/*
 * MacCoreASIO - macOS CoreAudio Real-Time Unix Backend (maccoreasio.so)
 * Connects Wine PE IASIO callbacks directly to macOS AudioUnit DefaultOutput/HALOutput
 * with lock-free SPSC float32 ring buffer and Mach real-time thread signaling.
 */

#ifdef __APPLE__

#include "unixlib.h"
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define RING_CAPACITY_FRAMES 4096 /* Power of two */
#define RING_MASK            (RING_CAPACITY_FRAMES - 1)

typedef struct {
    AudioComponentInstance audio_unit;
    double                 sample_rate;
    uint32_t               period_frames;
    _Atomic uint32_t       write_pos;
    _Atomic uint32_t       read_pos;
    _Atomic uint64_t       total_rendered_frames;
    _Atomic int            running;
    pthread_mutex_t        cycle_mutex;
    pthread_cond_t         cycle_cond;
    float                  ring_l[RING_CAPACITY_FRAMES];
    float                  ring_r[RING_CAPACITY_FRAMES];
} coreaudio_asio_ctx_t;

static coreaudio_asio_ctx_t g_ctx;
static int g_initialized = 0;

static OSStatus maccoreasio_render_cb(
    void *inRefCon,
    AudioUnitRenderActionFlags *ioActionFlags,
    const AudioTimeStamp *inTimeStamp,
    UInt32 inBusNumber,
    UInt32 inNumberFrames,
    AudioBufferList *ioData
) {
    (void)ioActionFlags;
    (void)inTimeStamp;
    (void)inBusNumber;

    coreaudio_asio_ctx_t *ctx = (coreaudio_asio_ctx_t *)inRefCon;
    if (!ioData || ioData->mNumberBuffers < 1) {
        return noErr;
    }

    float *outL = (float *)ioData->mBuffers[0].mData;
    float *outR = (ioData->mNumberBuffers > 1)
        ? (float *)ioData->mBuffers[1].mData
        : NULL;
    int interleaved = (ioData->mNumberBuffers == 1 && ioData->mBuffers[0].mNumberChannels == 2);

    uint32_t r = atomic_load_explicit(&ctx->read_pos, memory_order_relaxed);
    uint32_t w = atomic_load_explicit(&ctx->write_pos, memory_order_acquire);
    uint32_t avail = w - r;

    for (UInt32 i = 0; i < inNumberFrames; i++) {
        float l = 0.0f;
        float rv = 0.0f;
        if (i < avail) {
            uint32_t idx = (r + i) & RING_MASK;
            l = ctx->ring_l[idx];
            rv = ctx->ring_r[idx];
        }
        if (interleaved) {
            outL[i * 2]     = l;
            outL[i * 2 + 1] = rv;
        } else {
            outL[i] = l;
            if (outR) outR[i] = rv;
        }
    }

    uint32_t consumed = (inNumberFrames < avail) ? inNumberFrames : avail;
    atomic_store_explicit(&ctx->read_pos, r + consumed, memory_order_release);
    atomic_fetch_add_explicit(&ctx->total_rendered_frames, inNumberFrames, memory_order_relaxed);

    /* Wake ASIO bufferSwitch pump thread immediately */
    pthread_mutex_lock(&ctx->cycle_mutex);
    pthread_cond_broadcast(&ctx->cycle_cond);
    pthread_mutex_unlock(&ctx->cycle_mutex);

    return noErr;
}

