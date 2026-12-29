# Magix2 — pilotage supervisé

Recherche et proto de pilotage supervisé pour fauteuil électrique **Magix II (New Live)**, commande R-Net (PGDT / Curtiss-Wright), joystick CJSM2.

Logiciel libre, ROS 2 Jazzy, NVIDIA Jetson Orin Nano Super 8 Go.

- Mémoire d’équipe : [`docs/MEMORY.md`](docs/MEMORY.md)
- Décisions : [`docs/DECISIONS.md`](docs/DECISIONS.md)
- Spec proto 1 : [`docs/SPEC-PROTO1.md`](docs/SPEC-PROTO1.md)
- Travaux par rôle : [`work/`](work/)
- Appli iOS de test caméra + LiDAR (hors fauteuil) : [`ios/Magix2LidarTest/`](ios/Magix2LidarTest/)
- Spec navigation iOS (vue de dessus, cartes, chemin) : [`docs/SPEC-IOS-NAVIGATION.md`](docs/SPEC-IOS-NAVIGATION.md)

## Phase 1A — écoute seule R-Net (en cours)

Firmware ESP32-S3 Listen-Only + interface web iPhone, zéro soudure, zéro émission CAN :

- [`firmware/rnet-listener/`](firmware/rnet-listener/) — projet PlatformIO, UI embarquée, procédure de capture 30 s

Le code ROS du proto miniature reste hors de cette étape.
