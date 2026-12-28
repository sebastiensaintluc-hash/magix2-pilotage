#include "id_stats.h"

#include <string.h>

void id_stats_init(IdStatsTable *table, IdStat *items, uint16_t capacity) {
  table->items = items;
  table->capacity = capacity;
  id_stats_clear(table);
}

void id_stats_clear(IdStatsTable *table) {
  table->count = 0;
  if (table->items && table->capacity) {
    memset(table->items, 0, sizeof(IdStat) * table->capacity);
  }
}

void id_stats_observe(IdStatsTable *table, const CanFrame *frame) {
  if (!table->items || !frame) {
    return;
  }
  for (uint16_t i = 0; i < table->count; i++) {
    IdStat *s = &table->items[i];
    if (s->id == frame->id && s->extended == frame->extended) {
      s->count++;
      s->last_ms = frame->t_ms;
      s->rtr = frame->rtr;
      s->dlc = frame->dlc;
      memcpy(s->data, frame->data, 8);
      return;
    }
  }
  if (table->count >= table->capacity) {
    return;
  }
  IdStat *s = &table->items[table->count++];
  memset(s, 0, sizeof(*s));
  s->id = frame->id;
  s->extended = frame->extended;
  s->rtr = frame->rtr;
  s->count = 1;
  s->first_ms = frame->t_ms;
  s->last_ms = frame->t_ms;
  s->dlc = frame->dlc;
  memcpy(s->data, frame->data, 8);
}

uint32_t id_stats_period_ms(const IdStat *stat) {
  if (!stat || stat->count < 2) {
    return 0;
  }
  uint32_t span = stat->last_ms - stat->first_ms;
  return span / (stat->count - 1);
}
