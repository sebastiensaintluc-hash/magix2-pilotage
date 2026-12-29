# Magix2 — aide à la conduite, perception, cartes et chemin

Application **iOS native SwiftUI**, 100 % locale. Elle comprend l’espace autour du fauteuil, le mémorise, le nomme et **propose** un trajet. **Rien n’est branché au fauteuil.** Aucune commande n’est envoyée au Magix II ni au WHILL C2. Le joystick reste la seule commande. Le filtre `LIBRE` / `RALENTIR` / `STOP` garde la priorité d’affichage.

Cible : iPhone 17 Pro Max (LiDAR) + Mac avec Xcode. Bundle ID : `fr.magix2.lidartest`. iOS 17+.

Spécification : [`docs/SPEC-IOS-NAVIGATION.md`](../../docs/SPEC-IOS-NAVIGATION.md).

---

## Ouvrir le projet (1 clic)

1. `git pull` sur `main` une fois la PR fusionnée, ou la branche de cette PR.
2. Ouvrir `ios/Magix2LidarTest/Magix2LidarTest.xcodeproj`.
3. Choisir la cible **Magix2LidarTest**.
4. Sur simulateur **iPhone 17 Pro Max**, l’appli passe en **appartement synthétique**. Aucun outil supplémentaire n’est requis (pas de XcodeGen, pas de CocoaPods).

Le modèle **YOLOX-Nano** (Apache 2.0) est déjà dans `Models/YOLOXNano.mlpackage`. Il n’est pas téléchargé à l’exécution.

Tests :

```bash
cd ios/Magix2LidarTest
swift test
python3 scripts/validate_pbxproj.py
python3 scripts/ros2/test_session_to_mcap.py
```

---

## Utilisation

Écran d’accueil :

- **Conduire** : caméra ou simulation, bandeau de sécurité, vue de dessus.
- **Mes cartes** : bibliothèque locale, consultation 2D / 3D, caméra éteinte.
- **Cartographier** : parcours synthétique ou réel, puis enregistrement d’une carte 3D.
- **Calibrer le support** : mur, hauteur, masque d’auto-occlusion.

En conduite :

- **Vue** alterne caméra, vue de dessus, et partage.
- **Destination** ouvre la liste des lieux (salon, cuisine, porte, fenêtre en simulation). Toucher la vue de dessus propose aussi un chemin.
- **Effacer** remet la grille à zéro.
- **Sauver** enregistre un instantané consultable dans Mes cartes.
- Le chemin est une **proposition**. S’il n’y a pas la largeur du fauteuil + 10 cm de chaque côté : **Pas de passage**.

Le visualiseur affiche en permanence « Carte enregistrée le … — consultation ». Il n’affiche pas LIBRE. Mesures indicatives. « Conduire » relance la session.

Voix (micro coupé par défaut, bouton **Voix** dans le visualiseur) : « va à la cuisine », « ouvre mes cartes », « vue 3D », « mesure », etc. Tout se fait aussi par gros boutons.

Profils : Magix II (58 × 91 cm) et WHILL C2 (65,4 × 98,5 cm, configuration large). Réglages.

---

## Simulateur

Sur Mac, destination **iPhone 17 Pro Max**. L’appartement synthétique contient murs, porte, table, chaise et une personne qui traverse. La vue de dessus se construit, les lieux sont nommés, un chemin vers la cuisine peut être proposé, et une carte de démonstration apparaît dans Mes cartes.

Arguments de lancement utiles pour les captures : `-Magix2God`, `-Magix2Path`, `-Magix2Viewer2D`, `-Magix2Viewer3D`.

---

## ROS 2 (Mac, hors iPhone)

Enregistrer une session depuis l’appli (journal local), copier le dossier par câble ou AirDrop, puis :

```bash
python3 scripts/ros2/session_to_mcap.py /chemin/session-... /tmp/magix2.mcap
# Si ROS 2 Jazzy est installé :
# ros2 bag play /tmp/magix2.mcap
```

Le convertisseur écrit un MCAP sans ROS 2. Les topics suivent la spec : profondeur, camera_info, tf, détections, état de sécurité, carte.

---

## Essais à faire sur l’iPhone 17 Pro Max

Toujours avec un accompagnateur. L’appli ne pilote pas le fauteuil.

