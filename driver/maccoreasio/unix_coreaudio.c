/*
 * MacCoreASIO - macOS CoreAudio Real-Time Wine Unix Library (maccoreasio.so)
 *
 * Real-time safe: The CoreAudio HAL render callback performs ONLY lock-free
 * atomic loads/stores, float copies, and a non-blocking dispatch_semaphore_signal.
 * No mutexes, no heap allocations, no Objective-C messaging on the RT audio thread.
 */

#ifdef __APPLE__

#include "unixlib.h"
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <dispatch/dispatch.h>
#include <pthread/qos.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef uint32_t NTSTATUS;
#define STATUS_SUCCESS ((NTSTATUS)0x00000000U)
#define STATUS_UNSUCCESSFUL ((NTSTATUS)0xC0000001U)

typedef NTSTATUS (*unixlib_entry_t)(void *args);

#define RING_CAPACITY_FRAMES 4096U /* Power of two */
#define RING_MASK            (RING_CAPACITY_FRAMES - 1U)
#define I32_TO_F32_SCALE     (1.0f / 2147483648.0f)

typedef struct {
    AudioComponentInstance audio_unit;
    dispatch_semaphore_t   cycle_sem;
    double                 sample_rate;
    uint32_t               period_frames;
    uint32_t               hw_latency_frames;
    int                    device_listener_installed;
    _Atomic uint32_t       write_pos;
    _Atomic uint32_t       read_pos;
    _Atomic uint64_t       total_rendered_frames;
    _Atomic int            running;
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

    /* Lock-free wakeup of the Win32 THREAD_PRIORITY_TIME_CRITICAL ASIO pump thread */
    if (ctx->cycle_sem) {
        dispatch_semaphore_signal(ctx->cycle_sem);
    }
    return noErr;
}

static uint32_t query_device_output_latency(AudioDeviceID devID, uint32_t period_frames) {
    uint32_t total = period_frames;
    if (devID == kAudioObjectUnknown) return total;

    UInt32 devLat = 0, safety = 0;
    UInt32 sz = sizeof(UInt32);
    AudioObjectPropertyAddress addr = {
        kAudioDevicePropertyLatency,
        kAudioDevicePropertyScopeOutput,
        kAudioObjectPropertyElementMain
    };
    if (AudioObjectGetPropertyData(devID, &addr, 0, NULL, &sz, &devLat) == noErr) {
        total += devLat;
    }
    addr.mSelector = kAudioDevicePropertySafetyOffset;
    sz = sizeof(UInt32);
    if (AudioObjectGetPropertyData(devID, &addr, 0, NULL, &sz, &safety) == noErr) {
        total += safety;
    }
    return total;
}

static AudioDeviceID apply_low_latency_to_default_device(coreaudio_asio_ctx_t *ctx) {
    AudioDeviceID devID = kAudioObjectUnknown;
    UInt32 devSize = sizeof(devID);
    AudioObjectPropertyAddress defAddr = {
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &defAddr, 0, NULL, &devSize, &devID) != noErr ||
        devID == kAudioObjectUnknown) {
        return kAudioObjectUnknown;
    }

    /* Request target sample rate (e.g. 48,000 Hz) if the newly active device differs */
    if (ctx->sample_rate > 0.0) {
        Float64 currentRate = 0.0;
        UInt32 rateSz = sizeof(currentRate);
        AudioObjectPropertyAddress rateAddr = {
            kAudioDevicePropertyNominalSampleRate,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        if (AudioObjectGetPropertyData(devID, &rateAddr, 0, NULL, &rateSz, &currentRate) == noErr) {
            double diff = currentRate - ctx->sample_rate;
            if (diff < 0.0) diff = -diff;
            if (diff >= 1.0) {
                Float64 desiredRate = ctx->sample_rate;
                AudioObjectSetPropertyData(devID, &rateAddr, 0, NULL, sizeof(desiredRate), &desiredRate);
            }
        }
    }

    /* Clamp requested period frames safely to the device's supported CoreAudio buffer range */
    UInt32 frames = ctx->period_frames;
    AudioValueRange range = { 16.0, 4096.0 };
    UInt32 rangeSz = sizeof(range);
    AudioObjectPropertyAddress rangeAddr = {
        kAudioDevicePropertyBufferFrameSizeRange,
        kAudioDevicePropertyScopeOutput,
        kAudioObjectPropertyElementMain
    };
    if (AudioObjectGetPropertyData(devID, &rangeAddr, 0, NULL, &rangeSz, &range) == noErr) {
        if (frames < (UInt32)range.mMinimum) frames = (UInt32)range.mMinimum;
        if (frames > (UInt32)range.mMaximum) frames = (UInt32)range.mMaximum;
    }

    AudioObjectPropertyAddress bufAddr = {
        kAudioDevicePropertyBufferFrameSize,
        kAudioDevicePropertyScopeOutput,
        kAudioObjectPropertyElementMain
    };
    AudioObjectSetPropertyData(devID, &bufAddr, 0, NULL, sizeof(frames), &frames);
    if (ctx->audio_unit) {
        AudioUnitSetProperty(
            ctx->audio_unit,
            kAudioDevicePropertyBufferFrameSize,
            kAudioUnitScope_Global,
            0,
            &frames,
            sizeof(frames)
        );
    }

    ctx->hw_latency_frames = query_device_output_latency(devID, ctx->period_frames);
    return devID;
}

