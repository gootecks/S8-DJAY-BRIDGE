#import <AppKit/AppKit.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <time.h>

#include "RelaySink.h"
#include "RelaySourceStereo.h"

static const double sourceRate = 48000;
static const uint64_t firstBufferDeadline = 1000000000;
static const uint64_t stallDeadline = 500000000;
static const AudioObjectID systemAudio = kAudioObjectSystemObject;
static NSString *const djayBundles[] = {
    @"com.algoriddim.djay-iphone-free", @"com.algoriddim.djay-iphone-pro",
};

typedef struct {
    AudioObjectID object;
    AudioObjectPropertyAddress address;
} SourceWatch;

enum { callbackBusy = 1, callbackClosed = 2 };
_Static_assert(ATOMIC_INT_LOCK_FREE == 2 && ATOMIC_BOOL_LOCK_FREE == 2 &&
               ATOMIC_POINTER_LOCK_FREE == 2 && ATOMIC_LLONG_LOCK_FREE == 2,
               "Source atomics must be lock free on the audio thread");

// The serialized control queue owns HAL handles and identity. The source IOProc
// alone owns sample-time history. Watches can fault the relay on any HAL thread.
static struct {
    AudioObjectID process, device, stream, tap, aggregate, inputStream;
    AudioStreamBasicDescription deviceFormat, tapFormat, inputFormat;
    AudioDeviceIOProcID io;
    bool started, sinkStarted, teardownFailed, haveSampleTime;
    double nextSampleTime;
    uint64_t startTime;
    SourceWatch watches[12];
    unsigned watchCount;
    _Atomic unsigned callbackGate;
    _Atomic uint64_t verifiedUntil;
    _Atomic uint64_t lastBufferTime;
    _Atomic(const char *) fault;
} source = { .callbackGate = callbackClosed };
static NSRunningApplication *djayApp;
static NSString *sourceUID;

static bool property(AudioObjectID object, AudioObjectPropertySelector selector,
                     AudioObjectPropertyScope scope, UInt32 qualifierSize, const void *qualifier,
                     UInt32 expected, void *value) {
    const AudioObjectPropertyAddress address = {selector, scope, kAudioObjectPropertyElementMain};
    UInt32 size = expected;
    return AudioObjectGetPropertyData(object, &address, qualifierSize, qualifier, &size, value) == noErr &&
           size == expected;
}

static bool global(AudioObjectID object, AudioObjectPropertySelector selector, UInt32 size, void *value) {
    return property(object, selector, kAudioObjectPropertyScopeGlobal, 0, NULL, size, value);
}

static NSString *stringProperty(AudioObjectID object, AudioObjectPropertySelector selector) {
    CFStringRef value = NULL;
    if (!global(object, selector, sizeof(value), &value)) return nil;
    return CFBridgingRelease(value);
}

static bool onlyStream(AudioObjectID device, AudioObjectPropertyScope scope, AudioObjectID *stream) {
    const AudioObjectPropertyAddress address = {kAudioDevicePropertyStreams, scope, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    return AudioObjectGetPropertyDataSize(device, &address, 0, NULL, &size) == noErr &&
           size == sizeof(*stream) && property(device, address.mSelector, scope, 0, NULL, size, stream) &&
           *stream != kAudioObjectUnknown;
}

static NSRunningApplication *uniqueDjay(void) {
    NSRunningApplication *match = nil;
    for (unsigned i = 0; i < sizeof(djayBundles) / sizeof(*djayBundles); ++i) {
        for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:djayBundles[i]]) {
            if (app.terminated || ![app.bundleIdentifier isEqualToString:djayBundles[i]]) continue;
            if (match) return nil;
            match = app;
        }
    }
    return match;
}

API_AVAILABLE(macos(14.2))
static AudioObjectID djayProcess(NSRunningApplication *app) {
    if (!app || app.terminated) return kAudioObjectUnknown;
    pid_t pid = app.processIdentifier, halPID;
    AudioObjectID process = kAudioObjectUnknown;
    if (pid <= 0 || !property(systemAudio, kAudioHardwarePropertyTranslatePIDToProcessObject,
                             kAudioObjectPropertyScopeGlobal, sizeof(pid), &pid, sizeof(process), &process) ||
        process == kAudioObjectUnknown ||
        !global(process, kAudioProcessPropertyPID, sizeof(halPID), &halPID) || halPID != pid ||
        ![app.bundleIdentifier isEqualToString:stringProperty(process, kAudioProcessPropertyBundleID)] ||
        app.terminated) return kAudioObjectUnknown;
    return process;
}

