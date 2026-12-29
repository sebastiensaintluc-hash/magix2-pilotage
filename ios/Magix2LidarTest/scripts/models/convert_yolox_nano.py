#!/usr/bin/env python3
"""Convertit YOLOX-Nano (Apache 2.0) en Core ML pour Magix2.

Entrée : image RGB 416×416. Le wrapper inverse les canaux vers le BGR attendu par YOLOX.
Sortie : tenseur `detections` de forme [1, 3549, 85] = cx, cy, w, h, objectness, 80 scores COCO.
"""

from __future__ import annotations

import sys
from pathlib import Path

import coremltools as ct
import torch
from torch import nn

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "YOLOX"))

from yolox.exp import get_exp  # noqa: E402
from yolox.models.network_blocks import SiLU  # noqa: E402
from yolox.utils import replace_module  # noqa: E402


class RGBWrapper(nn.Module):
    def __init__(self, model: nn.Module) -> None:
        super().__init__()
        self.model = model

    def forward(self, image: torch.Tensor) -> torch.Tensor:
        bgr = image[:, [2, 1, 0], :, :]
        return self.model(bgr)


def main() -> None:
    exp = get_exp(None, "yolox-nano")
    exp.test_size = (416, 416)
    model = exp.get_model()
    ckpt = torch.load(ROOT / "yolox_nano.pth", map_location="cpu")
    model.load_state_dict(ckpt["model"])
    model.eval()
    model = replace_module(model, nn.SiLU, SiLU)
    model.head.decode_in_inference = True
    wrapped = RGBWrapper(model).eval()

    dummy = torch.zeros(1, 3, 416, 416)
    traced = torch.jit.trace(wrapped, dummy)
    mlmodel = ct.convert(
        traced,
        inputs=[
            ct.ImageType(
                name="image",
                shape=(1, 3, 416, 416),
                scale=1.0,
                color_layout=ct.colorlayout.RGB,
            )
        ],
        outputs=[ct.TensorType(name="detections")],
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS17,
        compute_precision=ct.precision.FLOAT16,
    )
    mlmodel.author = "Megvii YOLOX, conversion Magix2"
    mlmodel.license = "Apache-2.0"
    mlmodel.short_description = (
        "YOLOX-Nano COCO, entrée RGB 416x416, sortie detections [1,3549,85]"
    )
    mlmodel.version = "0.1.1rc0"
    out_path = ROOT / "YOLOXNano.mlpackage"
    mlmodel.save(str(out_path))
    print("écrit", out_path)
    loaded = ct.models.MLModel(str(out_path))
    spec = loaded.get_spec()
    print("inputs", [i.name for i in spec.description.input])
    print("outputs", [o.name for o in spec.description.output])


if __name__ == "__main__":
    main()
