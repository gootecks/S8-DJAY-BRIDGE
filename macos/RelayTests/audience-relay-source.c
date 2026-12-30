#include <assert.h>

#include "../RigAudioRelay/RelaySourceStereo.h"

int main(void) {
    const float input[] = {
        0.25f, -0.50f, 0.99f, -0.99f,
        0.75f, -0.25f, NAN, INFINITY,
        0.f, 0.f, -0.90f, 0.90f,
    };
    float stereo[6];
    assert(rigSourceExtractStereo(input, stereo, 3));
    assert(stereo[0] == 0.25f && stereo[1] == -0.50f);
    assert(stereo[2] == 0.75f && stereo[3] == -0.25f);
    assert(stereo[4] == 0.f && stereo[5] == 0.f);

    const float invalidLeft[] = { NAN, 0.f, 0.f, 0.f };
    const float invalidRight[] = { 0.f, INFINITY, 0.f, 0.f };
    assert(!rigSourceExtractStereo(invalidLeft, stereo, 1));
    assert(!rigSourceExtractStereo(invalidRight, stereo, 1));
}