API_AVAILABLE(macos(14.2))
static AudioObjectID uniqueS8(AudioObjectID process, NSString *uid) {
    const AudioObjectPropertyAddress address = {kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput,
                                                kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(process, &address, 0, NULL, &size) != noErr ||
        !size || size % sizeof(AudioObjectID)) return kAudioObjectUnknown;
    AudioObjectID *devices = malloc(size);
    if (!devices) return kAudioObjectUnknown;
    AudioObjectID match = kAudioObjectUnknown;
    if (property(process, address.mSelector, address.mScope, 0, NULL, size, devices)) {
        for (unsigned i = 0; i < size / sizeof(*devices); ++i) {
            UInt32 transport;
            if (!global(devices[i], kAudioDevicePropertyTransportType, sizeof(transport), &transport)) {
                match = kAudioObjectUnknown;
                break;
            }
            if (transport != kAudioDeviceTransportTypeUSB) continue;
            NSString *name = stringProperty(devices[i], kAudioObjectPropertyName);
            if (!name) {
                match = kAudioObjectUnknown;
                break;
            }
            if ([name caseInsensitiveCompare:@"Traktor Kontrol S8"] != NSOrderedSame) continue;
            if (match != kAudioObjectUnknown) {
                match = kAudioObjectUnknown;
                break;
            }
            match = devices[i];
        }
    }
    free(devices);
    if (match == kAudioObjectUnknown) return match;
    CFStringRef qualifier = (__bridge CFStringRef)uid;
    AudioObjectID translated = kAudioObjectUnknown;
    UInt32 alive;
    return [uid isEqualToString:stringProperty(match, kAudioDevicePropertyDeviceUID)] &&
           property(systemAudio, kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal,
                    sizeof(qualifier), &qualifier, sizeof(translated), &translated) && translated == match &&
           global(match, kAudioDevicePropertyDeviceIsAlive, sizeof(alive), &alive) && alive
        ? match : kAudioObjectUnknown;
}

static bool sourceFormat(AudioObjectID object, AudioObjectPropertySelector selector,
                         AudioStreamBasicDescription *format) {
    const AudioFormatFlags required = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    const AudioFormatFlags forbidden = kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsAlignedHigh |
                                       kAudioFormatFlagIsNonInterleaved | kAudioFormatFlagIsSignedInteger;
    return global(object, selector, sizeof(*format), format) && format->mFormatID == kAudioFormatLinearPCM &&
           (format->mFormatFlags & required) == required && !(format->mFormatFlags & forbidden) &&
           format->mChannelsPerFrame == 4 && format->mBitsPerChannel == 32 &&
           format->mBytesPerFrame == 4 * sizeof(float) && format->mFramesPerPacket == 1 &&
           format->mBytesPerPacket == format->mBytesPerFrame && format->mSampleRate == sourceRate;
}

static bool sameFormat(AudioObjectID object, AudioObjectPropertySelector selector,
                       AudioStreamBasicDescription expected) {
    AudioStreamBasicDescription actual;
    return sourceFormat(object, selector, &actual) && actual.mFormatFlags == expected.mFormatFlags;
}

static void faultSource(const char *issue) {
    const char *empty = NULL;
    atomic_compare_exchange_strong_explicit(&source.fault, &empty, issue, memory_order_release, memory_order_relaxed);
}

static OSStatus sourceChanged(AudioObjectID object, UInt32 count,
                              const AudioObjectPropertyAddress addresses[], void *context) {
    (void)object; (void)count; (void)addresses; (void)context;
    faultSource("djay Pro or the S8 capture route or format changed. Enable AirPlay audio again after checking routing.");
    return noErr;
}

