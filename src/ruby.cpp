#include "scripts.h"
#include "fingerprint.h"
#if !defined(SPINEL_STATIC_GAME) && !defined(_WIN32)
#include <dlfcn.h>
#endif
#include <signal.h>
#include <unistd.h>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/project_settings.hpp>
#include <algorithm>
#include <charconv>
#include <cmath>
#include <cstring>
#include <optional>
#include <regex>
#include <vector>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/classes/control.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/engine_debugger.hpp>
#include <godot_cpp/variant/callable_method_pointer.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/label.hpp>
#include <godot_cpp/classes/resource_format_loader.hpp>
#include <godot_cpp/classes/resource_format_saver.hpp>
#include <godot_cpp/classes/resource_loader.hpp>
#include <godot_cpp/classes/resource_saver.hpp>
#include <godot_cpp/classes/script_extension.hpp>
#include <godot_cpp/classes/script_language_extension.hpp>
#include <godot_cpp/core/gdextension_interface_loader.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
using namespace godot;

#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/classes/window.hpp>
#include <godot_cpp/classes/packed_scene.hpp>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#undef ERROR
#undef OK
#endif


#include "lifetime.h"

static thread_local Object *current;
static CharString result_text;

static const char *as_utf8(const String &s) {
    result_text = s.utf8();
    return result_text.get_data();
}

static Node *lookup(uint64_t root_id, const char *path) {
    Object *owner = ObjectDB::get_instance(root_id);
    auto *tree = Object::cast_to<SceneTree>(owner);
    Node *root = tree ? tree->get_root() : Object::cast_to<Node>(owner);
    return root ? root->get_node_or_null(NodePath(String::utf8(path))) : nullptr;
}

extern "C" GDE_EXPORT uint64_t gs_current_id() {
    ERR_FAIL_NULL_V(current, 0);
    return current->get_instance_id();
}
extern "C" GDE_EXPORT uint64_t gs_child_id(uint64_t root_id, const char *base, const char *path, const char *type) {
    Node *parent = lookup(root_id, base);
    Node *child = parent ? parent->get_node_or_null(NodePath(String::utf8(path))) : nullptr;
    return child && child->is_class(String::utf8(type)) ? child->get_instance_id() : 0;
}
static uint64_t borrow_node(Node *node) {
    return node ? node->get_instance_id() : 0;
}

extern "C" GDE_EXPORT int gs_object_valid(uint64_t id, const char *type) {
    Object *object = ObjectDB::get_instance(id);
    return object && object->is_class(String::utf8(type));
}

static uint64_t retain_resource(const Ref<RefCounted> &resource);
#include "bindings.inc"

extern "C" GDE_EXPORT void gs_queue_free(uint64_t id) {
    auto *node = Object::cast_to<Node>(ObjectDB::get_instance(id));
    ERR_FAIL_NULL(node);
    node->queue_free();
}

extern "C" GDE_EXPORT uint64_t gs_spawn_scene(uint64_t parent_id, const char *path, const char *name, double x, double y) {
    auto *parent = Object::cast_to<Node>(ObjectDB::get_instance(parent_id));
    ERR_FAIL_NULL_V(parent, 0);
    Ref<PackedScene> scene = ResourceLoader::get_singleton()->load(String::utf8(path));
    ERR_FAIL_COND_V(scene.is_null(), 0);
    Node *node = scene->instantiate();
    ERR_FAIL_NULL_V(node, 0);
    auto *child = Object::cast_to<Node2D>(node);
    if (!child) {
        memdelete(node);
        ERR_FAIL_V_MSG(0, "spawn_scene requires a Node2D root");
    }
    child->set_name(String::utf8(name));
    child->set_position(Vector2(x, y));
    uint64_t id = child->get_instance_id();
    parent->add_child(child);
    return id;
}

extern "C" GDE_EXPORT void gs_set_text(uint64_t root_id, const char *path, const char *value) {
    Label *label = Object::cast_to<Label>(lookup(root_id, path));
    ERR_FAIL_NULL_MSG(label, "Ruby expected a Label at " + String::utf8(path));
    label->set_text(String::utf8(value));
}
extern "C" GDE_EXPORT const char *gs_get_text(uint64_t root_id, const char *path) {
    auto *label = Object::cast_to<Label>(lookup(root_id, path));
    return label ? as_utf8(label->get_text()) : "";
}
extern "C" GDE_EXPORT const char *gs_script_path(uint64_t root_id, const char *path) {
    Node *node = lookup(root_id, path);
    ERR_FAIL_NULL_V(node, "");
    Ref<Script> script = node->get_script();
    return script.is_valid() ? as_utf8(script->get_path()) : "";
}
extern "C" GDE_EXPORT const char *gs_node_class(uint64_t root_id, const char *path) {
    Node *node = lookup(root_id, path);
    return node ? as_utf8(node->get_class()) : "";
}
extern "C" GDE_EXPORT void gs_set_process(uint64_t root_id, const char *path, int enabled) {
    Node *node = lookup(root_id, path);
    ERR_FAIL_NULL(node);
    node->set_process(enabled != 0);
}
extern "C" GDE_EXPORT void gs_set_script(uint64_t root_id, const char *path, const char *resource) {
    Node *node = lookup(root_id, path);
    ERR_FAIL_NULL(node);
    if (!*resource) {
        node->set_script(Variant());
        return;
    }
    Ref<Script> script = ResourceLoader::get_singleton()->load(String::utf8(resource));
    ERR_FAIL_COND(script.is_null());
    node->set_script(script);
    node->set_process(node->has_method("_process"));
    node->set_physics_process(node->has_method("_physics_process"));
}
extern "C" GDE_EXPORT int gs_add_scene(const char *path, const char *name) {
    auto *tree = Object::cast_to<SceneTree>(current);
    ERR_FAIL_NULL_V(tree, 0);
    Ref<PackedScene> scene = ResourceLoader::get_singleton()->load(String::utf8(path));
    if (scene.is_null()) return 0;
    Node *node = scene->instantiate();
    ERR_FAIL_NULL_V(node, 0);
    node->set_name(String::utf8(name));
    tree->get_root()->add_child(node);
    return 1;
}
extern "C" GDE_EXPORT void gs_quit(int code) {
    auto *tree = Object::cast_to<SceneTree>(current);
    ERR_FAIL_NULL(tree);
    tree->quit(code);
}

