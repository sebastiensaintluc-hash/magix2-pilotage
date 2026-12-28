#pragma once

#include <stdint.h>

#include "rnet_config.h"
#include "tx_guard.h"

// Phase 1B — emission securisee (inactive en 1A).
// Quand RNET_ALLOW_TX passera a 1, un watchdog 200 ms devra couper toute
// consigne joystick si le superviseur ne rafraichit plus la commande.
struct Phase1bTxWatchdog {
  uint32_t last_cmd_ms;
  bool armed;
};

inline void phase1b_watchdog_init(Phase1bTxWatchdog *wd) {
  wd->last_cmd_ms = 0;
  wd->armed = false;
}

inline bool phase1b_watchdog_expired(const Phase1bTxWatchdog *wd, uint32_t now_ms) {
  if (!rnet_tx_allowed() || !wd->armed) {
    return false;
  }
  return (now_ms - wd->last_cmd_ms) > RNET_TX_WATCHDOG_MS;
}

// Phase 2 — filtre de vitesse camera via UART SH1.0 (GPIO1/GPIO2).
// En 1A le port reste inutilise : aucune influence sur le bus fauteuil.
struct Phase2SpeedFilter {
  bool enabled;
  uint8_t cap_pct;
};

inline void phase2_speed_filter_init(Phase2SpeedFilter *f) {
  f->enabled = false;
  f->cap_pct = 100;
}
