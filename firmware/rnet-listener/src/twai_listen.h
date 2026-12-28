#pragma once

#include <stdint.h>

#include "rnet_frame.h"

enum TwaiBusState {
  TWAI_BUS_STOPPED = 0,
  TWAI_BUS_RUNNING,
  TWAI_BUS_ERROR,
  TWAI_BUS_BUS_OFF
};

bool twai_listen_begin();
bool twai_listen_poll(CanFrame *out, uint32_t now_ms);
TwaiBusState twai_listen_state();
const char *twai_listen_state_label();
uint32_t twai_listen_rx_count();
uint32_t twai_listen_err_count();
