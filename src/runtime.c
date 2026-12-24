#include "game.h"
#include <stdio.h>
#include <signal.h>

// sp_stack_guard_init in the pinned sp_fiber.c installs an alternate stack
// on the calling thread. Return that thread to Godot with its original stack.
extern void *sp_fiber_altstack;

static void initialize(void *unused) {
    (void)unused;
    game_init();
}

int initialize_ruby(void) {
    const char *type = NULL, *message = NULL;
    stack_t previous;
    if (sigaltstack(NULL, &previous))
        return 0;
    int failed = game_init_try(initialize, NULL, &type, &message);
    if (sigaltstack(&previous, NULL) == 0) {
        free(sp_fiber_altstack);
        sp_fiber_altstack = NULL;
    }
    if (failed) {
        fprintf(stderr, "Ruby initialization error %s: %s\n", type, message);
        return 0;
    }
    return 1;
}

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
