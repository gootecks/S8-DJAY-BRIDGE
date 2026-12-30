#ifndef RELAY_SINK_BUFFER_H
#define RELAY_SINK_BUFFER_H

#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#define RIG_SINK_CAPACITY (1u << 15)
#define RIG_SINK_MASK (RIG_SINK_CAPACITY - 1u)
#define RIG_SINK_PEAK 0.98f
#define RIG_SINK_DRIFT_LIMIT 0.001

_Static_assert(ATOMIC_LLONG_LOCK_FREE == 2 && ATOMIC_INT_LOCK_FREE == 2,
               "Relay audio callbacks require lock-free atomics");

typedef struct {
    atomic_ullong read, write, underruns, overruns;
    float pcm[RIG_SINK_CAPACITY][2];
    unsigned target;
    double nominalStep, outputRate;
    // Only the render callback touches these while running.
    double phase, correction;
    bool primed, played;
} RigSinkBuffer;

static inline void sinkBufferInit(RigSinkBuffer *b, double inputRate, double outputRate) {
    atomic_store_explicit(&b->read, 0, memory_order_relaxed);
    atomic_store_explicit(&b->write, 0, memory_order_relaxed);
    atomic_store_explicit(&b->underruns, 0, memory_order_relaxed);
    atomic_store_explicit(&b->overruns, 0, memory_order_relaxed);
    b->nominalStep = inputRate / outputRate;
    b->target = (unsigned)(inputRate * 0.15);
    b->outputRate = outputRate;
    b->phase = b->correction = 0;
    b->primed = b->played = false;
}

static inline float sinkBoundPeak(float sample) {
    return sample > RIG_SINK_PEAK ? RIG_SINK_PEAK : sample < -RIG_SINK_PEAK ? -RIG_SINK_PEAK : sample;
}

// One producer; one consumer. Publish only complete, finite stereo frames.
static inline bool sinkBufferPush(RigSinkBuffer *b, const float *pcm, unsigned frames) {
    const unsigned long long write = atomic_load_explicit(&b->write, memory_order_relaxed);
    const unsigned long long read = atomic_load_explicit(&b->read, memory_order_acquire);
    const unsigned space = RIG_SINK_CAPACITY - (unsigned)(write - read);
    const unsigned accepted = frames < space ? frames : space;
    for (unsigned i = 0; i < accepted; ++i) {
        const float left = pcm[i * 2], right = pcm[i * 2 + 1];
        if (!isfinite(left) || !isfinite(right)) return false;
        float *dst = b->pcm[(write + i) & RIG_SINK_MASK];
        dst[0] = sinkBoundPeak(left);
        dst[1] = sinkBoundPeak(right);
    }
    atomic_store_explicit(&b->write, write + accepted, memory_order_release);
    if (accepted < frames)
        atomic_fetch_add_explicit(&b->overruns, frames - accepted, memory_order_relaxed);
    return true;
}

static inline unsigned sinkBufferRender(RigSinkBuffer *b, float *output, unsigned frames) {
    if (!frames) return 0;
    unsigned long long read = atomic_load_explicit(&b->read, memory_order_relaxed);
    const unsigned long long write = atomic_load_explicit(&b->write, memory_order_acquire);
    const unsigned depth = (unsigned)(write - read);
    unsigned produced = 0;
    if (b->primed || depth >= b->target) {
        b->primed = true;
        // A slow occupancy servo accounts for independent device clocks without
        // letting the requested pitch correction exceed 1,000 ppm.
        const double error = ((double)depth - b->target) / b->target;
        const double requested = fmin(RIG_SINK_DRIFT_LIMIT, fmax(-RIG_SINK_DRIFT_LIMIT, error * 0.002));
        const double dt = (double)frames / b->outputRate;
        b->correction += (requested - b->correction) * dt / (1.0 + dt);
        const double step = b->nominalStep * (1.0 + b->correction);
        for (; produced < frames && write - read >= 2; ++produced) {
            const float *a = b->pcm[read & RIG_SINK_MASK];
            const float *z = b->pcm[(read + 1) & RIG_SINK_MASK];
            const float phase = (float)b->phase;
            output[produced * 2] = a[0] + (z[0] - a[0]) * phase;
            output[produced * 2 + 1] = a[1] + (z[1] - a[1]) * phase;
            b->phase += step;
            const unsigned advance = (unsigned)b->phase;
            b->phase -= advance;
            read += advance;
        }
        atomic_store_explicit(&b->read, read, memory_order_release);
        if (produced) b->played = true;
    }
    if (produced < frames) {
        memset(output + produced * 2, 0, (size_t)(frames - produced) * 2 * sizeof(float));
        if (b->played)
            atomic_fetch_add_explicit(&b->underruns, frames - produced, memory_order_relaxed);
        b->primed = false;
    }
    return produced;
}

static inline unsigned sinkBufferDepth(const RigSinkBuffer *b) {
    const unsigned long long read = atomic_load_explicit(&b->read, memory_order_acquire);
    const unsigned long long write = atomic_load_explicit(&b->write, memory_order_acquire);
    const unsigned long long depth = write - read;
    return depth > RIG_SINK_CAPACITY ? RIG_SINK_CAPACITY : (unsigned)depth;
}

#endif
