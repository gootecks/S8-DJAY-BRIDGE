#include "RelaySink.h"
#include "RelaySinkBuffer.h"
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>
#include <time.h>

enum SinkFault { sinkOK, sinkRouteLost, sinkInvalidPCM, sinkInvalidRender, sinkStalled };

static struct {
    AudioUnit unit;
    AudioDeviceID device;
    CFStringRef uid, name;
    double rate, deviceLatencyMS;
    bool listening, watchingAlive, watchingRate, initialized, running;
    atomic_bool active;
    atomic_uint fault;
    atomic_ullong renders;
    unsigned long long lastRenders;
    uint64_t lastProgress;
    RigSinkBuffer buffer;
} sink;

static const AudioObjectPropertyAddress deviceList = {
    kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
};
static const AudioObjectPropertyAddress aliveProperty = {
    kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
};
static const AudioObjectPropertyAddress rateProperty = {
    kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
};

static bool getProperty(AudioObjectID id, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope,
                        void *data, UInt32 size) {
    const AudioObjectPropertyAddress address = {selector, scope, kAudioObjectPropertyElementMain};
    UInt32 actual = size;
    return AudioObjectGetPropertyData(id, &address, 0, NULL, &actual, data) == noErr && actual == size;
}

static bool getDevice(AudioObjectID id, AudioObjectPropertySelector selector, void *data, UInt32 size) {
    return getProperty(id, selector, kAudioObjectPropertyScopeGlobal, data, size);
}

static AudioDeviceID findReceiver(void) {
    UInt32 bytes = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &deviceList, 0, NULL, &bytes) != noErr || !bytes)
        return kAudioObjectUnknown;
    AudioDeviceID *ids = malloc(bytes);
    if (!ids) return kAudioObjectUnknown;
    AudioDeviceID match = kAudioObjectUnknown;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &deviceList, 0, NULL, &bytes, ids) == noErr) {
        for (unsigned i = 0; i < bytes / sizeof(*ids); ++i) {
            UInt32 transport = 0;
            const bool identified = getDevice(ids[i], kAudioDevicePropertyTransportType, &transport, sizeof(transport));
            if (identified && transport != kAudioDeviceTransportTypeAirPlay) continue;
            CFStringRef name = NULL;
            const bool named = getDevice(ids[i], kAudioObjectPropertyName, &name, sizeof(name)) && name;
            const bool exact = named && CFEqual(name, sink.name);
            if (name) CFRelease(name);
            if (!named || (exact && (!identified || match != kAudioObjectUnknown))) {
                match = kAudioObjectUnknown;
                break;
            }
            if (exact) match = ids[i];
        }
    }
    free(ids);
    return match;
}

static bool routeIntact(void) {
    const AudioObjectPropertyAddress translate = {
        kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
    };
    AudioDeviceID byUID = kAudioObjectUnknown, bound = kAudioObjectUnknown;
    UInt32 size = sizeof(byUID), alive = 0;
    Float64 rate = 0;
    if (findReceiver() != sink.device ||
        AudioObjectGetPropertyData(kAudioObjectSystemObject, &translate, sizeof(sink.uid),
                                   &sink.uid, &size, &byUID) != noErr || byUID != sink.device ||
        !getDevice(byUID, kAudioDevicePropertyDeviceIsAlive, &alive, sizeof(alive)) || !alive ||
        !getDevice(byUID, kAudioDevicePropertyNominalSampleRate, &rate, sizeof(rate)) || rate != sink.rate)
        return false;
    size = sizeof(bound);
    if (AudioUnitGetProperty(sink.unit, kAudioOutputUnitProperty_CurrentDevice,
                             kAudioUnitScope_Global, 0, &bound, &size) != noErr || bound != sink.device)
        return false;
    AudioStreamBasicDescription format;
    size = sizeof(format);
    return AudioUnitGetProperty(sink.unit, kAudioUnitProperty_StreamFormat,
                                kAudioUnitScope_Output, 0, &format, &size) == noErr &&
           format.mChannelsPerFrame == 2 && format.mSampleRate == sink.rate;
}

// Local estimates only. AirPlay's network and receiver buffering are not measured here.
static double measureDeviceLatency(void) {
    const AudioObjectPropertyScope output = kAudioDevicePropertyScopeOutput;
    UInt32 device = 0, safety = 0, buffer = 0, stream = 0;
    getProperty(sink.device, kAudioDevicePropertyLatency, output, &device, sizeof(device));
    getProperty(sink.device, kAudioDevicePropertySafetyOffset, output, &safety, sizeof(safety));
    getProperty(sink.device, kAudioDevicePropertyBufferFrameSize, output, &buffer, sizeof(buffer));
    const AudioObjectPropertyAddress streams = {kAudioDevicePropertyStreams, output, kAudioObjectPropertyElementMain};
    UInt32 bytes = 0;
    if (AudioObjectGetPropertyDataSize(sink.device, &streams, 0, NULL, &bytes) == noErr && bytes) {
        AudioStreamID *ids = malloc(bytes);
        if (ids && AudioObjectGetPropertyData(sink.device, &streams, 0, NULL, &bytes, ids) == noErr) {
            for (unsigned i = 0; i < bytes / sizeof(*ids); ++i) {
                UInt32 latency = 0;
                if (getDevice(ids[i], kAudioStreamPropertyLatency, &latency, sizeof(latency)) && latency > stream)
                    stream = latency;
            }
        }
        free(ids);
    }
    return ((double)device + safety + buffer + stream) * 1000 / sink.rate;
}

