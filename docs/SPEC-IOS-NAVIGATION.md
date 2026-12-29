# Magix2 — spécification de l'évolution de l'appli iOS : perception, vue de dessus, carte et chemin

Version 0.2, 29 décembre 2026. Auteur : chef de projet. Les choix structurants sont décidés (section 15). Version 0.2 : ajout du visualiseur de cartes (section 7 bis) et correction de la partie licences.
Base de code : dépôt `sebastiensaintluc-hash/magix2-pilotage`, branche `main`, commit `78196f6` (28 décembre 2026, 21 h 55 heure de Paris), dossier `ios/Magix2LidarTest`.

Convention : **[sourcé]** = valeur lue dans une source citée en fin de document ; **[cible]** = valeur proposée par cette spec, à confirmer aux essais ; **[à mesurer]** = valeur inconnue à relever.

---

## 1. Objectif et périmètre

**Demande de Sébastien** : ajouter à l'appli iOS la reconnaissance visuelle de ce que voit la caméra, une vue de dessus (« godview ») qui s'enrichit au fur et à mesure comme dans une Tesla, une carte 3D de son appartement, la proposition d'un chemin visualisé, et un visualiseur dédié des cartes 2D et 3D sur l'iPhone. Capteurs iPhone et ROS 2 autorisés, « soit inventif ».

**Objectif** : transformer le banc d'essai caméra + LiDAR + filtre 3 couloirs en une aide à la conduite qui comprend l'espace autour du fauteuil, le mémorise, le nomme et propose un trajet, sans jamais commander le fauteuil.

**Dans le périmètre (socle)**

