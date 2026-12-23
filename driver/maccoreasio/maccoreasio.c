/*
 * MacCoreASIO - Windows x86_64 Wine Builtin COM ASIO 2.3 Driver (maccoreasio.dll)
 *
 * Exposes CLSID {A7D4E910-44C2-4B9E-9A15-D1AC04EA5100} ("DJMAX Mac CoreASIO")
 * implementing the exact 24-slot Win64 Steinberg IASIO COM vtable with 4-byte
 * struct packing (#pragma pack(push, 4)) matching FMOD Studio / DJMAX RESPECT V.
 */

#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <objbase.h>
#include <winternl.h>
#include <wine/unixlib.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#include "unixlib.h"

/* CLSID {A7D4E910-44C2-4B9E-9A15-D1AC04EA5100} */
static const GUID CLSID_DJMAXMacCoreASIO = {
    0xA7D4E910, 0x44C2, 0x4B9E,
    { 0x9A, 0x15, 0xD1, 0xAC, 0x04, 0xEA, 0x51, 0x00 }
};

/* ---------- Clean-room ASIO 2.3 ABI Definitions (Win64 pack(4)) ---------- */
#pragma pack(push, 4)

typedef long ASIOBool;
#define ASIOFalse 0
#define ASIOTrue  1

typedef double ASIOSampleRate;
typedef long ASIOSampleType;
typedef long ASIOError;

enum {
    ASIOSTInt32LSB = 18
};

enum {
    ASE_OK               = 0,
    ASE_SUCCESS          = 0x3f4847a0,
    ASE_NotPresent       = -1000,
    ASE_HWMalfunction    = -999,
    ASE_InvalidParameter = -998,
    ASE_InvalidMode      = -997,
    ASE_SPNotAdvancing   = -996,
    ASE_NoClock          = -995,
    ASE_NoMemory         = -994
};

enum {
    kAsioSelectorSupported    = 1,
    kAsioEngineVersion        = 2,
    kAsioResetRequest         = 3,
    kAsioBufferSizeChange     = 4,
    kAsioResyncRequest        = 5,
    kAsioLatenciesChanged     = 6,
    kAsioSupportsTimeInfo     = 7,
    kAsioSupportsTimeCode     = 8,
    kAsioSupportsInputMonitor = 9
};

enum {
    kAsioCanTimeInfo = 10,
    kAsioCanTimeCode = 11
};

enum {
    kSystemTimeValid     = 1,
    kSamplePositionValid = 1 << 1,
    kSampleRateValid     = 1 << 2,
    kSpeedValid          = 1 << 3
};

typedef struct ASIOSamples {
    unsigned long hi;
    unsigned long lo;
} ASIOSamples;

typedef struct ASIOTimeStamp {
    unsigned long hi;
    unsigned long lo;
} ASIOTimeStamp;

typedef struct ASIOClockSource {
    long     index;
    long     associatedChannel;
    long     associatedGroup;
    ASIOBool isCurrentSource;
    char     name[32];
} ASIOClockSource;

typedef struct ASIOChannelInfo {
    long           channel;
    ASIOBool       isInput;
    ASIOBool       isActive;
    long           channelGroup;
    ASIOSampleType type;
    char           name[32];
} ASIOChannelInfo;

typedef struct ASIOBufferInfo {
    ASIOBool isInput;
    long     channelNum;
    void    *buffers[2];
} ASIOBufferInfo;

typedef struct AsioTimeInfo {
    double        speed;
    ASIOTimeStamp systemTime;
    ASIOSamples   samplePosition;
    ASIOSampleRate sampleRate;
    unsigned long flags;
    char          reserved[12];
} AsioTimeInfo;

typedef struct ASIOTimeCode {
    double        speed;
    ASIOSamples   timeCodeSamples;
    unsigned long flags;
    char          future[64];
} ASIOTimeCode;

typedef struct ASIOTime {
    long         reserved[4];
    AsioTimeInfo timeInfo;
    ASIOTimeCode timeCode;
} ASIOTime;

typedef struct ASIOCallbacks {
    void      (*bufferSwitch)(long doubleBufferIndex, ASIOBool directProcess);
    void      (*sampleRateDidChange)(ASIOSampleRate sRate);
    long      (*asioMessage)(long selector, long value, void *message, double *opt);
    ASIOTime *(*bufferSwitchTimeInfo)(ASIOTime *params, long doubleBufferIndex, ASIOBool directProcess);
} ASIOCallbacks;

#pragma pack(pop)

/* ---------- IASIO 24-slot COM Vtable ---------- */

typedef struct IMacCoreASIO IMacCoreASIO;

