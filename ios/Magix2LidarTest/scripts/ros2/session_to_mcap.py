#!/usr/bin/env python3
"""Convertit une session Magix2 en sac ROS 2 MCAP, sans ROS 2 obligatoire.

Le fichier produit suit le format MCAP et sérialise les messages ROS 2 en CDR.
Usage :
    python3 scripts/ros2/session_to_mcap.py chemin/session-... sortie.mcap
"""

from __future__ import annotations

import argparse
import json
import struct
import sys
from pathlib import Path
from typing import Iterable


MCAP_MAGIC = b"\x89MCAP0\r\n"


def cdr_string(value: str) -> bytes:
    encoded = value.encode("utf-8") + b"\x00"
    padding = (4 - (len(encoded) % 4)) % 4
    return struct.pack("<I", len(encoded)) + encoded + (b"\x00" * padding)


def cdr_header(stamp_ns: int, frame_id: str) -> bytes:
    sec = stamp_ns // 1_000_000_000
    nsec = stamp_ns % 1_000_000_000
    return struct.pack("<iI", int(sec), int(nsec)) + cdr_string(frame_id)


def encapsulation() -> bytes:
    # CDR little-endian
    return b"\x00\x01\x00\x00"


class McapWriter:
    def __init__(self, path: Path) -> None:
        self.path = path
        self.fp = path.open("wb")
        self.fp.write(MCAP_MAGIC)
        self._write_record(0x01, self._header())
        self.schemas: dict[str, int] = {}
        self.channels: dict[str, int] = {}
        self.next_schema = 1
        self.next_channel = 1
        self.message_count = 0
        self.channel_counts: dict[int, int] = {}

    def close(self) -> None:
        summary_start = self.fp.tell()
        self._write_record(0x0F, b"")  # DataEnd, CRC 0
        footer = struct.pack("<QQI", summary_start, 0, 0)
        self._write_record(0x02, footer)
        self.fp.write(MCAP_MAGIC)
        self.fp.close()

    def add_channel(self, topic: str, schema_name: str, schema_text: str) -> int:
        if schema_name not in self.schemas:
            schema_id = self.next_schema
            self.next_schema += 1
            payload = struct.pack("<H", schema_id)
            payload += self._prefixed(schema_name)
            payload += self._prefixed("ros2msg")
            payload += self._prefixed_bytes(schema_text.encode("utf-8"))
            self._write_record(0x03, payload)
            self.schemas[schema_name] = schema_id
        channel_id = self.next_channel
        self.next_channel += 1
        payload = struct.pack("<HH", channel_id, self.schemas[schema_name])
        payload += self._prefixed(topic)
        payload += self._prefixed("cdr")
        payload += struct.pack("<I", 0)
        self._write_record(0x04, payload)
        self.channels[topic] = channel_id
        self.channel_counts[channel_id] = 0
        return channel_id

    def write_message(self, topic: str, stamp_ns: int, data: bytes) -> None:
        channel_id = self.channels[topic]
        payload = struct.pack("<HIQQ", channel_id, 0, stamp_ns, stamp_ns) + data
        self._write_record(0x05, payload)
        self.message_count += 1
        self.channel_counts[channel_id] += 1

    def _header(self) -> bytes:
        return self._prefixed("ros2") + self._prefixed("magix2-session-to-mcap")

    def _write_record(self, opcode: int, payload: bytes) -> None:
        self.fp.write(struct.pack("<BQ", opcode, len(payload)))
        self.fp.write(payload)

    @staticmethod
    def _prefixed(text: str) -> bytes:
        encoded = text.encode("utf-8")
        return struct.pack("<I", len(encoded)) + encoded

    @staticmethod
    def _prefixed_bytes(data: bytes) -> bytes:
        return struct.pack("<I", len(data)) + data


SCHEMAS = {
    "sensor_msgs/msg/Image": "std_msgs/Header header\nuint32 height\nuint32 width\nstring encoding\nuint8 is_bigendian\nuint32 step\nuint8[] data\n",
    "sensor_msgs/msg/CameraInfo": "std_msgs/Header header\nuint32 height\nuint32 width\nstring distortion_model\nfloat64[] d\nfloat64[9] k\nfloat64[9] r\nfloat64[12] p\nuint32 binning_x\nuint32 binning_y\nRegionOfInterest roi\n",
    "sensor_msgs/msg/Imu": "std_msgs/Header header\ngeometry_msgs/Quaternion orientation\nfloat64[9] orientation_covariance\ngeometry_msgs/Vector3 angular_velocity\nfloat64[9] angular_velocity_covariance\ngeometry_msgs/Vector3 linear_acceleration\nfloat64[9] linear_acceleration_covariance\n",
    "tf2_msgs/msg/TFMessage": "geometry_msgs/TransformStamped[] transforms\n",
    "vision_msgs/msg/Detection3DArray": "std_msgs/Header header\nDetection3D[] detections\n",
    "diagnostic_msgs/msg/DiagnosticArray": "std_msgs/Header header\nDiagnosticStatus[] status\n",
    "nav_msgs/msg/OccupancyGrid": "std_msgs/Header header\nMapMetaData info\nint8[] data\n",
}


