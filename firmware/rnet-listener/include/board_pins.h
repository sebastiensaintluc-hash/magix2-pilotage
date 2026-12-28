#pragma once

// Brochage CAN (TWAI) — configurable via platformio.ini
// Waveshare ESP32-S3-RS485-CAN (SKU 32154) : TX=GPIO15, RX=GPIO16
// Waveshare ESP32-S3-CAN-2CH (SKU 35815)   : CAN_1 TX=GPIO15, RX=GPIO16
//
// Surcharge possible :
//   build_flags = -DRNET_CAN_TX_GPIO=15 -DRNET_CAN_RX_GPIO=16

#ifndef RNET_CAN_TX_GPIO
#define RNET_CAN_TX_GPIO 15
#endif

#ifndef RNET_CAN_RX_GPIO
#define RNET_CAN_RX_GPIO 16
#endif

#ifndef RNET_BOARD_NAME
#if defined(RNET_BOARD_WAVESHARE_CAN_2CH)
#define RNET_BOARD_NAME "Waveshare ESP32-S3-CAN-2CH"
#elif defined(RNET_BOARD_WAVESHARE_RS485_CAN)
#define RNET_BOARD_NAME "Waveshare ESP32-S3-RS485-CAN"
#else
#define RNET_BOARD_NAME "ESP32-S3 CAN generique"
#endif
#endif
