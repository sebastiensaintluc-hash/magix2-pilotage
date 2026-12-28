#pragma once

#include "rnet_frame.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum RnetKind {
  RNET_KIND_UNKNOWN = 0,
  RNET_KIND_JOYSTICK,
  RNET_KIND_SPEED,
  RNET_KIND_BATTERY,
  RNET_KIND_PROFILE,
  RNET_KIND_MODE,
  RNET_KIND_HORN,
  RNET_KIND_LIGHTS,
  RNET_KIND_HEARTBEAT,
  RNET_KIND_SLEEP,
  RNET_KIND_AUTH,
  RNET_KIND_PARAM,
  RNET_KIND_MOTOR,
  RNET_KIND_POWER
} RnetKind;

typedef struct RnetDecoded {
  RnetKind kind;
  bool known;
  uint8_t slot;
  int8_t joy_x;
  int8_t joy_y;
  uint8_t speed_pct;
  uint8_t battery_pct;
  int profile;  // 1..8, -1 si inconnu
  int mode;     // 0..8, -1 si inconnu
  bool horn_on;
  char label[40];
  char detail[72];
} RnetDecoded;

void rnet_decode(const CanFrame *frame, RnetDecoded *out);
const char *rnet_kind_name(RnetKind kind);
int8_t rnet_i8(uint8_t raw);

#ifdef __cplusplus
}
#endif
