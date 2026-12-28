#include <Arduino.h>
#include <WiFi.h>

#include "board_pins.h"
#include "bus_source.h"
#include "capture.h"
#include "csv_format.h"
#include "net_server.h"
#include "phase_stubs.h"
#include "rnet_config.h"
#include "tx_guard.h"

static CanFrame g_ring_slots[RNET_RING_CAPACITY];
static IdStat g_id_slots[RNET_ID_STATS_MAX];
static CaptureEngine g_cap;
static Phase1bTxWatchdog g_wd;
static Phase2SpeedFilter g_speed_filter;
static uint32_t g_last_ws_ms = 0;

static void serial_banner() {
  Serial.println();
  Serial.println("Magix2 Phase 1A — ecoute seule R-Net");
  Serial.printf("Carte : %s\n", RNET_BOARD_NAME);
  Serial.printf("CAN TX=GPIO%d RX=GPIO%d  %d bit/s  LISTEN_ONLY\n", RNET_CAN_TX_GPIO,
                RNET_CAN_RX_GPIO, RNET_CAN_BITRATE);
  Serial.println(rnet_tx_badge());
#if RNET_SIMULATOR
  Serial.println("Source trames : SIMULATEUR R-Net (RNET_SIMULATOR=1)");
#else
  Serial.println("Source trames : TWAI materiel LISTEN_ONLY");
#endif
#if RNET_WIFI_WOKWI
  Serial.println("Wi-Fi : STA Wokwi-GUEST");
#else
  Serial.printf("Wi-Fi AP : %s  ->  http://192.168.4.1\n", RNET_WIFI_SSID);
#endif
  Serial.print(csv_header());
}

static void serial_mirror(const CanFrame *frame, const RnetDecoded *decoded) {
  char csv[192];
  if (csv_format_frame(frame, decoded, csv, sizeof(csv))) {
    Serial.print(csv);
  }
  char id[12];
  char payload[24];
  csv_format_id(frame, id, sizeof(id));
  csv_format_payload(frame, payload, sizeof(payload));
  Serial.printf("# %lu %s [%s] %s | %s\n", (unsigned long)frame->t_ms, id, payload,
                decoded->label, decoded->detail);
}

void setup() {
  Serial.begin(115200);
  delay(400);

  static_assert(RNET_ALLOW_TX == 0, "TX forbidden");
  phase1b_watchdog_init(&g_wd);
  phase2_speed_filter_init(&g_speed_filter);

  capture_begin(&g_cap, g_ring_slots, RNET_RING_CAPACITY, g_id_slots, RNET_ID_STATS_MAX);

  serial_banner();

  if (!bus_begin()) {
    Serial.println("ERREUR: source CAN / simulateur n'a pas demarre");
  } else {
    Serial.println(bus_state_label());
  }

  net_begin(&g_cap);
#if RNET_WIFI_WOKWI
  Serial.print("STA IP ");
  Serial.println(WiFi.localIP());
#else
  Serial.print("AP IP ");
  Serial.println(WiFi.softAPIP());
#endif
}

void loop() {
  const uint32_t now = millis();
  CanFrame frame;
  while (bus_poll(&frame, now)) {
    RnetDecoded decoded;
    capture_on_frame(&g_cap, &frame, &decoded);
    serial_mirror(&frame, &decoded);
  }
  capture_tick(&g_cap, now);
  net_loop();

  if (now - g_last_ws_ms >= 80) {
    g_last_ws_ms = now;
    net_broadcast_state();
  }
}
