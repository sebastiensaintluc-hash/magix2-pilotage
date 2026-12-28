# Magix2 — Phase 1A : écoute seule R-Net

Firmware ESP32-S3 **Listen-Only** + interface web locale pour iPhone (Safari).
Objectif : capturer et valider les vraies trames CAN du Magix II (R-Net, CJSM2) **sans jamais émettre** sur le bus du fauteuil.

- Débit : **125 kbit/s**, CAN 2.0B (trames standard 11 bits **et** étendues 29 bits — le R-Net utilise les deux).
- Mode matériel : `TWAI_MODE_LISTEN_ONLY` (pas d’ACK, pas de bit dominant).
- Garde de compilation : `RNET_ALLOW_TX=0`.
- Simulateur : `RNET_SIMULATOR=1` uniquement sur l’environnement `wokwi` (désactivé sur le build réel).
- Point d’accès : `Magix2-RNet` → [http://192.168.4.1](http://192.168.4.1)

Phase 1B (émission supervisée + watchdog 200 ms) et Phase 2 (filtre de vitesse caméra via UART GPIO1/GPIO2) sont prévues dans l’architecture, mais **inactives**.

## Matériel (zéro soudure)

| Élément | Rôle |
|---|---|
| Waveshare **ESP32-S3-RS485-CAN** (SKU **32154**) | Carte principale, CAN isolé, borniers à vis, boîtier rail DIN |
| Câble USB-C + batterie externe 5 V | Alimentation étape 1A (ne pas prendre le 24 V fauteuil) |
| Dérivation R-Net 4 broches (câble Y) **ou** accès CAN_H / CAN_L | Branchement sans couper le bus |
| iPhone | Interface Safari sur le Wi-Fi local |

### Brochage CAN vérifié

Source : [documentation Waveshare ESP32-S3-RS485-CAN](https://docs.waveshare.com/ESP32-S3-RS485-CAN).

| Signal TWAI | GPIO | Borne |
|---|---|---|
| CAN TX | **GPIO15** | interne vers transceiver isolé |
| CAN RX | **GPIO16** | interne vers transceiver isolé |
| Borne **H** | — | CAN_H |
| Borne **L** | — | CAN_L |

La carte **ESP32-S3-CAN-2CH** (SKU 35815) utilise le même couple GPIO15/GPIO16 pour **CAN_1**. Les broches restent configurables dans `platformio.ini` (`RNET_CAN_TX_GPIO` / `RNET_CAN_RX_GPIO`) et `include/board_pins.h`.

RS485 (inutilisé en 1A) : TX=GPIO17, RX=GPIO18, EN=GPIO21.

## Câblage sans soudure

```
Fauteuil Magix2 (bus R-Net déjà terminé 120 Ω aux deux bouts)
        │
        │  dérivation Y R-Net  (ne pas ouvrir le boîtier)
        │
        ├─ Broche 2  CAN_H  ──────►  borne H  Waveshare
        ├─ Broche 1  CAN_L  ──────►  borne L  Waveshare
        ├─ Broche 3  +24 V  ──────►  NE PAS CONNECTER
        └─ Broche 4  GND    ──────►  inutile (CAN isolé, bornier H/L seulement)

Waveshare ESP32-S3-RS485-CAN
        │
        └─ USB-C  ◄──── batterie externe 5 V  (étape 1A)
```

Connecteur R-Net (côté appareil) :

```
  ┌───┬───┐
  │ 1 │ 2 │     1: CAN_L
  ├───┼───┤     2: CAN_H
  │ 3 │ 4 │     3: +24 V  (interdit ici)
  └───┴───┘     4: GND
```

### Rappels impératifs

1. **Cavalier 120 Ω CAN = OFF.** Sur cette Waveshare la résistance 120 Ω est **NC par défaut**. Ne pas poser le cavalier : le bus fauteuil est déjà terminé. Un 120 Ω en trop fait chuter l’impédance et peut perturber le R-Net.
2. **Ne jamais brancher le +24 V** du connecteur R-Net sur la carte pendant l’étape 1A.
3. **Alimentation USB-C 5 V** uniquement (batterie externe). Le bornier 7–36 V de la Waveshare reste libre.
4. Fauteuil **à l’arrêt**, roues libres ou espace dégagé, accompagnant présent. Cette phase n’envoie aucune commande, mais le fauteuil reste conduit au joystick.
5. Vérifier CAN_H / CAN_L : une inversion n’émet rien (écoute seule) mais aucune trame n’apparaîtra.

## Flashage (PlatformIO)

Prérequis : [PlatformIO Core](https://platformio.org/) (`pip install platformio`), câble USB-C data.

```bash
cd firmware/rnet-listener
pio run -e waveshare-esp32s3-rs485-can
# alias équivalent, 100 % matériel listen-only :
pio run -e waveshare-esp32s3-can
pio run -e waveshare-esp32s3-rs485-can -t upload
pio device monitor -b 115200
```

Carte 2×CAN :

```bash
pio run -e waveshare-esp32s3-can-2ch -t upload
```

### Binaire prêt à flasher

Après `pio run`, les fichiers sont dans :

```
.pio/build/waveshare-esp32s3-rs485-can/firmware.bin
.pio/build/waveshare-esp32s3-rs485-can/bootloader.bin
.pio/build/waveshare-esp32s3-rs485-can/partitions.bin
```

Flash combiné (exemple esptool, port à adapter) :

```bash
pio pkg exec -p tool-esptoolpy -- esptool.py --chip esp32s3 --port /dev/ttyACM0 --baud 921600 \
  write_flash -z 0x0 .pio/build/waveshare-esp32s3-rs485-can/bootloader.bin \
  0x8000 .pio/build/waveshare-esp32s3-rs485-can/partitions.bin \
  0x10000 .pio/build/waveshare-esp32s3-rs485-can/firmware.bin
```

Si l’USB n’apparaît pas : maintenir **BOOT**, appuyer **RESET**, relâcher **BOOT**, puis relancer l’upload.

## Capture 30 secondes avec l’iPhone

1. Fauteuil éteint. Cavalier 120 Ω **OFF**. Brancher CAN_H / CAN_L. Alimenter la Waveshare en USB-C 5 V.
2. Allumer le Magix2. Le voyant CAN de la carte doit clignoter s’il y a du trafic.
3. Sur l’iPhone : Réglages → Wi-Fi → **Magix2-RNet** (réseau ouvert, sans Internet). Couper les données cellulaires si Safari tente de sortir.
4. Ouvrir Safari : [http://192.168.4.1](http://192.168.4.1)
5. Vérifier le bandeau **ÉCOUTE SEULE (TX désactivé)**, l’état TWAI « en marche », et un compteur de trames/s > 0.
6. Appuyer **Effacer**, puis **Démarrer**.
7. Pendant 30 s : joystick au centre, avant, arrière, gauche, droite ; un cran de vitesse +/− ; un changement de profil ; un appui klaxon.
8. **Pause**, puis **Télécharger le log (.csv)**. Le fichier s’ouvre / s’enregistre via Safari.
9. En parallèle, un PC peut lire le même flux CSV sur le port série USB-C (`pio device monitor`).

Colonnes CSV : `t_ms,id_hex,ext,rtr,dlc,data_hex,kind,detail`.

## Tester sans matériel Waveshare

Deux outils permettent d’ouvrir **la même interface iPhone** avant d’avoir la carte.

### 1. Prévisualisation locale (1 commande)

Aucune dépendance hors Python 3. Le script sert exactement `web/index.html` et pousse un flux WebSocket simulé (joystick, batterie, profil, vitesse, klaxon).

```bash
cd firmware/rnet-listener
python3 scripts/preview_server.py
```

- Sur l’ordinateur : [http://127.0.0.1:8080](http://127.0.0.1:8080)
- Sur l’iPhone (même Wi-Fi) : l’URL `http://<ip-de-l-ordinateur>:8080` affichée au lancement

Les boutons Démarrer / Pause / Effacer et le téléchargement `.csv` fonctionnent comme sur la carte.

### 2. Simulation Wokwi (firmware ESP32-S3)

L’environnement `wokwi` compile le firmware avec `RNET_SIMULATOR=1`. Le générateur interne produit des trames R-Net réalistes qui passent par le **même décodeur**, le **même ring buffer CSV** et la **même page web**. Le build matériel (`waveshare-esp32s3-can` / `waveshare-esp32s3-rs485-can`) reste `RNET_SIMULATOR=0` et `TWAI_MODE_LISTEN_ONLY`.

Prérequis : extension **Wokwi for VS Code** (ou Cursor), PlatformIO.

```bash
cd firmware/rnet-listener
pio run -e wokwi
```

Puis :

1. Ouvrir le dossier `firmware/rnet-listener` dans VS Code / Cursor.
2. Vérifier que `wokwi.toml` et `diagram.json` sont à la racine de ce dossier.
3. `F1` → **Wokwi: Start Simulator**.
4. Dans Wokwi, activer la passerelle IoT privée si besoin (`F1` → Enable Private Wokwi IoT Gateway). Safari n’est pas supporté pour cette passerelle : utiliser Chrome / Firefox / Edge sur l’ordinateur.
5. Ouvrir [http://localhost:8180](http://localhost:8180) (redirection `wokwi.toml` vers le port 80 de l’ESP32 simulé). Le WebSocket est redirigé de `localhost:8181` vers le port 81.

Le moniteur série simulé reste disponible (RFC2217 `localhost:4000` si configuré).

Wokwi ne simule pas le point d’accès `Magix2-RNet` : le firmware `wokwi` se connecte au Wi-Fi virtuel `Wokwi-GUEST`. Sur la vraie carte, l’iPhone rejoint toujours l’AP `Magix2-RNet`.

## Interface web

- 100 % embarquée en flash, **aucun CDN** (l’iPhone est hors ligne sur l’AP).
- Viseur joystick X/Y, cartes profil / vitesse / batterie / bouton, tableau des IDs, flux filtrable.
- Boutons Démarrer / Pause / Effacer / Télécharger `.csv`.
- Mode démo UI (sans carte) : ouvrir `web/index.html?demo=1`.

## Décodage R-Net

Conventions open-rnet / can2RNET, **hypothèses à confirmer** sur le Magix2 réel :

| ID | Type | Contenu |
|---|---|---|
| `0x02000X00` | étendu | Joystick X/Y signés (−100…+100), ~10 ms |
| `0x0A040X00` | étendu | Vitesse 0–100 % |
| `0x1C0C0X00` | étendu | Batterie 0–100 % |
| `0x0C040X00` / `…01` | étendu | Klaxon ON / OFF |
| `0x051` / `0x050` | standard | Profil |
| `0x061` | standard | Mode |
| `0x00E` | standard | Heartbeat n° de série JSM |

Toutes les trames brutes et les IDs inconnus sont conservés dans le log.

## Tests

```bash
cd firmware/rnet-listener
pio test -e native
pio run -e waveshare-esp32s3-rs485-can
```

## Architecture (suite)

- `src/tx_guard.h` : TX interdit.
- `src/phase_stubs.h` : emplacements Phase 1B (watchdog 200 ms) et Phase 2 (UART vitesse caméra).
- `lib/rnet_core/` : décodeur, ring buffer, CSV, stats — testables hors ESP32.
