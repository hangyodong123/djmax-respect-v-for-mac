#ifndef MACCOREASIO_UNIXLIB_H
#define MACCOREASIO_UNIXLIB_H

#include <stdint.h>

/*
 * DJMAX-Mac: MacCoreASIO (Clean-room Windows IASIO <-> macOS CoreAudio Bridge)
 * License: LGPL-2.1-or-later / MIT
 *
 * Bypasses Windows WASAPI / mmdevapi / AudioClient completely when "DJMAX Mac CoreASIO"
 * is selected inside DJMAX RESPECT V [F10 -> SOUND], bridging FMOD's ASIO double-buffer
 * directly to a real-time macOS CoreAudio AudioUnit at 32 / 64 / 128 frames (48,000 Hz).
 * Unlike Windows ASIO4ALL, macOS CoreAudio hardware mixing keeps Discord/YouTube/Recording alive!
 */

#define MACCOREASIO_MAX_CHANNELS 2
#define MACCOREASIO_MAX_FRAMES   1024
#define MACCOREASIO_DEFAULT_SR   48000.0

struct maccoreasio_config_params {
    double   sample_rate;
    uint32_t preferred_frames; /* 32, 64, 128, or 256 */
    uint32_t actual_frames;
    uint32_t input_latency_frames;
    uint32_t output_latency_frames;
};

struct maccoreasio_write_params {
    const float *interleaved_stereo_f32;
    uint32_t     frame_count;
    uint64_t    *out_sample_position;
};

enum maccoreasio_unix_funcs {
    unix_asio_open = 0,
    unix_asio_close,
    unix_asio_start,
    unix_asio_stop,
    unix_asio_write_frames,
    unix_asio_wait_cycle,
    unix_asio_funcs_count
};

#endif /* MACCOREASIO_UNIXLIB_H */
