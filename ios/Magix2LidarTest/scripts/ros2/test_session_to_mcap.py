#!/usr/bin/env python3
"""Teste le convertisseur MCAP sans ROS 2."""

from __future__ import annotations

import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import session_to_mcap as conv  # noqa: E402


def write_fake_session(root: Path) -> Path:
    session = root / "session-test"
    (session / "depth").mkdir(parents=True)
    (session / "confidence").mkdir()
    manifest = {
        "formatVersion": 1,
        "device": "simulateur",
        "profile": "Magix II",
        "startedAt": "2026-12-29T00:00:00Z",
        "notes": "synthese",
    }
    (session / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    lines = []
    for index, stamp in enumerate((0.0, 0.1, 0.25)):
        width, height = 4, 4
        depths = struct.pack("<" + "f" * (width * height), *([1.5] * (width * height)))
        (session / "depth" / f"{index}.f32").write_bytes(depths)
        record = {
            "index": index,
            "timestamp": stamp,
            "pose": [0, 1, 0, 0, 0, 0, 1],
            "wheelchair": [0, 0, 0, 0, 0, 0, 1],
            "tracking": "normal",
            "safety": "LIBRE",
            "fx": 160,
            "fy": 160,
            "cx": 2,
            "cy": 2,
            "width": width,
            "height": height,
            "detections": ["chaise, 1.8 m"],
        }
        lines.append(json.dumps(record))
    (session / "frames.jsonl").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return session


class ConverterTests(unittest.TestCase):
    def test_mcap_contains_expected_topics_and_magic(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            session = write_fake_session(root)
            output = root / "out.mcap"
            conv.convert(session, output)
            data = output.read_bytes()
            self.assertTrue(data.startswith(conv.MCAP_MAGIC))
            self.assertTrue(data.endswith(conv.MCAP_MAGIC))
            topics = conv.read_mcap_topics(output)
            for topic in (
                "/iphone/depth/image",
                "/iphone/depth/camera_info",
                "/tf",
                "/iphone/detections",
                "/magix2/safety_state",
                "/map",
            ):
                self.assertIn(topic, topics)

    def test_timestamps_are_strictly_increasing_in_source(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            session = write_fake_session(Path(tmp))
            _, frames = conv.load_session(session)
            stamps = [frame["timestamp"] for frame in frames]
            self.assertEqual(stamps, sorted(stamps))
            self.assertEqual(len(stamps), len(set(stamps)))


if __name__ == "__main__":
    unittest.main()
