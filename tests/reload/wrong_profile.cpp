// The ABI matches. Reject the profile before calling the initializer that aborts.
#include "scripts.h"
#include <cstdlib>
extern "C" uint64_t gs_current_id();
extern "C" const GameAPI *spinel_game() {
    static const ScriptInfo scripts[] = {{}};
    static const GameAPI bad = {GAME_ABI, "other-profile", 1, scripts, gs_current_id,
        []() -> int { std::abort(); }, [](int, int64_t, int, double, int, int64_t) { return 0; }};
    return &bad;
}
