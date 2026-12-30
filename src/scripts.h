#pragma once
#include <cstdint>

namespace godot { class StringName; }

// Only borrowed, immutable data and C function pointers cross the module boundary.
// Increment this version when changing the table, dispatch or binding ABI.
constexpr uint32_t GAME_ABI = 4;

struct ScriptInfo {
    const char *path;
    const char *base;
    const char *start;
    bool has_start;
    bool processes;
    bool physics;
    const char *declarations;

    int arity(const godot::StringName &method) const;
};

struct GameAPI {
    uint32_t abi;
    const char *bindings;
    unsigned script_count;
    const ScriptInfo *scripts;
    uint64_t (*current_id)();
    int (*initialize)();
    int (*dispatch)(int, int64_t, int, double, int, int64_t);
};
