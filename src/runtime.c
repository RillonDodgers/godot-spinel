#include "game.h"
#include <stdio.h>

struct Call {
    int index;
    int64_t id;
    int event;
    double delta;
    int token;
    int64_t argument;
};

static void dispatch(void *context) {
    struct Call *call = context;
    sp_Game_s_dispatch(call->index, call->id, call->event, call->delta, call->token, call->argument);
}

int run_ruby(int index, int64_t id, int event, double delta, int token, int64_t argument) {
    struct Call call = {index, id, event, delta, token, argument};
    const char *type = NULL, *message = NULL;
    if (game_init_try(dispatch, &call, &type, &message)) {
        fprintf(stderr, "Ruby error %s: %s\n", type, message);
        return 0;
    }
    return 1;
}
