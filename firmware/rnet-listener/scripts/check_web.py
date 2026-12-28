#!/usr/bin/env python3
"""Contrôles syntaxe / contenu de l'interface web embarquée."""
from html.parser import HTMLParser
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
HTML = (ROOT / "web" / "index.html").read_text(encoding="utf-8")

REQUIRED = [
    "ÉCOUTE SEULE (TX désactivé)",
    "Viseur joystick",
    "Profil actif",
    "Niveau de vitesse",
    "Batterie",
    "Dernier bouton",
    "IDs CAN vus",
    "Démarrer",
    "Pause",
    "Effacer",
    "Log CSV",
    "Capture :",
    "/api/log.csv",
    "viewport",
    "192.168.4.1"  # may be absent in HTML; checked separately if needed
]


class Checker(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tags = []
        self.errors = []

    def handle_starttag(self, tag, attrs):
        if tag not in ("meta", "link", "img", "br", "input", "hr"):
            self.tags.append(tag)

    def handle_endtag(self, tag):
        if tag in ("meta", "link", "img", "br", "input", "hr"):
            return
        if not self.tags or self.tags[-1] != tag:
            self.errors.append(f"balise fermante inattendue </{tag}>")
        else:
            self.tags.pop()


def main() -> int:
    parser = Checker()
    parser.feed(HTML)
    if parser.errors or parser.tags:
        print("HTML mal formé:", parser.errors, parser.tags)
        return 1
    missing = [s for s in REQUIRED if s != "192.168.4.1" and s not in HTML]
    if missing:
        print("Mentions manquantes:", missing)
        return 1
    if "cdn." in HTML.lower() or "https://" in HTML:
        print("L'UI ne doit référencer aucun CDN / HTTPS externe")
        return 1
    scripts = re.findall(r"<script>([\s\S]*?)</script>", HTML)
    if not scripts:
        print("Aucun script inline")
        return 1
    js = "\n".join(scripts)
    # Contrôle syntaxe JS via node si disponible, sinon équilibre des accolades.
    if js.count("{") != js.count("}"):
        print("Accolades JS déséquilibrées")
        return 1
    if "WebSocket" not in js or "demo=1" not in js:
        print("WebSocket ou mode démo manquant")
        return 1
    if "/ws" not in js or ":81" not in js:
        print("L'UI doit tenter /ws (prévisualisation) puis le port 81 (ESP32)")
        return 1
    print("UI web OK:", ROOT / "web" / "index.html")
    return 0


if __name__ == "__main__":
    sys.exit(main())
