#include "live_state.h"

#include <stdio.h>
#include <string.h>

void live_state_init(LiveState *state) {
  memset(state, 0, sizeof(*state));
  state->profile = -1;
  state->mode = -1;
}

void live_state_clear_events(LiveState *state) {
  state->last_button[0] = '\0';
  state->last_button_ms = 0;
}

void live_state_apply(LiveState *state, const CanFrame *frame, const RnetDecoded *decoded) {
  if (!state || !frame || !decoded) {
    return;
  }
  state->frames_seen++;
  switch (decoded->kind) {
    case RNET_KIND_JOYSTICK:
      state->joy_valid = true;
      state->joy_x = decoded->joy_x;
      state->joy_y = decoded->joy_y;
      state->joy_slot = decoded->slot;
      break;
    case RNET_KIND_SPEED:
      state->speed_valid = true;
      state->speed_pct = decoded->speed_pct;
      break;
    case RNET_KIND_BATTERY:
      state->battery_valid = true;
      state->battery_pct = decoded->battery_pct;
      break;
    case RNET_KIND_PROFILE:
      if (decoded->profile >= 0) {
        state->profile_valid = true;
        state->profile = decoded->profile;
      }
      snprintf(state->last_button, sizeof(state->last_button), "%s", decoded->label);
      state->last_button_ms = frame->t_ms;
      break;
    case RNET_KIND_MODE:
      if (decoded->mode >= 0) {
        state->mode_valid = true;
        state->mode = decoded->mode;
      }
      snprintf(state->last_button, sizeof(state->last_button), "%s", decoded->label);
      state->last_button_ms = frame->t_ms;
      break;
    case RNET_KIND_HORN:
    case RNET_KIND_LIGHTS:
      snprintf(state->last_button, sizeof(state->last_button), "%s", decoded->label);
      state->last_button_ms = frame->t_ms;
      break;
    default:
      break;
  }
}