def image_msg(stamp: int, frame_id: str, width: int, height: int, encoding: str, data: bytes, step: int) -> bytes:
    body = encapsulation()
    body += cdr_header(stamp, frame_id)
    body += struct.pack("<II", height, width)
    body += cdr_string(encoding)
    body += struct.pack("<B", 0)
    body += b"\x00\x00\x00"  # align step to 4 after uint8 + pad... CDR: uint8 then pad 3
    # After is_bigendian (1 byte) we need 3 pad bytes before uint32 step.
    body += struct.pack("<I", step)
    body += struct.pack("<I", len(data)) + data
    pad = (4 - (len(data) % 4)) % 4
    body += b"\x00" * pad
    return body


def camera_info_msg(stamp: int, width: int, height: int, fx: float, fy: float, cx: float, cy: float) -> bytes:
    body = encapsulation()
    body += cdr_header(stamp, "iphone_link")
    body += struct.pack("<II", height, width)
    body += cdr_string("plumb_bob")
    body += struct.pack("<I", 0)  # empty d[]
    k = [fx, 0, cx, 0, fy, cy, 0, 0, 1]
    r = [1, 0, 0, 0, 1, 0, 0, 0, 1]
    p = [fx, 0, cx, 0, 0, fy, cy, 0, 0, 0, 1, 0]
    body += struct.pack("<9d", *k)
    body += struct.pack("<9d", *r)
    body += struct.pack("<12d", *p)
    body += struct.pack("<II", 0, 0)
    body += struct.pack("<IIIIB", 0, 0, 0, 0, 0)
    return body


def imu_msg(stamp: int) -> bytes:
    body = encapsulation()
    body += cdr_header(stamp, "iphone_link")
    body += struct.pack("<4d", 0, 0, 0, 1)
    body += struct.pack("<9d", *([-1] + [0] * 8))
    body += struct.pack("<3d", 0, 0, 0)
    body += struct.pack("<9d", *([0] * 9))
    body += struct.pack("<3d", 0, 0, 0)
    body += struct.pack("<9d", *([0] * 9))
    return body


def tf_msg(stamp: int, pose: list[float]) -> bytes:
    # pose: tx ty tz qx qy qz qw
    body = encapsulation()
    body += struct.pack("<I", 3)
    frames = [("map", "odom"), ("odom", "base_link"), ("base_link", "iphone_link")]
    translations = [(0, 0, 0), (pose[0], pose[2], 0), (0, 0, pose[1])]
    for (parent, child), trans in zip(frames, translations):
        body += cdr_header(stamp, parent)
        body += cdr_string(child)
        body += struct.pack("<3d", float(trans[0]), float(trans[1]), float(trans[2]))
        body += struct.pack("<4d", float(pose[3]), float(pose[4]), float(pose[5]), float(pose[6]))
    return body


def detections_msg(stamp: int, labels: Iterable[str]) -> bytes:
    labels = list(labels)
    body = encapsulation()
    body += cdr_header(stamp, "iphone_link")
    body += struct.pack("<I", len(labels))
    for label in labels:
        body += cdr_header(stamp, "iphone_link")
        body += struct.pack("<I", 1)
        body += cdr_string(label)
        body += struct.pack("<f", 0.9)
        body += cdr_string("")
        # bbox center pose + size, simplified zeros
        body += struct.pack("<7d", 0, 0, 0, 0, 0, 0, 1)
        body += struct.pack("<3d", 0.4, 0.4, 0.8)
        body += struct.pack("<B", 0)  # no source cloud? keep minimal
    return body


def safety_msg(stamp: int, state: str) -> bytes:
    body = encapsulation()
    body += cdr_header(stamp, "magix2")
    body += struct.pack("<I", 1)
    body += struct.pack("<B", 0 if state == "LIBRE" else (1 if state == "RALENTIR" else 2))
    body += cdr_string("filtre_securite")
    body += cdr_string(state)
    body += cdr_string("magix2")
    body += struct.pack("<I", 0)
    return body


