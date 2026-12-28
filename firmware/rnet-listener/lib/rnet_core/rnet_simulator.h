#pragma once

#include <stdbool.h>
#include <stdint.h>

#include "rnet_frame.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct RnetSim {
  uint32_t start_ms;
  uint32_t next_joy_ms;
  uint32_t next_hb_ms;
  uint32_t next_jsm_ms;
  uint32_t next_batt_ms;
  uint32_t next_speed_ms;
  uint32_t next_profile_ms;
  uint32_t next_horn_ms;
  uint32_t next_unknown_ms;
  uint8_t battery_pct;
  uint8_t speed_pct;
  uint8_t profile;
  bool horn_on;
  uint32_t emitted;
} RnetSim;

void rnet_sim_init(RnetSim *sim, uint32_t now_ms);

// Produit au plus une trame due. Rappeler en boucle jusqu'a retour false.
bool rnet_sim_poll(RnetSim *sim, uint32_t now_ms, CanFrame *out);

#ifdef __cplusplus
}
#endif
