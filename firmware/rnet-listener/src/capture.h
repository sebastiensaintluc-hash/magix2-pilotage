#pragma once

#include <stddef.h>
#include <stdint.h>

#include "id_stats.h"
#include "live_state.h"
#include "rnet_decoder.h"
#include "rnet_frame.h"
#include "ring_buffer.h"

struct CaptureEngine {
  FrameRing ring;
  IdStatsTable ids;
  LiveState live;
  bool recording;
  uint32_t window_count;
  uint32_t window_start_ms;
  uint32_t fps;
};

void capture_begin(CaptureEngine *cap, CanFrame *ring_slots, uint16_t ring_cap, IdStat *id_slots,
                   uint16_t id_cap);
void capture_on_frame(CaptureEngine *cap, const CanFrame *frame, RnetDecoded *decoded_out);
void capture_tick(CaptureEngine *cap, uint32_t now_ms);
void capture_start(CaptureEngine *cap);
void capture_pause(CaptureEngine *cap);
void capture_clear(CaptureEngine *cap);
