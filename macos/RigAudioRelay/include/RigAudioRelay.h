#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint64_t underrunFrames;
    uint64_t overrunFrames;
    double latencyMS;
} RigRelayStats;

// Serialize all calls off the main thread. Errors are borrowed static strings.
// Poll while running; stop on any error. Stop is idempotent.
const char *rigRelayStart(const char *receiver, const char *sourceUID);
const char *rigRelayPoll(RigRelayStats *stats);
void rigRelayStop(void);
