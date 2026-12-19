#ifndef PILOTCLAW_LAYOUT_H
#define PILOTCLAW_LAYOUT_H

#include <stddef.h>
#include <stdint.h>

int32_t pilotclaw_layout_solve(
    const uint8_t *input, size_t input_length,
    double *frames, size_t frame_values,
    uint8_t *error, size_t error_length
);
int32_t pilotclaw_layout_fit(const uint8_t *input, size_t length, double *size);

typedef struct {
    uint8_t *data;
    size_t length;
    uint32_t width;
    uint32_t height;
    uint8_t orientation;
} PilotClawRasterBuffer;

typedef struct PilotClawGifFrames PilotClawGifFrames;
PilotClawGifFrames *pilotclaw_gif_create(const uint8_t *data, size_t length, size_t *count, int32_t *loop_count);
int32_t pilotclaw_gif_next(PilotClawGifFrames *gif, int32_t *delay_centiseconds, PilotClawRasterBuffer *output);
void pilotclaw_gif_release(PilotClawGifFrames *gif);

int32_t pilotclaw_image_probe(const uint8_t *data, size_t length);
int32_t pilotclaw_image_decode(const uint8_t *data, size_t length,
    uint32_t maximum, int32_t transform, PilotClawRasterBuffer *output);
int32_t pilotclaw_image_encode(const uint8_t *data, size_t length,
    uint32_t width, uint32_t height, uint8_t orientation, uint8_t jpeg_quality,
    PilotClawRasterBuffer *output);
int32_t pilotclaw_image_thumbnail(const uint8_t *data, size_t length,
    uint32_t width, uint32_t height, uint32_t maximum, PilotClawRasterBuffer *output);
void pilotclaw_image_release(uint8_t *data, size_t length);

#endif
