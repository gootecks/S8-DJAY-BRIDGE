#include "../RigAudioRelay/RelaySinkBuffer.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>

static RigSinkBuffer ring;
static float source[(RIG_SINK_CAPACITY + 4) * 2];
static float output[RIG_SINK_CAPACITY * 2];

static void expectSample(float actual, float expected) {
    assert(fabsf(actual - expected) < 0.000001f);
}

static void primingAndWrap(void) {
    sinkBufferInit(&ring, 48000, 48000);
    const unsigned long long start = ULLONG_MAX - 1;
    atomic_store(&ring.read, start);
    atomic_store(&ring.write, start);
    const float left = 0.67f, right = -0.31f;
    const float input[] = {left, right, 2, -2, -0.1f, 0.2f};
    assert(sinkBufferPush(&ring, input, 3));
    assert(sinkBufferRender(&ring, output, 2) == 0);
    assert(output[0] == 0 && output[1] == 0 && output[2] == 0 && output[3] == 0);
    assert(sinkBufferDepth(&ring) == 3);
    assert(atomic_load(&ring.underruns) == 0);
    assert(sinkBufferPush(&ring, source, 7197));
    assert(sinkBufferRender(&ring, output, 3) == 3);
    expectSample(output[0], left);
    expectSample(output[1], right);
    expectSample(output[2], RIG_SINK_PEAK);
    expectSample(output[3], -RIG_SINK_PEAK);
    expectSample(output[4], input[4]);
    expectSample(output[5], input[5]);
    assert(sinkBufferDepth(&ring) == 7197);
}

static void conversionPreservesBothChannels(void) {
    sinkBufferInit(&ring, 48000, 44100);
    const float input[] = {0.1f, 0.8f, 0.3f, 0.6f, 0.5f, -0.2f, 0.7f, 0};
    assert(sinkBufferPush(&ring, input, 4));
    assert(sinkBufferPush(&ring, source, 7196));
    assert(sinkBufferRender(&ring, output, 440) == 440);
    expectSample(output[0], input[0]);
    expectSample(output[1], input[1]);
    const float phase = 13.0f / 147;
    expectSample(output[2], 0.3f + 0.2f * phase);
    expectSample(output[3], 0.6f - 0.8f * phase);
    assert(sinkBufferDepth(&ring) == 7200 - 478);
}

static void countsOnlyShortagesAndDroppedFrames(void) {
    sinkBufferInit(&ring, 48000, 48000);
    assert(sinkBufferPush(&ring, source, RIG_SINK_CAPACITY + 4));
    assert(atomic_load(&ring.overruns) == 4);
    assert(sinkBufferPush(&ring, source, 7));
    assert(atomic_load(&ring.overruns) == 11);
    assert(sinkBufferDepth(&ring) == RIG_SINK_CAPACITY);
    const unsigned delivered = sinkBufferRender(&ring, output, RIG_SINK_CAPACITY);
    assert(delivered && delivered < RIG_SINK_CAPACITY);
    assert(atomic_load(&ring.underruns) == RIG_SINK_CAPACITY - delivered);
    assert(ring.correction > 0 && ring.correction <= RIG_SINK_DRIFT_LIMIT);
    assert(sinkBufferPush(&ring, source, 100));
    assert(sinkBufferRender(&ring, output, 100) == 0);
    assert(atomic_load(&ring.underruns) == RIG_SINK_CAPACITY - delivered + 100);
    assert(sinkBufferPush(&ring, source, 7200));
    assert(sinkBufferRender(&ring, output, 100) == 100);
    assert(atomic_load(&ring.underruns) == RIG_SINK_CAPACITY - delivered + 100);
}

static void followsIndependentClocks(int faster) {
    sinkBufferInit(&ring, 48000, 48000);
    assert(sinkBufferPush(&ring, source, 7200));
    for (unsigned slice = 0; slice < 10000; ++slice) {
        // Two extra or missing frames every 50 ms: roughly +/-833 ppm.
        const unsigned inputFrames = slice % 5 < 2 ? (faster ? 481 : 479) : 480;
        assert(sinkBufferPush(&ring, source, inputFrames));
        assert(sinkBufferRender(&ring, output, 480) == 480);
    }
    const double correction = faster ? ring.correction : -ring.correction;
    assert(correction > 0.0004 && correction <= RIG_SINK_DRIFT_LIMIT);
    assert(atomic_load(&ring.underruns) == 0);
    assert(atomic_load(&ring.overruns) == 0);
}

static void invalidStereoIsNotPublished(void) {
    sinkBufferInit(&ring, 48000, 48000);
    const float invalid[] = {0.7f, 0.2f, 0.4f, NAN};
    assert(!sinkBufferPush(&ring, invalid, 2));
    assert(sinkBufferDepth(&ring) == 0);
}

int main(void) {
    primingAndWrap();
    conversionPreservesBothChannels();
    countsOnlyShortagesAndDroppedFrames();
    followsIndependentClocks(1);
    followsIndependentClocks(0);
    invalidStereoIsNotPublished();
    puts("Audience relay buffer tests passed");
    return 0;
}
