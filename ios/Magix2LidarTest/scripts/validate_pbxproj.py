#!/usr/bin/env python3
"""Valide la syntaxe OpenStep et l'intégrité typée d'un project.pbxproj Xcode."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Any


ID_RE = re.compile(r"^[A-Fa-f0-9]{24}$")
BUILD_PHASE_ISAS = {
    "PBXSourcesBuildPhase",
    "PBXFrameworksBuildPhase",
    "PBXResourcesBuildPhase",
    "PBXCopyFilesBuildPhase",
    "PBXShellScriptBuildPhase",
    "PBXHeadersBuildPhase",
    "PBXRezBuildPhase",
}
GROUP_CHILD_ISAS = {"PBXFileReference", "PBXGroup", "PBXVariantGroup", "XCVersionGroup"}
FILE_SYSTEM_SYNCHRONIZED = {"PBXFileSystemSynchronizedRootGroup"}


class ParseError(Exception):
    pass


class OpenStepParser:
    """Parseur récursif du format plist OpenStep utilisé par Xcode."""

    def __init__(self, text: str) -> None:
        self.text = text
        self.i = 0
        self.n = len(text)
        self.duplicate_keys: list[tuple[str, str]] = []

    def parse(self) -> Any:
        self._skip()
        value = self._parse_value()
        self._skip()
        if self.i != self.n:
            raise ParseError(f"contenu résiduel à l'offset {self.i}: {self.text[self.i:self.i + 40]!r}")
        return value

    def _peek(self) -> str:
        return self.text[self.i] if self.i < self.n else ""

    def _skip(self) -> None:
        while self.i < self.n:
            ch = self.text[self.i]
            if ch in " \t\r\n":
                self.i += 1
                continue
            if self.text.startswith("//", self.i):
                nl = self.text.find("\n", self.i)
                self.i = self.n if nl < 0 else nl + 1
                continue
            if self.text.startswith("/*", self.i):
                end = self.text.find("*/", self.i + 2)
                if end < 0:
                    raise ParseError(f"commentaire /* non fermé à l'offset {self.i}")
                self.i = end + 2
                continue
            break

    def _parse_value(self) -> Any:
        self._skip()
        ch = self._peek()
        if ch == "{":
            return self._parse_dict()
        if ch == "(":
            return self._parse_array()
        if ch == '"':
            return self._parse_quoted()
        if ch == "":
            raise ParseError("fin de fichier inattendue")
        return self._parse_unquoted()

    def _parse_dict(self) -> dict[str, Any]:
        if self._peek() != "{":
            raise ParseError(f"dictionnaire attendu à l'offset {self.i}")
        self.i += 1
        result: dict[str, Any] = {}
        while True:
            self._skip()
            if self._peek() == "}":
                self.i += 1
                return result
            if self._peek() == "":
                raise ParseError("dictionnaire non fermé")
            key = self._parse_value()
            if not isinstance(key, str):
                raise ParseError(f"clé de dictionnaire invalide: {key!r}")
            self._skip()
            if self._peek() != "=":
                raise ParseError(f"'=' attendu après la clé {key!r} à l'offset {self.i}")
            self.i += 1
            value = self._parse_value()
            self._skip()
            if self._peek() != ";":
                raise ParseError(f"';' attendu après la valeur de {key!r} à l'offset {self.i}")
            self.i += 1
            if key in result:
                self.duplicate_keys.append((key, "dict"))
            result[key] = value

    def _parse_array(self) -> list[Any]:
        if self._peek() != "(":
            raise ParseError(f"tableau attendu à l'offset {self.i}")
        self.i += 1
        result: list[Any] = []
        while True:
            self._skip()
            if self._peek() == ")":
                self.i += 1
                return result
            if self._peek() == "":
                raise ParseError("tableau non fermé")
            result.append(self._parse_value())
            self._skip()
            if self._peek() == ",":
                self.i += 1
                continue
            if self._peek() == ")":
                self.i += 1
                return result
            raise ParseError(f"',' ou ')' attendu dans un tableau à l'offset {self.i}")

    def _parse_quoted(self) -> str:
        if self._peek() != '"':
            raise ParseError(f"chaîne attendue à l'offset {self.i}")
        self.i += 1
        chars: list[str] = []
        while self.i < self.n:
            ch = self.text[self.i]
            self.i += 1
            if ch == '"':
                return "".join(chars)
            if ch == "\\":
                if self.i >= self.n:
                    raise ParseError("séquence d'échappement incomplète")
                esc = self.text[self.i]
                self.i += 1
                mapping = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}
                chars.append(mapping.get(esc, esc))
                continue
            chars.append(ch)
        raise ParseError("chaîne non fermée")

    def _parse_unquoted(self) -> str:
        start = self.i
        while self.i < self.n:
            ch = self.text[self.i]
            if ch in " \t\r\n=;{}(),\"":
                break
            if self.text.startswith("//", self.i) or self.text.startswith("/*", self.i):
                break
            self.i += 1
        if self.i == start:
            raise ParseError(f"jeton inattendu {self._peek()!r} à l'offset {self.i}")
        return self.text[start:self.i]


def collect_object_ids_from_source(text: str) -> list[str]:
    """Repère les IDs d'objets même si le parseur de dict écrase les doublons."""
    ids: list[str] = []
    in_objects = False
    depth = 0
    i = 0
    n = len(text)
    while i < n:
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            continue
        if text.startswith("//", i):
            nl = text.find("\n", i)
            i = n if nl < 0 else nl + 1
            continue
        if text[i] == '"':
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if not in_objects:
            if text.startswith("objects", i) and (i == 0 or not text[i - 1].isalnum()):
                j = i + len("objects")
                while j < n and text[j] in " \t\r\n":
                    j += 1
                if j < n and text[j] == "=":
                    in_objects = True
                    i = j + 1
                    continue
            i += 1
            continue
        ch = text[i]
        if ch == "{":
            depth += 1
            i += 1
            continue
        if ch == "}":
            depth -= 1
            i += 1
            if depth <= 0:
                break
            continue
        if depth == 1:
            m = re.match(r"[A-Fa-f0-9]{24}", text[i:])
            if m:
                ids.append(m.group(0).upper())
                i += 24
                continue
        i += 1
    return ids


