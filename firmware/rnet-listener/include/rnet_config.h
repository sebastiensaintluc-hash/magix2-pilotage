#pragma once

// Phase 1A Magix2 : écoute seule. Toute émission CAN est interdite.
#ifndef RNET_ALLOW_TX
#define RNET_ALLOW_TX 0
#endif

// Simulateur R-Net : uniquement si le flag de compilation vaut 1.
// Le build matériel Waveshare laisse cette valeur à 0.
#ifndef RNET_SIMULATOR
#define RNET_SIMULATOR 0
#endif

#ifndef RNET_WIFI_WOKWI
#define RNET_WIFI_WOKWI 0
#endif

#if RNET_ALLOW_TX
#error "Phase 1A Magix2 : RNET_ALLOW_TX doit rester a 0. Aucune emission CAN n'est autorisee."
#endif

#ifndef RNET_CAN_BITRATE
#define RNET_CAN_BITRATE 125000
#endif

#ifndef RNET_RING_CAPACITY
#define RNET_RING_CAPACITY 8192
#endif

#ifndef RNET_ID_STATS_MAX
#define RNET_ID_STATS_MAX 96
#endif

#ifndef RNET_WIFI_SSID
#define RNET_WIFI_SSID "Magix2-RNet"
#endif

#ifndef RNET_WS_PORT
#define RNET_WS_PORT 81
#endif

// Phase 1B (futur) : watchdog d'emission 200 ms. Inactif tant que TX=0.
#ifndef RNET_TX_WATCHDOG_MS
#define RNET_TX_WATCHDOG_MS 200
#endif

// Phase 2 (futur) : UART filtre de vitesse camera. Broches SH1.0 GPIO1/GPIO2.
#ifndef RNET_SPEED_FILTER_UART_RX
#define RNET_SPEED_FILTER_UART_RX 1
#endif
#ifndef RNET_SPEED_FILTER_UART_TX
#define RNET_SPEED_FILTER_UART_TX 2
#endif
