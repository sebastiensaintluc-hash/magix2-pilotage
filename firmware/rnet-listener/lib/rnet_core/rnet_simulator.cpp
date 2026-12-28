#include "rnet_simulator.h"

#include <math.h>
#include <string.h>

static int8_t clamp_axis(float v) {
  if (v > 100.0f) {
    return 100;
  }
  if (v < -100.0f) {
    return -100;
  }
  return (int8_t)lrintf(v);
}

static void fill_frame(CanFrame *out, uint32_t now_ms, uint32_t id, bool ext, uint8_t dlc,
                       const uint8_t *data) {
  memset(out, 0, sizeof(*out));
  out->t_ms = now_ms;
  out->id = id;
  out->extended = ext;
  out->dlc = dlc;
  if (data && dlc) {
    memcpy(out->data, data, dlc);
  }
}

void rnet_sim_init(RnetSim *sim, uint32_t now_ms) {
  memset(sim, 0, sizeof(*sim));
  sim->start_ms = now_ms;
  sim->next_joy_ms = now_ms;
  sim->next_hb_ms = now_ms;
  sim->next_jsm_ms = now_ms + 20;
  sim->next_batt_ms = now_ms + 200;
  sim->next_speed_ms = now_ms + 400;
  sim->next_profile_ms = now_ms + 600;
  sim->next_horn_ms = now_ms + 3500;
  sim->next_unknown_ms = now_ms + 1500;
  sim->battery_pct = 92;
  sim->speed_pct = 50;
  sim->profile = 1;
  sim->horn_on = false;
}

bool rnet_sim_poll(RnetSim *sim, uint32_t now_ms, CanFrame *out) {
  if (!sim || !out) {
    return false;
  }

  if ((int32_t)(now_ms - sim->next_joy_ms) >= 0) {
    float t = (now_ms - sim->start_ms) / 1000.0f;
    int8_t x = clamp_axis(78.0f * sinf(t * 0.85f));
    int8_t y = clamp_axis(72.0f * sinf(t * 0.55f + 0.7f));
    uint8_t data[2] = {(uint8_t)x, (uint8_t)y};
    fill_frame(out, now_ms, 0x02000100u, true, 2, data);
    sim->next_joy_ms += 10;
    if ((int32_t)(now_ms - sim->next_joy_ms) > 50) {
      sim->next_joy_ms = now_ms + 10;
    }
    sim->emitted++;
    return true;
  }

  if ((int32_t)(now_ms - sim->next_hb_ms) >= 0) {
    uint8_t data[8] = {0x08, 0x90, 0x1C, 0x8A, 0x00, 0x00, 0x00, 0x00};
    fill_frame(out, now_ms, 0x00E, false, 8, data);
    sim->next_hb_ms += 50;
    sim->emitted++;
    return true;
  }

  if ((int32_t)(now_ms - sim->next_jsm_ms) >= 0) {
    uint8_t data[8] = {0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00};
    fill_frame(out, now_ms, 0x03C30F0Fu, true, 8, data);
    sim->next_jsm_ms += 100;
    sim->emitted++;
    return true;
  }

  if ((int32_t)(now_ms - sim->next_batt_ms) >= 0) {
    if (sim->battery_pct > 40 && ((now_ms - sim->start_ms) / 1000) % 20 == 0 &&
        ((now_ms - sim->start_ms) / 1000) != 0) {
      sim->battery_pct--;
    }
    uint8_t data[1] = {sim->battery_pct};
    fill_frame(out, now_ms, 0x1C0C0100u, true, 1, data);
    sim->next_batt_ms += 1000;
    sim->emitted++;
    return true;
  }

  if ((int32_t)(now_ms - sim->next_speed_ms) >= 0) {
    static const uint8_t steps[] = {25, 50, 75, 100, 75, 50};
    uint8_t idx = (uint8_t)(((now_ms - sim->start_ms) / 4000) % 6);
    sim->speed_pct = steps[idx];
    uint8_t data[1] = {sim->speed_pct};
    fill_frame(out, now_ms, 0x0A040100u, true, 1, data);
    sim->next_speed_ms += 4000;
    sim->emitted++;
    return true;
  }

  if ((int32_t)(now_ms - sim->next_profile_ms) >= 0) {
    sim->profile = (uint8_t)(1 + (((now_ms - sim->start_ms) / 7000) % 3));
    uint8_t data[4] = {0x00, 0x40, (uint8_t)(0x40 + sim->profile), 0x00};
    fill_frame(out, now_ms, 0x051, false, 4, data);
    sim->next_profile_ms += 7000;
    sim->emitted++;
    return true;
  }

  if ((int32_t)(now_ms - sim->next_horn_ms) >= 0) {
    sim->horn_on = !sim->horn_on;
    fill_frame(out, now_ms, sim->horn_on ? 0x0C040100u : 0x0C040101u, true, 0, NULL);
    sim->next_horn_ms += sim->horn_on ? 350 : 4650;
    sim->emitted++;
    return true;
  }

  if ((int32_t)(now_ms - sim->next_unknown_ms) >= 0) {
    uint8_t data[3] = {0xA5, 0x5A, (uint8_t)(sim->emitted & 0xFF)};
    fill_frame(out, now_ms, 0x1ABCDE01u, true, 3, data);
    sim->next_unknown_ms += 2000;
    sim->emitted++;
    return true;
  }

  return false;
}