class Validator:
    def __init__(self, pbxproj: Path) -> None:
        self.pbxproj = pbxproj
        self.project_dir = pbxproj.parent.parent
        self.errors: list[str] = []
        self.objects: dict[str, dict[str, Any]] = {}
        self.root: dict[str, Any] = {}

    def error(self, message: str) -> None:
        self.errors.append(message)

    def isa(self, obj_id: str) -> str | None:
        obj = self.objects.get(obj_id)
        if not isinstance(obj, dict):
            return None
        value = obj.get("isa")
        return value if isinstance(value, str) else None

    def require_id(self, obj_id: Any, expected: set[str] | str, context: str) -> dict[str, Any] | None:
        if not isinstance(obj_id, str) or not ID_RE.match(obj_id):
            self.error(f"{context}: identifiant invalide {obj_id!r}")
            return None
        key = obj_id.upper()
        obj = self.objects.get(key)
        if obj is None:
            self.error(f"{context}: référence inconnue {obj_id}")
            return None
        actual = obj.get("isa")
        allowed = {expected} if isinstance(expected, str) else expected
        if actual not in allowed:
            self.error(
                f"{context}: {obj_id} est un {actual}, types attendus: {', '.join(sorted(allowed))}"
            )
            return None
        return obj

    def resolve_file_path(self, file_obj: dict[str, Any], parent_dir: Path) -> Path | None:
        source_tree = file_obj.get("sourceTree", "<group>")
        path = file_obj.get("path")
        name = file_obj.get("name")
        if source_tree == "BUILT_PRODUCTS_DIR":
            return None
        if not isinstance(path, str) or path == "":
            if isinstance(name, str) and name:
                return parent_dir / name
            return None
        if source_tree == "SOURCE_ROOT":
            return self.project_dir / path
        if source_tree == "<absolute>":
            return Path(path)
        if source_tree in {"<group>", ""}:
            return parent_dir / path
        if source_tree == "SDKROOT":
            return None
        return parent_dir / path

    def walk_group(self, group_id: str, parent_dir: Path, seen: set[str]) -> None:
        if group_id in seen:
            self.error(f"cycle de groupes détecté sur {group_id}")
            return
        seen.add(group_id)
        group = self.objects.get(group_id)
        if not isinstance(group, dict):
            return
        group_dir = parent_dir
        path = group.get("path")
        source_tree = group.get("sourceTree", "<group>")
        if isinstance(path, str) and path:
            if source_tree == "SOURCE_ROOT":
                group_dir = self.project_dir / path
            elif source_tree == "<absolute>":
                group_dir = Path(path)
            else:
                group_dir = parent_dir / path
        children = group.get("children", [])
        if not isinstance(children, list):
            self.error(f"PBXGroup {group_id}: children n'est pas un tableau")
            return
        for child in children:
            child_obj = self.require_id(
                child,
                GROUP_CHILD_ISAS | FILE_SYSTEM_SYNCHRONIZED,
                f"PBXGroup {group_id} children",
            )
            if child_obj is None:
                continue
            child_isa = child_obj.get("isa")
            child_key = str(child).upper()
            if child_isa in {"PBXGroup", "PBXVariantGroup"} | FILE_SYSTEM_SYNCHRONIZED:
                self.walk_group(child_key, group_dir, seen)
            elif child_isa == "PBXFileReference":
                resolved = self.resolve_file_path(child_obj, group_dir)
                last_type = child_obj.get("lastKnownFileType") or child_obj.get("explicitFileType")
                path_value = child_obj.get("path")
                interesting = False
                if isinstance(path_value, str) and (
                    path_value.endswith(".swift") or path_value.endswith("Info.plist") or path_value.endswith(".plist")
                ):
                    interesting = True
                if last_type in {"sourcecode.swift", "text.plist.xml", "text.plist"}:
                    interesting = True
                if interesting:
                    if resolved is None:
                        self.error(f"PBXFileReference {child}: chemin introuvable")
                    elif not resolved.exists():
                        self.error(f"fichier référencé absent: {resolved} (id {child})")

    def validate(self) -> int:
        text = self.pbxproj.read_text(encoding="utf-8")
        if not text.startswith("// !$*UTF8*$!"):
            self.error("en-tête OpenStep // !$*UTF8*$! manquant")

        raw_ids = collect_object_ids_from_source(text)
        seen_raw: dict[str, int] = {}
        for obj_id in raw_ids:
            seen_raw[obj_id] = seen_raw.get(obj_id, 0) + 1
        for obj_id, count in sorted(seen_raw.items()):
            if count > 1:
                self.error(f"ID dupliqué dans objects: {obj_id} apparaît {count} fois")

        parser = OpenStepParser(text)
        try:
            parsed = parser.parse()
        except ParseError as exc:
            self.error(f"syntaxe OpenStep invalide: {exc}")
            return self._report()

        if parser.duplicate_keys:
            for key, _kind in parser.duplicate_keys:
                if ID_RE.match(key):
                    self.error(f"clé d'objet dupliquée pendant le parse: {key}")

        if not isinstance(parsed, dict):
            self.error("la racine du pbxproj n'est pas un dictionnaire")
            return self._report()
        self.root = parsed

        objects = parsed.get("objects")
        if not isinstance(objects, dict):
            self.error("objects manquant ou invalide")
            return self._report()

        for obj_id, obj in objects.items():
            if not ID_RE.match(obj_id):
                self.error(f"clé d'objet non hexadécimale 24 caractères: {obj_id!r}")
                continue
            if not isinstance(obj, dict):
                self.error(f"objet {obj_id} n'est pas un dictionnaire")
                continue
            if "isa" not in obj:
                self.error(f"objet {obj_id} sans isa")
            self.objects[obj_id.upper()] = obj

        if len(self.objects) != len(set(self.objects)):
            self.error("collision d'IDs après normalisation")

        root_id = parsed.get("rootObject")
        project = self.require_id(root_id, "PBXProject", "rootObject")
        if project is None:
            return self._report()

        self.require_id(project.get("mainGroup"), "PBXGroup", "PBXProject.mainGroup")
        if "productRefGroup" in project:
            self.require_id(project.get("productRefGroup"), "PBXGroup", "PBXProject.productRefGroup")
        self.require_id(
            project.get("buildConfigurationList"),
            "XCConfigurationList",
            "PBXProject.buildConfigurationList",
        )

        targets = project.get("targets")
        if not isinstance(targets, list) or not targets:
            self.error("PBXProject.targets doit être un tableau non vide")
            targets = []
        for target_id in targets:
            target = self.require_id(target_id, {"PBXNativeTarget", "PBXAggregateTarget"}, "PBXProject.targets")
            if target is None:
                continue
            self.require_id(
                target.get("buildConfigurationList"),
                "XCConfigurationList",
                f"{target.get('isa')} {target_id}.buildConfigurationList",
            )
            phases = target.get("buildPhases", [])
            if not isinstance(phases, list):
                self.error(f"cible {target_id}: buildPhases n'est pas un tableau")
                phases = []
            for phase_id in phases:
                self.require_id(phase_id, BUILD_PHASE_ISAS, f"cible {target_id}.buildPhases")
            if target.get("isa") == "PBXNativeTarget" and "productReference" in target:
                self.require_id(
                    target.get("productReference"),
                    "PBXFileReference",
                    f"PBXNativeTarget {target_id}.productReference",
                )

        for obj_id, obj in self.objects.items():
            isa = obj.get("isa")
            if isa == "PBXBuildFile":
                if "fileRef" in obj:
                    self.require_id(obj.get("fileRef"), "PBXFileReference", f"PBXBuildFile {obj_id}.fileRef")
                elif "productRef" not in obj:
                    self.error(f"PBXBuildFile {obj_id}: fileRef manquant")
            elif isa in BUILD_PHASE_ISAS:
                files = obj.get("files", [])
                if not isinstance(files, list):
                    self.error(f"{isa} {obj_id}: files n'est pas un tableau")
                    continue
                for build_file_id in files:
                    self.require_id(build_file_id, "PBXBuildFile", f"{isa} {obj_id}.files")
            elif isa == "XCConfigurationList":
                configs = obj.get("buildConfigurations", [])
                if not isinstance(configs, list):
                    self.error(f"XCConfigurationList {obj_id}: buildConfigurations n'est pas un tableau")
                    continue
                for config_id in configs:
                    self.require_id(
                        config_id,
                        "XCBuildConfiguration",
                        f"XCConfigurationList {obj_id}.buildConfigurations",
                    )
            elif isa == "PBXGroup":
                children = obj.get("children", [])
                if not isinstance(children, list):
                    self.error(f"PBXGroup {obj_id}: children n'est pas un tableau")
                    continue
                for child in children:
                    self.require_id(
                        child,
                        GROUP_CHILD_ISAS | FILE_SYSTEM_SYNCHRONIZED,
                        f"PBXGroup {obj_id}.children",
                    )
            elif isa == "XCBuildConfiguration":
                settings = obj.get("buildSettings", {})
                if isinstance(settings, dict):
                    info = settings.get("INFOPLIST_FILE")
                    if isinstance(info, str) and info and not info.startswith("$"):
                        info_path = self.project_dir / info
                        if not info_path.exists():
                            self.error(f"INFOPLIST_FILE introuvable: {info_path}")

        main_group = project.get("mainGroup")
        if isinstance(main_group, str) and ID_RE.match(main_group):
            self.walk_group(main_group.upper(), self.project_dir, set())

        referenced_swift: set[Path] = set()
        for obj in self.objects.values():
            if obj.get("isa") != "PBXFileReference":
                continue
            path_value = obj.get("path")
            if isinstance(path_value, str) and path_value.endswith(".swift"):
                resolved = self.resolve_file_path(obj, self.project_dir)
                if resolved is not None:
                    referenced_swift.add(resolved.resolve())

        app_swift = {
            p.resolve()
            for p in (self.project_dir / "Magix2LidarTest").rglob("*.swift")
        }
        safety_swift = {
            p.resolve()
            for p in (self.project_dir / "Sources" / "Magix2Safety").rglob("*.swift")
        }
        missing_refs = sorted((app_swift | safety_swift) - referenced_swift)
        for path in missing_refs:
            self.error(f"fichier Swift présent sur disque mais absent du projet: {path}")

        extra_refs = sorted(referenced_swift - (app_swift | safety_swift))
        for path in extra_refs:
            if not path.exists():
                self.error(f"référence Swift sans fichier: {path}")

        return self._report()

    def _report(self) -> int:
        if self.errors:
            print(f"ÉCHEC: {len(self.errors)} problème(s) dans {self.pbxproj}")
            for item in self.errors:
                print(f"  - {item}")
            return 1
        print(f"OK: {self.pbxproj} est syntaxiquement valide et cohérent ({len(self.objects)} objets).")
        return 0


def default_pbxproj() -> Path:
    here = Path(__file__).resolve().parent
    return here.parent / "Magix2LidarTest.xcodeproj" / "project.pbxproj"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "pbxproj",
        nargs="?",
        type=Path,
        default=default_pbxproj(),
        help="chemin vers project.pbxproj",
    )
    args = parser.parse_args()
    path = args.pbxproj.resolve()
    if not path.is_file():
        print(f"fichier introuvable: {path}", file=sys.stderr)
        return 2
    return Validator(path).validate()


if __name__ == "__main__":
    sys.exit(main())