| Lot | Contenu |
|---|---|
| 0 | Socle technique : modules, profil fauteuil, calibration du support, journal de session |
| 1 | Vue de dessus cumulée (grille d'occupation LiDAR + pose ARKit) ; première version 2D du visualiseur |
| 2 | Reconnaissance : classification du maillage ARKit + personnes et objets avec distance |
| 3 | Carte 3D de l'appartement, lieux nommés, relocalisation à la session suivante ; vue 3D du visualiseur |
| 4 | Chemin proposé (toucher ou voix), affiché au sol en RA et en vue de dessus, recalcul dynamique ; chemins dans le visualiseur |
| R | Enregistrement de trajets rejouables sous ROS 2 Jazzy / Nav2 sur le Mac (transverse, livré avec le lot 3) |

**Bonus, après le socle** : détection des trous et escaliers descendants, passages trop étroits, guidage vocal et haptique, pont ROS 2 en direct, modèle de langage embarqué pour les demandes libres.

**Hors périmètre**

- Toute commande du fauteuil. Aucune écriture R-Net, aucun lien vers la passerelle ESP32. L'interface future est seulement décrite (section 12).
- ROS 2 exécuté sur l'iPhone.
- Conduite autonome, suivi de chemin automatique.
- Extérieur, marches montantes, trottoirs.
- Tout service en ligne.

**Invariants repris de l'existant**

- Le `SafetyFilter` actuel (LIBRE / RALENTIR / STOP, seuils par défaut 0,80 m et 1,60 m, hystérésis 8 cm, STOP si le couloir central n'a pas de distance fiable) reste la seule source de l'état de sécurité affiché. Les nouvelles fonctions informent, elles ne peuvent jamais faire passer un STOP à RALENTIR ou LIBRE.
- Le joystick reste la seule commande du fauteuil.
- Aucune dépendance réseau, aucun paquet externe dans l'appli.

---

## 2. Point de départ vérifié dans le code

| Élément | Constat sur `main` |
|---|---|
| Cible | iOS 17.0 minimum, iPhone uniquement, bundle `fr.magix2.lidartest` |
| Session ARKit | `ARWorldTrackingConfiguration`, `worldAlignment = .gravity`, `smoothedSceneDepth` si disponible sinon `sceneDepth`. Ni maillage, ni segmentation de personnes aujourd'hui. |
| Cadence | Traitement plafonné à 20 images par seconde |
| Cœur | `Sources/Magix2Safety` : `SafetyFilter`, `DepthZoneAnalyzer`, `DepthSimulator`, `DepthFrame`, `SafetyModels`. N'importe ni SwiftUI ni ARKit. |
| Tests | `swift test` dans `ios/Magix2LidarTest` (18 tests à la PR #8) + `scripts/validate_pbxproj.py` |
| Simulation | Mode simulation sur simulateur Xcode ou par bouton |
| Changements locaux | Sébastien a signalé des changements locaux le 28 décembre. Aucun commit de sa part n'apparaît sur `main`. À pousser ou à écarter avant de commencer le lot 0. |

---

## 3. Architecture

### 3.1 Principe

On garde le principe actuel : un cœur Swift pur, sans ARKit ni SwiftUI, testable par `swift test` sur Mac, alimenté soit par l'iPhone, soit par un simulateur ou un enregistrement rejoué.

```
iPhone (ARKit, Vision, Core ML, RoomPlan)          Simulateur / rejeu d'enregistrement
        │                                                    │
        ▼                                                    ▼
  Adaptateurs capteurs  ───────────  trames neutres (profondeur, pose, maillage, détections)
                                             │
        ┌────────────────────────────────────┼───────────────────────────────┐
        ▼                                    ▼                               ▼
 Magix2Safety (existant)          Magix2Perception (nouveau)        Magix2World (nouveau)
 filtre 3 couloirs                projection, sol, grille,          carte persistante,
 LIBRE/RALENTIR/STOP              objets suivis, auto-occlusion     lieux nommés
        │                                    │                               │
        │                                    └──────────────┬────────────────┘
        │                                                   ▼
        │                                        Magix2Planning (nouveau)
        │                                        inflation, A*, lissage, largeur de passage
        ▼                                                   │
  Bandeau de sécurité  ◄──── priorité d'affichage ────  Vue de dessus, RA, chemin, voix

  Magix2World ── copie enregistrée, lecture seule ──► Visualiseur « Mes cartes » (2D / 3D)
                                                     caméra arrêtée, sans session ARKit
```

### 3.2 Modules

| Module | Rôle | Dépendances |
|---|---|---|
| `Magix2Safety` | Inchangé. Filtre 3 couloirs. | Foundation |
| `Magix2Perception` | Projection des points de profondeur dans le repère monde, estimation du plan du sol, grille d'occupation 2,5D, suivi des objets détectés, masque d'auto-occlusion, détection des ruptures de sol (bonus). | Foundation, simd |
| `Magix2World` | Dès le lot 1 : instantané local versionné de la grille et des trajectoires. Au lot 2 : classes et objets. Au lot 3 : carte complète (grille + maillage simplifié + lieux nommés), recalage entre session courante et carte enregistrée. Au lot 4 : chemins enregistrés. Contrôle de version du format ; coupe en hauteur et mesures réutilisables en lecture seule. | Magix2Perception |
| `Magix2Planning` | Inflation selon le profil fauteuil, recherche de chemin, lissage, vérification de la largeur de passage, recalcul. | Magix2Perception |
| `Magix2Recording` | Journal de session (format section 8), export. | Foundation |
| Appli SwiftUI | ARKit, Vision, Core ML, RoomPlan, rendu de la vue de dessus, RA, voix, réglages ; visualiseur dédié « Mes cartes » en lecture seule (section 7 bis). | modules ci-dessus |

Les modules sont ajoutés comme cibles du `Package.swift` existant pour que `swift test` les couvre tous.

La vue de conduite et le visualiseur réutilisent le même format de carte et les mêmes couleurs de calques. Le composant vocal est avancé au lot 1 pour le visualiseur, puis réutilisé au lot 4 pour les destinations.

### 3.3 Repères

- Repère monde ARKit, aligné sur la gravité (déjà le cas).
- Repère fauteuil : origine au sol sous le centre de rotation, axe avant = sens de marche. La transformation téléphone → fauteuil vient de la calibration (3.5).
- Repère carte : celui de la carte enregistrée. Le recalage session → carte est une transformation plane (translation + rotation autour de la verticale), estimée à la relocalisation.

### 3.4 Profil fauteuil

Un profil décrit l'emprise utilisée par la vue de dessus et le planificateur. Décision : l'appli fournit un profil distinct pour chacun des deux fauteuils.

| Paramètre | Magix II | WHILL C2 |
|---|---|---|
| Largeur | 58 cm, largeur de la base roulante [sourcé New Live] | 55,4 à 65,4 cm selon configuration [sourcé WHILL] |
| Longueur | 91 cm, palette repose-pieds repliée [sourcé New Live] | 98,5 cm [sourcé WHILL] |
| Rayon de giration | 52 cm minimum [sourcé New Live] | 76 cm [sourcé WHILL] |
| Position du centre de rotation dans la longueur | [à mesurer] | [à mesurer] |
| Hauteur et inclinaison du téléphone sur son support | [à mesurer] | [à mesurer] |
| Masque des parties du fauteuil vues par la caméra | [à mesurer] | [à mesurer] |

Le rayon de giration sourcé sert de repère. Le planificateur utilise par défaut un modèle qui autorise la rotation sur place, avec un rayon balayé égal à la distance entre le centre de rotation et le point le plus éloigné de l'emprise [cible, à vérifier en faisant tourner chaque fauteuil sur place].

### 3.5 Calibration du support (lot 0)

Procédure courte, faisable avec un accompagnateur :

1. Fauteuil contre un mur droit, face au mur, à une distance mesurée au mètre ruban.
2. L'appli estime le plan du sol et le mur, puis en déduit hauteur, inclinaison et décalage latéral du téléphone.
3. On avance de 1 m en ligne droite : l'appli compare la pose ARKit et vérifie que l'axe avant du fauteuil correspond à l'axe avant estimé.
4. On relève le masque d'auto-occlusion : à l'arrêt face à un espace dégagé, les pixels de profondeur qui tombent sur les jambes, les pieds, le repose-pieds ou les accoudoirs sont enregistrés comme masque.

Résultat stocké dans le profil, refait si le support bouge.

### 3.6 Simulateur et rejeu

- Le `DepthSimulator` existant est étendu : appartement synthétique (murs, porte, table, personne qui traverse), pose simulée, objets étiquetés.
- Un enregistrement réel (section 8) peut être rejoué dans le simulateur et dans `swift test`, ce qui permet de régler la grille et le planificateur sans iPhone.

---

## 4. Lot 1 — Vue de dessus cumulée

### 4.1 Fonctions

- Projection de chaque pixel de profondeur LiDAR en point 3D dans le repère monde, avec la pose ARKit et les paramètres internes de la caméra.
- Estimation du plan du sol : plan horizontal détecté par ARKit, consolidé par les faces classées « sol » du maillage quand le lot 2 l'active.
- Classement de chaque point : sol, obstacle (entre le sol et la hauteur utile), au-dessus (table haute, linteau), sous le sol (rupture, bonus).
- Grille d'occupation 2D cumulée : chaque cellule compte les observations « occupé » et « libre » (un rayon libre entre le téléphone et le point touché). Une cellule devient occupée ou libre par seuils, ce qui filtre le bruit.
- Mémoire hors champ : les cellules gardent leur état quand elles sortent du champ de la caméra. Les obstacles mobiles (personnes) s'effacent quand un rayon libre les traverse ensuite.
- Affichage : vue de dessus centrée sur le fauteuil, orientée dans le sens de marche ou nord de la carte, emprise du fauteuil à l'échelle, champ de vision courant, cellules inconnues en gris, libres en clair, occupées en foncé. Couleurs doublées par une texture pour le daltonisme.
- Le bandeau LIBRE / RALENTIR / STOP reste visible par-dessus.

### 4.2 Paramètres proposés

| Paramètre | Valeur | Statut |
|---|---|---|
| Taille de cellule | 5 cm | [cible], même résolution que slam_toolbox du proto 1 |
| Hauteur minimale d'un obstacle au-dessus du sol | 5 cm | [cible] |
| Hauteur maximale utile | hauteur du dossier ou de la tête, réglable | [cible], [à mesurer] sur le fauteuil |
| Portée utile du LiDAR | environ 5 m | [sourcé], portée annoncée par Apple selon sources secondaires |
| Rafraîchissement de la vue de dessus | 10 Hz | [cible] |
| Cadence de la chaîne sécurité | 20 Hz, inchangée | existant |

### 4.3 Comportement visible

- Un bouton « Vue de dessus » bascule entre caméra seule, vue de dessus seule, et partage d'écran caméra en haut / vue de dessus en bas.
- En roulant, les murs et meubles déjà vus restent dessinés derrière et sur les côtés.
- Un bouton « Effacer la vue » remet la grille à zéro.
- Un bouton « Enregistrer la carte » sauvegarde un instantané local, consultable ensuite dans « Mes cartes » (section 7 bis).

### 4.4 Critères d'acceptation

| Id | Critère | Mesure |
|---|---|---|
| L1-1 | Un mur vu puis sorti du champ reste affiché | Après un demi-tour sur place, le mur vu avant est toujours dessiné, sur 3 essais sur 3 |
| L1-2 | Le sol n'est pas un obstacle | Sur 2 m de sol dégagé devant le fauteuil, aucune cellule « occupée » dans l'emprise du couloir central, 3 essais |
| L1-3 | Échelle juste | Distance entre deux murs mesurée sur la vue de dessus à ±10 cm de la mesure au mètre ruban, sur 3 paires de murs [cible] |
| L1-4 | Emprise à l'échelle | L'emprise dessinée correspond au profil choisi (largeur et longueur du tableau 3.4) |
| L1-5 | Obstacle mobile effacé | Une chaise déplacée disparaît de son ancienne position après avoir été revue libre |
| L1-6 | Sécurité inchangée | Les 18 tests existants passent ; à l'écran, le bandeau réagit comme avant l'ajout |
| L1-7 | Fluidité | Vue de dessus à 10 Hz ou plus et chaîne sécurité à 20 Hz, relevé sur 5 min [cible] |
| L1-8 | Simulateur | La grille se construit en mode simulation et en rejeu, sans LiDAR |

---

## 5. Lot 2 — Reconnaissance visuelle

### 5.1 Fonctions

- **Classification du maillage ARKit** (`meshWithClassification`) : sol, mur, plafond, table, siège, porte, fenêtre, non classé [sourcé, liste Apple]. Sert à exclure le sol, à colorer murs et portes sur la vue de dessus, et à repérer les portes.
- **Personnes** : segmentation des personnes fournie par ARKit, ou détection de personnes de Vision. Choix au lot 2 selon le test de compatibilité 5.3.
- **Objets courants** : détecteur Core ML sous licence libre (section 5.4), classes utiles en intérieur : chaise, canapé, table, lit, plante, sac, valise, animal, porte si le modèle la connaît.
- **Distance** : médiane de la profondeur LiDAR dans la boîte détectée, en écartant les pixels peu fiables, même principe que le percentile du filtre actuel.
- **Report sur la vue de dessus** : chaque objet devient une étiquette posée à sa position au sol, avec sa distance (« chaise, 1,8 m »). Suivi simple entre images pour éviter le clignotement des étiquettes.
- Les objets détectés ne modifient pas l'état de sécurité. Une personne est dessinée comme obstacle dans la grille par sa profondeur, pas par son étiquette.

### 5.2 Comportement visible

- Étiquettes sur la caméra et sur la vue de dessus, activables séparément.
- Une liste courte « Autour de moi » lisible à voix haute par VoiceOver : les 3 objets les plus proches et leur distance.

### 5.3 Compatibilité ARKit à vérifier au début du lot

| Combinaison | Ce qu'on sait | Action |
|---|---|---|
| `sceneDepth` + `meshWithClassification` | Aucune exclusion documentée trouvée | Tester sur l'iPhone, relever la cadence |
| + segmentation des personnes | Apple indique que, si la reconstruction de scène est active, le maillage est ajusté selon les personnes détectées par la segmentation : les deux coexistent donc [sourcé] | Tester la cadence avec les trois |
| RoomPlan sur session partagée | Voir lot 3 | — |

### 5.4 Détecteur d'objets et licence

| Option | Licence | Décision |
|---|---|---|
| YOLOX (Megvii) | Apache 2.0 [sourcé] | **Retenu**. Converti en Core ML sur le Mac, fichier de licence joint. |
| RT-DETR | Apache 2.0 [sourcé] | Repli si YOLOX est trop lent ou trop peu précis |
| YOLOv3 Core ML publié par Apple | MIT indiqué sur la fiche Hugging Face [sourcé, secondaire] | Repli acceptable |
| Ultralytics YOLOv5 / YOLOv8 et dérivés | AGPL-3.0 [sourcé] | Non retenu. L'AGPL-3.0 est une licence libre copyleft ; on préfère Apache 2.0, plus permissive, pour une réutilisation plus simple |

**Livraison** : le modèle converti est intégré au binaire de l'appli, pas téléchargé. L'appli reste sans réseau et sans dépendance externe. Le script de conversion (exécuté sur le Mac) et la licence sont versés dans le dépôt ; les poids d'origine ne le sont que si leur taille reste raisonnable, sinon le script indique où les obtenir.

### 5.5 Critères d'acceptation

| Id | Critère | Mesure |
|---|---|---|
| L2-1 | Sol, murs et portes classés | Dans le salon, les murs et le sol sont majoritairement bien classés à l'œil, portes repérées sur 3 passages |
| L2-2 | Personne détectée | Une personne immobile à 1, 2 et 3 m est étiquetée « personne » dans au moins 9 cas sur 10 [cible] |
| L2-3 | Distance juste | Distance affichée à ±15 cm de la mesure au mètre ruban entre 0,5 et 3 m [cible] |
| L2-4 | Objets reportés | Chaise et table visibles dans la pièce apparaissent sur la vue de dessus à moins de 30 cm de leur position réelle [cible] |
| L2-5 | Cadence | Chaîne sécurité toujours à 20 Hz ; détection d'objets à 5 Hz ou plus [cible] |
| L2-6 | Licence | Fichier de licence du modèle présent ; le modèle retenu est sous licence Apache 2.0 |

---

## 6. Lot 3 — Carte 3D de l'appartement, lieux nommés, relocalisation

### 6.1 Fonctions

- **Mode cartographie** distinct du mode conduite : on parcourt l'appartement avec un accompagnateur, la grille, le maillage classé et la carte de localisation ARKit (`ARWorldMap`) se construisent ensemble.
- **Données 3D** : maillage classé simplifié, produit pour le visualiseur unique « Mes cartes » (section 7 bis), qui affiche le plan 2D et la vue 3D.
- **RoomPlan** (disponible depuis iOS 16, multi-pièces depuis iOS 17 [sourcé]) en option du mode cartographie, pour obtenir des murs, portes, fenêtres et meubles sous forme de volumes propres, exportables en USDZ.
- **Lieux nommés** : « cuisine », « fenêtre », « bureau ». Créés en touchant la carte, ou à la voix « ici c'est la cuisine » quand le fauteuil est sur place. Renommer et supprimer possibles.
- **Enregistrement local** de la carte : le format d'instantané du lot 1 est étendu avec `ARWorldMap` archivée, maillage simplifié, lieux et profil fauteuil. Les instantanés antérieurs restent lisibles (vue 2D).
- **Relocalisation** au lancement suivant : chargement de la carte comme `initialWorldMap`, attente de la fin de relocalisation, puis recalage. Si la relocalisation échoue, l'appli le dit et propose de repartir d'une carte neuve ou de réessayer depuis un lieu connu.
- Plusieurs cartes possibles (appartement, autre lieu), une seule active.

### 6.2 Points techniques vérifiés

- `ARWorldMap` s'archive et se recharge avec `NSKeyedArchiver` / `NSKeyedUnarchiver`, et se réutilise par `initialWorldMap` [sourcé Apple]. Elle contient l'état de cartographie et les ancres, pas le maillage ni notre grille : ceux-ci sont enregistrés à part, dans le même repère.
- La relocalisation n'a pas de délai maximal garanti et peut rester bloquée si la pièce a changé, si la lumière est très différente ou si l'on démarre ailleurs [sourcé, sources secondaires]. D'où un délai d'abandon [cible : 20 s] et un message clair.
- RoomPlan peut utiliser une `ARSession` fournie par l'appli (`RoomCaptureSession(arSession:)`, depuis iOS 17) [sourcé Apple]. Mais un développeur rapporte que `sceneDepth` disparaît des images quand RoomPlan démarre, et revient si l'on relance une configuration avec `sceneDepth` après le démarrage de RoomPlan [sourcé, forum Apple, non confirmé par Apple]. **Décision** : RoomPlan seulement en mode cartographie, jamais pendant la conduite ; le contournement est testé au lot 3.

### 6.3 Comportement visible

- Écran « Mes cartes » : bibliothèque unique du visualiseur (section 7 bis), créée au lot 1 ; le lot 3 y ajoute la création en mode cartographie et le choix de la carte active pour la relocalisation.
- Pendant la cartographie : indicateur de qualité de la carte ARKit avant l'enregistrement.
- Au lancement : « Recherche de ma position… », puis « Position retrouvée » ou « Position non retrouvée ».
- Les lieux nommés apparaissent sur la vue de dessus et dans une liste à gros boutons.

### 6.4 Critères d'acceptation

| Id | Critère | Mesure |
|---|---|---|
| L3-1 | Carte complète | Toutes les pièces de l'appartement visitées apparaissent sur le plan |
| L3-2 | Persistance | Après fermeture complète de l'appli et relance, la carte et les lieux sont toujours là |
| L3-3 | Relocalisation | Départ depuis 3 endroits différents de l'appartement, lumière de jour : position retrouvée en moins de 20 s dans au moins 2 cas sur 3 [cible] |
| L3-4 | Précision après recalage | Un lieu nommé s'affiche à moins de 30 cm de sa position réelle après relocalisation [cible] |
| L3-5 | Échec propre | Lumière éteinte ou départ hors carte : message « Position non retrouvée », aucune position fausse affichée comme sûre |
| L3-6 | Vie privée | Fichiers de carte dans le dossier de l'appli, exclus de la sauvegarde iCloud, rien dans le dépôt |

---

## 7. Lot 4 — Chemin proposé et visualisé

### 7.1 Fonctions

- **Destination** : toucher un point de la vue de dessus, toucher un lieu nommé dans la liste, ou dire « va à la cuisine ».
- **Planification** : A* sur la grille gonflée des obstacles. Le gonflement vaut la moitié de la largeur du fauteuil plus une marge latérale [cible : 10 cm de chaque côté]. Le modèle de mouvement autorise la rotation sur place (section 3.4) et pénalise les virages serrés.
- **Contrôle de passage** : un chemin n'est proposé que si la largeur libre reste supérieure à la largeur du fauteuil plus les marges sur toute sa longueur.
- **Affichage** : tracé au sol en réalité augmentée devant le fauteuil, et tracé sur la vue de dessus, avec la destination et la distance restante.
- **Recalcul dynamique** : si un obstacle nouveau coupe le chemin (personne, chaise déplacée), le chemin est recalculé ; si aucun chemin n'existe, « Pas de passage » est affiché et annoncé.
- **Destination inconnue ou non cartographiée** : refus explicite, pas de chemin inventé à travers l'inconnu. Option : autoriser un chemin vers une zone visible non encore cartographiée, marqué « zone non explorée ».
- Le chemin est une proposition. Le fauteuil suit le joystick de Sébastien. Le bandeau de sécurité garde la priorité d'affichage.

### 7.2 Voix

- Commandes courtes à vocabulaire fermé : « va à … », « arrête le guidage », « où est … », « efface la vue ».
- Reconnaissance sur l'appareil uniquement. iOS 17 : `SFSpeechRecognizer` avec reconnaissance locale exigée, si le français est disponible hors ligne sur l'appareil [à vérifier]. iOS 26 et suivants : `SpeechAnalyzer` / `SpeechTranscriber`, disponibilité du français [à vérifier].
- Réponses parlées par la synthèse vocale d'iOS, en français.
- Tout ce qui se fait à la voix se fait aussi par gros boutons.

### 7.3 Critères d'acceptation

| Id | Critère | Mesure |
|---|---|---|
| L4-1 | Chemin valide | Sur 5 destinations dans l'appartement, chaque chemin reste à au moins la marge latérale des obstacles |
| L4-2 | Passage étroit refusé | Vers une pièce dont la porte est plus étroite que le fauteuil + marges, l'appli répond « Pas de passage » |
| L4-3 | Recalcul | Une chaise posée sur le chemin fait apparaître un nouveau chemin ou « Pas de passage » en moins de 2 s [cible] |
| L4-4 | Affichage RA | Le tracé au sol reste aligné sur le sol pendant un trajet de 3 m, sans saut visible |
| L4-5 | Voix | « va à la cuisine » lance le même chemin que le bouton « cuisine », en mode avion |
| L4-6 | Sécurité inchangée | Un obstacle à moins de 0,80 m affiche STOP même si un chemin est affiché |

---

## 7 bis. Visualiseur de cartes sur iPhone

Écran dédié à la consultation des cartes enregistrées, distinct de la vue de conduite en direct. Il utilise l’unique écran « Mes cartes » et les mêmes données `Magix2World` : pas de second stockage ni de second écran 3D.

### 7 bis.1 Livraison progressive

| Lot | Fonctions livrées dans le visualiseur |
|---|---|
| 1 | Bibliothèque locale ; sauvegarde d'un instantané 2D (grille et trajectoire) ; vue 2D avec déplacement et zoom ; calques grille et trajectoires ; mesure de distance et de largeur de passage ; boutons accessibles et voix |
| 2 | Calques classes (projection 2D du maillage classé) et objets |
| 3 | Vue 3D orbitale, bascule 2D/3D, plafond masqué, coupe en hauteur ; calque lieux ; même bibliothèque pour les instantanés et les cartes complètes |
| 4 | Calque chemins ; aperçu d'un chemin entre deux points de la carte, avec le planificateur du lot 4 |

Chaque calque n'apparaît dans le menu que lorsque le lot correspondant est livré et que la carte contient ces données. Une carte enregistrée à un lot antérieur reste consultable.

### 7 bis.2 Fonctions et comportement visible

- **Bibliothèque** : accessible depuis l'écran d'accueil, même si l'accès à la caméra est refusé, et depuis la vue de conduite après arrêt du fauteuil. Liste : nom, date, profil fauteuil, type (2D ou 3D), taille. Ouvrir, renommer, supprimer (avec confirmation), choisir la carte active à partir du lot 3.
- **Caméra éteinte** : à l'ouverture du visualiseur, la session de conduite enregistre l'instantané si l'utilisateur l'a demandé, puis s'arrête. La session ARKit est mise en pause et la caméra libérée. Le visualiseur n'a pas besoin de relocalisation.
- **Retour à la conduite** : action explicite « Conduire ». La session ARKit redémarre ; à partir du lot 3, elle se relocalise sur la carte active. Avant le lot 3, une nouvelle session de conduite démarre sur une grille neuve, sans effacer les instantanés.
- **Vue 2D** : vue de dessus fixe, avec échelle métrique. Glisser pour déplacer, pincer pour zoomer, double toucher pour cadrer toute la carte. Les mêmes actions existent en gros boutons.
- **Vue 3D** : rotation orbitale autour d'un centre, zoom et déplacement du centre. Un bouton « 2D » / « 3D » bascule en conservant le centre et les calques actifs. Le plafond (faces classées « plafond ») est masqué par défaut et peut être réaffiché. Les volumes RoomPlan, s'ils existent, s'affichent dans le calque classes, sans créer une seconde vue.
- **Coupe en hauteur** : boutons « Plus haut », « Plus bas » et « Pleine hauteur », et curseur. Seule la géométrie située sous la hauteur choisie est affichée. Plage : du sol au point le plus haut de la carte ; pas de 10 cm [cible].
- **Calques** activables séparément, avec légende :
  - grille d'occupation ;
  - classes du maillage (et volumes RoomPlan éventuels) ;
  - objets reconnus ;
  - lieux nommés ;
  - trajectoires parcourues ;
  - chemins proposés.
- **Trajectoires** : suite de poses sous-échantillonnée, sans images caméra, enregistrée avec la carte dès le lot 1. Indépendante de l'enregistrement ROS 2, qui reste optionnel.
- **Mesure de distance** : toucher deux points, ou placer un viseur au centre avec les flèches puis « Poser un point ». Affichage de la distance horizontale dans le plan du sol ; en 3D, affichage aussi de la différence de hauteur.
- **Largeur de passage** : poser un point au milieu d'un passage et choisir l'axe du passage (ou tracer une ligne entre deux murs). L'appli mesure la distance entre les premiers obstacles de part et d'autre, sur la grille. Elle compare le résultat à la largeur du profil choisi (Magix II ou WHILL C2) plus 10 cm de marge de chaque côté. Si la ligne atteint une cellule inconnue avant un obstacle, le résultat est « mesure incertaine ». La valeur est indicative et porte la date de la carte.
- **Chemins (lot 4)** : choisir un départ et une arrivée parmi les lieux nommés ou des points ; le même `Magix2Planning` calcule un aperçu. Le chemin peut être enregistré avec la carte. Rien n'est envoyé au fauteuil, et le retour en conduite recalcule le chemin depuis la position réelle.

### 7 bis.3 Contrôles accessibles

- Gros boutons d'au moins 60 pt [cible] : zoom +, zoom −, quatre flèches de déplacement, rotation gauche / droite en 3D, « Recadrer », 2D / 3D, calques, mesurer, retour.
- Commandes vocales locales dès le lot 1, réutilisées ensuite : « ouvre mes cartes », « ouvre la carte … », « zoome », « dézoome », « vers la gauche », « vue 3D », « vue 2D », « affiche les objets », « cache les trajectoires », « mesure », « centre sur la cuisine ». Les réponses (mesures comprises) sont lues à voix haute.
- Micro coupé par défaut dans le visualiseur ; il est activé par le bouton « Voix » ou par un raccourci Contrôle de sélection, et coupé à la fermeture.
- Compatibilité avec les exigences de la section 11.

### 7 bis.4 Technologie de rendu

| Vue | Choix | Raison |
|---|---|---|
| 2D | SwiftUI `Canvas`, grille dessinée comme une image mise à l'échelle, calques vectoriels par-dessus | Fourni par iOS, suffisant pour une grille fixe, disponible sur la cible iOS 17 |
| 3D | RealityKit `ARView` en mode `.nonAR`, maillage converti en `MeshResource`, caméra virtuelle orbitale pilotée par l'appli | `ARView` et son mode `.nonAR` existent depuis iOS 13 [sourcé] ; ce mode n'a pas besoin de la caméra [sourcé] |

Écartés : `RealityView`, disponible seulement depuis iOS 18 [sourcé] ; SceneKit `SCNView`, parce qu'Apple a annoncé la dépréciation progressive de SceneKit en 2025 [sourcé]. La vue caméra actuelle `ARSCNView` reste inchangée. Coupe en hauteur : génération d'un maillage d'affichage découpé dans `Magix2World`, sans modifier la carte enregistrée ; le calcul est fait par blocs pour limiter le coût.

### 7 bis.5 Critères d'acceptation

| Id | Lot | Critère | Mesure |
|---|---|---|---|
| V-1 | 1 | Consultation hors conduite | Après fermeture complète de l'appli, en mode avion, la carte enregistrée s'ouvre depuis « Mes cartes » ; elle s'ouvre aussi si l'accès caméra est refusé |
| V-2 | 1 | Caméra éteinte | Aucun indicateur caméra iOS pendant la consultation ; le journal de session ne reçoit aucune image caméra ni profondeur |
| V-3 | 1 | Déplacement et zoom | Glisser, pincer, flèches et boutons zoom déplacent et agrandissent la carte ; « Recadrer » remet toute la carte à l'écran, en portrait et en paysage, sans débordement |
| V-4 | 1 | Calques | Chaque calque disponible s'affiche et se masque indépendamment, sans déplacer les autres |
| V-5 | 1 | Mesures | Sur 3 distances et 3 passages réels, écart ≤ 10 cm avec le mètre ruban [cible] ; la comparaison donne le bon fauteuil pour les deux profils ; une zone inconnue donne « mesure incertaine » |
| V-6 | 1 | Accessibilité | Toutes les actions de consultation se font sans glisser ni pincer, uniquement avec les boutons ; les commandes vocales de la section 7 bis.3 fonctionnent en mode avion, 9 commandes réussies sur 10 [cible] |
| V-7 | 3 | Vue 3D | Orbite complète de 360°, plafond masqué à l'ouverture et réaffichable ; la bascule 2D/3D conserve le centre et les calques |
| V-8 | 3 | Coupe | Avec une coupe à 1 m, la hauteur de la géométrie affichée ne dépasse pas 1 m ; « Pleine hauteur » rétablit tout ; le fichier enregistré est inchangé |
| V-9 | 3 | Performance | Carte complète de l'appartement ouverte en moins de 3 s [cible] ; rotation 3D à 30 images/s ou plus pendant la manipulation [cible] ; mémoire libérée après fermeture |
| V-10 | 4 | Chemins | Un chemin enregistré s'affiche au même endroit en 2D et en 3D ; un aperçu entre deux lieux est identique à celui que calcule le planificateur pour les mêmes points |
| V-11 | 1, 3, 4 | Lecture seule et vie privée | Consulter, masquer un calque ou mesurer ne modifie pas la carte ; supprimer une carte efface aussi ses trajectoires et chemins ; aucun fichier n'entre dans le dépôt |
| V-12 | 1, 3 | Retour à la conduite | « Conduire » relance la caméra et le filtre de sécurité ; la carte consultée n'est jamais utilisée comme image de profondeur |

---

## 8. ROS 2 : enregistrement et pont optionnel

ROS 2 ne tourne pas sur iPhone. Le lien avec ROS 2 Jazzy passe par des enregistrements.

### 8.1 Enregistrement de trajets (socle, livré avec le lot 3)

- Format : dossier de session contenant un manifeste JSON (version, appareil, profil fauteuil, calibration, date) et des fichiers de données : profondeur et confiance, images caméra sous-échantillonnées, poses ARKit, état de suivi, maillage, détections, décision du filtre, lieux.
- Export : partage local par câble ou AirDrop vers le Mac, jamais par un service en ligne.
- Sur le Mac : un convertisseur (Python, licence libre) transforme la session en sac ROS 2 au format MCAP, format par défaut de rosbag2 dans Jazzy [sourcé].
- Topics proposés, alignés sur les conventions du proto 1 :

| Topic | Type ROS 2 | Contenu |
|---|---|---|
| `/iphone/depth/image` | `sensor_msgs/Image` | Profondeur LiDAR |
| `/iphone/depth/camera_info` | `sensor_msgs/CameraInfo` | Paramètres internes |
| `/iphone/color/image` | `sensor_msgs/Image` | Image caméra |
| `/iphone/imu` | `sensor_msgs/Imu` | Mouvement, si exporté |
| `/tf` | `tf2_msgs/TFMessage` | `map` → `odom` → `base_link` → `iphone_link` |
| `/iphone/detections` | `vision_msgs/Detection3DArray` | Objets et personnes |
| `/magix2/safety_state` | message simple ou `diagnostic_msgs` | LIBRE / RALENTIR / STOP |
| `/map` | `nav_msgs/OccupancyGrid` | Grille de la vue de dessus |

- Usage : rejouer un trajet dans RViz, construire une carte, tester Nav2 avec l'emprise du fauteuil, comparer le chemin Nav2 et le chemin de l'iPhone.

### 8.2 Pont en direct (bonus)

Diffusion locale des mêmes données vers le Mac sur le réseau domestique, en lecture seule côté robot. Utile pour observer en direct, pas nécessaire au socle. Aucune donnée ne sort du réseau local.

### 8.3 Critères d'acceptation

| Id | Critère | Mesure |
|---|---|---|
| R-1 | Rejeu | Une session de 2 min s'ouvre avec `ros2 bag play` sous Jazzy et s'affiche dans RViz |
| R-2 | Temps | Les horodatages sont croissants et cohérents entre profondeur, pose et détections |
| R-3 | Nav2 | Nav2 calcule un chemin sur la grille exportée avec l'emprise du profil fauteuil |

---

## 9. Capteurs de l'iPhone

| Capteur | Usage | Décision |
|---|---|---|
| LiDAR (profondeur de scène) | Grille, distances, sol, ruptures de sol | Retenu, socle |
| Caméra arrière | Suivi ARKit, reconnaissance, RA | Retenu, socle |
| Centrale inertielle (via ARKit) | Pose, gravité, orientation | Retenu, socle |
| Micros | Commandes vocales | Retenu, lot 4 |
| Haut-parleur | Annonces vocales | Retenu |
| Moteur haptique | Alertes, guidage (bonus) | Retenu |
| État thermique et niveau de batterie (système) | Modes dégradés | Retenu |
| Caméra avant | Voit Sébastien, pas la route ; utile seulement pour un contacteur visuel | Écarté du socle, bonus accessibilité à étudier |
| GPS | Imprécis en intérieur, donnée de localisation sensible | Écarté |
| Boussole | Perturbée en intérieur par le métal et les moteurs | Écartée |
| Baromètre | Sert à l'altitude, pas aux seuils de quelques centimètres | Écarté |
| Bluetooth, Ultra Wideband | Demanderaient des balises à poser dans l'appartement | Écartés du socle |
| Réseau Wi-Fi | Seulement pour le pont bonus, en local | Écarté du socle |

---

## 10. Sécurité et modes dégradés

Règle générale : en cas de doute, l'appli le dit, fige ce qui n'est plus fiable, et le bandeau de sécurité reste affiché. La chaîne de sécurité continue de fonctionner sur la profondeur instantanée même quand la carte ou le suivi sont dégradés, tant que la profondeur est disponible.

| Situation | Détection | Comportement |
|---|---|---|
| Perte ou baisse du suivi ARKit | État de suivi limité : initialisation, peu de détails visuels, mouvement trop rapide, relocalisation [sourcé Apple] | La grille cesse d'accumuler (pas de points mal placés), la vue de dessus est grisée avec « Suivi perdu », chemin masqué, filtre 3 couloirs toujours actif |
| Faible lumière | Suivi limité pour manque de détails, profondeur peu fiable | Message « Lumière insuffisante », reconnaissance ralentie ou suspendue |
| Vitres et miroirs | Non détectables de façon fiable : le LiDAR peut traverser une vitre, voir ce qui est derrière, ou renvoyer un reflet [sourcé, littérature LiDAR] | Les surfaces classées « fenêtre » par le maillage sont marquées « vitre, prudence » ; jamais considérées comme libres ; limite affichée dans l'aide |
| Chauffe | État thermique sérieux ou critique | Baisse de cadence de la reconnaissance puis de la vue de dessus, message, chaîne sécurité conservée en dernier |
| Batterie faible ou mode économie d'énergie | Niveau de batterie, mode économie | Même réduction progressive, proposition de brancher l'iPhone |
| Parties du fauteuil dans le champ | Masque d'auto-occlusion calibré (3.5) | Pixels du masque ignorés par la grille et la reconnaissance ; le filtre actuel garde sa bande analysée réglable |
| Profondeur absente | Aucune image de profondeur reçue depuis un délai | STOP affiché, comme aujourd'hui quand le couloir central n'a pas de distance fiable |
| Carte non retrouvée | Relocalisation au-delà du délai | Mode « sans carte » : vue de dessus de la session seulement, lieux indisponibles |
| Application en arrière-plan ou interrompue | Cycle de vie iOS | À la reprise, relocalisation ; rien n'est affiché comme sûr avant |

Consultation : le visualiseur n'est pas une aide à la conduite. Il affiche en permanence « Carte enregistrée le … — consultation », et n'affiche pas d'état LIBRE. Dans ce mode, un fichier illisible ou trop récent produit un message d'erreur sans démarrer la caméra.

Essais toujours avec un accompagnateur, comme pour le banc actuel.

---

## 11. Accessibilité

L’utilisateur peut avoir une motricité des mains réduite. L'appli doit être utilisable sans geste fin.

- Boutons d'au moins 60 pt de côté [cible], peu nombreux sur l'écran principal : vue, destination, effacer, réglages.
- Liste de destinations à gros boutons plutôt que toucher précis sur la carte.
- Commandes vocales pour toutes les actions du visualiseur dès le lot 1, puis du lot 4 et des lieux nommés.
- VoiceOver : libellés complets, annonce des changements d'état de sécurité et du résultat de relocalisation.
- Compatibilité Contrôle de sélection et Contrôle vocal d'iOS, vérifiée à chaque lot.
- Aucune action importante derrière un appui long, un glissement ou un pincement seul.
- Textes grands, contrastes forts, information jamais portée par la couleur seule.
- Bonus : contacteur externe compatible Contrôle de sélection, suivi du regard si iOS le propose sur l'appareil [à vérifier].

---

## 12. Vie privée

- La carte du domicile, les lieux nommés et les enregistrements restent sur l'iPhone, dans le dossier de l'appli.
- Exclusion de la sauvegarde iCloud pour ces fichiers.
- Aucun envoi réseau dans le socle. Le pont bonus reste sur le réseau local.
- Rien de tout cela n'entre dans le dépôt Git : ajout de règles d'exclusion (`*.worldmap`, `*.usdz`, dossiers de cartes et de sessions, enregistrements).
- Export vers le Mac seulement par action explicite, par câble ou AirDrop.
- Suppression complète des cartes depuis « Mes cartes », y compris les instantanés 2D du lot 1, les trajectoires, les chemins enregistrés et les miniatures.
- Les images caméra ne sont enregistrées que si l'enregistrement de trajet est activé.

---

## 13. Interface future vers la passerelle R-Net (décrite, non implémentée)

Pour ne pas fermer la suite, les modules produisent dès maintenant des sorties neutres, sans aucun émetteur :

| Sortie | Contenu | Usage futur possible |
|---|---|---|
| `SafetyDecision` (existant) | LIBRE / RALENTIR / STOP, facteur de vitesse | Entrée d'un superviseur |
| `GuidanceHint` | Direction conseillée (gauche, tout droit, droite), distance restante, écart au chemin | Affichage, puis aide à la conduite supervisée |
| `Intent` | Aller à un lieu nommé, aller à un point, annuler, stop | Même vocabulaire que `magix2_msgs/Intent` du proto 1 |

Règles pour plus tard, hors de cette spec : le joystick garde la priorité, toute aide passe par la passerelle en écoute seule d'abord, arrêt matériel obligatoire, présence de l'utilisateur.

---

## 14. Planning par lots, effort relatif

Effort en points relatifs, le lot 0 valant 1. Pas de dates : elles dépendent du temps disponible pour les essais sur fauteuil.

Le visualiseur n'est pas un lot séparé : il est intégré aux lots existants. L'effort ajouté est indiqué entre parenthèses et inclus dans le total de chaque ligne.

| Lot | Contenu | Effort relatif | Dépend de | Essai avec Sébastien |
|---|---|---|---|---|
| 0 | Modules, deux profils fauteuil, calibration, journal | 1 | — | Calibration du support |
| 1 | Vue de dessus cumulée ; visualiseur : bibliothèque, 2D, trajectoires, mesures, boutons et voix | 4,5 (+1,5) | 0 | Parcours d'une pièce, puis consultation de la carte caméra éteinte |
| 2 | Reconnaissance ; calques classes et objets | 3,25 (+0,25) | 1 | Objets et personnes de l'appartement |
| 3 | Carte 3D, lieux, relocalisation ; visualiseur 3D, plafond, coupe, lieux | 5,25 (+1,25) | 1 (2 pour les classes et objets du visualiseur) | Cartographie avec accompagnateur, puis visite 3D |
| R | Enregistrement et conversion ROS 2 | 2 | 1 | Copie sur le Mac |
| 4 | Chemin et visualisation ; calque chemins et aperçu dans le visualiseur | 4,5 (+0,5) | 2, 3 | Trajets entre lieux nommés |
| Bonus | Trous, passages étroits, guidage vocal et haptique, pont direct | 3 | 4 | Selon choix |

Ordre : 0 → 1 → 2 → 3 + R → 4 → bonus. Le lot 2 peut avancer en parallèle du lot 3 après le lot 1.

---

## 15. Décisions structurantes

1. **Profils fauteuil.** L'appli a un profil pour le Magix II (58 cm de large, 52 cm de giration) et un profil pour le WHILL C2 (55,4 à 65,4 cm de large, 76 cm de giration). Chaque profil a sa propre calibration du support.
2. **Version minimale d'iOS.** iOS 17 minimum. Les fonctions plus récentes (reconnaissance vocale iOS 26, modèle de langage embarqué iOS 26/27) sont optionnelles et activées seulement si l'iPhone les offre.
3. **Carte 3D.** Maillage classé ARKit + grille comme socle ; RoomPlan en option du mode cartographie, jamais pendant la conduite, après test du partage de session.

---

## 16. Risques

| Risque | Effet | Parade |
|---|---|---|
| Dérive de la pose ARKit sur un long parcours | Carte déformée, lieux décalés | Relocalisation sur la carte enregistrée, contrôle de cohérence avec les murs |
| Relocalisation qui échoue | Lieux indisponibles | Message clair, mode sans carte, redémarrage depuis un lieu connu |
| Vitres, miroirs, surfaces noires ou brillantes | Obstacles manqués ou fantômes | Marquage « prudence », jamais « libre » par défaut |
| Trous et escaliers descendants mal vus par un LiDAR orienté vers l'avant | Danger non signalé | Bonus seulement, pas de promesse ; ceinture ToF prévue pour la phase fauteuil |
| Charge de calcul et chauffe | Ralentissements, baisse de cadence | Cadences séparées, réduction progressive, mesure à chaque lot |
| Autonomie de l'iPhone | Sessions courtes | Support alimenté, mesure d'autonomie à chaque lot |
| Changements locaux non poussés | Conflits ou perte | Régler avant le lot 0 |
| RoomPlan qui coupe la profondeur | Sécurité dégradée si utilisé en conduite | RoomPlan en cartographie seulement |
| Licence d'un modèle | Contraintes de redistribution ou de réutilisation | YOLOX Apache 2.0, vérification de la licence avant intégration |
| Reconnaissance vocale française hors ligne | Commandes vocales indisponibles | Vérifier sur l'appareil ; gros boutons toujours disponibles |
| Faux sentiment de sécurité | L'utilisateur se fie au chemin | Mention « aide à la conduite », bandeau sécurité prioritaire, essais accompagnés |
| Carte consultée périmée ou confondue avec le direct | Sébastien se fie à une ancienne mesure de passage | Mention permanente « carte enregistrée » datée, mesures présentées comme indicatives, recalcul au retour en conduite |
| Mémoire et stockage du visualiseur | Ouverture lente ou arrêt de l'appli sur un grand maillage | Maillage simplifié découpé en blocs, libération à la fermeture, affichage de la taille dans la bibliothèque |
| Changement de format entre les lots | Instantanés 2D du lot 1 illisibles au lot 3 | Format versionné dès le lot 1, champs ajoutés comme optionnels, test de lecture des anciennes versions |
| Caméra encore active dans le visualiseur | Consommation et vie privée | Arrêt de la session ARKit avant l'ouverture, test V-2 |

---

## 17. Bonus, après le socle

- **Trous et escaliers descendants** : repérer une rupture du sol (absence de retour du sol au-delà d'une distance, points sous le plan du sol). Fiabilité limitée avec un téléphone orienté vers l'avant ; à évaluer, sans critère bloquant.
- **Passages trop étroits** : signalement automatique en conduite des passages trop étroits, avec la même mesure de largeur libre que le visualiseur, comparée à la largeur du fauteuil + marges ; portes signalées.
- **Guidage vocal et haptique** : « tourne légèrement à gauche », vibration côté à suivre.
- **Pont ROS 2 en direct** (8.2).
- **Demandes libres en langage naturel** : le modèle embarqué Foundation Models (iOS 26 et suivants ; sur iOS 27, l'iPhone 17 Pro Max exécute la variante « Core Advanced » [sourcé, source secondaire citant Apple]) peut traduire « emmène-moi près de la fenêtre » en intention. Jamais dans la chaîne de sécurité.

---

## Sources

- Dépôt `sebastiensaintluc-hash/magix2-pilotage`, `main` `78196f6` : `ios/Magix2LidarTest/README.md`, `Sources/Magix2Safety`, `LidarSessionController.swift`, `project.yml`, `docs/SPEC-PROTO1.md`, `docs/DECISIONS.md`.
- Apple, ARKit `frameSemantics` : segmentation des personnes et ajustement du maillage. https://developer.apple.com/documentation/arkit/arconfiguration/framesemantics-swift.property
- Apple, `ARMeshClassification` : plafond, porte, sol, non classé, siège, table, mur, fenêtre. https://developer.apple.com/documentation/arkit/armeshclassification
- Apple, `ARWorldMap`. https://developer.apple.com/documentation/arkit/arworldmap
- Apple, RoomPlan `RoomCaptureSession.arSession`. https://developer.apple.com/documentation/roomplan/roomcapturesession/arsession
- Forum Apple, RoomPlan sur session partagée et `sceneDepth`. https://developer.apple.com/forums/thread/763400
- Apple, RoomPlan `StructureBuilder` / `CapturedStructure` (multi-pièces). https://developer.apple.com/documentation/roomplan/structurebuilder
- Apple, suivi de session. https://developer.apple.com/documentation/arkit/managing-session-life-cycle-and-tracking-quality
- Foundation Models selon les appareils sur iOS 27. https://www.ideaxecution.com/apple-foundation-models-which-device-runs-which-model/ et https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models
- Apple, guide WWDC26 iOS (Foundation Models multimodal, Core AI). https://developer.apple.com/wwdc26/guides/ios/
- YOLOX, licence Apache 2.0. https://github.com/Megvii-BaseDetection/YOLOX
- New Live, dimensions Magix II. https://newlive.fr/fr/equipements-et-option-magix-ii/
- WHILL, brochure Model C2. https://whill.inc/product-literature/au/model-c2-brochure.pdf
- Portée LiDAR d'environ 5 m. https://www.zdnet.com/article/8-really-cool-ways-i-use-lidar-on-my-iphone-and-ipad-and-you-can-too/
- MCAP par défaut dans rosbag2. https://foxglove.dev/blog/mcap-as-the-ros2-default-bag-format
- Apple, RealityKit `ARView` (iOS 13+) et mode `.nonAR` (iOS 13+). https://developer.apple.com/documentation/realitykit/arview et https://developer.apple.com/documentation/realitykit/arview/cameramode-swift.enum/nonar
- Apple, `RealityView` (iOS 18+). https://developer.apple.com/documentation/realitykit/realityview
- Apple, dépréciation progressive de SceneKit. https://developer.apple.com/documentation/realitykit/bringing-your-scenekit-projects-to-realitykit
