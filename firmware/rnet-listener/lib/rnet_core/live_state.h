#pragma once

#include "rnet_decoder.h"
#include "rnet_frame.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LiveState {
  bool joy_valid;
  int8_t joy_x;
  int8_t joy_y;
  uint8_t joy_slot;
  bool speed_valid;
  uint8_t speed_pct;
  bool battery_valid;
  uint8_t battery_pct;
  bool profile_valid;
  int profile;
  bool mode_valid;
  int mode;
  char last_button[48];
  uint32_t last_button_ms;
  uint32_t frames_seen;
} LiveState;

void live_state_init(LiveState *state);
void live_state_clear_events(LiveState *state);
void live_state_apply(LiveState *state, const CanFrame *frame, const RnetDecoded *decoded);

#ifdef __cplusplus
}
#endif