typedef struct IMacCoreASIOVtbl {
    /* IUnknown (slots 0..2) */
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(IMacCoreASIO *This, REFIID riid, void **ppvObject);
    ULONG   (STDMETHODCALLTYPE *AddRef)(IMacCoreASIO *This);
    ULONG   (STDMETHODCALLTYPE *Release)(IMacCoreASIO *This);
    /* IASIO (slots 3..23) */
    ASIOBool  (STDMETHODCALLTYPE *init)(IMacCoreASIO *This, void *sysHandle);
    void      (STDMETHODCALLTYPE *getDriverName)(IMacCoreASIO *This, char *name);
    long      (STDMETHODCALLTYPE *getDriverVersion)(IMacCoreASIO *This);
    void      (STDMETHODCALLTYPE *getErrorMessage)(IMacCoreASIO *This, char *string);
    ASIOError (STDMETHODCALLTYPE *start)(IMacCoreASIO *This);
    ASIOError (STDMETHODCALLTYPE *stop)(IMacCoreASIO *This);
    ASIOError (STDMETHODCALLTYPE *getChannels)(IMacCoreASIO *This, long *numInputChannels, long *numOutputChannels);
    ASIOError (STDMETHODCALLTYPE *getLatencies)(IMacCoreASIO *This, long *inputLatency, long *outputLatency);
    ASIOError (STDMETHODCALLTYPE *getBufferSize)(IMacCoreASIO *This, long *minSize, long *maxSize, long *preferredSize, long *granularity);
    ASIOError (STDMETHODCALLTYPE *canSampleRate)(IMacCoreASIO *This, ASIOSampleRate sampleRate);
    ASIOError (STDMETHODCALLTYPE *getSampleRate)(IMacCoreASIO *This, ASIOSampleRate *sampleRate);
    ASIOError (STDMETHODCALLTYPE *setSampleRate)(IMacCoreASIO *This, ASIOSampleRate sampleRate);
    ASIOError (STDMETHODCALLTYPE *getClockSources)(IMacCoreASIO *This, ASIOClockSource *clocks, long *numSources);
    ASIOError (STDMETHODCALLTYPE *setClockSource)(IMacCoreASIO *This, long reference);
    ASIOError (STDMETHODCALLTYPE *getSamplePosition)(IMacCoreASIO *This, ASIOSamples *sPos, ASIOTimeStamp *tStamp);
    ASIOError (STDMETHODCALLTYPE *getChannelInfo)(IMacCoreASIO *This, ASIOChannelInfo *info);
    ASIOError (STDMETHODCALLTYPE *createBuffers)(IMacCoreASIO *This, ASIOBufferInfo *bufferInfos, long numChannels, long bufferSize, ASIOCallbacks *callbacks);
    ASIOError (STDMETHODCALLTYPE *disposeBuffers)(IMacCoreASIO *This);
    ASIOError (STDMETHODCALLTYPE *controlPanel)(IMacCoreASIO *This);
    ASIOError (STDMETHODCALLTYPE *future)(IMacCoreASIO *This, long selector, void *opt);
    ASIOError (STDMETHODCALLTYPE *outputReady)(IMacCoreASIO *This);
} IMacCoreASIOVtbl;

struct IMacCoreASIO {
    const IMacCoreASIOVtbl *lpVtbl;
    LONG           ref_count;
    ASIOSampleRate sample_rate;
    uint32_t       preferred_frames;
    uint32_t       buffer_frames;
    uint32_t       actual_hw_frames;
    uint32_t       input_latency;
    uint32_t       output_latency;
    uint32_t       last_latency_epoch;
    uint64_t       asio_sample_pos;
    uint64_t       underrun_offset_frames;
    uint64_t       last_emitted_ns;
    uint64_t       published_sample_pos;
    uint64_t       published_time_ns;
    int            published_valid;
    CRITICAL_SECTION clock_cs;
    CRITICAL_SECTION state_cs;
    int            initialized;
    int            buffers_created;
    volatile LONG  running;
    volatile LONG  release_requested;
    volatile LONG  thread_exiting;
    volatile LONG  cleanup_claimed;
    int            use_time_info;
    int            channel_active[MACCOREASIO_MAX_CHANNELS];
    int32_t       *out_bufs[MACCOREASIO_MAX_CHANNELS][2];
    ASIOCallbacks  callbacks;
    HANDLE         pump_thread;
    LARGE_INTEGER  qpc_freq;
    char           error_msg[128];
};

static LONG g_dll_refs = 0;

static uint32_t get_env_preferred_frames(void) {
    char buf[32] = {0};
    DWORD n = GetEnvironmentVariableA("DJMAX_AUDIO_PERIOD_FRAMES", buf, sizeof(buf));
    if (n > 0 && n < sizeof(buf)) {
        int val = atoi(buf);
        if (val >= 32 && val <= 512) return (uint32_t)val;
    }
    return 64;
}

static uint64_t now_nanoseconds(LARGE_INTEGER freq) {
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    if (freq.QuadPart <= 0 || now.QuadPart <= 0) return 0;
    /* Use 128-bit arithmetic: at QPF=10MHz, (now * 1e9) overflows uint64_t after only 30.7 min of uptime! */
    unsigned __int128 ns = ((unsigned __int128)(uint64_t)now.QuadPart * 1000000000ULL) / (uint64_t)freq.QuadPart;
    return (uint64_t)ns;
}

static void split_u64(uint64_t v, unsigned long *hi, unsigned long *lo) {
    *hi = (unsigned long)(v >> 32);
    *lo = (unsigned long)(v & 0xFFFFFFFFULL);
}