static bool watch(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    const SourceWatch item = {object, {selector, scope, kAudioObjectPropertyElementMain}};
    if (source.watchCount == sizeof(source.watches) / sizeof(*source.watches) ||
        AudioObjectAddPropertyListener(object, &item.address, sourceChanged, NULL) != noErr) return false;
    source.watches[source.watchCount++] = item;
    return true;
}

API_AVAILABLE(macos(14.2))
static bool watchSource(void) {
    const AudioObjectPropertyScope output = kAudioObjectPropertyScopeOutput;
    const AudioObjectPropertyScope input = kAudioObjectPropertyScopeInput;
    const AudioObjectPropertyScope globalScope = kAudioObjectPropertyScopeGlobal;
    return watch(source.process, kAudioProcessPropertyDevices, output) &&
           watch(source.device, kAudioDevicePropertyDeviceIsAlive, globalScope) &&
           watch(source.device, kAudioDevicePropertyNominalSampleRate, globalScope) &&
           watch(source.device, kAudioDevicePropertyStreams, output) &&
           watch(source.stream, kAudioStreamPropertyVirtualFormat, globalScope) &&
           watch(source.stream, kAudioStreamPropertyPhysicalFormat, globalScope) &&
           watch(source.tap, kAudioTapPropertyFormat, globalScope) &&
           watch(source.aggregate, kAudioDevicePropertyStreams, input) &&
           watch(source.inputStream, kAudioStreamPropertyVirtualFormat, globalScope);
}

API_AVAILABLE(macos(14.2))
static bool revalidateSource(void) {
    AudioObjectID stream = kAudioObjectUnknown;
    NSRunningApplication *app = uniqueDjay();
    return app && app.processIdentifier == djayApp.processIdentifier &&
           djayProcess(djayApp) == source.process && uniqueS8(source.process, sourceUID) == source.device &&
           onlyStream(source.device, kAudioObjectPropertyScopeOutput, &stream) && stream == source.stream &&
           sameFormat(source.stream, kAudioStreamPropertyVirtualFormat, source.deviceFormat) &&
           sameFormat(source.tap, kAudioTapPropertyFormat, source.tapFormat) &&
           onlyStream(source.aggregate, kAudioObjectPropertyScopeInput, &stream) && stream == source.inputStream &&
           sameFormat(source.inputStream, kAudioStreamPropertyVirtualFormat, source.inputFormat);
}

static bool canPush(void) {
    return atomic_load_explicit(&source.callbackGate, memory_order_acquire) == callbackBusy &&
           !atomic_load_explicit(&source.fault, memory_order_acquire);
}

static void readMaster(AudioObjectID device, const AudioBufferList *input, const AudioTimeStamp *inputTime) {
    const unsigned stride = 4 * sizeof(float);
    if (device != source.aggregate || !input || input->mNumberBuffers != 1 ||
        input->mBuffers[0].mNumberChannels != 4 || input->mBuffers[0].mDataByteSize % stride) {
        faultSource("S8 capture did not deliver the verified four-channel interleaved layout.");
        return;
    }
    const unsigned frames = input->mBuffers[0].mDataByteSize / stride;
    if (!frames) return;
    const uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    const uint64_t last = atomic_load_explicit(&source.lastBufferTime, memory_order_relaxed);
    if (last && now - last >= stallDeadline) {
        faultSource("S8 master capture stalled.");
        return;
    }
    const float *s8 = input->mBuffers[0].mData;
    if (!s8 || !inputTime || !(inputTime->mFlags & kAudioTimeStampSampleTimeValid) ||
        !isfinite(inputTime->mSampleTime) ||
        (source.haveSampleTime && fabs(inputTime->mSampleTime - source.nextSampleTime) > 0.5)) {
        faultSource("S8 master capture lost sample-time continuity.");
        return;
    }
    source.haveSampleTime = true;
    source.nextSampleTime = inputTime->mSampleTime + frames;
    enum { chunk = 256 };
    float stereo[chunk * 2];
    const uint64_t verifiedUntil = atomic_load_explicit(&source.verifiedUntil, memory_order_acquire);
    if (verifiedUntil && now >= verifiedUntil) {
        faultSource("The AirPlay route check stopped responding.");
        return;
    }
    for (unsigned offset = 0; offset < frames && canPush();) {
        const unsigned count = frames - offset < chunk ? frames - offset : chunk;
        if (!rigSourceExtractStereo(s8 + (size_t)offset * 4, stereo, count)) {
            faultSource("S8 master capture delivered invalid stereo samples.");
            return;
        }
        if (verifiedUntil && canPush()) rigSinkPush(stereo, count);
        offset += count;
    }
    atomic_store_explicit(&source.lastBufferTime, now, memory_order_release);
}