struct Export {
    PropertyInfo property;
    Variant initial;

    Export(const char *name, const Variant &value) :
        property(value.get_type(), name, PROPERTY_HINT_NONE, "",
                 PROPERTY_USAGE_DEFAULT | PROPERTY_USAGE_SCRIPT_VARIABLE), initial(value) {}
};

// Intern once while Godot is alive. These belong to the bridge, so no
// StringName or gameplay-module pointer survives extension shutdown.
struct CallbackNames {
    StringName process{"_process"}, physics{"_physics_process"};
    StringName ready{"_ready"}, initialize{"_initialize"};
    StringName exiting{"_spinel_source_exiting"};
    StringName signal{"_spinel_signal"}, notify{"_spinel_notify"};
};
static std::optional<CallbackNames> callbacks_by_name;

int ScriptInfo::arity(const StringName &method) const {
    const auto &names = *callbacks_by_name;
    if (processes && method == names.process) return 1;
    if (physics && method == names.physics) return 1;
    if (method == names.signal) return 2;
    if (method == names.notify || method == names.exiting) return 1;
    if (has_start && method == (std::strcmp(start, "_ready") == 0 ? names.ready : names.initialize)) return 0;
    return -1;
}

static thread_local struct Instance *active_instance = nullptr;
// A module owns its Spinel kernel, GC roots, dispatch code and script table.
// Keep its handle alive for every attachment, including nested notifications.
#ifndef SPINEL_STATIC_GAME
#ifdef _WIN32
static HMODULE game_handle = nullptr;
static void close_game(HMODULE handle) { FreeLibrary(handle); }
#else
static void *game_handle = nullptr;
static void close_game(void *handle) { dlclose(handle); }
#endif
#endif
static const GameAPI *game = nullptr;
static unsigned live_instances = 0;
static uint64_t generation = 0;
static bool switching = false;

#ifndef SPINEL_STANDALONE
static void *open_game(const String &path) {
    if (!game_handle) return dlopen(path.utf8().get_data(), RTLD_NOW | RTLD_LOCAL);

    // dlopen can return the existing image for the same pathname even after
    // atomic replacement. Give each candidate a fresh inode beside the bridge.
    auto bytes = FileAccess::get_file_as_bytes(path);
    if (bytes.is_empty()) return nullptr;
    auto name = (path.get_base_dir() + "/.spinel-XXXXXX").utf8();
    int fd = mkstemp(name.ptrw());
    if (fd < 0) return nullptr;
    int64_t offset = 0;
    while (offset < bytes.size()) {
        ssize_t count = write(fd, bytes.ptr() + offset, bytes.size() - offset);
        if (count <= 0) break;
        offset += count;
    }
    bool ready = close(fd) == 0 && offset == bytes.size();
    void *handle = ready ? dlopen(name.get_data(), RTLD_NOW | RTLD_LOCAL) : nullptr;
    unlink(name.get_data());
    return handle;
}

#if defined(__APPLE__) && defined(SPINEL_PACKAGED)
static constexpr const char *game_path = "res://.godot/spinel/libgame.dylib";
#elif defined(__APPLE__)
static constexpr const char *game_path = "res://addons/godot_spinel/libgame.dylib";
#else
static constexpr const char *game_path = "res://.godot/spinel/libgame.so";
#endif
#endif

#ifdef SPINEL_STATIC_GAME
extern "C" const GameAPI *spinel_game();
#endif