static void pump_one_asio_block(
    IMacCoreASIO *self,
    long toggle,
    uint64_t hw_sample_pos,
    uint64_t hw_host_time_ns,
    uint64_t hw_underrun_frames
) {
    /* Keep `asio_sample_pos` strictly aligned to multiples of `buffer_frames` per Steinberg ASIO 2.3 spec.
       Track `underrun_offset_frames` separately so even partial / mismatched-size underruns recover
       exact 0.000ms hardware clock alignment without breaking ASIO block alignment! */
    self->underrun_offset_frames = hw_underrun_frames;
    uint64_t block_pos = self->asio_sample_pos;
    uint64_t ts_ns = 0;

    if (hw_host_time_ns > 0 && self->sample_rate > 0.0) {
        int64_t logical_hw_pos = (int64_t)hw_sample_pos - (int64_t)self->underrun_offset_frames;
        int64_t delta_frames = (int64_t)block_pos - logical_hw_pos;
        if (delta_frames > 4096) delta_frames = 4096;
        if (delta_frames < -4096) delta_frames = -4096;
        int64_t delta_ns = (int64_t)(((double)delta_frames * 1000000000.0) / self->sample_rate);
        if (delta_ns >= 0) {
            ts_ns = hw_host_time_ns + (uint64_t)delta_ns;
        } else {
            uint64_t back = (uint64_t)(-delta_ns);
            ts_ns = (hw_host_time_ns > back) ? (hw_host_time_ns - back) : 0;
        }
    } else {
        ts_ns = now_nanoseconds(self->qpc_freq);
    }

    if (self->last_emitted_ns > 0 && ts_ns <= self->last_emitted_ns) {
        uint64_t block_ns = (self->sample_rate > 0.0)
            ? (uint64_t)(((double)self->buffer_frames * 1000000000.0) / self->sample_rate)
            : 1000000ULL;
        ts_ns = self->last_emitted_ns + (block_ns ? block_ns : 1ULL);
    }
    self->last_emitted_ns = ts_ns;

    /* Publish coherent (block_pos, ts_ns) before invoking host so ASIOGetSamplePosition()
       called inside bufferSwitchTimeInfo() returns the exact same sample position & timestamp. */
    EnterCriticalSection(&self->clock_cs);
    self->published_sample_pos = block_pos;
    self->published_time_ns = ts_ns;
    self->published_valid = 1;
    LeaveCriticalSection(&self->clock_cs);

    if (self->use_time_info && self->callbacks.bufferSwitchTimeInfo) {
        ASIOTime t;
        memset(&t, 0, sizeof(t));
        t.timeInfo.speed = 1.0;
        t.timeInfo.sampleRate = self->sample_rate;
        split_u64(ts_ns, &t.timeInfo.systemTime.hi, &t.timeInfo.systemTime.lo);
        split_u64(block_pos, &t.timeInfo.samplePosition.hi, &t.timeInfo.samplePosition.lo);
        t.timeInfo.flags = kSystemTimeValid | kSamplePositionValid | kSampleRateValid | kSpeedValid;
        self->callbacks.bufferSwitchTimeInfo(&t, toggle, ASIOTrue);
    } else if (self->callbacks.bufferSwitch) {
        self->callbacks.bufferSwitch(toggle, ASIOTrue);
    }

    if (InterlockedCompareExchange(&self->running, 0, 0) == 0) {
        return;
    }

    struct maccoreasio_write_params wr;
    wr.left_i32 = self->channel_active[0] ? self->out_bufs[0][toggle] : NULL;
    wr.right_i32 = self->channel_active[1] ? self->out_bufs[1][toggle] : NULL;
    wr.frame_count = self->buffer_frames;
    wr.reserved = 0;
    wr.out_sample_pos = 0;
    WINE_UNIX_CALL(unix_asio_write_int32, &wr);

    self->asio_sample_pos = block_pos + self->buffer_frames;
}

