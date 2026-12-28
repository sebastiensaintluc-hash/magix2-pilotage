#pragma once

#include <stdint.h>

#include "rnet_frame.h"

bool bus_begin();
bool bus_poll(CanFrame *out, uint32_t now_ms);
const char *bus_state_label();
uint32_t bus_rx_count();
uint32_t bus_err_count();
bool bus_is_simulator();
