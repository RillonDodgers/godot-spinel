// Static dispatch table generated from extension_api.json. A call carries a
// numeric slot, never a Ruby-supplied method name. Resolve and cache Godot's
// versioned MethodBind just like godot-cpp's generated classes.
#include <deque>
#include <string>
#include <godot_cpp/core/object.hpp>

struct NativeClass {
    const char *name;
    int parent;
    bool constructible;
    const char *singleton;
};
enum SlotKind { METHOD_SLOT, SIGNAL_SLOT, READ_SLOT, WRITE_SLOT };
struct NativeMethod {
    int owner, slot, declaring;
    const char *name;
    uint32_t hash;
    const char *arguments;
    int index;
    SlotKind kind;
    GDExtensionMethodBindPtr bind;
};
#include "bindings.inc"

static int native_type(Object *object) {
    if (!object) return 0;
    static const auto ids = [] {
        std::unordered_map<std::string, int> table;
        for (size_t i = 1; i < std::size(runtime_classes); ++i) table.emplace(runtime_classes[i].name, i);
        return table;
    }();
    auto found = ids.find(object->get_class().utf8().get_data());
    if (found != ids.end()) return found->second;
    // Extension-defined subclasses can still use their engine base.
    for (int i = int(std::size(runtime_classes)) - 1; i; --i)
        if (object->is_class(runtime_classes[i].name)) return i;
    return 0;
}

static NativeMethod *find_slot(int type, int slot) {
    while (type) {
        auto *last = std::end(runtime_methods);
        auto *it = std::lower_bound(std::begin(runtime_methods), last, std::pair(type, slot),
            [](const NativeMethod &m, auto key) { return std::pair(m.owner, m.slot) < key; });
        if (it != last && it->owner == type && it->slot == slot) return it;
        type = runtime_classes[type].parent;
    }
    return nullptr;
}

static int64_t expose(Object *object) {
    if (!object) return 0;
    uint64_t id = object->get_instance_id();
    if (auto *reference = Object::cast_to<RefCounted>(object)) {
        pending_refs.erase(id);
        resources.try_emplace(id, reference);
    }
    if (auto *node = Object::cast_to<Node>(object)) {
        while (node->get_parent()) node = node->get_parent();
        pending_nodes.erase(node->get_instance_id());
    }
    return int64_t(id);
}

extern "C" GDE_EXPORT int gs_type(int64_t id) {
    return native_type(ObjectDB::get_instance(id));
}

extern "C" GDE_EXPORT int64_t gs_construct(int type) {
    if (type < 1 || size_t(type) >= std::size(runtime_classes) || !runtime_classes[type].constructible) return 0;
    StringName name(runtime_classes[type].name);
    auto raw = gdextension_interface::classdb_construct_object2(name._native_ptr());
    if (!raw) return 0;
    auto *obj = internal::get_object_instance_binding(raw);
    auto id = expose(obj);
    if (Object::cast_to<Node>(obj)) created_nodes.insert(id);
    obj->notification(Object::NOTIFICATION_POSTINITIALIZE);
    return id;
}

// A separate frame per call lets a synchronous signal enter Ruby recursively.
// Ruby releases its frame in ensure, including conversion errors.
struct NativeCall {
    std::vector<Variant> values;
    std::vector<Variant> signal;
    std::string error;
};
static thread_local std::deque<NativeCall> calls;
static Variant &top_value() { return calls.back().values.back(); }
static void push_value(Variant value) { calls.back().values.push_back(value); }
extern "C" GDE_EXPORT void gs_begin() { calls.emplace_back(); }
extern "C" GDE_EXPORT void gs_signal_arg(int index) { push_value(calls.back().signal.at(index)); }
extern "C" GDE_EXPORT void gs_finish() { calls.pop_back(); }
extern "C" GDE_EXPORT void gs_pop() { calls.back().values.pop_back(); }
extern "C" GDE_EXPORT void gs_nil() { push_value(Variant()); }
extern "C" GDE_EXPORT void gs_bool(int v) { push_value(bool(v)); }
extern "C" GDE_EXPORT void gs_i64(int64_t v) { push_value(v); }
extern "C" GDE_EXPORT void gs_float(double v) { push_value(v); }
extern "C" GDE_EXPORT void gs_string(const char *s) { push_value(String::utf8(s)); }
extern "C" GDE_EXPORT int gs_object(int64_t id) {
    auto *obj = ObjectDB::get_instance(id);
    if (!obj) return 0;
    push_value(obj);
    return 1;
}
extern "C" GDE_EXPORT int gs_result_type() { return top_value().get_type(); }
extern "C" GDE_EXPORT int64_t gs_read_int() { return int64_t(top_value()); }
extern "C" GDE_EXPORT double gs_read_float() { return double(top_value()); }
extern "C" GDE_EXPORT const char *gs_read_string() { return as_utf8(String(top_value())); }
extern "C" GDE_EXPORT int64_t gs_read_object() { return expose(top_value().get_validated_object()); }
extern "C" GDE_EXPORT const char *gs_call_error() { return calls.back().error.c_str(); }
extern "C" GDE_EXPORT void gs_element(int index) {
    Array a = top_value();
    push_value(a[index]);
}
extern "C" GDE_EXPORT void gs_dict_element(int index, int key) {
    Dictionary d = top_value();
    Variant k = d.keys()[index];
    push_value(key ? k : d[k]);
}
extern "C" GDE_EXPORT int gs_length() {
    if (top_value().get_type() == Variant::DICTIONARY) return Dictionary(top_value()).size();
    if (top_value().get_type() != Variant::ARRAY) top_value() = Array(top_value());
    return Array(top_value()).size();
}

