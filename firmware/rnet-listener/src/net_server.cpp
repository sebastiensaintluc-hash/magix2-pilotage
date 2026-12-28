#include "net_server.h"

#include <Arduino.h>
#include <ArduinoJson.h>
#include <WebServer.h>
#include <WebSocketsServer.h>
#include <WiFi.h>
#include <stdio.h>
#include <string.h>

#include "board_pins.h"
#include "bus_source.h"
#include "csv_format.h"
#include "rnet_config.h"
#include "tx_guard.h"
#include "web_page.h"

static CaptureEngine *g_cap = nullptr;
static WebServer g_http(80);
static WebSocketsServer g_ws(RNET_WS_PORT);

static void send_index() { g_http.send_P(200, "text/html; charset=utf-8", INDEX_HTML); }

static void send_captive_ok() {
  g_http.send(200, "text/html",
              "<HTML><HEAD><TITLE>Success</TITLE></HEAD><BODY>Success</BODY></HTML>");
}

static void fill_state(JsonDocument &doc) {
  doc["badge"] = "ÉCOUTE SEULE (TX désactivé)";
  doc["tx"] = false;
  doc["listen_only"] = true;
  doc["board"] = RNET_BOARD_NAME;
  doc["fps"] = g_cap->fps;
  doc["total"] = g_cap->live.frames_seen;
  doc["log_count"] = ring_count(&g_cap->ring);
  doc["recording"] = g_cap->recording;
  doc["twai"] = bus_state_label();
  doc["rx"] = bus_rx_count();
  doc["err"] = bus_err_count();
  doc["simulator"] = bus_is_simulator();

  JsonObject joy = doc["joy"].to<JsonObject>();
  joy["x"] = g_cap->live.joy_valid ? g_cap->live.joy_x : 0;
  joy["y"] = g_cap->live.joy_valid ? g_cap->live.joy_y : 0;

  if (g_cap->live.profile_valid) {
    doc["profile"] = g_cap->live.profile;
  } else {
    doc["profile"] = nullptr;
  }
  if (g_cap->live.speed_valid) {
    doc["speed"] = g_cap->live.speed_pct;
  } else {
    doc["speed"] = nullptr;
  }
  if (g_cap->live.battery_valid) {
    doc["battery"] = g_cap->live.battery_pct;
  } else {
    doc["battery"] = nullptr;
  }
  doc["button"] = g_cap->live.last_button[0] ? g_cap->live.last_button : nullptr;

  JsonArray ids = doc["ids"].to<JsonArray>();
  for (uint16_t i = 0; i < g_cap->ids.count; i++) {
    const IdStat *s = &g_cap->ids.items[i];
    JsonObject row = ids.add<JsonObject>();
    char idbuf[12];
    CanFrame tmp{};
    tmp.id = s->id;
    tmp.extended = s->extended;
    csv_format_id(&tmp, idbuf, sizeof(idbuf));
    row["id"] = idbuf;
    row["ext"] = s->extended ? 1 : 0;
    row["n"] = s->count;
    row["period_ms"] = id_stats_period_ms(s);
    char payload[24];
    tmp.dlc = s->dlc;
    tmp.rtr = s->rtr;
    memcpy(tmp.data, s->data, 8);
    csv_format_payload(&tmp, payload, sizeof(payload));
    row["data"] = payload;
  }

  JsonArray frames = doc["frames"].to<JsonArray>();
  uint16_t n = ring_count(&g_cap->ring);
  uint16_t start = n > 12 ? (uint16_t)(n - 12) : 0;
  for (uint16_t i = start; i < n; i++) {
    CanFrame fr;
    if (!ring_get(&g_cap->ring, i, &fr)) {
      continue;
    }
    RnetDecoded dec;
    rnet_decode(&fr, &dec);
    char line[160];
    char idbuf[12];
    char payload[24];
    csv_format_id(&fr, idbuf, sizeof(idbuf));
    csv_format_payload(&fr, payload, sizeof(payload));
    snprintf(line, sizeof(line), "%lu %s %s %s %s", (unsigned long)fr.t_ms, idbuf, payload,
             rnet_kind_name(dec.kind), dec.detail);
    JsonObject row = frames.add<JsonObject>();
    row["line"] = line;
  }
}

static void handle_state() {
  JsonDocument doc;
  fill_state(doc);
  String out;
  serializeJson(doc, out);
  g_http.send(200, "application/json", out);
}

static void handle_csv() {
  g_http.setContentLength(CONTENT_LENGTH_UNKNOWN);
  g_http.send(200, "text/csv; charset=utf-8", "");
  g_http.sendContent(csv_header());
  uint16_t n = ring_count(&g_cap->ring);
  char line[192];
  for (uint16_t i = 0; i < n; i++) {
    CanFrame fr;
    if (!ring_get(&g_cap->ring, i, &fr)) {
      continue;
    }
    RnetDecoded dec;
    rnet_decode(&fr, &dec);
    if (csv_format_frame(&fr, &dec, line, sizeof(line))) {
      g_http.sendContent(line);
    }
  }
  g_http.sendContent("");
}

void net_begin(CaptureEngine *cap) {
  g_cap = cap;

#if RNET_WIFI_WOKWI
  WiFi.mode(WIFI_STA);
  WiFi.begin("Wokwi-GUEST", "", 6);
  uint32_t start = millis();
  while (WiFi.status() != WL_CONNECTED && (millis() - start) < 15000) {
    delay(100);
  }
#else
  WiFi.mode(WIFI_AP);
  WiFi.softAP(RNET_WIFI_SSID);
  delay(100);
#endif

  g_http.on("/", HTTP_GET, send_index);
  g_http.on("/index.html", HTTP_GET, send_index);
  g_http.on("/api/state", HTTP_GET, handle_state);
  g_http.on("/api/log.csv", HTTP_GET, handle_csv);
  g_http.on("/api/start", HTTP_POST, []() {
    capture_start(g_cap);
    g_http.send(200, "application/json", "{\"ok\":true,\"recording\":true}");
  });
  g_http.on("/api/pause", HTTP_POST, []() {
    capture_pause(g_cap);
    g_http.send(200, "application/json", "{\"ok\":true,\"recording\":false}");
  });
  g_http.on("/api/clear", HTTP_POST, []() {
    capture_clear(g_cap);
    g_http.send(200, "application/json", "{\"ok\":true}");
  });
  g_http.on("/hotspot-detect.html", HTTP_GET, send_captive_ok);
  g_http.on("/library/test/success.html", HTTP_GET, send_captive_ok);
  g_http.on("/generate_204", HTTP_GET, []() { g_http.send(204); });
  g_http.on("/canonical.html", HTTP_GET, send_captive_ok);
  g_http.onNotFound(send_index);
  g_http.begin();

  g_ws.begin();
}

void net_loop() {
  g_http.handleClient();
  g_ws.loop();
}

void net_broadcast_state() {
  if (g_ws.connectedClients() == 0) {
    return;
  }
  JsonDocument doc;
  fill_state(doc);
  String out;
  serializeJson(doc, out);
  g_ws.broadcastTXT(out);
}