/* Dedicated Win32 real-time thread so FMOD's bufferSwitch runs with a valid Wine TEB */
static DWORD WINAPI asio_pump_thread_proc(LPVOID param) {
    IMacCoreASIO *self = (IMacCoreASIO *)param;
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);

    long toggle = 0;

    /* Pre-fill initial ring buffer BEFORE calling AudioOutputUnitStart (Steinberg ASIO 2.3 startup).
       Guarantees the very first CoreAudio HAL render callback reads real FMOD audio with 0 startup silence. */
    uint32_t prefill_target = (self->buffer_frames < 64) ? 64 : self->buffer_frames;
    if (self->actual_hw_frames > prefill_target) {
        prefill_target = self->actual_hw_frames;
    }
    if (prefill_target > 2048) prefill_target = 2048;

    uint32_t prefilled = 0;
    while (prefilled < prefill_target && InterlockedCompareExchange(&self->running, 0, 0) != 0) {
        pump_one_asio_block(self, toggle, 0, 0, 0);
        prefilled += self->buffer_frames;
        toggle ^= 1;
    }

    if (InterlockedCompareExchange(&self->running, 0, 0) == 0) {
        goto exit_thread;
    }
    if (WINE_UNIX_CALL(unix_asio_start, NULL) != 0) {
        lstrcpynA(self->error_msg, "CoreAudio AudioOutputUnitStart failed", sizeof(self->error_msg));
        InterlockedExchange(&self->running, 0);
        goto exit_thread;
    }

    while (InterlockedCompareExchange(&self->running, 0, 0) != 0) {
        struct maccoreasio_wait_params wp;
        memset(&wp, 0, sizeof(wp));
        /* Keep at least 1 period (min 64 frames; unix_coreaudio auto-raises to actual HW callback size if larger) */
        wp.target_fill_frames = (self->buffer_frames < 64) ? 64 : self->buffer_frames;
        wp.timeout_ms = 25;

        if (WINE_UNIX_CALL(unix_asio_wait_cycle, &wp) != 0) {
            break;
        }
        if (!wp.still_running || InterlockedCompareExchange(&self->running, 0, 0) == 0) {
            break;
        }

        if (wp.out_output_latency_frames > 0 && wp.out_latency_epoch != self->last_latency_epoch) {
            self->output_latency = wp.out_output_latency_frames;
            self->last_latency_epoch = wp.out_latency_epoch;
            if (self->callbacks.asioMessage &&
                self->callbacks.asioMessage(kAsioSelectorSupported, kAsioLatenciesChanged, NULL, NULL) == 1) {
                self->callbacks.asioMessage(kAsioLatenciesChanged, 0, NULL, NULL);
            }
        }

        pump_one_asio_block(self, toggle, wp.out_sample_pos, wp.out_host_time_ns, wp.out_underrun_frames);
        toggle ^= 1;
    }

exit_thread:
    /* Dekker barrier with asio_Release(): if COM owner already released & timed out, this thread
       owns deferred buffer/object/DLL-ref cleanup so DllCanUnloadNow() never returns S_OK early and nothing leaks. */
    InterlockedExchange(&self->thread_exiting, 1);
    if (InterlockedCompareExchange(&self->release_requested, 0, 0) != 0 &&
        InterlockedCompareExchange(&self->cleanup_claimed, 1, 0) == 0) {
        WINE_UNIX_CALL(unix_asio_stop, NULL);
        if (self->buffers_created) {
            WINE_UNIX_CALL(unix_asio_close, NULL);
            for (int ch = 0; ch < MACCOREASIO_MAX_CHANNELS; ch++) {
                for (int b = 0; b < 2; b++) {
                    if (self->out_bufs[ch][b]) {
                        HeapFree(GetProcessHeap(), 0, self->out_bufs[ch][b]);
                        self->out_bufs[ch][b] = NULL;
                    }
                }
                self->channel_active[ch] = 0;
            }
            self->buffers_created = 0;
        }
        if (self->pump_thread) {
            CloseHandle(self->pump_thread);
            self->pump_thread = NULL;
        }
        DeleteCriticalSection(&self->clock_cs);
        DeleteCriticalSection(&self->state_cs);
        HeapFree(GetProcessHeap(), 0, self);
        InterlockedDecrement(&g_dll_refs); /* COM object ref */
    }
    InterlockedDecrement(&g_dll_refs); /* pump_thread active ref */
    return 0;
}

/* ---------- IASIO Methods ---------- */

