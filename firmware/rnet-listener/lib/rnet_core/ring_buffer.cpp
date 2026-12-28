#include "ring_buffer.h"

#include <string.h>

void ring_init(FrameRing *ring, CanFrame *slots, uint16_t capacity) {
  ring->slots = slots;
  ring->capacity = capacity;
  ring_clear(ring);
}

void ring_clear(FrameRing *ring) {
  ring->head = 0;
  ring->count = 0;
  ring->dropped = 0;
  ring->total_pushed = 0;
  if (ring->slots && ring->capacity) {
    memset(ring->slots, 0, sizeof(CanFrame) * ring->capacity);
  }
}

bool ring_push(FrameRing *ring, const CanFrame *frame) {
  if (!ring->slots || ring->capacity == 0 || frame == NULL) {
    return false;
  }
  ring->slots[ring->head] = *frame;
  ring->head = (uint16_t)((ring->head + 1) % ring->capacity);
  if (ring->count < ring->capacity) {
    ring->count++;
  } else {
    ring->dropped++;
  }
  ring->total_pushed++;
  return true;
}

uint16_t ring_count(const FrameRing *ring) { return ring->count; }

bool ring_get(const FrameRing *ring, uint16_t chronological_index, CanFrame *out) {
  if (!ring->slots || chronological_index >= ring->count || out == NULL) {
    return false;
  }
  uint16_t start;
  if (ring->count < ring->capacity) {
    start = 0;
  } else {
    start = ring->head;  // plus ancienne trame
  }
  uint16_t idx = (uint16_t)((start + chronological_index) % ring->capacity);
  *out = ring->slots[idx];
  return true;
}

bool ring_latest(const FrameRing *ring, CanFrame *out) {
  if (ring->count == 0) {
    return false;
  }
  return ring_get(ring, (uint16_t)(ring->count - 1), out);
}
