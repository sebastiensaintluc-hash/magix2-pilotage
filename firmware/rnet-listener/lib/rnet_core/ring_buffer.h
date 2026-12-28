#pragma once

#include "rnet_frame.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct FrameRing {
  CanFrame *slots;
  uint16_t capacity;
  uint16_t head;   // prochain index d'ecriture
  uint16_t count;
  uint32_t dropped;
  uint32_t total_pushed;
} FrameRing;

void ring_init(FrameRing *ring, CanFrame *slots, uint16_t capacity);
void ring_clear(FrameRing *ring);
bool ring_push(FrameRing *ring, const CanFrame *frame);
uint16_t ring_count(const FrameRing *ring);
bool ring_get(const FrameRing *ring, uint16_t chronological_index, CanFrame *out);
bool ring_latest(const FrameRing *ring, CanFrame *out);

#ifdef __cplusplus
}
#endif