static void fail(enum SinkFault fault) {
    unsigned expected = sinkOK;
    atomic_compare_exchange_strong(&sink.fault, &expected, fault);
}

static bool canOutput(void) {
    return atomic_load(&sink.active) && atomic_load(&sink.fault) == sinkOK;
}

static void bindingChanged(void *ref, AudioUnit unit, AudioUnitPropertyID property,
                           AudioUnitScope scope, AudioUnitElement element) {
    (void)ref; (void)unit; (void)property; (void)scope; (void)element;
    fail(sinkRouteLost);
}

static OSStatus deviceChanged(AudioObjectID id, UInt32 count, const AudioObjectPropertyAddress *addresses,
                              void *ref) {
    (void)id; (void)count; (void)addresses; (void)ref;
    fail(sinkRouteLost);
    return noErr;
}

static OSStatus render(void *ref, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                       UInt32 bus, UInt32 frames, AudioBufferList *io) {
    (void)ref; (void)time; (void)bus;
    if (!frames) return noErr;
    const size_t bytes = (size_t)frames * 2 * sizeof(float);
    if (!io || io->mNumberBuffers != 1 || io->mBuffers[0].mNumberChannels != 2 ||
        !io->mBuffers[0].mData || io->mBuffers[0].mDataByteSize < bytes) {
        fail(sinkInvalidRender);
        return kAudio_ParamError;
    }
    float *out = io->mBuffers[0].mData;
    unsigned produced = 0;
    if (canOutput()) {
        produced = sinkBufferRender(&sink.buffer, out, frames);
        // A binding notification racing this callback cancels the whole slice.
        if (!canOutput()) {
            memset(out, 0, bytes);
            produced = 0;
        }
    } else {
        memset(out, 0, bytes);
    }
    if (produced) *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
    else *flags |= kAudioUnitRenderAction_OutputIsSilence;
    atomic_fetch_add_explicit(&sink.renders, 1, memory_order_relaxed);
    return noErr;
}

void rigSinkStop(void) {
    atomic_store(&sink.active, false);
    if (sink.watchingAlive) AudioObjectRemovePropertyListener(sink.device, &aliveProperty, deviceChanged, NULL);
    if (sink.watchingRate) AudioObjectRemovePropertyListener(sink.device, &rateProperty, deviceChanged, NULL);
    if (sink.running) AudioOutputUnitStop(sink.unit);
    if (sink.listening) AudioUnitRemovePropertyListenerWithUserData(
        sink.unit, kAudioOutputUnitProperty_CurrentDevice, bindingChanged, NULL);
    if (sink.initialized) AudioUnitUninitialize(sink.unit);
    if (sink.unit) AudioComponentInstanceDispose(sink.unit);
    if (sink.uid) CFRelease(sink.uid);
    if (sink.name) CFRelease(sink.name);
    sink.uid = sink.name = NULL;
    sink.unit = NULL;
    sink.watchingAlive = sink.watchingRate = sink.running = sink.listening = sink.initialized = false;
}

