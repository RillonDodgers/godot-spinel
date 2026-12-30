// Single-threaded, module-local handles for the pinned Spinel collector.
// The bridge holds Godot IDs and Ref values only. Ruby pointers never survive
// a module swap. Inject the trace step before finalization (see build_native.rb).
static void trace_bindings(int full);
#include "sp_gc.c"
#include <sys/mman.h>

extern int64_t gs_lifetime(int64_t id, int script);
extern void gs_retire(int64_t id);

typedef struct {
    int64_t id, group;
    sp_RbVal object;
    int script;
} Handle;

static Handle *handles;
static size_t used, capacity;

sp_RbVal sp_binding_get(sp_int id) {
    for (size_t i = used; i; --i)
        if (handles[i - 1].id == id && handles[i - 1].script >= 0)
            return handles[i - 1].object;
    return sp_box_nil();
}

void sp_binding_register(sp_int id, sp_RbVal value, sp_int script) {
    if (!id || value.tag != SP_TAG_OBJ) return;
    if (used == capacity) {
        capacity = capacity ? 2 * capacity : 64;
        handles = realloc(handles, capacity * sizeof(Handle));
        if (!handles) abort();
    }
    handles[used++] = (Handle){id, 0, value, (int)script};
}

void sp_binding_detach(sp_int id) {
    int active = 0;
    for (size_t i = 0; i < used; ++i) {
        if (handles[i].id == id && handles[i].script > 0) handles[i].script = -1;
        if (handles[i].script > 0) active++;
    }
    // The last detach can be the final call before reloading the module.
    if (!active) {
        sp_gc_full_next = 1;
        sp_gc_collect();
    }
}

sp_int sp_binding_count(sp_int nodes_only) {
    sp_int count = 0;
    for (size_t i = 0; i < used; ++i) {
        if (handles[i].script > nodes_only) count++;
    }
    return count;
}

static int reachable(const Handle *h, int full) {
    return sp_ivt_key_live(h->object.v.p, full);
}

// A detached branch is one reachability group. A script in one branch can
// hold a child in another, so drain new marks until no group gains a root.
static void trace_bindings(int full) {
    if (!used) return;
    for (size_t i = 0; i < used; ++i) {
        Handle *h = handles + i;
        h->group = gs_lifetime(h->id, h->script > 0);
        if (h->group == 0) sp_gc_mark(h->object.v.p);
    }
    for (;;) {
        sp_ivt_drain();
        if (sp_ivt_n) sp_ivt_mark(full, sp_ivt_drain);
        int changed = 0;
        for (size_t i = 0; i < used; ++i) {
            Handle *h = handles + i;
            if (h->group <= 0 || reachable(h, full)) continue;
            for (size_t j = 0; j < used; ++j) {
                if (handles[j].group == h->group && reachable(handles + j, full)) {
                    sp_gc_mark(h->object.v.p);
                    changed = 1;
                    break;
                }
            }
        }
        if (!changed) break;
    }
    size_t kept = 0;
    for (size_t i = 0; i < used; ++i) {
        Handle h = handles[i];
        if (reachable(&h, full)) handles[kept++] = h;
        else if (h.group > 0) gs_retire(h.group);
        else if (h.group == -2) gs_retire(h.id);
    }
    used = kept;
}

__attribute__((destructor)) static void release_collector(void) {
    used = 0;
    free(handles);
    if (sp_gc_mark_globals_hook) {
        sp_gc_mark_globals_hook = NULL;
        sp_gc_full_next = 1;
        sp_gc_collect();
    }
    free(sp_gc_mark_stack);
    free(sp_gc_roots_ext);
    if (sp_slab_base && sp_slab_cap && munmap((void *)sp_slab_base, sp_slab_cap) != 0)
        perror("Spinel slab release");
}
