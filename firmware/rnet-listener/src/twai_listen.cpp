#include "twai_listen.h"

#include <Arduino.h>
#include <driver/twai.h>
#include <string.h>

#include "board_pins.h"
#include "rnet_config.h"
#include "tx_guard.h"

static bool g_started = false;
static TwaiBusState g_state = TWAI_BUS_STOPPED;
static uint32_t g_rx = 0;
static uint32_t g_err = 0;

bool twai_listen_begin() {
  // Phase 1A : le mode LISTEN_ONLY est fige ici. Aucun appel a twai_transmit.
  if (rnet_tx_allowed()) {
    g_state = TWAI_BUS_ERROR;
    return false;
  }

  twai_general_config_t g_config = TWAI_GENERAL_CONFIG_DEFAULT(
      (gpio_num_t)RNET_CAN_TX_GPIO, (gpio_num_t)RNET_CAN_RX_GPIO, TWAI_MODE_LISTEN_ONLY);
  g_config.rx_queue_len = 128;
  g_config.tx_queue_len = 0;

  twai_timing_config_t t_config = TWAI_TIMING_CONFIG_125KBITS();
  twai_filter_config_t f_config = TWAI_FILTER_CONFIG_ACCEPT_ALL();

  if (twai_driver_install(&g_config, &t_config, &f_config) != ESP_OK) {
    g_state = TWAI_BUS_ERROR;
    return false;
  }
  if (twai_start() != ESP_OK) {
    g_state = TWAI_BUS_ERROR;
    return false;
  }

  uint32_t alerts = TWAI_ALERT_RX_DATA | TWAI_ALERT_ERR_PASS | TWAI_ALERT_BUS_ERROR |
                    TWAI_ALERT_RX_QUEUE_FULL | TWAI_ALERT_BUS_OFF;
  twai_reconfigure_alerts(alerts, NULL);

  g_started = true;
  g_state = TWAI_BUS_RUNNING;
  return true;
}

bool twai_listen_poll(CanFrame *out, uint32_t now_ms) {
  if (!g_started || out == NULL) {
    return false;
  }

  uint32_t alerts = 0;
  twai_read_alerts(&alerts, 0);
  twai_status_info_t st;
  if (twai_get_status_info(&st) == ESP_OK) {
    if (st.state == TWAI_STATE_BUS_OFF) {
      g_state = TWAI_BUS_BUS_OFF;
    } else if (st.state == TWAI_STATE_RUNNING) {
      g_state = TWAI_BUS_RUNNING;
    }
    if (alerts & (TWAI_ALERT_BUS_ERROR | TWAI_ALERT_RX_QUEUE_FULL | TWAI_ALERT_ERR_PASS)) {
      g_err++;
    }
  }

  twai_message_t msg;
  if (twai_receive(&msg, 0) != ESP_OK) {
    return false;
  }

  memset(out, 0, sizeof(*out));
  out->t_ms = now_ms;
  out->id = msg.identifier;
  out->extended = msg.extd;
  out->rtr = msg.rtr;
  out->dlc = msg.data_length_code > 8 ? 8 : msg.data_length_code;
  if (!msg.rtr) {
    memcpy(out->data, msg.data, out->dlc);
  }
  g_rx++;
  return true;
}

TwaiBusState twai_listen_state() { return g_state; }

const char *twai_listen_state_label() {
  switch (g_state) {
    case TWAI_BUS_RUNNING:
      return "TWAI en marche";
    case TWAI_BUS_ERROR:
      return "TWAI erreur";
    case TWAI_BUS_BUS_OFF:
      return "TWAI bus-off";
    case TWAI_BUS_STOPPED:
    default:
      return "TWAI arrete";
  }
}

uint32_t twai_listen_rx_count() { return g_rx; }
uint32_t twai_listen_err_count() { return g_err; }