static bool construct_value(int type, Variant *items, int count, Variant &result) {
    std::vector<GDExtensionConstVariantPtr> args;
    for (int i = 0; i < count; ++i) args.push_back(&items[i]);
    GDExtensionCallError error{};
    gdextension_interface::variant_construct(GDExtensionVariantType(type), &result, args.data(), count, &error);
    return error.error == GDEXTENSION_CALL_OK;
}

extern "C" GDE_EXPORT int gs_compose(int type, int count) {
    auto &v = calls.back().values;
    if (count < 0 || size_t(count) > v.size()) return 0;
    size_t start = v.size() - count;
    Variant result;
    if (type == Variant::ARRAY) {
        Array a;
        a.resize(count);
        for (int i = 0; i < count; ++i) a[i] = v[start + i];
        result = a;
    } else if (type == Variant::DICTIONARY) {
        Dictionary d;
        for (int i = 0; i + 1 < count; i += 2) d[v[start+i]] = v[start+i+1];
        result = d;
    } else if (!construct_value(type, v.data() + start, count, result)) return 0;
    v.resize(start);
    push_value(result);
    return 1;
}

extern "C" GDE_EXPORT void gs_components() {
    auto &v = top_value();
    switch (v.get_type()) {
#define PARTS(type, cls, ...) case Variant::type: { cls x = v; v = Array{__VA_ARGS__}; break; }
        PARTS(VECTOR2, Vector2, x.x, x.y)
        PARTS(VECTOR2I, Vector2i, x.x, x.y)
        PARTS(VECTOR3, Vector3, x.x, x.y, x.z)
        PARTS(VECTOR3I, Vector3i, x.x, x.y, x.z)
        PARTS(VECTOR4, Vector4, x.x, x.y, x.z, x.w)
        PARTS(VECTOR4I, Vector4i, x.x, x.y, x.z, x.w)
        PARTS(RECT2, Rect2, x.position, x.size)
        PARTS(RECT2I, Rect2i, x.position, x.size)
        PARTS(TRANSFORM2D, Transform2D, x[0], x[1], x[2])
        PARTS(TRANSFORM3D, Transform3D, x.basis, x.origin)
        PARTS(PLANE, Plane, x.normal.x, x.normal.y, x.normal.z, x.d)
        PARTS(AABB, AABB, x.position, x.size)
        PARTS(QUATERNION, Quaternion, x.x, x.y, x.z, x.w)
        PARTS(BASIS, Basis, x.get_column(0), x.get_column(1), x.get_column(2))
        PARTS(PROJECTION, Projection, x[0], x[1], x[2], x[3])
        PARTS(COLOR, Color, x.r, x.g, x.b, x.a)
#undef PARTS
        default: break;
    }
}

static int variant_index(const std::string &name) {
    static const auto types = [] {
        std::unordered_map<std::string, int> map;
        for (int i = 1; i < Variant::VARIANT_MAX; ++i)
            map.emplace(Variant::get_type_name(Variant::Type(i)).utf8().get_data(), i);
        return map;
    }();
    auto it = types.find(name);
    return it == types.end() ? Variant::OBJECT : it->second;
}