const char *rigSinkStart(const char *receiver, double inputRate) {
    if (sink.unit) return "An AirPlay relay is already running.";
    if (inputRate != 48000) return "The master relay requires 48 kHz input.";
    if (!receiver || !*receiver) return "Specify the AirPlay receiver's exact name.";
    const char *error = "The exact AirPlay receiver name must identify one available receiver.";
    sink.name = CFStringCreateWithCString(NULL, receiver, kCFStringEncodingUTF8);
    if (!sink.name) return error;
    sink.device = findReceiver();
    if (sink.device == kAudioObjectUnknown ||
        !getDevice(sink.device, kAudioDevicePropertyDeviceUID, &sink.uid, sizeof(sink.uid)) || !sink.uid)
        goto failed;
    error = "The AirPlay receiver must support stereo at 44.1 or 48 kHz.";
    if (!getDevice(sink.device, kAudioDevicePropertyNominalSampleRate, &sink.rate, sizeof(sink.rate)) ||
        (sink.rate != 44100 && sink.rate != 48000)) goto failed;

    const AudioComponentDescription description = {
        .componentType = kAudioUnitType_Output, .componentSubType = kAudioUnitSubType_HALOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple
    };
    AudioComponent component = AudioComponentFindNext(NULL, &description);
    error = "Could not create an explicit AirPlay output.";
    if (!component || AudioComponentInstanceNew(component, &sink.unit) != noErr) goto failed;
    const UInt32 inputOff = 0, outputOn = 1;
    error = "Could not bind stereo output to the selected AirPlay receiver.";
    if (AudioUnitSetProperty(sink.unit, kAudioOutputUnitProperty_EnableIO,
                             kAudioUnitScope_Input, 1, &inputOff, sizeof(inputOff)) != noErr ||
        AudioUnitSetProperty(sink.unit, kAudioOutputUnitProperty_EnableIO,
                             kAudioUnitScope_Output, 0, &outputOn, sizeof(outputOn)) != noErr ||
        AudioUnitSetProperty(sink.unit, kAudioOutputUnitProperty_CurrentDevice,
                             kAudioUnitScope_Global, 0, &sink.device, sizeof(sink.device)) != noErr ||
        !routeIntact()) goto failed;

    sinkBufferInit(&sink.buffer, inputRate, sink.rate);
    atomic_store(&sink.fault, sinkOK);
    atomic_store_explicit(&sink.renders, 0, memory_order_relaxed);
    sink.lastRenders = 0;
    const AudioStreamBasicDescription format = {
        .mSampleRate = sink.rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mBytesPerPacket = 2 * sizeof(float),
        .mFramesPerPacket = 1, .mBytesPerFrame = 2 * sizeof(float), .mChannelsPerFrame = 2,
        .mBitsPerChannel = 32
    };
    const AURenderCallbackStruct callback = {.inputProc = render};
    if (AudioUnitSetProperty(sink.unit, kAudioUnitProperty_StreamFormat,
                             kAudioUnitScope_Input, 0, &format, sizeof(format)) != noErr ||
        AudioUnitSetProperty(sink.unit, kAudioUnitProperty_SetRenderCallback,
                             kAudioUnitScope_Input, 0, &callback, sizeof(callback)) != noErr) goto failed;
    error = "Could not monitor the selected AirPlay receiver's binding and format.";
    if (AudioUnitAddPropertyListener(sink.unit, kAudioOutputUnitProperty_CurrentDevice,
                                     bindingChanged, NULL) != noErr) goto failed;
    sink.listening = true;
    if (AudioObjectAddPropertyListener(sink.device, &aliveProperty, deviceChanged, NULL) != noErr) goto failed;
    sink.watchingAlive = true;
    if (AudioObjectAddPropertyListener(sink.device, &rateProperty, deviceChanged, NULL) != noErr) goto failed;
    sink.watchingRate = true;

    error = "Could not start the selected AirPlay output.";
    if (AudioUnitInitialize(sink.unit) != noErr) goto failed;
    sink.initialized = true;
    if (atomic_load(&sink.fault) != sinkOK || !routeIntact() || AudioOutputUnitStart(sink.unit) != noErr) goto failed;
    sink.running = true;
    sink.deviceLatencyMS = measureDeviceLatency();
    if (!routeIntact() || atomic_load(&sink.fault) != sinkOK) goto failed;
    sink.lastProgress = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    atomic_store(&sink.active, true);
    return NULL;

failed:
    rigSinkStop();
    return error;
}

void rigSinkPush(const float *interleavedStereo, unsigned frames) {
    if (!frames || !canOutput()) return;
    if (!interleavedStereo || !sinkBufferPush(&sink.buffer, interleavedStereo, frames)) fail(sinkInvalidPCM);
}

const char *rigSinkPoll(RigRelayStats *stats) {
    if (!sink.running) return "The selected AirPlay output is not running.";
    if (atomic_load(&sink.fault) == sinkOK && !routeIntact()) fail(sinkRouteLost);
    const uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    const unsigned long long renders = atomic_load_explicit(&sink.renders, memory_order_relaxed);
    if (renders != sink.lastRenders) {
        sink.lastProgress = now;
        sink.lastRenders = renders;
    } else if (now - sink.lastProgress >= UINT64_C(5000000000)) {
        fail(sinkStalled);
    }
    if (stats) {
        stats->underrunFrames = atomic_load_explicit(&sink.buffer.underruns, memory_order_relaxed);
        stats->overrunFrames = atomic_load_explicit(&sink.buffer.overruns, memory_order_relaxed);
        stats->latencyMS = sinkBufferDepth(&sink.buffer) * 1000.0 / (sink.buffer.nominalStep * sink.rate) +
                           sink.deviceLatencyMS;
    }
    switch (atomic_load(&sink.fault)) {
    case sinkOK: return NULL;
    case sinkRouteLost: return "The selected AirPlay receiver disconnected or changed.";
    case sinkInvalidPCM: return "The master relay received invalid audio samples.";
    case sinkInvalidRender: return "The AirPlay device no longer accepts the stereo output format.";
    case sinkStalled: return "The selected AirPlay output stopped requesting audio.";
    default: return "The AirPlay output failed.";
    }
}