1. Autoriser caméra, puis micro seulement si vous testez la voix.
2. Vérifier le bandeau STOP / RALENTIR / LIBRE comme avant, y compris avec un chemin affiché.
3. Vue de dessus : un mur vu puis sorti du champ reste dessiné après un demi-tour.
4. Sol dégagé : pas de cellules occupées dans le couloir central.
5. Mes cartes en mode avion, caméra refusée si possible : la carte s’ouvre, pas d’indicateur caméra.
6. Portrait et paysage : le HUD reste dans l’écran.
7. Relocalisation : message « Position retrouvée » ou « Position non retrouvée », jamais une pose inventée.
8. YOLOX : une chaise ou une personne réelle doit pouvoir être étiquetée. La simulation fournit déjà des étiquettes.
9. Calibration du support face à un mur, avec un mètre ruban.

Les cartes et sessions restent dans le dossier de l’appli, hors iCloud, hors dépôt.

---

## Organisation

| Chemin | Rôle |
|---|---|
| `Magix2LidarTest.xcodeproj` | Projet Xcode |
| `Magix2LidarTest/` | Interface, ARKit, Vision, Core ML, voix |
| `Sources/Magix2Safety/` | Filtre 3 couloirs, inchangé dans son rôle |
| `Sources/Magix2Perception/` | Projection, sol, grille, suivi, appartement synthétique |
| `Sources/Magix2World/` | Cartes, lieux, mesures, voix |
| `Sources/Magix2Planning/` | A*, inflation, largeur de passage |
| `Sources/Magix2Recording/` | Journal de session |
| `Models/YOLOXNano.mlpackage` | Détecteur Apache 2.0 |
| `scripts/ros2/` | Convertisseur MCAP |

## Chemin réel sur iPhone

Sur l’iPhone, la simulation ne démarre que si vous touchez **Simulation**. Un échec ARKit affiche STOP et ne bascule pas en appartement synthétique. La carte démo n’est créée que sur le Simulateur.

Le maillage classé ARKit est lu en entier, puis simplifié par regroupement de sommets pour garder une surface continue. La carte de localisation `ARWorldMap` est archivée avant de mettre la session en pause, puis la carte enregistrée devient active. Une carte sans `ARWorldMap` n’est pas rechargée dans un nouveau repère. Si la position n’est pas retrouvée en 20 s, la session repart sans carte et l’échec reste figé.

Le travail LiDAR, le maillage, l’enregistrement disque et la détection tournent hors du thread principal. Les images en trop sont jetées. L’inflation de la grille est mise en cache : sur ce Mac, une grille 320×320 s’inflate en environ 44 ms en Debug.

La grille part de 16 m autour de l’origine ARKit et s’étend dans toutes les directions, jusqu’à 48 m. Les cellules sont stockées de façon compacte.

Le visualiseur 3D utilise SceneKit, se cadre sur les bornes réelles de la carte, et affiche lieux et chemins. La coupe en hauteur est relative au sol.

La profondeur est tournée pour l’écran, mais la projection utilise les intrinsèques et les axes du capteur. La pose du fauteuil applique la calibration du support.

Le détecteur tourne hors du thread principal, avec letterbox 416 et orientation de l’image. `personSegmentationWithDepth` n’est pas activé : les personnes viennent de Vision, pour ne pas risquer la session LiDAR + maillage.

Le chemin est dessiné au sol dans la vue caméra ARKit, et sur la vue de dessus. Le recalcul tient compte de l’emprise gonflée et n’est pas relancé plus souvent que toutes les 0,6 s.

**Session** permet de masquer la carte LiDAR, d’enregistrer un trajet et de l’exporter par la feuille de partage. Les lieux se nomment par un choix ou un nom libre.

## Écarts à la spec

- YOLOX-**Nano** plutôt que YOLOX-S/L : 1,9 Mo, Apache 2.0 vérifiée. Sur Mac, le modèle chargé produit une détection sur une photo réelle (classe bus, score 0,90). Les classes retenues dans l’appli restent les classes d’intérieur.
- RoomPlan n’est pas branché.
- Le visualiseur 3D utilise SceneKit. Il a été vu sur le Simulateur, y compris avec un maillage décentré. Il n’a pas été vu sur l’iPhone lui-même.
- `ros2 bag play` reste à confirmer sur un Mac où Jazzy est installé.
- La cadence réelle, la relocalisation dans un logement et le maillage d’un appartement entier restent à mesurer sur l’iPhone 17 Pro Max.