static OSStatus default_output_device_changed_cb(
    AudioObjectID inObjectID,
    UInt32 inNumberAddresses,
    const AudioObjectPropertyAddress *inAddresses,
    void *inClientData
) {
    (void)inObjectID;
    (void)inNumberAddresses;
    (void)inAddresses;
    coreaudio_asio_ctx_t *ctx = (coreaudio_asio_ctx_t *)inClientData;
    if (!ctx || !g_initialized) return noErr;
    /* Re-apply low-latency buffer size & 48kHz when user plugs in wired earphones or USB DAC mid-game */
    apply_low_latency_to_default_device(ctx);
    return noErr;
}

static NTSTATUS unix_open(void *args) {
    struct maccoreasio_open_params *p = (struct maccoreasio_open_params *)args;
    if (!p) return STATUS_UNSUCCESSFUL;

    if (g_initialized) {
        p->actual_frames = g_ctx.period_frames;
        p->input_latency_frames = g_ctx.period_frames;
        p->output_latency_frames = g_ctx.hw_latency_frames;
        p->status = 0;
        return STATUS_SUCCESS;
    }

    memset(&g_ctx, 0, sizeof(g_ctx));

    uint32_t target_frames = p->preferred_frames ? p->preferred_frames : 64;
    const char *env_frames = getenv("DJMAX_AUDIO_PERIOD_FRAMES");
    if (env_frames && atoi(env_frames) >= 16 && atoi(env_frames) <= 512) {
        /* If host requested default/0, honor DJMAX_AUDIO_PERIOD_FRAMES */
        if (p->preferred_frames == 0) {
            target_frames = (uint32_t)atoi(env_frames);
        }
    }
    if (target_frames < 16) target_frames = 32;
    if (target_frames > MACCOREASIO_MAX_FRAMES) target_frames = MACCOREASIO_MAX_FRAMES;

    g_ctx.sample_rate = (p->sample_rate > 0.0) ? p->sample_rate : MACCOREASIO_DEFAULT_SR;
    g_ctx.period_frames = target_frames;
    g_ctx.cycle_sem = dispatch_semaphore_create(0);

    AudioComponentDescription desc = {
        .componentType = kAudioUnitType_Output,
        .componentSubType = kAudioUnitSubType_DefaultOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
        .componentFlags = 0,
        .componentFlagsMask = 0
    };

    AudioComponent comp = AudioComponentFindNext(NULL, &desc);
    if (!comp) { p->status = -1; return STATUS_UNSUCCESSFUL; }
    if (AudioComponentInstanceNew(comp, &g_ctx.audio_unit) != noErr) {
        p->status = -2;
        return STATUS_UNSUCCESSFUL;
    }

    /* Request low-latency per-client CoreAudio HAL buffer frame size & sample rate */
    AudioDeviceID devID = apply_low_latency_to_default_device(&g_ctx);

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
        p->status = -3;
        return STATUS_UNSUCCESSFUL;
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

    UInt32 maxFrames = 4096;
    AudioUnitSetProperty(
        g_ctx.audio_unit,
        kAudioUnitProperty_MaximumFramesPerSlice,
        kAudioUnitScope_Global,
        0,
        &maxFrames,
        sizeof(maxFrames)
    );

    if (AudioUnitInitialize(g_ctx.audio_unit) != noErr) {
        AudioComponentInstanceDispose(g_ctx.audio_unit);
        p->status = -4;
        return STATUS_UNSUCCESSFUL;
    }

    g_ctx.hw_latency_frames = query_device_output_latency(devID, g_ctx.period_frames);
    p->actual_frames = g_ctx.period_frames;
    p->input_latency_frames = g_ctx.period_frames;
    p->output_latency_frames = g_ctx.hw_latency_frames;
    p->status = 0;
    g_initialized = 1;

    AudioObjectPropertyAddress defOutAddr = {
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    if (AudioObjectAddPropertyListener(
            kAudioObjectSystemObject,
            &defOutAddr,
            default_output_device_changed_cb,
            &g_ctx) == noErr) {
        g_ctx.device_listener_installed = 1;
    }
    return STATUS_SUCCESS;
}

static NTSTATUS unix_stop(void *args) {
    (void)args;
    if (!g_initialized) return STATUS_SUCCESS;
    atomic_store_explicit(&g_ctx.running, 0, memory_order_release);
    AudioOutputUnitStop(g_ctx.audio_unit);
    if (g_ctx.cycle_sem) {
        dispatch_semaphore_signal(g_ctx.cycle_sem);
    }
    return STATUS_SUCCESS;
}

static NTSTATUS unix_close(void *args) {
    (void)args;
    if (!g_initialized) return STATUS_SUCCESS;
    if (g_ctx.device_listener_installed) {
        AudioObjectPropertyAddress defOutAddr = {
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        AudioObjectRemovePropertyListener(
            kAudioObjectSystemObject,
            &defOutAddr,
            default_output_device_changed_cb,
            &g_ctx
        );
        g_ctx.device_listener_installed = 0;
    }
    unix_stop(NULL);
    AudioUnitUninitialize(g_ctx.audio_unit);
    AudioComponentInstanceDispose(g_ctx.audio_unit);
    g_ctx.audio_unit = NULL;
    if (g_ctx.cycle_sem) {
        dispatch_release(g_ctx.cycle_sem);
        g_ctx.cycle_sem = NULL;
    }
    g_initialized = 0;
    return STATUS_SUCCESS;
}

static NTSTATUS unix_start(void *args) {
    (void)args;
    if (!g_initialized) return STATUS_UNSUCCESSFUL;
    atomic_store_explicit(&g_ctx.write_pos, 0, memory_order_relaxed);
    atomic_store_explicit(&g_ctx.read_pos, 0, memory_order_relaxed);
    atomic_store_explicit(&g_ctx.total_rendered_frames, 0, memory_order_relaxed);
    atomic_store_explicit(&g_ctx.running, 1, memory_order_release);
    return (AudioOutputUnitStart(g_ctx.audio_unit) == noErr) ? STATUS_SUCCESS : STATUS_UNSUCCESSFUL;
}

static NTSTATUS unix_write_int32(void *args) {
    struct maccoreasio_write_params *p = (struct maccoreasio_write_params *)args;
    if (!g_initialized || !p) return STATUS_UNSUCCESSFUL;

    uint32_t w = atomic_load_explicit(&g_ctx.write_pos, memory_order_relaxed);
    uint32_t r = atomic_load_explicit(&g_ctx.read_pos, memory_order_acquire);
    uint32_t free_space = RING_CAPACITY_FRAMES - (w - r);
    uint32_t to_write = (p->frame_count <= free_space) ? p->frame_count : free_space;

    for (uint32_t i = 0; i < to_write; i++) {
        uint32_t idx = (w + i) & RING_MASK;
        g_ctx.ring_l[idx] = p->left_i32  ? ((float)p->left_i32[i]  * I32_TO_F32_SCALE) : 0.0f;
        g_ctx.ring_r[idx] = p->right_i32 ? ((float)p->right_i32[i] * I32_TO_F32_SCALE) : 0.0f;
    }
    atomic_store_explicit(&g_ctx.write_pos, w + to_write, memory_order_release);
    p->out_sample_pos = atomic_load_explicit(&g_ctx.total_rendered_frames, memory_order_relaxed);
    return STATUS_SUCCESS;
}

static NTSTATUS unix_wait_cycle(void *args) {
    struct maccoreasio_wait_params *p = (struct maccoreasio_wait_params *)args;
    if (!g_initialized || !p) return STATUS_UNSUCCESSFUL;

    static _Thread_local int pump_qos_applied = 0;
    if (!pump_qos_applied) {
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
        pump_qos_applied = 1;
    }

    uint32_t timeout_ms = p->timeout_ms ? p->timeout_ms : 50;
    while (atomic_load_explicit(&g_ctx.running, memory_order_acquire)) {
        uint32_t w = atomic_load_explicit(&g_ctx.write_pos, memory_order_relaxed);
        uint32_t r = atomic_load_explicit(&g_ctx.read_pos, memory_order_acquire);
        if ((w - r) <= p->target_fill_frames) {
            break;
        }
        dispatch_time_t dl = dispatch_time(DISPATCH_TIME_NOW, (int64_t)timeout_ms * 1000000LL);
        if (dispatch_semaphore_wait(g_ctx.cycle_sem, dl) != 0) {
            /* Do NOT break and over-pump the ring buffer during transient CoreAudio pauses (e.g. earphone hot-plug);
               loop back so `running == 0` still exits cleanly within timeout_ms without desyncing FMOD's clock. */
            continue;
        }
    }

    p->out_sample_pos = atomic_load_explicit(&g_ctx.total_rendered_frames, memory_order_relaxed);
    p->still_running = atomic_load_explicit(&g_ctx.running, memory_order_acquire);
    return STATUS_SUCCESS;
}

static NTSTATUS unix_get_position(void *args) {
    struct maccoreasio_pos_params *p = (struct maccoreasio_pos_params *)args;
    if (!p) return STATUS_UNSUCCESSFUL;
    p->out_sample_pos = atomic_load_explicit(&g_ctx.total_rendered_frames, memory_order_relaxed);
    return STATUS_SUCCESS;
}

/* Exported Wine Unix Call Dispatch Table */
__attribute__((visibility("default")))
const unixlib_entry_t __wine_unix_call_funcs[] = {
    unix_open,         /* unix_asio_open */
    unix_close,        /* unix_asio_close */
    unix_start,        /* unix_asio_start */
    unix_stop,         /* unix_asio_stop */
    unix_write_int32,  /* unix_asio_write_int32 */
    unix_wait_cycle,   /* unix_asio_wait_cycle */
    unix_get_position, /* unix_asio_get_position */
};

#endif /* __APPLE__ */
