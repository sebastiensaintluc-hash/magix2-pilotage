# Détecteur d’objets YOLOX-Nano

- Réseau : YOLOX-Nano, Megvii, poids officiels `yolox_nano.pth` (release 0.1.1rc0).
- Licence : **Apache License 2.0**, texte dans `LICENSE-YOLOX.txt`. Vérifiée sur le dépôt [Megvii-BaseDetection/YOLOX](https://github.com/Megvii-BaseDetection/YOLOX) le 29 décembre 2026.
- Conversion : `scripts/models/convert_yolox_nano.py` (PyTorch → Core ML, iOS 17, entrée RGB 416×416, sortie `detections` `[1, 3549, 85]`).
- Le fichier converti est versionné (`YOLOXNano.mlpackage`, environ 1,9 Mo) pour qu’un `git pull` suffise. Les poids PyTorch d’origine ne sont pas dans le dépôt.
- Classes retenues en intérieur : personne, chaise, canapé, table, lit, plante, sac, valise, animal. Les portes viennent du maillage ARKit quand il est disponible.

YOLOX a été retenu comme dans la spec. La variante Nano est utilisée parce qu’elle tient dans le dépôt et tourne sur l’appareil sans réseau. Ultralytics YOLOv5/v8 (AGPL-3.0) n’est pas utilisé.
