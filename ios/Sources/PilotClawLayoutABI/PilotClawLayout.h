#ifndef PILOTCLAW_LAYOUT_H
#define PILOTCLAW_LAYOUT_H

#include <stddef.h>
#include <stdint.h>

int32_t pilotclaw_layout_solve(
    const uint8_t *input, size_t input_length,
    double *frames, size_t frame_values,
    uint8_t *error, size_t error_length
);

typedef struct {
    uint8_t *data;
    size_t length;
    uint32_t width;
    uint32_t height;
    uint8_t orientation;
} PilotClawRasterBuffer;

int32_t pilotclaw_image_probe(const uint8_t *data, size_t length);
int32_t pilotclaw_image_decode(const uint8_t *data, size_t length,
    uint32_t maximum, int32_t transform, PilotClawRasterBuffer *output);
int32_t pilotclaw_image_encode(const uint8_t *data, size_t length,
    uint32_t width, uint32_t height, uint8_t orientation, uint8_t jpeg_quality,
    PilotClawRasterBuffer *output);
void pilotclaw_image_release(uint8_t *data, size_t length);

#endif