static bool convert_argument(Variant &value, const std::string &name) {
    if (name == "Variant") return true;
    if (name.rfind("enum::", 0) == 0 || name.rfind("bitfield::", 0) == 0) return value.get_type() == Variant::INT;
    if (name.rfind("typedarray::", 0) == 0) {
        if (value.get_type() != Variant::ARRAY) return false;
        auto item = name.substr(12);
        int t = variant_index(item);
        Array source = value;
        Array typed;
        typed.set_typed(t, t == Variant::OBJECT ? StringName(item.c_str()) : StringName(), Variant());
        for (int i = 0; i < source.size(); ++i) {
            if (!convert_argument(source[i], item)) return false;
            typed.push_back(source[i]);
        }
        value = typed;
        return true;
    }
    int type = variant_index(name);
    if (type == Variant::OBJECT) {
        if (value.get_type() == Variant::NIL) return true;
        if (value.get_type() != Variant::OBJECT) return false;
        auto *obj = value.get_validated_object();
        return obj && obj->is_class(name.c_str());
    }
    if (value.get_type() == type) return true;
    if (type >= Variant::PACKED_BYTE_ARRAY && value.get_type() == Variant::ARRAY) {
        const char *items[] = {"int","int","int","float","float","String","Vector2","Vector3","Color","Vector4"};
        Array source = value;
        for (int i = 0; i < source.size(); ++i)
            if (!convert_argument(source[i], items[type - Variant::PACKED_BYTE_ARRAY])) return false;
    } else if (!Variant::can_convert_strict(value.get_type(), Variant::Type(type))) return false;
    Variant converted;
    if (!construct_value(type, &value, 1, converted)) return false;
    value = converted;
    return true;
}

extern "C" GDE_EXPORT int gs_invoke(int64_t id, int slot, int type) {
    auto &frame = calls.back();
    auto &values = frame.values;
    auto *obj = id ? ObjectDB::get_instance(id) : nullptr;
    if (!type) type = native_type(obj);
    if (type <= 0 || size_t(type) >= std::size(runtime_classes)) {
        frame.error = "Invalid or freed Godot receiver";
        return -1;
    }
    auto *method = find_slot(type, slot);
    if (!method) {
        frame.error = std::string("Unavailable method on ") + runtime_classes[type].name;
        return -1;
    }
    if (method->kind == SIGNAL_SLOT) {
        push_value(String(method->name));
        return *method->arguments ? 2 + std::count(method->arguments, method->arguments + strlen(method->arguments), ';') : 1;
    }
    Variant out;
    if (method->kind == READ_SLOT || method->kind == WRITE_SLOT) {
        if (!obj) return -1;
        if (method->kind == READ_SLOT) out = obj->get(method->name);
        else if (values.size() == 1) obj->set(method->name, values.front());
        else return -1;
    } else {
        auto &owner = runtime_classes[method->declaring];
        if (!method->bind) method->bind = internal::get_method_bind(owner.name, method->name, method->hash);
        if (!method->bind) {
            frame.error = std::string("Missing method bind: ") + owner.name + "." + method->name;
            return -1;
        }
        if (method->index != -1) values.insert(values.begin(), Variant(method->index));
        std::vector<GDExtensionConstVariantPtr> args;
        const char *spec = method->arguments;
        for (auto &value : values) {
            if (*spec) {
                auto *end = strchr(spec, ';');
                std::string expected(spec, end ? size_t(end - spec) : strlen(spec));
                if (!convert_argument(value, expected)) {
                    frame.error = std::string(owner.name) + "." + method->name + " expected " + expected;
                    return -1;
                }
                spec += expected.size() + (end ? 1 : 0);
            }
            args.push_back(&value);
        }
        GDExtensionObjectPtr receiver = obj ? obj->_owner : nullptr;
        if (!receiver && *owner.singleton)
            receiver = gdextension_interface::global_get_singleton(StringName(owner.singleton)._native_ptr());
        GDExtensionCallError error{};
        gdextension_interface::object_method_bind_call(method->bind, receiver, args.data(), int(args.size()), &out, &error);
        if (error.error != GDEXTENSION_CALL_OK) {
            frame.error = std::string(owner.name) + "." + method->name + " failed at argument " + std::to_string(error.argument);
            return -1;
        }
    }
    values.clear();
    push_value(out);
    return 0;
}

// RID, Callable and Signal are opaque, copyable Variant values.

extern "C" GDE_EXPORT int64_t gs_save_value() {
    auto id = --next_value;
    opaque_values.emplace(id, top_value());
    return id;
}
extern "C" GDE_EXPORT void gs_restore_value(int64_t id) {
    auto it = opaque_values.find(id);
    push_value(it == opaque_values.end() ? Variant() : it->second);
}
