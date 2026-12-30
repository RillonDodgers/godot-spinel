#include "scripts.h"
#include "fingerprint.h"

#ifdef _WIN32
extern "C" __declspec(dllimport) uint64_t gs_current_id();
// A static initializer can resolve to a local MinGW thunk instead of the bridge.
__attribute__((noinline)) static auto current_id_address() { return &gs_current_id; }
#define GAME_EXPORT __declspec(dllexport)
#else
extern "C" uint64_t gs_current_id();
static constexpr auto current_id_address() { return &gs_current_id; }
#define GAME_EXPORT __attribute__((visibility("default")))
#endif
extern "C" int initialize_ruby();
extern "C" int run_ruby(int, int64_t, int, double, int, int64_t);

#include "scripts.inc"

extern "C" GAME_EXPORT const GameAPI *spinel_game() {
    static const GameAPI api = {GAME_ABI, SPINEL_BINDINGS, script_count, scripts, current_id_address(), initialize_ruby, run_ruby};
    return &api;
}
