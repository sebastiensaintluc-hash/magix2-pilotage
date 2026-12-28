#include <string.h>
#include <unity.h>

#include "csv_format.h"
#include "id_stats.h"
#include "live_state.h"
#include "rnet_config.h"
#include "rnet_decoder.h"
#include "rnet_simulator.h"
#include "ring_buffer.h"

void setUp(void) {}
void tearDown(void) {}

static CanFrame make_frame(uint32_t t, uint32_t id, bool ext, uint8_t dlc, const uint8_t *data) {
  CanFrame f;
  memset(&f, 0, sizeof(f));
  f.t_ms = t;
  f.id = id;
  f.extended = ext;
  f.dlc = dlc;
  if (data && dlc) {
    memcpy(f.data, data, dlc);
  }
  return f;
}

void test_tx_compile_guard_is_off(void) {
  TEST_ASSERT_EQUAL(0, RNET_ALLOW_TX);
  TEST_ASSERT_EQUAL(0, RNET_SIMULATOR);
}

void test_joystick_signed_xy(void) {
  uint8_t data[2] = {0x9C, 0x64};  // X=-100, Y=+100
  CanFrame f = make_frame(10, 0x02000100, true, 2, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  TEST_ASSERT_TRUE(d.known);
  TEST_ASSERT_EQUAL(RNET_KIND_JOYSTICK, d.kind);
  TEST_ASSERT_EQUAL_INT8(-100, d.joy_x);
  TEST_ASSERT_EQUAL_INT8(100, d.joy_y);
  TEST_ASSERT_EQUAL_UINT8(1, d.slot);
}

void test_joystick_center_and_negative_one(void) {
  uint8_t z[2] = {0x00, 0x00};
  uint8_t n[2] = {0xFF, 0x9C};
  CanFrame a = make_frame(0, 0x02000100, true, 2, z);
  CanFrame b = make_frame(0, 0x02000100, true, 2, n);
  RnetDecoded da, db;
  rnet_decode(&a, &da);
  rnet_decode(&b, &db);
  TEST_ASSERT_EQUAL_INT8(0, da.joy_x);
  TEST_ASSERT_EQUAL_INT8(0, da.joy_y);
  TEST_ASSERT_EQUAL_INT8(-1, db.joy_x);
  TEST_ASSERT_EQUAL_INT8(-100, db.joy_y);
}

void test_battery_percent(void) {
  uint8_t data[1] = {0x56};  // 86 %
  CanFrame f = make_frame(1000, 0x1C0C0100, true, 1, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  TEST_ASSERT_EQUAL(RNET_KIND_BATTERY, d.kind);
  TEST_ASSERT_EQUAL_UINT8(86, d.battery_pct);
}

void test_speed_percent(void) {
  uint8_t data[1] = {0x32};  // 50 %
  CanFrame f = make_frame(20, 0x0A040100, true, 1, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  TEST_ASSERT_EQUAL(RNET_KIND_SPEED, d.kind);
  TEST_ASSERT_EQUAL_UINT8(50, d.speed_pct);
}

void test_profile_select(void) {
  uint8_t data[4] = {0x00, 0x40, 0x42, 0x00};  // profil 2
  CanFrame f = make_frame(30, 0x051, false, 4, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  TEST_ASSERT_EQUAL(RNET_KIND_PROFILE, d.kind);
  TEST_ASSERT_EQUAL(2, d.profile);
}

void test_profile_info_init(void) {
  uint8_t data[4] = {0xD0, 0x00, 0xFF, 0x02};
  CanFrame f = make_frame(31, 0x050, false, 4, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  TEST_ASSERT_EQUAL(RNET_KIND_PROFILE, d.kind);
  TEST_ASSERT_EQUAL(2, d.profile);
}

void test_horn_events(void) {
  CanFrame on = make_frame(40, 0x0C040100, true, 0, NULL);
  CanFrame off = make_frame(41, 0x0C040101, true, 0, NULL);
  RnetDecoded don, doff;
  rnet_decode(&on, &don);
  rnet_decode(&off, &doff);
  TEST_ASSERT_EQUAL(RNET_KIND_HORN, don.kind);
  TEST_ASSERT_TRUE(don.horn_on);
  TEST_ASSERT_FALSE(doff.horn_on);
}

void test_unknown_frame_kept(void) {
  uint8_t data[3] = {0x11, 0x22, 0x33};
  CanFrame f = make_frame(50, 0x12345678, true, 3, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  TEST_ASSERT_FALSE(d.known);
  TEST_ASSERT_EQUAL(RNET_KIND_UNKNOWN, d.kind);
  TEST_ASSERT_NOT_NULL(strstr(d.label, "12345678"));
}

void test_csv_format_joystick(void) {
  uint8_t data[2] = {0x00, 0x64};
  CanFrame f = make_frame(1234, 0x02000100, true, 2, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  char line[192];
  size_t n = csv_format_frame(&f, &d, line, sizeof(line));
  TEST_ASSERT_TRUE(n > 0);
  TEST_ASSERT_NOT_NULL(strstr(line, "1234,02000100,1,0,2,0064,joystick,"));
  TEST_ASSERT_EQUAL_STRING("t_ms,id_hex,ext,rtr,dlc,data_hex,kind,detail\n", csv_header());
}

void test_csv_unknown_and_standard_id(void) {
  uint8_t data[1] = {0xAB};
  CanFrame f = make_frame(9, 0x00E, false, 1, data);
  RnetDecoded d;
  rnet_decode(&f, &d);
  char id[12];
  csv_format_id(&f, id, sizeof(id));
  TEST_ASSERT_EQUAL_STRING("00E", id);
  char line[192];
  TEST_ASSERT_TRUE(csv_format_frame(&f, &d, line, sizeof(line)) > 0);
  TEST_ASSERT_NOT_NULL(strstr(line, "00E,0,0,1,AB,heartbeat,"));
}

void test_ring_buffer_order_and_wrap(void) {
  CanFrame slots[3];
  FrameRing ring;
  ring_init(&ring, slots, 3);
  for (uint32_t i = 1; i <= 5; i++) {
    CanFrame f = make_frame(i, i, false, 0, NULL);
    TEST_ASSERT_TRUE(ring_push(&ring, &f));
  }
  TEST_ASSERT_EQUAL_UINT16(3, ring_count(&ring));
  TEST_ASSERT_EQUAL_UINT32(2, ring.dropped);
  CanFrame out;
  TEST_ASSERT_TRUE(ring_get(&ring, 0, &out));
  TEST_ASSERT_EQUAL_UINT32(3, out.t_ms);
  TEST_ASSERT_TRUE(ring_get(&ring, 2, &out));
  TEST_ASSERT_EQUAL_UINT32(5, out.t_ms);
  TEST_ASSERT_TRUE(ring_latest(&ring, &out));
  TEST_ASSERT_EQUAL_UINT32(5, out.id);
  ring_clear(&ring);
  TEST_ASSERT_EQUAL_UINT16(0, ring_count(&ring));
}

void test_live_state_and_id_stats(void) {
  LiveState live;
  live_state_init(&live);
  uint8_t joy[2] = {0x10, 0x20};
  CanFrame f = make_frame(100, 0x02000100, true, 2, joy);
  RnetDecoded d;
  rnet_decode(&f, &d);
  live_state_apply(&live, &f, &d);
  TEST_ASSERT_TRUE(live.joy_valid);
  TEST_ASSERT_EQUAL_INT8(16, live.joy_x);
  TEST_ASSERT_EQUAL_INT8(32, live.joy_y);

  IdStat items[4];
  IdStatsTable table;
  id_stats_init(&table, items, 4);
  id_stats_observe(&table, &f);
  CanFrame f2 = make_frame(110, 0x02000100, true, 2, joy);
  id_stats_observe(&table, &f2);
  TEST_ASSERT_EQUAL_UINT16(1, table.count);
  TEST_ASSERT_EQUAL_UINT32(2, table.items[0].count);
  TEST_ASSERT_EQUAL_UINT32(10, id_stats_period_ms(&table.items[0]));
}

void test_simulator_emits_decoded_traffic(void) {
  RnetSim sim;
  rnet_sim_init(&sim, 0);
  LiveState live;
  live_state_init(&live);
  CanFrame ring_slots[64];
  FrameRing ring;
  ring_init(&ring, ring_slots, 64);

  bool saw_joy = false, saw_batt = false, saw_speed = false, saw_profile = false, saw_horn = false;
  bool saw_unknown = false;
  int joy_changes = 0;
  int8_t last_x = 0, last_y = 0;

  for (uint32_t t = 0; t <= 8000; t += 5) {
    CanFrame fr;
    while (rnet_sim_poll(&sim, t, &fr)) {
      RnetDecoded d;
      rnet_decode(&fr, &d);
      live_state_apply(&live, &fr, &d);
      ring_push(&ring, &fr);
      if (d.kind == RNET_KIND_JOYSTICK) {
        if (saw_joy && (d.joy_x != last_x || d.joy_y != last_y)) {
          joy_changes++;
        }
        last_x = d.joy_x;
        last_y = d.joy_y;
        saw_joy = true;
      } else if (d.kind == RNET_KIND_BATTERY) {
        saw_batt = true;
        TEST_ASSERT_TRUE(d.battery_pct <= 100);
      } else if (d.kind == RNET_KIND_SPEED) {
        saw_speed = true;
      } else if (d.kind == RNET_KIND_PROFILE) {
        saw_profile = true;
      } else if (d.kind == RNET_KIND_HORN) {
        saw_horn = true;
      } else if (!d.known) {
        saw_unknown = true;
      }
    }
  }

  TEST_ASSERT_TRUE(saw_joy);
  TEST_ASSERT_TRUE(saw_batt);
  TEST_ASSERT_TRUE(saw_speed);
  TEST_ASSERT_TRUE(saw_profile);
  TEST_ASSERT_TRUE(saw_horn);
  TEST_ASSERT_TRUE(saw_unknown);
  TEST_ASSERT_TRUE(joy_changes > 10);
  TEST_ASSERT_TRUE(live.joy_valid);
  TEST_ASSERT_TRUE(ring_count(&ring) > 20);

  char csv[192];
  CanFrame first;
  TEST_ASSERT_TRUE(ring_get(&ring, 0, &first));
  RnetDecoded decoded;
  rnet_decode(&first, &decoded);
  TEST_ASSERT_TRUE(csv_format_frame(&first, &decoded, csv, sizeof(csv)) > 0);
}

int main(int argc, char **argv) {
  (void)argc;
  (void)argv;
  UNITY_BEGIN();
  RUN_TEST(test_tx_compile_guard_is_off);
  RUN_TEST(test_joystick_signed_xy);
  RUN_TEST(test_joystick_center_and_negative_one);
  RUN_TEST(test_battery_percent);
  RUN_TEST(test_speed_percent);
  RUN_TEST(test_profile_select);
  RUN_TEST(test_profile_info_init);
  RUN_TEST(test_horn_events);
  RUN_TEST(test_unknown_frame_kept);
  RUN_TEST(test_csv_format_joystick);
  RUN_TEST(test_csv_unknown_and_standard_id);
  RUN_TEST(test_ring_buffer_order_and_wrap);
  RUN_TEST(test_live_state_and_id_stats);
  RUN_TEST(test_simulator_emits_decoded_traffic);
  return UNITY_END();
}
