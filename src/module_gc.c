// Spinel 2026.12.22.1 has no embedding shutdown hook. Compile the pinned
// single-threaded collector in this unit instead of pulling sp_gc.o from
// the archive so we can release its private mark stack on module unload.
#include "sp_gc.c"
#include <sys/mman.h>

__attribute__((destructor)) static void release_collector(void) {
    // The generated registries still root their hash buffers after detach.
    // Let Spinel finalize them while their code and heap are both available.
    if (sp_gc_mark_globals_hook) {
        sp_gc_mark_globals_hook = NULL;
        sp_gc_full_next = 1;
        sp_gc_collect();
    }
    free(sp_gc_mark_stack);
    free(sp_gc_roots_ext);
    // sp_slab_reserve in sp_slab.c uses mmap on both supported hosts.
    if (sp_slab_base && sp_slab_cap && munmap((void *)sp_slab_base, sp_slab_cap) != 0)
        perror("Spinel slab release");
}
