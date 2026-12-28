#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct CanFrame {
  uint32_t t_ms;
  uint32_t id;
  uint8_t dlc;
  uint8_t data[8];
  bool extended;
  bool rtr;
} CanFrame;

#ifdef __cplusplus
}
#endif
