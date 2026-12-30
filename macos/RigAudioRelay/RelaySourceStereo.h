#ifndef RELAY_SOURCE_STEREO_H
#define RELAY_SOURCE_STEREO_H

#include <math.h>
#include <stdbool.h>

// S8 stream 0 on the qualified setup is [Master L, Master R, Cue L, Cue R].
static inline bool rigSourceExtractStereo(const float *s8, float *master, unsigned frames) {
    for (unsigned i = 0; i < frames; ++i, s8 += 4, master += 2) {
        const float left = s8[0], right = s8[1];
        if (!isfinite(left) || !isfinite(right)) return false;
        master[0] = left;
        master[1] = right;
    }
    return true;
}

#endif
