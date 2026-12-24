#include "scripts.h"

extern "C" uint64_t gs_current_id();
extern "C" int initialize_ruby();
extern "C" int run_ruby(int, int64_t, int, double, int, int64_t);

#include "scripts.inc"

extern "C" __attribute__((visibility("default"))) const GameAPI *spinel_game() {
    static const GameAPI api = {GAME_ABI, script_count, scripts, gs_current_id, initialize_ruby, run_ruby};
    return &api;
}