static HRESULT STDMETHODCALLTYPE asio_QueryInterface(IMacCoreASIO *This, REFIID riid, void **ppvObject) {
    if (!ppvObject) return E_POINTER;
    if (IsEqualGUID(riid, &IID_IUnknown) || IsEqualGUID(riid, &CLSID_DJMAXMacCoreASIO)) {
        *ppvObject = This;
        This->lpVtbl->AddRef(This);
        return S_OK;
    }
    *ppvObject = NULL;
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE asio_AddRef(IMacCoreASIO *This) {
    return (ULONG)InterlockedIncrement(&This->ref_count);
}

static ASIOError STDMETHODCALLTYPE asio_disposeBuffers(IMacCoreASIO *This);

static ULONG STDMETHODCALLTYPE asio_Release(IMacCoreASIO *This) {
    ULONG r = (ULONG)InterlockedDecrement(&This->ref_count);
    if (r == 0) {
        if (asio_disposeBuffers(This) == ASE_OK && This->pump_thread == NULL) {
            if (InterlockedCompareExchange(&This->cleanup_claimed, 1, 0) == 0) {
                DeleteCriticalSection(&This->clock_cs);
                DeleteCriticalSection(&This->state_cs);
                HeapFree(GetProcessHeap(), 0, This);
                InterlockedDecrement(&g_dll_refs);
            }
        } else {
            /* Keep g_dll_refs elevated until pump_thread actually finishes; hand off cleanup atomically */
            InterlockedExchange(&This->release_requested, 1);
            if (InterlockedCompareExchange(&This->thread_exiting, 0, 0) != 0 &&
                InterlockedCompareExchange(&This->cleanup_claimed, 1, 0) == 0) {
                if (This->pump_thread) {
                    WaitForSingleObject(This->pump_thread, 2000);
                    CloseHandle(This->pump_thread);
                    This->pump_thread = NULL;
                }
                WINE_UNIX_CALL(unix_asio_stop, NULL);
                if (This->buffers_created) {
                    WINE_UNIX_CALL(unix_asio_close, NULL);
                    for (int ch = 0; ch < MACCOREASIO_MAX_CHANNELS; ch++) {
                        for (int b = 0; b < 2; b++) {
                            if (This->out_bufs[ch][b]) {
                                HeapFree(GetProcessHeap(), 0, This->out_bufs[ch][b]);
                                This->out_bufs[ch][b] = NULL;
                            }
                        }
                        This->channel_active[ch] = 0;
                    }
                    This->buffers_created = 0;
                }
                DeleteCriticalSection(&This->clock_cs);
                DeleteCriticalSection(&This->state_cs);
                HeapFree(GetProcessHeap(), 0, This);
                InterlockedDecrement(&g_dll_refs);
            }
        }
    }
    return r;
}

static ASIOBool STDMETHODCALLTYPE asio_init(IMacCoreASIO *This, void *sysHandle) {
    (void)sysHandle;
    This->preferred_frames = get_env_preferred_frames();
    This->buffer_frames = This->preferred_frames;
    This->sample_rate = MACCOREASIO_DEFAULT_SR;
    This->input_latency = This->preferred_frames;
    This->output_latency = This->preferred_frames;
    This->initialized = 1;
    This->error_msg[0] = '\0';
    return ASIOTrue;
}

static void STDMETHODCALLTYPE asio_getDriverName(IMacCoreASIO *This, char *name) {
    (void)This;
    if (name) {
        lstrcpynA(name, "DJMAX Mac CoreASIO", 32);
    }
}

static long STDMETHODCALLTYPE asio_getDriverVersion(IMacCoreASIO *This) {
    (void)This;
    return 2;
}

static void STDMETHODCALLTYPE asio_getErrorMessage(IMacCoreASIO *This, char *string) {
    if (string) {
        lstrcpynA(string, This->error_msg, 124);
    }
}

static ASIOError STDMETHODCALLTYPE asio_start(IMacCoreASIO *This) {
    if (!This->buffers_created) return ASE_NotPresent;

    EnterCriticalSection(&This->state_cs);
    if (This->pump_thread) {
        if (WaitForSingleObject(This->pump_thread, 0) == WAIT_OBJECT_0) {
            CloseHandle(This->pump_thread);
            This->pump_thread = NULL;
            WINE_UNIX_CALL(unix_asio_stop, NULL);
        } else {
            /* Either already running or a prior stop timed out with thread still active */
            ASIOError err = (InterlockedCompareExchange(&This->running, 0, 0) != 0) ? ASE_OK : ASE_HWMalfunction;
            LeaveCriticalSection(&This->state_cs);
            return err;
        }
    }

    if (InterlockedCompareExchange(&This->running, 1, 0) != 0) {
        LeaveCriticalSection(&This->state_cs);
        return ASE_OK;
    }

    /* Guarantee clean ring state before the new pump thread pre-fills initial FMOD audio */
    WINE_UNIX_CALL(unix_asio_stop, NULL);

    This->asio_sample_pos = 0;
    This->underrun_offset_frames = 0;
    This->last_emitted_ns = 0;
    EnterCriticalSection(&This->clock_cs);
    This->published_sample_pos = 0;
    This->published_time_ns = 0;
    This->published_valid = 0;
    LeaveCriticalSection(&This->clock_cs);

    /* Hold a DLL reference for the lifetime of pump_thread so DllCanUnloadNow() stays S_FALSE until exit */
    InterlockedExchange(&This->thread_exiting, 0);
    InterlockedIncrement(&g_dll_refs);

    /* Launch pump thread first so it pre-fills initial FMOD audio blocks into the ring BEFORE
       calling AudioOutputUnitStart (avoids startup silence frames & deadlock with FMOD ASIOStart mutex). */
    This->pump_thread = CreateThread(NULL, 0, asio_pump_thread_proc, This, 0, NULL);
    if (!This->pump_thread) {
        InterlockedDecrement(&g_dll_refs);
        InterlockedExchange(&This->running, 0);
        LeaveCriticalSection(&This->state_cs);
        return ASE_NoMemory;
    }
    LeaveCriticalSection(&This->state_cs);
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_stop(IMacCoreASIO *This) {
    EnterCriticalSection(&This->state_cs);
    InterlockedExchange(&This->running, 0);
    /* 1. Wake up any blocked unix_wait_cycle() and request HAL stop */
    WINE_UNIX_CALL(unix_asio_stop, NULL);
    ASIOError res = ASE_OK;
    if (This->pump_thread) {
        /* 2. Wait for pump_thread (and any in-flight FMOD callback) to finish before resetting ring or freeing buffers */
        DWORD wr = WaitForSingleObject(This->pump_thread, 2000);
        if (wr == WAIT_OBJECT_0) {
            CloseHandle(This->pump_thread);
            This->pump_thread = NULL;
            /* 3. Final post-exit HAL stop + ring zeroing ensures 0 stale frames survive for the next start() */
            WINE_UNIX_CALL(unix_asio_stop, NULL);
        } else {
            lstrcpynA(This->error_msg, "ASIO pump thread did not exit within timeout", sizeof(This->error_msg));
            res = ASE_HWMalfunction;
        }
    }
    LeaveCriticalSection(&This->state_cs);
    return res;
}

static ASIOError STDMETHODCALLTYPE asio_getChannels(IMacCoreASIO *This, long *numInputChannels, long *numOutputChannels) {
    (void)This;
    if (numInputChannels)  *numInputChannels = 0;
    if (numOutputChannels) *numOutputChannels = MACCOREASIO_MAX_CHANNELS;
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_getLatencies(IMacCoreASIO *This, long *inputLatency, long *outputLatency) {
    if (This->buffers_created) {
        struct maccoreasio_pos_params pp;
        memset(&pp, 0, sizeof(pp));
        if (WINE_UNIX_CALL(unix_asio_get_position, &pp) == 0 && pp.out_output_latency_frames > 0) {
            This->output_latency = pp.out_output_latency_frames;
            This->last_latency_epoch = pp.out_latency_epoch;
        }
    }
    if (inputLatency)  *inputLatency = (long)This->input_latency;
    if (outputLatency) *outputLatency = (long)This->output_latency;
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_getBufferSize(IMacCoreASIO *This, long *minSize, long *maxSize, long *preferredSize, long *granularity) {
    if (minSize)       *minSize = 32;
    if (maxSize)       *maxSize = 512;
    if (preferredSize) *preferredSize = (long)This->preferred_frames;
    if (granularity)   *granularity = 32;
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_canSampleRate(IMacCoreASIO *This, ASIOSampleRate sampleRate) {
    (void)This;
    if (sampleRate == 44100.0 || sampleRate == 48000.0 || sampleRate == 96000.0) {
        return ASE_OK;
    }
    return ASE_NoClock;
}

static ASIOError STDMETHODCALLTYPE asio_getSampleRate(IMacCoreASIO *This, ASIOSampleRate *sampleRate) {
    if (!sampleRate) return ASE_InvalidParameter;
    *sampleRate = This->sample_rate;
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_setSampleRate(IMacCoreASIO *This, ASIOSampleRate sampleRate) {
    if (asio_canSampleRate(This, sampleRate) != ASE_OK) return ASE_NoClock;
    This->sample_rate = sampleRate;
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_getClockSources(IMacCoreASIO *This, ASIOClockSource *clocks, long *numSources) {
    (void)This;
    if (!clocks || !numSources || *numSources < 1) return ASE_InvalidParameter;
    clocks[0].index = 0;
    clocks[0].associatedChannel = -1;
    clocks[0].associatedGroup = -1;
    clocks[0].isCurrentSource = ASIOTrue;
    lstrcpynA(clocks[0].name, "Apple CoreAudio Internal", 32);
    *numSources = 1;
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_setClockSource(IMacCoreASIO *This, long reference) {
    (void)This;
    return (reference == 0) ? ASE_OK : ASE_InvalidParameter;
}

static ASIOError STDMETHODCALLTYPE asio_getSamplePosition(IMacCoreASIO *This, ASIOSamples *sPos, ASIOTimeStamp *tStamp) {
    uint64_t sample_pos = 0;
    uint64_t ts_ns = 0;
    int have_published = 0;

    EnterCriticalSection(&This->clock_cs);
    if (This->published_valid) {
        sample_pos = This->published_sample_pos;
        ts_ns = This->published_time_ns;
        have_published = 1;
    }
    LeaveCriticalSection(&This->clock_cs);

    if (!have_published) {
        struct maccoreasio_pos_params pp;
        memset(&pp, 0, sizeof(pp));
        WINE_UNIX_CALL(unix_asio_get_position, &pp);
        sample_pos = pp.out_sample_pos;
        ts_ns = pp.out_host_time_ns ? pp.out_host_time_ns : now_nanoseconds(This->qpc_freq);
    }

    if (sPos)   split_u64(sample_pos, &sPos->hi, &sPos->lo);
    if (tStamp) split_u64(ts_ns, &tStamp->hi, &tStamp->lo);
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_getChannelInfo(IMacCoreASIO *This, ASIOChannelInfo *info) {
    if (!info) return ASE_InvalidParameter;
    if (info->isInput || info->channel < 0 || info->channel >= MACCOREASIO_MAX_CHANNELS) {
        return ASE_InvalidParameter;
    }
    info->isActive = This->channel_active[info->channel] ? ASIOTrue : ASIOFalse;
    info->channelGroup = 0;
    info->type = ASIOSTInt32LSB;
    lstrcpynA(info->name, (info->channel == 0) ? "Mac CoreAudio Out L" : "Mac CoreAudio Out R", 32);
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_createBuffers(
    IMacCoreASIO *This,
    ASIOBufferInfo *bufferInfos,
    long numChannels,
    long bufferSize,
    ASIOCallbacks *callbacks
) {
    if (!bufferInfos || !callbacks || numChannels <= 0 || bufferSize < 16 || bufferSize > MACCOREASIO_MAX_FRAMES) {
        return ASE_InvalidParameter;
    }

    EnterCriticalSection(&This->state_cs);
    if (This->buffers_created) {
        ASIOError dispose_err = asio_disposeBuffers(This);
        if (dispose_err != ASE_OK) {
            LeaveCriticalSection(&This->state_cs);
            return dispose_err;
        }
    }
    if (This->pump_thread != NULL) {
        LeaveCriticalSection(&This->state_cs);
        return ASE_HWMalfunction;
    }

    struct maccoreasio_open_params op;
    memset(&op, 0, sizeof(op));
    op.sample_rate = This->sample_rate;
    op.preferred_frames = (uint32_t)bufferSize;
    if (WINE_UNIX_CALL(unix_asio_open, &op) != 0 || op.status != 0) {
        lstrcpynA(This->error_msg, "CoreAudio AudioUnit initialization failed", sizeof(This->error_msg));
        LeaveCriticalSection(&This->state_cs);
        return ASE_HWMalfunction;
    }

    This->buffer_frames = (uint32_t)bufferSize;
    This->actual_hw_frames = op.actual_frames;
    This->input_latency = op.input_latency_frames;
    This->output_latency = op.output_latency_frames;
    This->callbacks = *callbacks;

    /* Check if host prefers bufferSwitchTimeInfo */
    This->use_time_info = 0;
    if (callbacks->asioMessage && callbacks->bufferSwitchTimeInfo) {
        if (callbacks->asioMessage(kAsioSelectorSupported, kAsioSupportsTimeInfo, NULL, NULL) == 1 &&
            callbacks->asioMessage(kAsioSupportsTimeInfo, 0, NULL, NULL) == 1) {
            This->use_time_info = 1;
        }
    }

    for (long i = 0; i < numChannels; i++) {
        ASIOBufferInfo *bi = &bufferInfos[i];
        if (bi->isInput || bi->channelNum < 0 || bi->channelNum >= MACCOREASIO_MAX_CHANNELS) {
            bi->buffers[0] = NULL;
            bi->buffers[1] = NULL;
            continue;
        }
        int ch = (int)bi->channelNum;
        size_t bytes = (size_t)bufferSize * sizeof(int32_t);
        This->out_bufs[ch][0] = (int32_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, bytes);
        This->out_bufs[ch][1] = (int32_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, bytes);
        if (!This->out_bufs[ch][0] || !This->out_bufs[ch][1]) {
            This->buffers_created = 1;
            asio_disposeBuffers(This);
            LeaveCriticalSection(&This->state_cs);
            return ASE_NoMemory;
        }
        bi->buffers[0] = This->out_bufs[ch][0];
        bi->buffers[1] = This->out_bufs[ch][1];
        This->channel_active[ch] = 1;
    }

    This->buffers_created = 1;
    LeaveCriticalSection(&This->state_cs);
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_disposeBuffers(IMacCoreASIO *This) {
    EnterCriticalSection(&This->state_cs);
    if (asio_stop(This) != ASE_OK || This->pump_thread != NULL) {
        /* Never free double-buffers while the pump thread is still alive */
        LeaveCriticalSection(&This->state_cs);
        return ASE_HWMalfunction;
    }
    if (This->buffers_created) {
        WINE_UNIX_CALL(unix_asio_close, NULL);
        for (int ch = 0; ch < MACCOREASIO_MAX_CHANNELS; ch++) {
            for (int b = 0; b < 2; b++) {
                if (This->out_bufs[ch][b]) {
                    HeapFree(GetProcessHeap(), 0, This->out_bufs[ch][b]);
                    This->out_bufs[ch][b] = NULL;
                }
            }
            This->channel_active[ch] = 0;
        }
        This->buffers_created = 0;
    }
    LeaveCriticalSection(&This->state_cs);
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_controlPanel(IMacCoreASIO *This) {
    (void)This;
    return ASE_OK;
}

static ASIOError STDMETHODCALLTYPE asio_future(IMacCoreASIO *This, long selector, void *opt) {
    (void)This;
    (void)opt;
    switch (selector) {
        case kAsioCanTimeInfo:
        case kAsioCanTimeCode:
            return ASE_SUCCESS;
        default:
            return ASE_InvalidParameter;
    }
}

static ASIOError STDMETHODCALLTYPE asio_outputReady(IMacCoreASIO *This) {
    (void)This;
    return ASE_OK;
}

static const IMacCoreASIOVtbl g_asio_vtbl = {
    asio_QueryInterface,
    asio_AddRef,
    asio_Release,
    asio_init,
    asio_getDriverName,
    asio_getDriverVersion,
    asio_getErrorMessage,
    asio_start,
    asio_stop,
    asio_getChannels,
    asio_getLatencies,
    asio_getBufferSize,
    asio_canSampleRate,
    asio_getSampleRate,
    asio_setSampleRate,
    asio_getClockSources,
    asio_setClockSource,
    asio_getSamplePosition,
    asio_getChannelInfo,
    asio_createBuffers,
    asio_disposeBuffers,
    asio_controlPanel,
    asio_future,
    asio_outputReady
};

/* ---------- COM IClassFactory ---------- */

static HRESULT STDMETHODCALLTYPE cf_QueryInterface(IClassFactory *This, REFIID riid, void **ppv) {
    if (!ppv) return E_POINTER;
    if (IsEqualGUID(riid, &IID_IUnknown) || IsEqualGUID(riid, &IID_IClassFactory)) {
        *ppv = This;
        return S_OK;
    }
    *ppv = NULL;
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE cf_AddRef(IClassFactory *This) { (void)This; return 2; }
static ULONG STDMETHODCALLTYPE cf_Release(IClassFactory *This) { (void)This; return 1; }

static HRESULT STDMETHODCALLTYPE cf_CreateInstance(IClassFactory *This, IUnknown *pUnkOuter, REFIID riid, void **ppv) {
    (void)This;
    if (!ppv) return E_POINTER;
    *ppv = NULL;
    if (pUnkOuter) return CLASS_E_NOAGGREGATION;

    IMacCoreASIO *obj = (IMacCoreASIO *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(IMacCoreASIO));
    if (!obj) return E_OUTOFMEMORY;

    obj->lpVtbl = &g_asio_vtbl;
    obj->ref_count = 1;
    obj->sample_rate = MACCOREASIO_DEFAULT_SR;
    obj->preferred_frames = get_env_preferred_frames();
    obj->buffer_frames = obj->preferred_frames;
    QueryPerformanceFrequency(&obj->qpc_freq);
    InitializeCriticalSection(&obj->clock_cs);
    InitializeCriticalSection(&obj->state_cs);
    InterlockedIncrement(&g_dll_refs);

    HRESULT hr = obj->lpVtbl->QueryInterface(obj, riid, ppv);
    obj->lpVtbl->Release(obj);
    return hr;
}

static HRESULT STDMETHODCALLTYPE cf_LockServer(IClassFactory *This, BOOL fLock) {
    (void)This;
    if (fLock) InterlockedIncrement(&g_dll_refs);
    else       InterlockedDecrement(&g_dll_refs);
    return S_OK;
}

static const IClassFactoryVtbl g_cf_vtbl = {
    cf_QueryInterface,
    cf_AddRef,
    cf_Release,
    cf_CreateInstance,
    cf_LockServer
};

static IClassFactory g_class_factory = { (IClassFactoryVtbl *)&g_cf_vtbl };

/* ---------- Standard COM DLL Entry Points ---------- */

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID reserved) {
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(hinst);
        if (__wine_init_unix_call() != 0) {
            return FALSE;
        }
    }
    return TRUE;
}

HRESULT WINAPI DllGetClassObject(REFCLSID rclsid, REFIID riid, LPVOID *ppv) {
    if (!ppv) return E_POINTER;
    if (!IsEqualGUID(rclsid, &CLSID_DJMAXMacCoreASIO)) {
        *ppv = NULL;
        return CLASS_E_CLASSNOTAVAILABLE;
    }
    return g_class_factory.lpVtbl->QueryInterface(&g_class_factory, riid, ppv);
}

HRESULT WINAPI DllCanUnloadNow(void) {
    return (InterlockedCompareExchange(&g_dll_refs, 0, 0) == 0) ? S_OK : S_FALSE;
}

HRESULT WINAPI DllRegisterServer(void) {
    HKEY hk = NULL;
    const char *clsidStr = "{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}";
    const char *desc = "DJMAX Mac CoreASIO (Direct CoreAudio Low-Latency)";

    if (RegCreateKeyExA(HKEY_LOCAL_MACHINE, "Software\\ASIO\\DJMAX Mac CoreASIO", 0, NULL, 0, KEY_WRITE, NULL, &hk, NULL) == ERROR_SUCCESS) {
        RegSetValueExA(hk, "CLSID", 0, REG_SZ, (const BYTE *)clsidStr, (DWORD)strlen(clsidStr) + 1);
        RegSetValueExA(hk, "Description", 0, REG_SZ, (const BYTE *)desc, (DWORD)strlen(desc) + 1);
        RegCloseKey(hk);
    }
    if (RegCreateKeyExA(HKEY_CLASSES_ROOT, "CLSID\\{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}", 0, NULL, 0, KEY_WRITE, NULL, &hk, NULL) == ERROR_SUCCESS) {
        RegSetValueExA(hk, NULL, 0, REG_SZ, (const BYTE *)"DJMAX Mac CoreASIO", 19);
        RegCloseKey(hk);
    }
    if (RegCreateKeyExA(HKEY_CLASSES_ROOT, "CLSID\\{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}\\InprocServer32", 0, NULL, 0, KEY_WRITE, NULL, &hk, NULL) == ERROR_SUCCESS) {
        const char *dllPath = "C:\\windows\\system32\\maccoreasio.dll";
        const char *model = "Both";
        RegSetValueExA(hk, NULL, 0, REG_SZ, (const BYTE *)dllPath, (DWORD)strlen(dllPath) + 1);
        RegSetValueExA(hk, "ThreadingModel", 0, REG_SZ, (const BYTE *)model, (DWORD)strlen(model) + 1);
        RegCloseKey(hk);
    }
    return S_OK;
}

HRESULT WINAPI DllUnregisterServer(void) {
    RegDeleteKeyA(HKEY_LOCAL_MACHINE, "Software\\ASIO\\DJMAX Mac CoreASIO");
    RegDeleteKeyA(HKEY_CLASSES_ROOT, "CLSID\\{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}\\InprocServer32");
    RegDeleteKeyA(HKEY_CLASSES_ROOT, "CLSID\\{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}");
    return S_OK;
}
