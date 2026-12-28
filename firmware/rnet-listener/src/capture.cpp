#include "capture.h"

void capture_begin(CaptureEngine *cap, CanFrame *ring_slots, uint16_t ring_cap, IdStat *id_slots,
                   uint16_t id_cap) {
  ring_init(&cap->ring, ring_slots, ring_cap);
  id_stats_init(&cap->ids, id_slots, id_cap);
  live_state_init(&cap->live);
  cap->recording = true;
  cap->window_count = 0;
  cap->window_start_ms = 0;
  cap->fps = 0;
}

void capture_on_frame(CaptureEngine *cap, const CanFrame *frame, RnetDecoded *decoded_out) {
  RnetDecoded decoded;
  rnet_decode(frame, &decoded);
  if (decoded_out) {
    *decoded_out = decoded;
  }
  live_state_apply(&cap->live, frame, &decoded);
  id_stats_observe(&cap->ids, frame);
  cap->window_count++;
  if (cap->recording) {
    ring_push(&cap->ring, frame);
  }
}

void capture_tick(CaptureEngine *cap, uint32_t now_ms) {
  if (cap->window_start_ms == 0) {
    cap->window_start_ms = now_ms;
    return;
  }
  uint32_t dt = now_ms - cap->window_start_ms;
  if (dt >= 1000) {
    cap->fps = (cap->window_count * 1000u) / dt;
    cap->window_count = 0;
    cap->window_start_ms = now_ms;
  }
}

void capture_start(CaptureEngine *cap) { cap->recording = true; }
void capture_pause(CaptureEngine *cap) { cap->recording = false; }

void capture_clear(CaptureEngine *cap) {
  ring_clear(&cap->ring);
  id_stats_clear(&cap->ids);
  live_state_init(&cap->live);
}