static OSStatus sourceIO(AudioObjectID device, const AudioTimeStamp *now,
                         const AudioBufferList *input, const AudioTimeStamp *inputTime,
                         AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    (void)now; (void)output; (void)outputTime; (void)context;
    unsigned idle = 0;
    if (!atomic_compare_exchange_strong_explicit(&source.callbackGate, &idle, callbackBusy,
                                                 memory_order_acquire, memory_order_relaxed)) {
        if (idle == callbackBusy) faultSource("S8 capture delivered overlapping callbacks.");
        return noErr;
    }
    if (canPush()) readMaster(device, input, inputTime);
    atomic_fetch_and_explicit(&source.callbackGate, ~((unsigned)callbackBusy), memory_order_release);
    return noErr;
}

API_AVAILABLE(macos(14.2))
static void stopSource(void) {
    atomic_fetch_or_explicit(&source.callbackGate, callbackClosed, memory_order_acq_rel);
    if (source.started) AudioDeviceStop(source.aggregate, source.io);
    // Even if HAL teardown fails, no producer may touch the sink after this barrier.
    while (atomic_load_explicit(&source.callbackGate, memory_order_acquire) & callbackBusy)
        nanosleep(&(struct timespec){.tv_nsec = 1000000}, NULL);
    for (unsigned i = source.watchCount; i > 0; --i) {
        const SourceWatch item = source.watches[i - 1];
        if (AudioObjectRemovePropertyListener(item.object, &item.address, sourceChanged, NULL) != noErr &&
            AudioObjectHasProperty(item.object, &item.address)) source.teardownFailed = true;
    }
    if (source.io) AudioDeviceDestroyIOProcID(source.aggregate, source.io);
    if (source.aggregate && AudioHardwareDestroyAggregateDevice(source.aggregate) != noErr)
        source.teardownFailed = true;
    if (source.tap && AudioHardwareDestroyProcessTap(source.tap) != noErr) source.teardownFailed = true;
    if (source.sinkStarted) rigSinkStop();
    source.started = source.sinkStarted = false;
    source.io = NULL;
    source.watchCount = 0;
    source.tap = source.aggregate = kAudioObjectUnknown;
    djayApp = nil;
    sourceUID = nil;
}

API_AVAILABLE(macos(14.2))
static const char *startSource(const char *receiver, const char *uid) {
    sourceUID = uid ? [NSString stringWithUTF8String:uid] : nil;
    if (!sourceUID.length) return "An exact S8 audio device UID is required for AirPlay audio.";
    djayApp = uniqueDjay();
    source.process = djayProcess(djayApp);
    if (!source.process) return "Start exactly one verified djay Pro process before enabling AirPlay audio.";
    source.device = uniqueS8(source.process, sourceUID);
    if (!source.device || !onlyStream(source.device, kAudioObjectPropertyScopeOutput, &source.stream) ||
        !sourceFormat(source.stream, kAudioStreamPropertyVirtualFormat, &source.deviceFormat))
        return "djay Pro must use the selected USB Kontrol S8 with one interleaved four-channel 48 kHz output stream.";

    CATapDescription *description = [[CATapDescription alloc] initWithProcesses:@[@(source.process)]
                                                                  andDeviceUID:sourceUID withStream:0];
    if (!description) return "Could not configure the private djay Pro audio tap.";
    description.name = @"DJ Rig S8 Master Audio";
    description.exclusive = NO;
    description.mono = NO;
    description.mixdown = NO;
    description.privateTap = YES;
    description.muteBehavior = CATapUnmuted;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) description.processRestoreEnabled = NO;
