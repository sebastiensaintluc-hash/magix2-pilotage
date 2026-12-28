#pragma once

#include "rnet_frame.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct IdStat {
  uint32_t id;
  bool extended;
  bool rtr;
  uint32_t count;
  uint32_t first_ms;
  uint32_t last_ms;
  uint8_t dlc;
  uint8_t data[8];
} IdStat;

typedef struct IdStatsTable {
  IdStat *items;
  uint16_t capacity;
  uint16_t count;
} IdStatsTable;

void id_stats_init(IdStatsTable *table, IdStat *items, uint16_t capacity);
void id_stats_clear(IdStatsTable *table);
void id_stats_observe(IdStatsTable *table, const CanFrame *frame);
uint32_t id_stats_period_ms(const IdStat *stat);

#ifdef __cplusplus
}
#endif