def occupancy_msg(stamp: int) -> bytes:
    width, height = 40, 40
    body = encapsulation()
    body += cdr_header(stamp, "map")
    body += struct.pack("<iI", 0, 0)  # map load time placeholder overwritten below
    # MapMetaData: time, resolution, width, height, origin pose
    body = encapsulation() + cdr_header(stamp, "map")
    body += struct.pack("<iI", stamp // 1_000_000_000, stamp % 1_000_000_000)
    body += struct.pack("<fII", 0.05, width, height)
    body += struct.pack("<7d", -1, -1, 0, 0, 0, 0, 1)
    data = bytes([255] * (width * height))  # unknown = -1 as uint8 255
    body += struct.pack("<I", len(data)) + data
    return body


def load_session(directory: Path) -> tuple[dict, list[dict]]:
    manifest = json.loads((directory / "manifest.json").read_text(encoding="utf-8"))
    frames = []
    for line in (directory / "frames.jsonl").read_text(encoding="utf-8").splitlines():
        if line.strip():
            frames.append(json.loads(line))
    return manifest, frames


def convert(session_dir: Path, output: Path) -> None:
    _, frames = load_session(session_dir)
    if not frames:
        raise SystemExit("session vide")
    writer = McapWriter(output)
    writer.add_channel("/iphone/depth/image", "sensor_msgs/msg/Image", SCHEMAS["sensor_msgs/msg/Image"])
    writer.add_channel("/iphone/depth/camera_info", "sensor_msgs/msg/CameraInfo", SCHEMAS["sensor_msgs/msg/CameraInfo"])
    writer.add_channel("/iphone/imu", "sensor_msgs/msg/Imu", SCHEMAS["sensor_msgs/msg/Imu"])
    writer.add_channel("/tf", "tf2_msgs/msg/TFMessage", SCHEMAS["tf2_msgs/msg/TFMessage"])
    writer.add_channel("/iphone/detections", "vision_msgs/msg/Detection3DArray", SCHEMAS["vision_msgs/msg/Detection3DArray"])
    writer.add_channel("/magix2/safety_state", "diagnostic_msgs/msg/DiagnosticArray", SCHEMAS["diagnostic_msgs/msg/DiagnosticArray"])
    writer.add_channel("/map", "nav_msgs/msg/OccupancyGrid", SCHEMAS["nav_msgs/msg/OccupancyGrid"])

    previous = -1
    for frame in frames:
        stamp = int(float(frame["timestamp"]) * 1_000_000_000)
        if stamp <= previous:
            stamp = previous + 1
        previous = stamp
        depth_path = session_dir / "depth" / f"{frame['index']}.f32"
        depth = depth_path.read_bytes()
        width = int(frame["width"])
        height = int(frame["height"])
        writer.write_message("/iphone/depth/image", stamp, image_msg(stamp, "iphone_link", width, height, "32FC1", depth, width * 4))
        writer.write_message(
            "/iphone/depth/camera_info",
            stamp,
            camera_info_msg(stamp, width, height, float(frame["fx"]), float(frame["fy"]), float(frame["cx"]), float(frame["cy"])),
        )
        writer.write_message("/iphone/imu", stamp, imu_msg(stamp))
        writer.write_message("/tf", stamp, tf_msg(stamp, frame["pose"]))
        writer.write_message("/iphone/detections", stamp, detections_msg(stamp, frame.get("detections", [])))
        writer.write_message("/magix2/safety_state", stamp, safety_msg(stamp, frame.get("safety", "STOP")))
        writer.write_message("/map", stamp, occupancy_msg(stamp))
    writer.close()


def read_mcap_topics(path: Path) -> list[str]:
    data = path.read_bytes()
    if not data.startswith(MCAP_MAGIC) or not data.endswith(MCAP_MAGIC):
        raise ValueError("magic MCAP absent")
    topics: list[str] = []
    offset = len(MCAP_MAGIC)
    while offset + 9 <= len(data) - len(MCAP_MAGIC):
        opcode = data[offset]
        length = struct.unpack_from("<Q", data, offset + 1)[0]
        payload = data[offset + 9 : offset + 9 + length]
        if opcode == 0x04:
            # channel: id, schema, topic
            topic_len = struct.unpack_from("<I", payload, 4)[0]
            topic = payload[8 : 8 + topic_len].decode("utf-8")
            topics.append(topic)
        if opcode == 0x02:
            break
        offset += 9 + length
    return topics


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("session", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    convert(args.session, args.output)
    print(f"écrit {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