static Error load_game(const char *prepared = nullptr) {
    auto *os = OS::get_singleton();
    if (Engine::get_singleton()->is_editor_hint() || os->get_thread_caller_id() != os->get_main_thread_id())
        return ERR_UNAVAILABLE;
    if (switching || live_instances || active_instance) return ERR_BUSY;
#ifndef _WIN32
    // Spinel constructors and stack guard initialization can install fault
    // handlers. Never leave a process-wide pointer into an unloadable module.
    struct sigaction segv, bus;
    if (sigaction(SIGSEGV, nullptr, &segv) || sigaction(SIGBUS, nullptr, &bus)) return ERR_UNAVAILABLE;
#endif
    switching = true;
#ifdef SPINEL_STATIC_GAME
    const GameAPI *next = spinel_game();
#elif defined(_WIN32)
    String path = ProjectSettings::get_singleton()->globalize_path("res://.godot/spinel/libgame.dll");
    auto candidate = LoadLibraryExW(path.wide_string().get_data(), nullptr,
            LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    auto query = candidate ? reinterpret_cast<const GameAPI *(*)()>(GetProcAddress(candidate, "spinel_game")) : nullptr;
    const GameAPI *next = query ? query() : nullptr;
#else
    dlerror();
#ifndef SPINEL_STANDALONE
    void *candidate = prepared ? dlopen(prepared, RTLD_NOW | RTLD_LOCAL)
                               : open_game(ProjectSettings::get_singleton()->globalize_path(game_path));
#else
    // Both signed libraries are siblings in Contents/Frameworks.
    void *candidate = dlopen("@loader_path/libgame.dylib", RTLD_NOW | RTLD_LOCAL);
#endif
    auto query = candidate ? reinterpret_cast<const GameAPI *(*)()>(dlsym(candidate, "spinel_game")) : nullptr;
    const GameAPI *next = query ? query() : nullptr;
#endif
    bool valid = next && next != game && next->abi == GAME_ABI && next->bindings &&
                 std::strcmp(next->bindings, SPINEL_BINDINGS) == 0 && next->current_id == gs_current_id &&
                 next->initialize && next->dispatch && next->scripts && next->initialize();
#ifndef _WIN32
    sigaction(SIGSEGV, &segv, nullptr);
    sigaction(SIGBUS, &bus, nullptr);
#endif
    Error result = OK;
    if (valid) {
#ifndef SPINEL_STATIC_GAME
        auto previous = game_handle;
        game_handle = candidate;
#endif
        game = next;
        ++generation;
#ifdef SPINEL_STATIC_GAME
    } else {
        result = ERR_INVALID_DATA;
#else
        if (previous) close_game(previous);
    } else if (candidate || next) {
        if (candidate) close_game(candidate);
        result = ERR_INVALID_DATA;
    } else {
#ifdef _WIN32
        WARN_PRINT(path + " failed to load. Windows error " + String::num_int64(GetLastError()));
#else
        if (const char *error = dlerror()) WARN_PRINT(String::utf8(error));
#endif
        result = ERR_CANT_OPEN;
#endif
    }
    switching = false;
    return result;
}

static const ScriptInfo *find_script(const String &path) {
    if (!game) return nullptr;
    const auto utf8 = path.utf8();
    for (unsigned i = 0; i < game->script_count; ++i)
        if (std::strcmp(utf8.get_data(), game->scripts[i].path) == 0) return &game->scripts[i];
    return nullptr;
}

#include "export_rules.inc"

static String source_base(const String &source) {
    for (const String &line : source.split("\n")) {
        String code = line.get_slice("#", 0).strip_edges().replace("\t", " ");
        if (!code.begins_with("class ")) continue;
        String base = code.get_slice("<", 1).strip_edges();
        if (base.begins_with("Godot::")) return base.trim_prefix("Godot::");
    }
    return {};
}

// In the editor read declarations from the current buffer. The game reads
// only the declarations linked alongside its compiled Ruby dispatch table.
static int parse_exports(const String &source, std::vector<Export> &items, bool editor = false) {
    if (!source.contains("export")) return 0;
    static const std::regex declaration(export_pattern);
    const char *reserved = "";
    if (editor) {
        String base = source_base(source);
        for (const auto &rule : export_reserved)
            if (base == rule.base) reserved = rule.names;
    }
    int number = 0;
    for (const String &line : source.split("\n")) {
        ++number;
        String text = line.strip_edges();
        if (text != "export" && !text.begins_with("export ") && !text.begins_with("export\t")) continue;
        std::string code(text.utf8().get_data());
        std::smatch match;
        if (!std::regex_match(code, match, declaration)) return number;
        std::string name = match[1].str();
        if (std::strstr(reserved, (" " + name + " ").c_str())) return number;
        for (const auto &item : items)
            if (item.property.name == StringName(name.c_str())) return number;
        String token = String::utf8(match[2].str().c_str());
        Variant value;
        if (token == "true" || token == "false") {
            value = token == "true";
        } else if (token.begins_with("\"") || token.begins_with("'")) {
            if (token.contains("#{")) return number;
            value = token.substr(1, token.length() - 2);
        } else if (token.contains(".")) {
            double real = token.to_float();
            if (!std::isfinite(real)) return number;
            value = real;
        } else {
            int64_t integer;
            std::string digits = match[2].str();
            if (std::from_chars(digits.data(), digits.data() + digits.size(), integer).ec != std::errc()) return number;
            value = integer;
        }
        items.emplace_back(name.c_str(), value);
    }
    return 0;
}

static ScriptLanguage *language;
static bool watching = false;
static PackedStringArray extensions() {
    PackedStringArray result;
    result.append("rb");
    return result;
}

class RubyScript : public ScriptExtension {
    GDCLASS(RubyScript, ScriptExtension)
    String source;
    mutable uint64_t exports_generation = 0;
    mutable bool exports_loaded = false;
    mutable std::vector<Export> exports;
    mutable std::vector<GDExtensionPropertyInfo> properties;
    mutable std::vector<void *> placeholders;

    void update_placeholder(void *placeholder) const {
        auto list = _get_script_property_list();
        Dictionary defaults;
        for (const auto &item : exports) defaults[item.property.name] = item.initial;
        gdextension_interface::placeholder_script_instance_update(placeholder, list._native_ptr(), defaults._native_ptr());
    }

protected:
    static void _bind_methods() {}
public:
    const std::vector<Export> &get_exports() const {
        // PackedScene and Script resources can survive a scene teardown.
        if (exports_generation != generation) {
            exports_generation = generation;
            properties.clear();
            exports.clear();
            exports_loaded = false;
        }
        if (!exports_loaded && !get_path().is_empty()) {
            exports_loaded = true;
            const auto *info = find_script(get_path());
            if (info && *info->declarations) {
                ERR_FAIL_COND_V(parse_exports(String::utf8(info->declarations), exports), exports);
                for (const auto &item : exports)
                    properties.push_back(item.property._to_gdextension());
            }
        }
        return exports;
    }
    const GDExtensionPropertyInfo *property_list(uint32_t *count) const {
        *count = get_exports().size();
        return properties.data();
    }
    int export_index(const StringName &name) const {
        const auto &items = get_exports();
        for (size_t i = 0; i < items.size(); i++)
            if (items[i].property.name == name) return int(i);
        return -1;
    }
    bool _can_instantiate() const override {
        return !Engine::get_singleton()->is_editor_hint() && !switching && find_script(get_path());
    }
    StringName _get_instance_base_type() const override {
        // An open editor can have an older compiled table than the source on disk.
        if (!Engine::get_singleton()->is_editor_hint()) {
            if (const auto *info = find_script(get_path())) return info->base;
        }
        return source_base(source);
    }
    ScriptLanguage *_get_language() const override { return language; }
    void *_instance_create(Object *obj) const override;
    void *_placeholder_instance_create(Object *obj) const override {
        auto *placeholder = gdextension_interface::placeholder_script_instance_create(language->_owner, _owner, obj->_owner);
        if (placeholder) {
            placeholders.push_back(placeholder);
            update_placeholder(placeholder);
        }
        return placeholder;
    }
    bool _instance_has(Object *obj) const override {
        return obj && Object::cast_to<RubyScript>((Object *)obj->get_script()) == this;
    }
    bool _has_source_code() const override { return true; }
    String _get_source_code() const override { return source; }
    void _set_source_code(const String &code) override {
        if (code == source) return;
        source = code;
        _update_exports();
    }
    bool _is_valid() const override { return true; }
    bool _has_method(const StringName &name) const override {
        const auto *info = find_script(get_path());
        return info && info->arity(name) >= 0;
    }
    Error _reload(bool) override {
        _update_exports();
        return OK;
    }
    Variant _get_rpc_config() const override { return Dictionary(); }
    bool _editor_can_reload_from_file() override { return true; }
    void _placeholder_erased(void *placeholder) override {
        auto it = std::find(placeholders.begin(), placeholders.end(), placeholder);
        if (it != placeholders.end()) placeholders.erase(it);
    }
    Ref<Script> _get_base_script() const override { return {}; }
    StringName _get_global_name() const override { return {}; }
    bool _inherits_script(const Ref<Script> &p_script) const override { return {}; }
    StringName _get_doc_class_name() const override { return {}; }
    TypedArray<Dictionary> _get_documentation() const override { return {}; }
    String _get_class_icon_path() const override { return {}; }
    bool _has_static_method(const StringName &p_method) const override { return {}; }
    Variant _get_script_method_argument_count(const StringName &method) const override {
        const auto *info = find_script(get_path());
        int count = info ? info->arity(method) : -1;
        return count < 0 ? Variant() : Variant(count);
    }
    Dictionary _get_method_info(const StringName &p_method) const override { return {}; }
    bool _is_tool() const override { return {}; }
    bool _is_abstract() const override { return {}; }
    bool _has_script_signal(const StringName &p_signal) const override { return {}; }
    TypedArray<Dictionary> _get_script_signal_list() const override { return {}; }
    bool _has_property_default_value(const StringName &name) const override { return export_index(name) >= 0; }
    Variant _get_property_default_value(const StringName &name) const override {
        int index = export_index(name);
        return index < 0 ? Variant() : exports[index].initial;
    }
    void _update_exports() override {
        if (!Engine::get_singleton()->is_editor_hint()) return;
        std::vector<Export> next;
        if (parse_exports(source, next, true)) return; // Keep valid fields during incomplete edits.
        bool same = exports_loaded && next.size() == exports.size();
        for (size_t i = 0; same && i < next.size(); ++i)
            same = next[i].property.name == exports[i].property.name &&
                   next[i].property.type == exports[i].property.type && next[i].initial == exports[i].initial;
        if (same) return;
        exports_loaded = true;
        exports = std::move(next);
        for (void *placeholder : placeholders) update_placeholder(placeholder);
    }
    TypedArray<Dictionary> _get_script_method_list() const override { return {}; }
    TypedArray<Dictionary> _get_script_property_list() const override {
        TypedArray<Dictionary> list;
        for (const auto &item : get_exports()) list.append(Dictionary(item.property));
        return list;
    }
    int32_t _get_member_line(const StringName &p_member) const override { return {}; }
    Dictionary _get_constants() const override { return {}; }
    TypedArray<StringName> _get_members() const override { return {}; }
    bool _is_placeholder_fallback_enabled() const override { return {}; }
};

class RubyLanguage : public ScriptLanguageExtension {
    GDCLASS(RubyLanguage, ScriptLanguageExtension)
protected:
    static void _bind_methods() {
#ifndef SPINEL_STANDALONE
        ClassDB::bind_method(D_METHOD("reload_gameplay"), &RubyLanguage::reload_gameplay);
#endif
    }
public:
#ifndef SPINEL_STANDALONE
    Error reload_gameplay() { return load_game(); }
#endif
    String _get_name() const override { return "Ruby"; }
    String _get_type() const override { return "RubyScript"; }
    String _get_extension() const override { return "rb"; }
    PackedStringArray _get_recognized_extensions() const override { return extensions(); }
    mutable Ref<RubyScript> pending;
    Object *_create_script() const override { pending.instantiate(); return pending.ptr(); }
    Ref<Script> _make_template(const String &, const String &name, const String &parent) const override {
        Ref<RubyScript> script;
        script.instantiate();
        String klass = name.to_pascal_case();
        if (klass.is_empty()) klass = "Main";
        // Use the nearest generated script base, including non-CanvasItem nodes like Timer.
        String base;
        for (StringName type = parent; base.is_empty() && !type.is_empty(); type = ClassDB::get_parent_class(type)) {
            for (const auto &rule : export_reserved) {
                if (type == StringName(rule.base)) {
                    base = rule.base;
                    break;
                }
            }
        }
        if (base.is_empty()) base = "Control";
        script->_set_source_code("class " + klass + " < Godot::" + base + "\n  def _ready\n  end\nend\n");
        return script;
    }
    PackedStringArray _get_comment_delimiters() const override {
        PackedStringArray result;
        result.append("#");
        return result;
    }
    PackedStringArray _get_string_delimiters() const override {
        PackedStringArray result;
        result.append("\" \"");
        result.append("' '");
        return result;
    }
    Dictionary _validate(const String &code, const String &path, bool, bool, bool, bool) const override {
        Dictionary result;
        std::vector<Export> fields;
        int line = parse_exports(code, fields, true);
        result["valid"] = line == 0; // Spinel checks the full Ruby program at build time.
        if (line) {
            Dictionary error;
            error["path"] = path;
            error["line"] = line;
            error["column"] = 1;
            error["message"] = "Invalid, reserved or duplicate export. Expected export :name, default: literal";
            Array errors;
            errors.append(error);
            result["errors"] = errors;
        }
        return result;
    }
    String _auto_indent_code(const String &code, int32_t, int32_t) const override { return code; }
    int32_t _find_function(const String &, const String &) const override { return -1; }
    Error _open_in_external_editor(const Ref<Script> &, int32_t, int32_t) override { return ERR_UNAVAILABLE; }
    void _init() override { }
    void _finish() override { pending.unref(); }
    PackedStringArray _get_reserved_words() const override { return {}; }
    bool _is_control_flow_keyword(const String &p_keyword) const override { return {}; }
    PackedStringArray _get_doc_comment_delimiters() const override { return {}; }
    TypedArray<Dictionary> _get_built_in_templates(const StringName &p_object) const override { return {}; }
    bool _is_using_templates() override { return {}; }
    String _validate_path(const String &p_path) const override { return {}; }
    bool _has_named_classes() const override { return {}; }
    bool _supports_builtin_mode() const override { return {}; }
    bool _supports_documentation() const override { return {}; }
    bool _can_inherit_from_file() const override { return {}; }
    String _make_function(const String &p_class_name, const String &p_function_name, const PackedStringArray &p_function_args) const override { return {}; }
    bool _can_make_function() const override { return {}; }
    bool _overrides_external_editor() override { return {}; }
    ScriptLanguage::ScriptNameCasing _preferred_file_name_casing() const override { return {}; }
    Dictionary _complete_code(const String &p_code, const String &p_path, Object *) const override { return {}; }
    Dictionary _lookup_code(const String &, const String &, const String &, Object *) const override {
        // Godot validates both fields even when symbol lookup is unavailable.
        Dictionary reply;
        reply["result"] = ERR_UNAVAILABLE;
        reply["type"] = LOOKUP_RESULT_SCRIPT_LOCATION;
        return reply;
    }
    void _add_global_constant(const StringName &p_name, const Variant &p_value) override { }
    void _add_named_global_constant(const StringName &p_name, const Variant &p_value) override { }
    void _remove_named_global_constant(const StringName &p_name) override { }
    void _thread_enter() override { }
    void _thread_exit() override { }
    String _debug_get_error() const override { return {}; }
    int32_t _debug_get_stack_level_count() const override { return {}; }
    int32_t _debug_get_stack_level_line(int32_t) const override { return {}; }
    String _debug_get_stack_level_function(int32_t) const override { return {}; }
    String _debug_get_stack_level_source(int32_t) const override { return {}; }
    Dictionary _debug_get_stack_level_locals(int32_t, int32_t, int32_t) override { return {}; }
    Dictionary _debug_get_stack_level_members(int32_t, int32_t, int32_t) override { return {}; }
    void *_debug_get_stack_level_instance(int32_t) override { return {}; }
    Dictionary _debug_get_globals(int32_t, int32_t) override { return {}; }
    String _debug_parse_stack_level_expression(int32_t, const String &p_expression, int32_t, int32_t) override { return {}; }
    TypedArray<Dictionary> _debug_get_current_stack_info() override { return {}; }
    void _reload_all_scripts() override { }
    void _reload_scripts(const Array &changed, bool) override {
        if (!Engine::get_singleton()->is_editor_hint()) return;
        for (int i = 0; i < changed.size(); ++i) {
            Ref<RubyScript> script = changed[i];
            if (script.is_null()) continue;
            auto file = FileAccess::open(script->get_path(), FileAccess::READ);
            if (file.is_valid()) script->_set_source_code(file->get_as_text());
        }
    }
    void _reload_tool_script(const Ref<Script> &p_script, bool) override { }
    TypedArray<Dictionary> _get_public_functions() const override { return {}; }
    Dictionary _get_public_constants() const override { return {}; }
    TypedArray<Dictionary> _get_public_annotations() const override { return {}; }
    void _profiling_start() override { }
    void _profiling_stop() override { }
    void _profiling_set_save_native_calls(bool) override { }
#ifndef SPINEL_STANDALONE
    String requested_game;

    bool capture(const String &message, const Array &data) {
        if (message != "reload" || data.size() != 1) return false;
        // Debugger messages can arrive inside a callback. Only queue work here.
        requested_game = data[0];
        return true;
    }

    void _frame() override {
        if (requested_game.is_empty() || active_instance || switching) return;
        auto *tree = Object::cast_to<SceneTree>(Engine::get_singleton()->get_main_loop());
        Node *scene = tree ? tree->get_current_scene() : nullptr;
        if (!scene || scene->is_queued_for_deletion()) return;
        String digest = requested_game;
        requested_game = String();
        String path = scene->get_scene_file_path();
        Ref<PackedScene> packed;
        if (!path.is_empty()) packed = ResourceLoader::get_singleton()->load(path);
        ERR_FAIL_COND_MSG(packed.is_null(), "Spinel: cannot restart unsaved scene");
        // Pin the exact, prewarmed inode across verification and teardown.
        // Each watch build is atomically published under a fresh inode.
        String installed = ProjectSettings::get_singleton()->globalize_path(game_path);
        auto name = (installed.get_base_dir() + "/.spinel-XXXXXX").utf8();
        int fd = mkstemp(name.ptrw());
        ERR_FAIL_COND_MSG(fd < 0, "Spinel: cannot reserve gameplay path");
        close(fd);
        unlink(name.get_data());
        ERR_FAIL_COND_MSG(link(installed.utf8().get_data(), name.get_data()) != 0, "Spinel: cannot pin gameplay");
        if (FileAccess::get_sha256(String::utf8(name.get_data())) != digest) {
            unlink(name.get_data());
            WARN_PRINT("Spinel: skipped superseded gameplay build");
            return;
        }
        tree->unload_current_scene();
        Error status = load_game(name.get_data());
        unlink(name.get_data());
        if (status != OK)
            WARN_PRINT(String("Spinel: gameplay reload rejected, restoring previous code. Error ") + String::num_int64(status));
        ERR_FAIL_COND_MSG(tree->change_scene_to_packed(packed) != OK, "Spinel: scene restart failed");
        if (status == OK) UtilityFunctions::print("Spinel: loaded generation ", generation, " for ", path);
    }
#else
    void _frame() override {}
#endif
    bool _handles_global_class_type(const String &p_type) const override { return {}; }
    Dictionary _get_global_class_name(const String &p_path) const override { return {}; }
};

class RubyLoader : public ResourceFormatLoader {
    GDCLASS(RubyLoader, ResourceFormatLoader)
protected:
    static void _bind_methods() {}
public:
    PackedStringArray _get_recognized_extensions() const override { return extensions(); }
    bool _handles_type(const StringName &type) const override {
        return type == StringName("RubyScript") || type == StringName("Script");
    }
    String _get_resource_type(const String &path) const override {
        return path.get_extension() == "rb" ? "RubyScript" : "";
    }
    Variant _load(const String &path, const String &, bool, int32_t) const override {
        auto file = FileAccess::open(path, FileAccess::READ);
        if (file.is_null()) return FileAccess::get_open_error();
        Ref<RubyScript> script;
        script.instantiate();
        script->_set_source_code(file->get_as_text());
        return script;
    }
};

class RubySaver : public ResourceFormatSaver {
    GDCLASS(RubySaver, ResourceFormatSaver)
protected:
    static void _bind_methods() {}
public:
    bool _recognize(const Ref<Resource> &resource) const override {
        return Object::cast_to<RubyScript>(resource.ptr()) != nullptr;
    }
    PackedStringArray _get_recognized_extensions(const Ref<Resource> &) const override { return extensions(); }
    Error _save(const Ref<Resource> &resource, const String &path, uint32_t) override {
        Ref<RubyScript> script = resource;
        if (script.is_null()) return ERR_INVALID_PARAMETER;
        auto file = FileAccess::open(path, FileAccess::WRITE);
        if (file.is_null()) return FileAccess::get_open_error();
        file->store_string(script->_get_source_code());
        file->flush();
        return file->get_error();
    }
};

// Numeric events match the dispatch cases generated in generate.rb.
enum Event { ATTACH, DETACH, START, PROCESS, PHYSICS, SIGNAL_EVENT, DISCONNECT };
struct Connection {
    uint64_t source;
    StringName name;
    Callable callback;
};
struct Instance {
    Object *owner;
    Ref<RubyScript> script;
    const ScriptInfo *info;
    int64_t id;

    // The current callback's attachment owns one reference per returned ID.
    // No Ruby pointer or gameplay-module destructor crosses a reload.
    std::unordered_map<uint64_t, Ref<RefCounted>> retained;
    std::vector<Connection> connections;
    std::vector<Variant> values;

    // Only SceneTree callbacks return a quit flag or quit on exceptions.
    // The owner cannot change during this attachment.
    SceneTree *tree = Object::cast_to<SceneTree>(owner);

    int slot(const void *name) const {
        return script->export_index(*static_cast<const StringName *>(name));
    }

    bool send(Event event, double delta = 0, int token = 0, int64_t argument = 0) {
        Instance *previous_instance = active_instance;
        active_instance = this;
        Object *previous = current;
        current = owner;
        bool ok = game->dispatch(int(info - game->scripts), id, event, delta, token, argument);
        active_instance = previous_instance;
        current = previous;
        if (!previous_instance) drain_releases();
        return ok;
    }
};
static uint64_t retain_resource(const Ref<RefCounted> &resource) {
    if (!active_instance || resource.is_null()) return 0;
    uint64_t id = resource->get_instance_id();
    active_instance->retained.emplace(id, resource);
    return id;
}

extern "C" GDE_EXPORT int gs_release_resource(uint64_t id) {
    return active_instance && active_instance->retained.erase(id) != 0;
}

// Resolve the receiving node, including cross-script calls. During initialize
// Godot has not attached its ScriptInstance yet, so use the active attachment.
static Variant *export_value(uint64_t id, int script, int slot) {
    Object *owner = ObjectDB::get_instance(id);
    ERR_FAIL_NULL_V(owner, nullptr);
    auto *instance = owner == current ? active_instance :
        static_cast<Instance *>(gdextension_interface::object_get_script_instance(owner->_owner, language->_owner));
    ERR_FAIL_NULL_V(instance, nullptr);
    ERR_FAIL_COND_V(instance->info - game->scripts != script, nullptr);
    ERR_FAIL_INDEX_V(slot, int(instance->values.size()), nullptr);
    return &instance->values[slot];
}

extern "C" GDE_EXPORT double gs_export_float(uint64_t id, int script, int slot) {
    auto *v = export_value(id, script, slot);
    return v ? double(*v) : 0.0;
}
extern "C" GDE_EXPORT int64_t gs_export_int(uint64_t id, int script, int slot) {
    auto *v = export_value(id, script, slot);
    return v ? int64_t(*v) : 0;
}
extern "C" GDE_EXPORT int gs_export_bool(uint64_t id, int script, int slot) {
    auto *v = export_value(id, script, slot);
    return v && bool(*v);
}
extern "C" GDE_EXPORT const char *gs_export_string(uint64_t id, int script, int slot) {
    auto *v = export_value(id, script, slot);
    return v ? as_utf8(String(*v)) : "";
}
extern "C" GDE_EXPORT void gs_set_export_float(uint64_t id, int script, int slot, double value) {
    if (auto *v = export_value(id, script, slot)) *v = value;
}
extern "C" GDE_EXPORT void gs_set_export_int(uint64_t id, int script, int slot, int64_t value) {
    if (auto *v = export_value(id, script, slot)) *v = value;
}
extern "C" GDE_EXPORT void gs_set_export_bool(uint64_t id, int script, int slot, int value) {
    if (auto *v = export_value(id, script, slot)) *v = value != 0;
}
extern "C" GDE_EXPORT void gs_set_export_string(uint64_t id, int script, int slot, const char *value) {
    if (auto *v = export_value(id, script, slot)) *v = String::utf8(value);
}

// The active script owns the blocks. Sources are borrowed for their time in the tree.
static void disconnect_source(Instance *instance, uint64_t id, bool notify) {
    Object *source = ObjectDB::get_instance(id);
    if (source && source != instance->owner) {
        Callable cleanup = Callable(instance->owner, callbacks_by_name->exiting).bind(id);
        if (source->is_connected("tree_exiting", cleanup)) source->disconnect("tree_exiting", cleanup);
    }
    for (size_t i = 0; i < instance->connections.size(); ++i) {
        auto &connection = instance->connections[i];
        if (connection.source != id) continue;
        if (source && source->is_connected(connection.name, connection.callback))
            source->disconnect(connection.name, connection.callback);
        connection = {};
        if (notify) instance->send(DISCONNECT, 0, int(i));
    }
}

extern "C" GDE_EXPORT int gs_connect(uint64_t id, const char *name, int count, int token) {
    auto *source = Object::cast_to<Node>(ObjectDB::get_instance(id));
    ERR_FAIL_COND_V(!active_instance || !source, 0);
    auto &connections = active_instance->connections;
    ERR_FAIL_COND_V(token < 0 || token > int(connections.size()), 0);
    ERR_FAIL_COND_V(token < int(connections.size()) && connections[token].source, 0);
    StringName signal(String::utf8(name));
    Callable callback = Callable(current, count ? callbacks_by_name->signal : callbacks_by_name->notify).bind(token);
    ERR_FAIL_COND_V(source->connect(signal, callback) != OK, 0);
    if (source != current) {
        Callable cleanup = Callable(current, callbacks_by_name->exiting).bind(id);
        if (!source->is_connected("tree_exiting", cleanup) && source->connect("tree_exiting", cleanup) != OK) {
            source->disconnect(signal, callback);
            return 0;
        }
    }
    if (token == int(connections.size())) connections.emplace_back();
    connections[token] = {id, signal, callback};
    return 1;
}

static int arity(void *data, const void *name) {
    return static_cast<Instance *>(data)->info->arity(*static_cast<const StringName *>(name));
}
static void invoke(void *data, const void *name, const void *const *args, GDExtensionInt argc,
                   void *result, GDExtensionCallError *error) {
    auto &output = *static_cast<Variant *>(result);
    output = Variant();
    int count = arity(data, name);
    if (count < 0) {
        error->error = GDEXTENSION_CALL_ERROR_INVALID_METHOD;
        return;
    }
    if (argc != count) {
        error->error = argc > count ? GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
        error->expected = count;
        return;
    }
    error->error = GDEXTENSION_CALL_OK;
    auto *instance = static_cast<Instance *>(data);
    const auto &method = *static_cast<const StringName *>(name);
    if (method == callbacks_by_name->exiting) {
        uint64_t id = *static_cast<const Variant *>(args[0]);
        if (id && id != instance->owner->get_instance_id()) disconnect_source(instance, id, true);
        return;
    }
    if (method == callbacks_by_name->signal || method == callbacks_by_name->notify) {
        const Variant &slot = *static_cast<const Variant *>(args[count - 1]);
        int token = int(slot);
        if (slot.get_type() != Variant::INT || token < 0 || token >= int(instance->connections.size())) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->argument = count - 1;
            error->expected = GDEXTENSION_VARIANT_TYPE_INT;
            return;
        }
        if (!instance->connections[token].source) return;
        int64_t argument = 0;
        if (count == 2) {
            const Variant &value = *static_cast<const Variant *>(args[0]);
            auto *node = Object::cast_to<Node2D>((Object *)value);
            if (!node) return;
            argument = node->get_instance_id();
        }
        instance->send(SIGNAL_EVENT, 0, token, argument);
        return;
    }
    double delta = 0;
    if (count) {
        const Variant &arg = *static_cast<const Variant *>(args[0]);
        if (arg.get_type() != Variant::FLOAT && arg.get_type() != Variant::INT) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->argument = 0;
            error->expected = GDEXTENSION_VARIANT_TYPE_FLOAT;
            return;
        }
        delta = double(arg);
    }
    auto *tree = instance->tree;
    Event event = count ? PROCESS : START;
    if (method == callbacks_by_name->physics) event = PHYSICS;
    if (!instance->send(event, delta) && tree) tree->quit(1);
    if (tree && count) output = false;
}

