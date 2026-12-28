#!/usr/bin/env python3
"""Prévisualisation locale de l'UI Magix2 (même page iPhone + flux WebSocket simulé).

Usage :
  python3 scripts/preview_server.py
  python3 scripts/preview_server.py --port 8080
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import math
import socket
import struct
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
INDEX = ROOT / "web" / "index.html"
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

CSV_HEADER = "t_ms,id_hex,ext,rtr,dlc,data_hex,kind,detail\n"


def i8(raw: int) -> int:
    return raw - 256 if raw >= 128 else raw


def decode(frame: dict) -> dict:
    fid = frame["id"]
    data = frame["data"]
    ext = frame["ext"]
    out = {
        "kind": "inconnu",
        "detail": f"DLC={len(data)}",
        "known": False,
        "joy_x": 0,
        "joy_y": 0,
        "speed": None,
        "battery": None,
        "profile": None,
        "label": f"Etendu 0x{fid:08X}" if ext else f"Standard 0x{fid:03X}",
    }
    if not ext:
        if fid == 0x00E:
            out.update(kind="heartbeat", known=True, label="Heartbeat serie",
                       detail="serie " + "".join(f"{b:02X}" for b in data[:4]))
        elif fid == 0x051 and len(data) >= 3:
            profile = data[2] - 0x40 if data[2] >= 0x40 else data[2]
            out.update(kind="profil", known=True, label="Select profil", profile=profile,
                       detail=f"profil {profile}")
        return out
    if (fid & 0xFFFFF0FF) == 0x02000000 and len(data) >= 2:
        x, y = i8(data[0]), i8(data[1])
        out.update(kind="joystick", known=True, label="Joystick CJSM2", joy_x=x, joy_y=y,
                   detail=f"X={x} Y={y} slot {(fid >> 8) & 0xF}")
    elif (fid & 0xFFFFF0FF) == 0x0A040000 and data:
        out.update(kind="vitesse", known=True, label="Niveau vitesse", speed=data[0],
                   detail=f"{data[0]} %")
    elif (fid & 0xFFFFF0FF) == 0x1C0C0000 and data:
        out.update(kind="batterie", known=True, label="Batterie", battery=data[0],
                   detail=f"{data[0]} %")
    elif (fid & 0xFFFFF0F0) == 0x0C040000:
        on = (fid & 0x0F) == 0
        out.update(kind="klaxon", known=True, label="Klaxon ON" if on else "Klaxon OFF",
                   detail="slot 1")
    elif fid == 0x03C30F0F:
        out.update(kind="heartbeat", known=True, label="Heartbeat JSM", detail="periodique")
    return out


def csv_id(frame: dict) -> str:
    return f"{frame['id']:08X}" if frame["ext"] else f"{frame['id']:03X}"


def csv_payload(frame: dict) -> str:
    return "".join(f"{b:02X}" for b in frame["data"])


class Simulator:
    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.t0 = time.monotonic()
        self.recording = True
        self.frames: list[dict] = []
        self.ids: dict[tuple[int, bool], dict] = {}
        self.live = {
            "joy": {"x": 0, "y": 0},
            "profile": None,
            "speed": None,
            "battery": None,
            "button": None,
        }
        self.total = 0
        self.fps = 0
        self._window = 0
        self._window_t = time.monotonic()
        self.battery = 92
        self.speed = 50
        self.profile = 1
        self.horn_on = False
        self.next = {
            "joy": 0.0,
            "hb": 0.0,
            "jsm": 0.02,
            "batt": 0.2,
            "speed": 0.4,
            "profile": 0.6,
            "horn": 3.5,
            "unknown": 1.5,
        }

    def now_ms(self) -> int:
        return int((time.monotonic() - self.t0) * 1000)

    def elapsed(self) -> float:
        return time.monotonic() - self.t0

    def emit(self, fid: int, ext: bool, data: list[int]) -> None:
        frame = {"t_ms": self.now_ms(), "id": fid, "ext": ext, "data": data}
        decoded = decode(frame)
        self.total += 1
        self._window += 1
        key = (fid, ext)
        slot = self.ids.get(key)
        if slot is None:
            self.ids[key] = {
                "id": csv_id(frame),
                "ext": 1 if ext else 0,
                "n": 1,
                "first": frame["t_ms"],
                "last": frame["t_ms"],
                "data": " ".join(f"{b:02X}" for b in data),
            }
        else:
            slot["n"] += 1
            slot["last"] = frame["t_ms"]
            slot["data"] = " ".join(f"{b:02X}" for b in data)
        if decoded["kind"] == "joystick":
            self.live["joy"] = {"x": decoded["joy_x"], "y": decoded["joy_y"]}
        elif decoded["kind"] == "vitesse":
            self.live["speed"] = decoded["speed"]
        elif decoded["kind"] == "batterie":
            self.live["battery"] = decoded["battery"]
        elif decoded["kind"] == "profil":
            self.live["profile"] = decoded["profile"]
            self.live["button"] = decoded["label"]
        elif decoded["kind"] == "klaxon":
            self.live["button"] = decoded["label"]
        if self.recording:
            self.frames.append({**frame, "decoded": decoded})
            if len(self.frames) > 8192:
                self.frames = self.frames[-8192:]

    def tick(self) -> None:
        t = self.elapsed()
        with self.lock:
            guard = 0
            while t >= self.next["joy"] and guard < 40:
                x = int(round(78 * math.sin(t * 0.85)))
                y = int(round(72 * math.sin(t * 0.55 + 0.7)))
                self.emit(0x02000100, True, [x & 0xFF, y & 0xFF])
                self.next["joy"] += 0.010
                guard += 1
            if t - self.next["joy"] > 0.05:
                self.next["joy"] = t + 0.010
            while t >= self.next["hb"]:
                self.emit(0x00E, False, [0x08, 0x90, 0x1C, 0x8A, 0, 0, 0, 0])
                self.next["hb"] += 0.050
            while t >= self.next["jsm"]:
                self.emit(0x03C30F0F, True, [0] * 8)
                self.next["jsm"] += 0.100
            if t >= self.next["batt"]:
                if self.battery > 40 and int(t) % 20 == 0 and int(t) != 0:
                    self.battery -= 1
                self.emit(0x1C0C0100, True, [self.battery])
                self.next["batt"] += 1.0
            if t >= self.next["speed"]:
                steps = [25, 50, 75, 100, 75, 50]
                self.speed = steps[int(t / 4) % 6]
                self.emit(0x0A040100, True, [self.speed])
                self.next["speed"] += 4.0
            if t >= self.next["profile"]:
                self.profile = 1 + (int(t / 7) % 3)
                self.emit(0x051, False, [0x00, 0x40, 0x40 + self.profile, 0x00])
                self.next["profile"] += 7.0
            if t >= self.next["horn"]:
                self.horn_on = not self.horn_on
                self.emit(0x0C040100 if self.horn_on else 0x0C040101, True, [])
                self.next["horn"] += 0.35 if self.horn_on else 4.65
            if t >= self.next["unknown"]:
                self.emit(0x1ABCDE01, True, [0xA5, 0x5A, self.total & 0xFF])
                self.next["unknown"] += 2.0
            now = time.monotonic()
            if now - self._window_t >= 1.0:
                self.fps = int(self._window / (now - self._window_t))
                self._window = 0
                self._window_t = now

    def snapshot(self) -> dict:
        with self.lock:
            ids = []
            for slot in self.ids.values():
                period = 0
                if slot["n"] >= 2:
                    period = (slot["last"] - slot["first"]) // (slot["n"] - 1)
                ids.append({
                    "id": slot["id"],
                    "ext": slot["ext"],
                    "n": slot["n"],
                    "period_ms": period,
                    "data": slot["data"],
                })
            recent = self.frames[-12:]
            lines = []
            for fr in recent:
                d = fr["decoded"]
                lines.append({
                    "line": f"{fr['t_ms']} {csv_id(fr)} {csv_payload(fr)} {d['kind']} {d['detail']}"
                })
            return {
                "badge": "ÉCOUTE SEULE (TX désactivé)",
                "tx": False,
                "listen_only": True,
                "simulator": True,
                "fps": self.fps,
                "total": self.total,
                "log_count": len(self.frames),
                "recording": self.recording,
                "twai": "simulateur local",
                "joy": dict(self.live["joy"]),
                "profile": self.live["profile"],
                "speed": self.live["speed"],
                "battery": self.live["battery"],
                "button": self.live["button"],
                "ids": ids,
                "frames": lines,
            }

    def csv_text(self) -> str:
        with self.lock:
            rows = [CSV_HEADER]
            for fr in self.frames:
                d = fr["decoded"]
                rows.append(
                    f"{fr['t_ms']},{csv_id(fr)},{1 if fr['ext'] else 0},0,{len(fr['data'])},"
                    f"{csv_payload(fr)},{d['kind']},{d['detail']}\n"
                )
            return "".join(rows)

    def start(self) -> None:
        with self.lock:
            self.recording = True

    def pause(self) -> None:
        with self.lock:
            self.recording = False

    def clear(self) -> None:
        with self.lock:
            self.frames.clear()
            self.ids.clear()
            self.live = {
                "joy": {"x": 0, "y": 0},
                "profile": None,
                "speed": None,
                "battery": None,
                "button": None,
            }


SIM = Simulator()
CLIENTS: list[socket.socket] = []
CLIENTS_LOCK = threading.Lock()


def lan_ip() -> str:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("8.8.8.8", 80))
        return sock.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        sock.close()


def ws_accept(key: str) -> str:
    digest = hashlib.sha1((key + WS_GUID).encode("ascii")).digest()
    return base64.b64encode(digest).decode("ascii")


def ws_send(sock: socket.socket, payload: str) -> None:
    data = payload.encode("utf-8")
    header = bytearray([0x81])
    n = len(data)
    if n < 126:
        header.append(n)
    elif n < 65536:
        header.append(126)
        header.extend(struct.pack("!H", n))
    else:
        header.append(127)
        header.extend(struct.pack("!Q", n))
    sock.sendall(header + data)


def ws_loop(sock: socket.socket) -> None:
    sock.settimeout(0.2)
    try:
        while True:
            try:
                chunk = sock.recv(1024)
                if not chunk:
                    break
                if chunk[0] & 0x0F == 0x8:
                    break
            except socket.timeout:
                pass
            except OSError:
                break
    finally:
        with CLIENTS_LOCK:
            if sock in CLIENTS:
                CLIENTS.remove(sock)
        try:
            sock.close()
        except OSError:
            pass


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt: str, *args) -> None:
        print("[http]", fmt % args)

    def _send(self, code: int, body: bytes, content_type: str, extra: dict | None = None) -> None:
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        if extra:
            for k, v in extra.items():
                self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        path = urlparse(self.path).path
        if path in ("/", "/index.html"):
            self._send(200, INDEX.read_bytes(), "text/html; charset=utf-8")
            return
        if path == "/api/state":
            self._send(200, json.dumps(SIM.snapshot()).encode("utf-8"), "application/json")
            return
        if path == "/api/log.csv":
            body = SIM.csv_text().encode("utf-8")
            self._send(200, body, "text/csv; charset=utf-8",
                       {"Content-Disposition": "attachment; filename=magix2-rnet.csv"})
            return
        if path == "/ws" and "websocket" not in self.headers.get("Upgrade", "").lower():
            self._send(426, b"Upgrade Required", "text/plain")
            return
        if path == "/ws" and "websocket" in self.headers.get("Upgrade", "").lower():
            key = self.headers.get("Sec-WebSocket-Key")
            if not key:
                self._send(400, b"missing key", "text/plain")
                return
            accept = ws_accept(key)
            self.send_response(101, "Switching Protocols")
            self.send_header("Upgrade", "websocket")
            self.send_header("Connection", "Upgrade")
            self.send_header("Sec-WebSocket-Accept", accept)
            self.end_headers()
            sock = self.connection
            with CLIENTS_LOCK:
                CLIENTS.append(sock)
            ws_loop(sock)
            return
        self._send(404, b"not found", "text/plain")

    def do_POST(self) -> None:  # noqa: N802
        path = urlparse(self.path).path
        if path == "/api/start":
            SIM.start()
            self._send(200, b'{"ok":true,"recording":true}', "application/json")
            return
        if path == "/api/pause":
            SIM.pause()
            self._send(200, b'{"ok":true,"recording":false}', "application/json")
            return
        if path == "/api/clear":
            SIM.clear()
            self._send(200, b'{"ok":true}', "application/json")
            return
        self._send(404, b"not found", "text/plain")


def pump() -> None:
    while True:
        SIM.tick()
        snap = json.dumps(SIM.snapshot())
        with CLIENTS_LOCK:
            dead = []
            for sock in CLIENTS:
                try:
                    ws_send(sock, snap)
                except OSError:
                    dead.append(sock)
            for sock in dead:
                if sock in CLIENTS:
                    CLIENTS.remove(sock)
        time.sleep(0.08)


def main() -> None:
    parser = argparse.ArgumentParser(description="Prévisualisation UI Magix2 R-Net")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    if not INDEX.is_file():
        raise SystemExit(f"Page introuvable : {INDEX}")

    threading.Thread(target=pump, daemon=True).start()
    httpd = ThreadingHTTPServer((args.host, args.port), Handler)
    ip = lan_ip()
    print("Magix2 — prévisualisation locale (simulateur, aucune carte requise)")
    print(f"  Ordinateur : http://127.0.0.1:{args.port}")
    print(f"  iPhone     : http://{ip}:{args.port}  (même Wi-Fi que cet ordinateur)")
    print("  Arrêt      : Ctrl+C")
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nArrêt.")
        httpd.server_close()


if __name__ == "__main__":
    main()
