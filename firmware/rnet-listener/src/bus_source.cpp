#include "bus_source.h"

#include "rnet_config.h"
#include "rnet_simulator.h"
#include "twai_listen.h"

#if RNET_SIMULATOR
static RnetSim g_sim;
static uint32_t g_rx = 0;
#endif

bool bus_is_simulator() { return RNET_SIMULATOR != 0; }

bool bus_begin() {
#if RNET_SIMULATOR
  rnet_sim_init(&g_sim, 0);
  g_rx = 0;
  return true;
#else
  return twai_listen_begin();
#endif
}

bool bus_poll(CanFrame *out, uint32_t now_ms) {
#if RNET_SIMULATOR
  if (rnet_sim_poll(&g_sim, now_ms, out)) {
    g_rx++;
    return true;
  }
  return false;
#else
  return twai_listen_poll(out, now_ms);
#endif
}

const char *bus_state_label() {
#if RNET_SIMULATOR
  return "simulateur R-Net";
#else
  return twai_listen_state_label();
#endif
}

uint32_t bus_rx_count() {
#if RNET_SIMULATOR
  return g_rx;
#else
  return twai_listen_rx_count();
#endif
}

uint32_t bus_err_count() {
#if RNET_SIMULATOR
  return 0;
#else
  return twai_listen_err_count();
#endif
}