int maccoreasio_host_open(struct maccoreasio_config_params *params) {
    if (g_initialized) {
        return 0;
    }
    memset(&g_ctx, 0, sizeof(g_ctx));
    pthread_mutex_init(&g_ctx.cycle_mutex, NULL);
    pthread_cond_init(&g_ctx.cycle_cond, NULL);

    const char *env_frames = getenv("DJMAX_AUDIO_PERIOD_FRAMES");
    uint32_t target_frames = params->preferred_frames ? params->preferred_frames : 64;
    if (env_frames && atoi(env_frames) >= 16 && atoi(env_frames) <= 1024) {
        target_frames = (uint32_t)atoi(env_frames);
    }

    g_ctx.sample_rate = (params->sample_rate > 0) ? params->sample_rate : MACCOREASIO_DEFAULT_SR;
    g_ctx.period_frames = target_frames;

    AudioComponentDescription desc = {
        .componentType = kAudioUnitType_Output,
        .componentSubType = kAudioUnitSubType_DefaultOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
        .componentFlags = 0,
        .componentFlagsMask = 0
    };

    AudioComponent comp = AudioComponentFindNext(NULL, &desc);
    if (!comp) return -1;
    if (AudioComponentInstanceNew(comp, &g_ctx.audio_unit) != noErr) return -2;

    /* Request low-latency I/O buffer frame size on the underlying output device */
    AudioDeviceID devID = kAudioObjectUnknown;
    UInt32 devSize = sizeof(devID);
    AudioObjectPropertyAddress defAddr = {
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &defAddr, 0, NULL, &devSize, &devID) == noErr &&
        devID != kAudioObjectUnknown) {
        UInt32 frames = target_frames;
        AudioObjectPropertyAddress bufAddr = {
            kAudioDevicePropertyBufferFrameSize,
            kAudioDevicePropertyScopeOutput,
            kAudioObjectPropertyElementMain
        };
        AudioObjectSetPropertyData(devID, &bufAddr, 0, NULL, sizeof(frames), &frames);
    }

    /* Non-interleaved 32-bit float stereo @ 48,000 Hz */
    AudioStreamBasicDescription asbd = {
        .mSampleRate = g_ctx.sample_rate,
        .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
        .mBytesPerPacket = sizeof(float),
        .mFramesPerPacket = 1,
        .mBytesPerFrame = sizeof(float),
        .mChannelsPerFrame = 2,
        .mBitsPerChannel = 32,
        .mReserved = 0
    };
    if (AudioUnitSetProperty(
            g_ctx.audio_unit,
            kAudioUnitProperty_StreamFormat,
            kAudioUnitScope_Input,
            0,
            &asbd,
            sizeof(asbd)) != noErr) {
        AudioComponentInstanceDispose(g_ctx.audio_unit);
        return -3;
    }

    AURenderCallbackStruct cb = {
        .inputProc = maccoreasio_render_cb,
        .inputProcRefCon = &g_ctx
    };
    AudioUnitSetProperty(
        g_ctx.audio_unit,
        kAudioUnitProperty_SetRenderCallback,
        kAudioUnitScope_Input,
        0,
        &cb,
        sizeof(cb)
    );

    if (AudioUnitInitialize(g_ctx.audio_unit) != noErr) {
        AudioComponentInstanceDispose(g_ctx.audio_unit);
        return -4;
    }

    params->actual_frames = g_ctx.period_frames;
    params->input_latency_frames = g_ctx.period_frames;
    params->output_latency_frames = g_ctx.period_frames;
    g_initialized = 1;
    return 0;
}

int maccoreasio_host_start(void) {
    if (!g_initialized) return -1;
    atomic_store(&g_ctx.write_pos, 0);
    atomic_store(&g_ctx.read_pos, 0);
    atomic_store(&g_ctx.running, 1);
    return (AudioOutputUnitStart(g_ctx.audio_unit) == noErr) ? 0 : -2;
}

int maccoreasio_host_stop(void) {
    if (!g_initialized) return 0;
    atomic_store(&g_ctx.running, 0);
    AudioOutputUnitStop(g_ctx.audio_unit);
    pthread_mutex_lock(&g_ctx.cycle_mutex);
    pthread_cond_broadcast(&g_ctx.cycle_cond);
    pthread_mutex_unlock(&g_ctx.cycle_mutex);
    return 0;
}

int maccoreasio_host_write_planar(const float *left, const float *right, uint32_t frames, uint64_t *sample_pos) {
    if (!g_initialized) return -1;
    uint32_t w = atomic_load_explicit(&g_ctx.write_pos, memory_order_relaxed);
    uint32_t r = atomic_load_explicit(&g_ctx.read_pos, memory_order_acquire);
    uint32_t free_space = RING_CAPACITY_FRAMES - (w - r);
    uint32_t to_write = (frames <= free_space) ? frames : free_space;

    for (uint32_t i = 0; i < to_write; i++) {
        uint32_t idx = (w + i) & RING_MASK;
        g_ctx.ring_l[idx] = left[i];
        g_ctx.ring_r[idx] = right[i];
    }
    atomic_store_explicit(&g_ctx.write_pos, w + to_write, memory_order_release);
    if (sample_pos) {
        *sample_pos = atomic_load_explicit(&g_ctx.total_rendered_frames, memory_order_relaxed);
    }
    return 0;
}

int maccoreasio_host_wait_cycle(uint32_t target_buffer_fill_frames) {
    if (!g_initialized) return -1;
    pthread_mutex_lock(&g_ctx.cycle_mutex);
    while (atomic_load(&g_ctx.running)) {
        uint32_t w = atomic_load_explicit(&g_ctx.write_pos, memory_order_relaxed);
        uint32_t r = atomic_load_explicit(&g_ctx.read_pos, memory_order_acquire);
        if ((w - r) <= target_buffer_fill_frames) {
            break;
        }
        pthread_cond_wait(&g_ctx.cycle_cond, &g_ctx.cycle_mutex);
    }
    pthread_mutex_unlock(&g_ctx.cycle_mutex);
    return 0;
}

void maccoreasio_host_close(void) {
    if (!g_initialized) return;
    maccoreasio_host_stop();
    AudioUnitUninitialize(g_ctx.audio_unit);
    AudioComponentInstanceDispose(g_ctx.audio_unit);
    pthread_mutex_destroy(&g_ctx.cycle_mutex);
    pthread_cond_destroy(&g_ctx.cycle_cond);
    g_initialized = 0;
}

#endif /* __APPLE__ */
