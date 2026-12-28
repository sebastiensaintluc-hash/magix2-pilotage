#pragma once

#include "rnet_config.h"

// Garde de compilation + runtime : Phase 1A n'emet aucun bit CAN, ni ACK.
static_assert(RNET_ALLOW_TX == 0, "Phase 1A: TX must stay disabled");

inline bool rnet_tx_allowed() { return false; }

inline const char *rnet_tx_badge() { return "ECOUTE SEULE (TX desactive)"; }
