#ifndef MACCOREASIO_UNIXLIB_H
#define MACCOREASIO_UNIXLIB_H

#include <stdint.h>

/*
 * DJMAX-Mac: MacCoreASIO (Clean-room Windows IASIO <-> macOS CoreAudio Bridge)
 * License: LGPL-2.1-or-later / MIT
 *
 * Implements a native Wine Builtin DLL pair (maccoreasio.dll + maccoreasio.so)
 * bridging Windows FMOD/ASIO double-buffers straight to a macOS CoreAudio
 * AudioUnit HAL output stream at 32 / 64 / 128 frames @ 48,000 Hz.
 * Unlike Windows ASIO4ALL, macOS CoreAudio hardware mixing keeps Discord,
 * YouTube, and screen recording alive simultaneously with zero exclusive lock!
 */

#define MACCOREASIO_MAX_CHANNELS 2
#define MACCOREASIO_MAX_FRAMES   1024
#define MACCOREASIO_DEFAULT_SR   48000.0

struct maccoreasio_open_params {
    double   sample_rate;
    uint32_t preferred_frames;      /* Requested: 32, 64, 128, or 256 */
    uint32_t actual_frames;         /* Out: negotiated CoreAudio I/O period */
    uint32_t input_latency_frames;  /* Out: reported input latency */
    uint32_t output_latency_frames; /* Out: real CoreAudio device+buffer latency */
    int32_t  status;                /* Out: 0 on success */
};

struct maccoreasio_write_params {
    const int32_t *left_i32;        /* Planar Int32LSB left channel buffer (or NULL for silence) */
    const int32_t *right_i32;       /* Planar Int32LSB right channel buffer (or NULL for silence) */
    uint32_t       frame_count;
    uint32_t       reserved;
    uint64_t       out_sample_pos;  /* Out: cumulative frames rendered by CoreAudio */
};

struct maccoreasio_wait_params {
    uint32_t target_fill_frames;    /* Wake when ring occupancy <= target_fill_frames */
    uint32_t timeout_ms;            /* Safety wakeup timeout (e.g. 50 ms) */
    uint64_t out_sample_pos;        /* Out: cumulative frames rendered */
    int32_t  still_running;         /* Out: 1 if audio unit still running, 0 if stopped */
};

struct maccoreasio_pos_params {
    uint64_t out_sample_pos;
};

enum maccoreasio_unix_funcs {
    unix_asio_open = 0,
    unix_asio_close,
    unix_asio_start,
    unix_asio_stop,
    unix_asio_write_int32,
    unix_asio_wait_cycle,
    unix_asio_get_position,
    unix_asio_funcs_count
};

#endif /* MACCOREASIO_UNIXLIB_H */
