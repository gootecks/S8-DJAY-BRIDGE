#ifndef RELAY_SINK_H
#define RELAY_SINK_H

#include "RigAudioRelay.h"

// Start, poll and stop are serialized. The single producer is quiesced before stop.
const char *rigSinkStart(const char *receiver, double inputRate);
void rigSinkPush(const float *interleavedStereo, unsigned frames);
const char *rigSinkPoll(RigRelayStats *stats);
void rigSinkStop(void);

#endif
