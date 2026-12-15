#ifndef PILOTCLAW_LAYOUT_H
#define PILOTCLAW_LAYOUT_H

#include <stddef.h>
#include <stdint.h>

int32_t pilotclaw_layout_solve(
    const uint8_t *input, size_t input_length,
    double *frames, size_t frame_values,
    uint8_t *error, size_t error_length
);

#endif
