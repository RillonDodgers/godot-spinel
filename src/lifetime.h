// Keep only native IDs across callbacks. Recheck the actual parent chain at
// collection time, including changes made from GDScript or engine code.
static std::unordered_set<uint64_t> created_nodes, pending_nodes, pending_refs;
static std::unordered_map<uint64_t, Ref<RefCounted>> resources;
static int64_t next_value = 0;
static std::unordered_map<int64_t, Variant> opaque_values;

extern "C" GDE_EXPORT int64_t gs_lifetime(int64_t id, int script) {
    if (resources.count(id) || opaque_values.count(id)) return -2;
    Object *object = ObjectDB::get_instance(id);
    auto *node = Object::cast_to<Node>(object);
    if (!node) return script && object ? 0 : -1;
    auto *root = node;
    while (auto *parent = root->get_parent()) root = parent;
    uint64_t key = root->get_instance_id();
    if (created_nodes.count(key)) return key;
    // Parented objects keep their script identity and ownership record.
    return script || created_nodes.count(id) ? 0 : -1;
}

extern "C" GDE_EXPORT void gs_retire(int64_t id) {
    if (resources.count(id) || opaque_values.count(id)) pending_refs.insert(id);
    if (created_nodes.count(id)) pending_nodes.insert(id);
}

static void drain_releases() {
    auto nodes = std::exchange(pending_nodes, {});
    for (auto id : nodes) {
        auto *node = Object::cast_to<Node>(ObjectDB::get_instance(id));
        if (node && !node->get_parent() && !node->is_queued_for_deletion() && created_nodes.count(id))
            node->queue_free();
    }
    auto refs = std::exchange(pending_refs, {});
    for (auto id : refs) {
        resources.erase(id);
        opaque_values.erase(id);
    }
    for (auto it = created_nodes.begin(); it != created_nodes.end();) {
        if (!ObjectDB::get_instance(*it)) it = created_nodes.erase(it);
        else ++it;
    }
}