static GDExtensionScriptInstanceInfo3 callbacks() {
    GDExtensionScriptInstanceInfo3 info{};
    info.get_property_list_func = [](void *data, uint32_t *count) {
        return static_cast<Instance *>(data)->script->property_list(count);
    };
    // Property descriptors and their string storage belong to the script resource.
    info.free_property_list_func = [](void *, const GDExtensionPropertyInfo *, uint32_t) {};
    info.get_property_type_func = [](void *data, const void *name, GDExtensionBool *valid) {
        auto *instance = static_cast<Instance *>(data);
        int slot = instance->slot(name);
        if (valid) *valid = slot >= 0;
        return slot < 0 ? GDEXTENSION_VARIANT_TYPE_NIL : GDExtensionVariantType(instance->values[slot].get_type());
    };
    info.get_func = [](void *data, const void *name, void *out) -> GDExtensionBool {
        auto *instance = static_cast<Instance *>(data);
        int slot = instance->slot(name);
        if (slot < 0) return false;
        *static_cast<Variant *>(out) = instance->values[slot];
        return true;
    };
    info.set_func = [](void *data, const void *name, const void *input) -> GDExtensionBool {
        auto *instance = static_cast<Instance *>(data);
        int slot = instance->slot(name);
        if (slot < 0) return false;
        const Variant &value = *static_cast<const Variant *>(input);
        auto &dest = instance->values[slot];
        if (dest.get_type() == value.get_type()) dest = value;
        else if (dest.get_type() == Variant::FLOAT && value.get_type() == Variant::INT) dest = double(value);
        else return false;
        return true;
    };
    info.property_can_revert_func = [](void *data, const void *name) -> GDExtensionBool {
        return static_cast<Instance *>(data)->slot(name) >= 0;
    };
    info.property_get_revert_func = [](void *data, const void *name, void *out) -> GDExtensionBool {
        auto *instance = static_cast<Instance *>(data);
        int slot = instance->slot(name);
        if (slot < 0) return false;
        *static_cast<Variant *>(out) = instance->script->get_exports()[slot].initial;
        return true;
    };
    info.get_property_state_func = [](void *data, GDExtensionScriptInstancePropertyStateAdd add, void *context) {
        auto *instance = static_cast<Instance *>(data);
        const auto &items = instance->script->get_exports();
        for (size_t i = 0; i < items.size(); i++)
            add(items[i].property.name._native_ptr(), &instance->values[i], context);
    };
    info.get_owner_func = [](void *data) -> void * { return static_cast<Instance *>(data)->owner->_owner; };
    info.get_script_func = [](void *data) -> void * { return static_cast<Instance *>(data)->script->_owner; };
    info.get_language_func = [](void *) -> void * { return language->_owner; };
    info.has_method_func = [](void *data, const void *name) -> GDExtensionBool { return arity(data, name) >= 0; };
    info.get_method_argument_count_func = [](void *data, const void *name, GDExtensionBool *valid) -> GDExtensionInt {
        int count = arity(data, name);
        if (valid) *valid = count >= 0;
        return count < 0 ? 0 : count;
    };
    info.call_func = invoke;
    info.free_func = [](void *data) {
        auto *instance = static_cast<Instance *>(data);
        for (const auto &connection : instance->connections) {
            if (connection.source) disconnect_source(instance, connection.source, false);
        }
        instance->send(DETACH);
        --live_instances;
        delete instance;
    };
    return info;
}