#endif
    if (AudioHardwareCreateProcessTap(description, &source.tap) != noErr)
        return "Could not open the private djay Pro audio tap. Check macOS System Audio Recording permission.";
    if (!sourceFormat(source.tap, kAudioTapPropertyFormat, &source.tapFormat))
        return "The private djay Pro tap does not expose the verified S8 audio layout.";
    NSString *tapUID = stringProperty(source.tap, kAudioTapPropertyUID);
    if (!tapUID.length) return "The private djay Pro audio tap has no device UID.";
    NSDictionary *composition = @{
        @kAudioAggregateDeviceNameKey: @"DJ Rig Private S8 Capture",
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey: @1,
        @kAudioAggregateDeviceTapAutoStartKey: @0,
        @kAudioAggregateDeviceTapListKey: @[@{@kAudioSubTapUIDKey: tapUID}],
    };
    if (AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)composition, &source.aggregate) != noErr ||
        !onlyStream(source.aggregate, kAudioObjectPropertyScopeInput, &source.inputStream) ||
        !sourceFormat(source.inputStream, kAudioStreamPropertyVirtualFormat, &source.inputFormat))
        return "The private capture device does not expose the verified S8 audio layout.";

    atomic_store_explicit(&source.fault, NULL, memory_order_relaxed);
    atomic_store_explicit(&source.verifiedUntil, 0, memory_order_relaxed);
    atomic_store_explicit(&source.lastBufferTime, 0, memory_order_relaxed);
    source.haveSampleTime = false;
    if (!watchSource() || !revalidateSource()) return "The djay Pro and S8 capture route could not be verified.";
    const char *issue = rigSinkStart(receiver, sourceRate);
    if (issue) return issue;
    source.sinkStarted = true;
    issue = atomic_load_explicit(&source.fault, memory_order_acquire);
    if (issue) return issue;
    if (AudioDeviceCreateIOProcID(source.aggregate, sourceIO, NULL, &source.io) != noErr)
        return "Could not create the private S8 capture callback.";
    atomic_store_explicit(&source.callbackGate, 0, memory_order_release);
    if (AudioDeviceStart(source.aggregate, source.io) != noErr)
        return "Could not start the private S8 capture. Check macOS System Audio Recording permission.";
    source.started = true;
    source.startTime = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    return NULL;
}

const char *rigRelayStart(const char *receiver, const char *uid) {
    if (@available(macOS 14.2, *)) {
        @autoreleasepool {
            if (source.started) return "AirPlay master audio is already running.";
            if (source.teardownFailed) return "Could not release the previous S8 capture cleanly. Quit and reopen DJ Rig.";
            const char *issue = startSource(receiver, uid);
            if (issue) stopSource();
            return issue;
        }
    }
    return "AirPlay master capture requires macOS 14.2 or later.";
}

const char *rigRelayPoll(RigRelayStats *stats) {
    if (@available(macOS 14.2, *)) {
        @autoreleasepool {
            if (!source.started) return "AirPlay master audio is not running.";
            const char *issue = atomic_load_explicit(&source.fault, memory_order_acquire);
            if (!issue && !revalidateSource()) issue = "djay Pro or the selected S8 audio route is no longer verified.";
            const uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
            const uint64_t last = atomic_load_explicit(&source.lastBufferTime, memory_order_acquire);
            if (!issue && !last && now - source.startTime >= firstBufferDeadline)
                issue = "No S8 master buffers arrived. Check System Audio Recording permission and djay Pro playback.";
            if (!issue && last && now > last && now - last >= stallDeadline) issue = "S8 master capture stalled.";
            // Do not publish running stats before capture has produced a complete buffer.
            if (!issue) issue = rigSinkPoll(last ? stats : NULL);
            if (!issue) issue = atomic_load_explicit(&source.fault, memory_order_acquire);
            if (issue) {
                stopSource();
                return issue;
            }
            // Four missed 250 ms route checks revoke the send even if the UI hangs.
            if (last) atomic_store_explicit(&source.verifiedUntil, now + UINT64_C(1000000000), memory_order_release);
            return NULL;
        }
    }
    return "AirPlay master capture requires macOS 14.2 or later.";
}

void rigRelayStop(void) {
    if (@available(macOS 14.2, *)) {
        @autoreleasepool { stopSource(); }
    }
}
