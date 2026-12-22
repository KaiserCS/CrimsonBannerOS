#ifndef REDSTAR_SIMULATED_INPUT_H
#define REDSTAR_SIMULATED_INPUT_H
#include <stdbool.h>
struct wlr_backend;
/* The tests' pen tablet and touchscreen (simulated-input.c). False: not understood, or not on the virtual screen. */
bool simulated_input(struct wlr_backend *backend, const char *command);
#endif