void *RubyScript::_instance_create(Object *obj) const {
    const auto *script = find_script(get_path());
    ERR_FAIL_NULL_V_MSG(script, nullptr, "Rebuild to compile " + get_path());
    ERR_FAIL_COND_V(!obj->is_class(script->base), nullptr);
    static const auto info = callbacks();
    static int64_t next_id = 0;
    auto *instance = new Instance{obj, Ref<RubyScript>(const_cast<RubyScript *>(this)), script, ++next_id};
    for (const auto &item : get_exports()) instance->values.push_back(item.initial);
    ++live_instances;
    if (!instance->send(ATTACH)) {
        --live_instances;
        delete instance;
        return nullptr;
    }
    auto *handle = gdextension_interface::script_instance_create3(&info, instance);
    if (!handle) info.free_func(instance);
    return handle;
}

static Ref<RubyLoader> loader;
static Ref<RubySaver> saver;
static void start(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
    callbacks_by_name.emplace();
    GDREGISTER_CLASS(RubyScript);
    GDREGISTER_CLASS(RubyLanguage);
    GDREGISTER_CLASS(RubyLoader);
    GDREGISTER_CLASS(RubySaver);
    language = memnew(RubyLanguage);
    ERR_FAIL_COND(Engine::get_singleton()->register_script_language(language) != OK);
    loader.instantiate();
    saver.instantiate();
    ResourceLoader::get_singleton()->add_resource_format_loader(loader);
    ResourceSaver::get_singleton()->add_resource_format_saver(saver);
    if (!Engine::get_singleton()->is_editor_hint()) {
#ifndef SPINEL_STANDALONE
        ERR_FAIL_COND_MSG(load_game() != OK, "Could not initialize Spinel gameplay. Enable Spinel Build and press Play to rebuild.");
        auto *debugger = EngineDebugger::get_singleton();
        if (OS::get_singleton()->has_feature("editor") && debugger->is_active()) {
            debugger->register_message_capture("spinel", callable_mp(static_cast<RubyLanguage *>(language), &RubyLanguage::capture));
            watching = true;
        }
#else
        ERR_FAIL_COND_MSG(load_game() != OK, "Could not initialize Spinel gameplay. Check the addon version and rebuild.");
#endif
    }
}

static void stop(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
    ResourceSaver::get_singleton()->remove_resource_format_saver(saver);
    ResourceLoader::get_singleton()->remove_resource_format_loader(loader);
    result_text = CharString();
    saver.unref();
    loader.unref();
    Engine::get_singleton()->unregister_script_language(language);
#ifndef SPINEL_STANDALONE
    if (watching) EngineDebugger::get_singleton()->unregister_message_capture("spinel");
#endif
    memdelete(language);
    language = nullptr;
    resources.clear();
    callbacks_by_name.reset();
#ifndef SPINEL_STATIC_GAME
    if (game_handle && !live_instances) {
        game = nullptr;
        close_game(game_handle);
        game_handle = nullptr;
    }
#endif
}

extern "C" GDExtensionBool GDE_EXPORT spinel_entry(GDExtensionInterfaceGetProcAddress get,
        GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
    GDExtensionBinding::InitObject binding(get, library, init);
    binding.register_initializer(start);
    binding.register_terminator(stop);
    binding.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return binding.init();
}
