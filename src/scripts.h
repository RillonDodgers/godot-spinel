#pragma once

namespace godot { class StringName; }

// Keep game-specific metadata independent of the godot-cpp headers.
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

extern const ScriptInfo scripts[];
extern const unsigned script_count;
