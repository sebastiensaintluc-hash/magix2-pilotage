# Magix2 — appli de test caméra + LiDAR

Petite application **iOS native SwiftUI**, 100 % locale, pour tester sur iPhone :

- le flux caméra ;
- la carte de distance LiDAR en temps réel ;
- le découpage en 3 couloirs (Gauche / Centre / Droite) ;
- le filtre de sécurité `LIBRE` / `RALENTIR` / `STOP`.

**Rien n’est branché au fauteuil.** Aucune commande n’est envoyée au Magix II. C’est un banc d’essai capteur + filtre, avant la Phase 2.

Cible : iPhone 17 Pro Max (LiDAR) + Mac avec Xcode. Bundle ID : `fr.magix2.lidartest`. iOS 17+.

---

## Ce que fait l’appli

1. Affiche la caméra ARKit et une **carte de profondeur colorisée** :
   - rouge : plus près que le seuil STOP (défaut **0,80 m**) ;
   - orange : entre STOP et Ralentir (défaut **1,60 m**) ;
   - vert : au-delà.
2. Analyse une bande utile devant le fauteuil (le haut / ciel et le bas très proche sont ignorés).
3. Pour chaque couloir, calcule une distance robuste en **centimètres** (percentile bas P10 + filtre de confiance, pour ignorer un pixel bruité).
4. Le `SafetyFilter` (Swift pur, réutilisable plus tard) décide :
   - `STOP` → facteur de vitesse `0` ;
   - `RALENTIR` → facteur proportionnel entre `0` et `1` ;
   - `LIBRE` → facteur `1`.
   Une hystérésis de 8 cm évite le clignotement. Le couloir le plus dégagé est indiqué.
5. **Mode simulation** : sur Simulateur Xcode (pas de LiDAR) ou via le bouton **Simulation**, une carte animée permet de tester tout de suite sur Mac.

Réglages dans l’appli : seuil STOP, seuil Ralentir, opacité de la carte, retour sonore / haptique, bande analysée.

---

## Ouvrir le projet sur Mac (1 clic)

1. Récupérer le dépôt (branche de cette appli, ou `main` une fois fusionnée).
2. Dans le Finder, ouvrir le dossier `ios/Magix2LidarTest/`.
3. Double-cliquer **`Magix2LidarTest.xcodeproj`**.
4. En haut de Xcode, choisir la cible **Magix2LidarTest**.

Aucune dépendance externe (pas de CocoaPods, pas de paquet réseau).

Tests du module Swift pur (filtre + analyse 3 couloirs), dans le Terminal :

```bash
cd ios/Magix2LidarTest
swift test
```

Vérifier l’intégrité du projet Xcode (IDs uniques, types des références) :

```bash
python3 scripts/validate_pbxproj.py
```

---

## Compiler sur l’iPhone 17 Pro Max (USB-C)

### 1. Compte Apple dans Xcode

1. Brancher l’iPhone au Mac avec le câble USB-C.
2. Sur l’iPhone, si une alerte apparaît : **Se fier** à cet ordinateur.
3. Dans Xcode : **Xcode → Settings… → Accounts**.
4. **+** → **Apple ID** → se connecter avec l’identifiant Apple de Sébastien.
5. Un compte gratuit suffit (**Personal Team**).

### 2. Signature automatique

1. Cliquer le projet bleu **Magix2LidarTest** dans la barre de gauche.
2. Cible **Magix2LidarTest** → onglet **Signing & Capabilities**.
3. Cocher **Automatically manage signing**.
4. **Team** : choisir le Personal Team (souvent « Sébastien … (Personal Team) »).
5. Vérifier que le Bundle Identifier est `fr.magix2.lidartest`. S’il est déjà pris, ajouter un suffixe, par exemple `fr.magix2.lidartest.seb`.

### 3. Lancer sur l’iPhone

1. En haut de Xcode, à côté du bouton Play, choisir **l’iPhone de Sébastien** (pas un simulateur).
2. Déverrouiller l’iPhone.
3. Cliquer **Play** (ou `Cmd + R`).
4. La première fois, iOS peut refuser d’ouvrir l’appli : c’est normal, il faut faire confiance au certificat.

### 4. Faire confiance au certificat (Réglages iOS)

1. Sur l’iPhone : **Réglages → Général → VPN et gestion de l’appareil**  
   (parfois **Réglages → Général → Gestion de l’appareil**).
2. Sous **App de développement**, toucher le compte Apple utilisé.
3. Toucher **Se fier à « … »** puis confirmer.
4. Relancer l’appli depuis l’icône **Magix2 LiDAR**, ou recliquer Play dans Xcode.
5. À la première ouverture : autoriser la **caméra**.

Un compte Personal Team expire au bout d’environ 7 jours : il suffit de recompiler depuis Xcode.

---

## Tester en roulant (sans brancher le fauteuil)

L’appli **ne pilote pas** le fauteuil. Le joystick reste la seule commande. Un accompagnateur est recommandé.

1. Fixer l’iPhone, caméra arrière vers l’avant, hauteur à peu près dossier / accoudoir, sans masquer le LiDAR (pastille noire à côté des caméras). Le HUD reste dans les marges en portrait comme en paysage.
2. Ouvrir **Magix2 LiDAR**. Vérifier le bandeau : `LIBRE` (vert), `RALENTIR` (orange) ou `STOP` (rouge), distances en cm, facteur de vitesse.
3. À l’arrêt, approcher une main ou un carton : le centre doit passer orange puis rouge vers 80 cm.
4. Masquer / afficher la carte, changer l’opacité, couper le son si besoin.
5. Roue lente en intérieur : un mur, une porte, une personne doivent faire baisser la distance du couloir concerné.
6. Noter les faux positifs (sol trop proche, reflet, ciel) et ajuster la bande analysée dans Réglages.

Sur Mac, sans iPhone : Xcode → destination **iPhone 17 Pro Max Simulator** → Play. L’appli passe toute seule en **SIMULATION**.

---

## Organisation du dossier

| Chemin | Rôle |
|---|---|
| `Magix2LidarTest.xcodeproj` | Projet Xcode à ouvrir |
| `Magix2LidarTest/` | App SwiftUI + ARKit |
| `Sources/Magix2Safety/` | `SafetyFilter`, `DepthZoneAnalyzer`, simulateur (Swift pur) |
| `Tests/Magix2SafetyTests/` | Tests unitaires |
| `Package.swift` | Paquet Swift pour `swift test` |
| `project.yml` | Description XcodeGen (optionnelle) |

Le module `Magix2Safety` n’importe ni SwiftUI ni ARKit : il pourra être repris en Phase 2.
