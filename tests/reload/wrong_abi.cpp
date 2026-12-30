#include "scripts.h"
extern "C" const GameAPI *spinel_game() {
    static const GameAPI bad = {GAME_ABI + 1};
    return &bad;
}
