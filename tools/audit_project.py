#!/usr/bin/env python3
"""Static release dependency and asset-integrity audit; no Godot process required."""

import argparse
import collections
import csv
import hashlib
import json
from pathlib import Path
import re
import sys
import zipfile

MODULES = {
    "P2 Light Rampant": "scenes/p2/p2_lr_main.tscn",
    "P3 Ultimate Relativity": "scenes/p3/p3_ur_main.tscn",
    "P3 Sextuple Apocalypse": "scenes/p3/p3_apoc_main.tscn",
    "P4 Darklit Dragonsong": "scenes/p4/p4_dd_main.tscn",
    "P4 Crystallize Time": "scenes/p4/p4_ct_main.tscn",
    "P5": "scenes/p5/p5_main.tscn",
    "P2 Diamond Dust": "scenes/p2/diamond_dust/diamond_dust_practice.tscn",
}
TEXT_EXT = {".gd", ".tscn", ".tres", ".gdshader", ".godot"}
RESOURCE_EXT = TEXT_EXT | {".res", ".png", ".otf", ".ttf", ".svg"}
OPEN_FONT = "assets/common/fonts/fru-cjk/FRU-CJK-UI.otf"
FONT_EXT = {".otf", ".ttf", ".woff", ".woff2", ".fnt", ".fontdata"}


def dependencies(path):
    with path.open("rb") as stream:
        for line in stream:
            if b"res://" not in line or (line.lstrip().startswith(b"#") and not line.lstrip().startswith(b"#include")):
                continue
            for match in re.finditer(rb'res://[^"\r\n]+', line):
                ref = match.group().decode("utf-8", errors="replace").rstrip("' )];,")
                if len(ref) < 250:
                    yield ref[6:]


def closure(root, seeds, graph):
    visited = set()
    queue = collections.deque(seeds)
    missing = set()
    while queue:
        rel = queue.popleft()
        if rel in visited:
            continue
        visited.add(rel)
        for dep in graph.get(rel, ()):
            if not (root / dep).is_file():
                missing.add((rel, dep))
            else:
                queue.append(dep)
    return visited, missing


def resource_inventory(root):
    """Source resources recognized by this project's Godot export presets."""
    files = {str(path.relative_to(root)) for folder in ("assets", "scenes", "scripts")
             for path in (root / folder).rglob("*")
             if path.is_file() and path.suffix.lower() in RESOURCE_EXT}
    if (root / "icon.svg").is_file():
        files.add("icon.svg")
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--apk", type=Path, help="Also audit the exported APK's asset/remap entries")
    parser.add_argument("--slim", action="store_true", help="Require the slim preset and (with --apk) prove its exclusions are absent")
    parser.add_argument("--print-slim-exclusions", action="store_true", help="Emit the generated Godot PackedStringArray exclusion list")
    args = parser.parse_args()
    root = args.project.resolve()
    manifest = args.manifest or root / "docs/recovery-manifest.tsv"
    errors = []
    with manifest.open(encoding="utf-8", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter="\t"))
    for row in rows:
        path = root / row["path"][6:]
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != row["sha256"]:
            errors.append(f"Missing or modified recovered asset: {row['path']}")
    print(f"Manifest: {len(rows)} assets; {len(errors)} missing/modified")
    # Retain locally recovered originals for the RC1 audit, but never ship
    # any font with unclear redistribution rights. Only this OFL subset is
    # permitted in new Android APKs, regardless of renderer or export tier.
    legacy_fonts = {str(p.relative_to(root)) for p in (root / "assets").rglob("*")
                    if p.is_file() and p.suffix.lower() in FONT_EXT}
    legacy_fonts.discard(OPEN_FONT)

    graph = {}
    for path in (root / "scenes").rglob("*"):
        if path.is_file() and path.suffix in TEXT_EXT:
            graph[str(path.relative_to(root))] = set(dependencies(path))
    for path in (root / "scripts").rglob("*"):
        if path.is_file() and path.suffix in TEXT_EXT:
            graph[str(path.relative_to(root))] = set(dependencies(path))
    for path in (root / "assets").rglob("*"):
        if path.is_file() and path.suffix in TEXT_EXT:
            graph[str(path.relative_to(root))] = set(dependencies(path))
    graph["project.godot"] = set(dependencies(root / "project.godot"))
    for rel, deps in graph.items():
        for dep in deps:
            if Path(dep).suffix.lower() in FONT_EXT and dep != OPEN_FONT:
                errors.append(f"UNAPPROVED FONT REFERENCE: {rel} -> {dep}")
        if Path(rel).suffix.lower() in {".tscn", ".tres"} and re.search(
                rb'(?m)^\[sub_resource type="FontFile"', (root / rel).read_bytes()):
            errors.append(f"UNAPPROVED EMBEDDED FONT: {rel}")
    # Also trace exact string dependencies embedded in restored binary resources.
    for path in (root / "assets").rglob("*.res"):
        relative = str(path.relative_to(root))
        graph[relative] = {m.group()[6:].decode("utf-8", errors="replace")
                           for m in re.finditer(rb"res://[^\x00]{1,250}(?=\x00)", path.read_bytes())}
    for module, scene in MODULES.items():
        if not (root / scene).is_file():
            errors.append(f"Missing module: {scene}")
        visited, missing = closure(root, [scene], graph)
        print(f"{module}: {len(visited)} dependencies incl. root, {len(missing)} missing references")
    reachable, active_missing = closure(root, ["project.godot", *MODULES.values()], graph)
    print(f"Active release closure: {len(reachable)} files; {len(active_missing)} missing references")
    for scene, missing in sorted(active_missing):
        errors.append(f"ACTIVE: {scene} -> res://{missing}")
    # GDScript global types can create implicit dependencies without any path
    # literal. Include class_name references as a conservative second pass.
    class_paths = {}
    sources = {}
    for relative in graph:
        if not relative.endswith(".gd"):
            continue
        content = (root / relative).read_text(encoding="utf-8")
        sources[relative] = content
        match = re.search(r"^class_name\s+(\w+)", content, re.MULTILINE)
        if match:
            class_paths[match.group(1)] = relative
    expanded = {path: set(deps) for path, deps in graph.items()}
    for relative, content in sources.items():
        # Do not treat display strings as type references (e.g. "Force Tether"
        # in a localized UI does not instantiate the legacy Tether class).
        # Explicit res:// string dependencies are already traced above.
        code = "\n".join(line for line in content.splitlines() if not line.lstrip().startswith("#"))
        code = re.sub(r'"""[\s\S]*?"""|\x27\x27\x27[\s\S]*?\x27\x27\x27|"(?:\\.|[^"\\\n])*"|\x27(?:\\.|[^\x27\\\n])*\x27|#[^\n]*', " ", code)
        tokens = set(re.findall(r"\b\w+\b", code))
        expanded[relative].update(class_paths[token] for token in tokens.intersection(class_paths))
    expanded_reachable, expanded_missing = closure(root, ["project.godot", *MODULES.values()], expanded)
    known_hidden = ("scenes/common/sequence.gd", "scenes/encounters/dsr/main_menu.tscn")
    # The upstream legacy MainMenuButton is hidden in all six published
    # scenes. Preserve that dormant path rather than invent a new menu flow.
    hidden = all(re.search(rb'\[node name="MainMenuButton"[^\n]*\]\nvisible = false',
                           (root / scene).read_bytes()) for scene in MODULES.values())
    print(f"Class-expanded closure: {len(expanded_reachable)} files; {len(expanded_missing)} path references missing")
    for file, dep in sorted(expanded_missing):
        if (file, dep) == known_hidden and hidden:
            print(f"  KNOWN DORMANT: {file} -> res://{dep} (hidden upstream button)")
        else:
            errors.append(f"CLASS-EXPANDED: {file} -> res://{dep}")
    legacy_missing = {(file, dep) for file, deps in graph.items() if file not in reachable
                      for dep in deps if not (root / dep).is_file()}
    print(f"Outside explicit active closure: {len(legacy_missing)} missing references (not patched by audit)")
    for file, dep in sorted(legacy_missing):
        print(f"  {file} -> res://{dep}")

    # Android may omit known unpublished/broken scene files, but never a
    # member of the active literal or class-expanded dependency closure.
    presets = (root / "export_presets.cfg").read_text(encoding="utf-8")
    sections = re.split(r"(?m)^\[preset\.\d+\]\s*$", presets)
    slim_excluded = resource_inventory(root) - expanded_reachable
    if args.print_slim_exclusions:
        print("SLIM_EXPORT_FILES=PackedStringArray(" + ", ".join(json.dumps("res://" + p) for p in sorted(slim_excluded)) + ")")
    slim_presets = ("Android ARM64 Slim Debug", "Android ARM64 Mobile Renderer Debug", "Android ARM64 English Debug", "Android ARM64 OpenGL Debug")
    for preset in ("Android ARM64 Debug", *slim_presets):
        android = next((section for section in sections if f'name="{preset}"' in section), None)
        if not android:
            if args.slim and preset in slim_presets:
                errors.append(f"Missing {preset} preset")
            continue
        files = re.search(r"(?m)^export_files=PackedStringArray\(([^\n]*)\)", android)
        if files:
            excluded = set(re.findall(r'"res://([^"\n]+)"', files.group(1)))
            for rel in sorted(legacy_fonts - excluded):
                errors.append(f"ANDROID INCLUDES UNAPPROVED FONT: {preset}: {rel}")
            overlaps = excluded & expanded_reachable
            for file in sorted(overlaps):
                errors.append(f"ANDROID EXCLUDES ACTIVE RELEASE FILE: {file}")
            print(f"{preset} exclusion audit: {len(excluded)} explicit exclusions, {len(overlaps)} active dependencies excluded")
            if preset in slim_presets:
                if 'export_filter="exclude"' not in android:
                    errors.append("Slim preset must select all resources except its explicit exclusions")
                for rel in sorted(slim_excluded - excluded):
                    errors.append(f"SLIM PRESET STILL INCLUDES UNUSED RESOURCE: {rel}")
                for rel in sorted(excluded - slim_excluded):
                    errors.append(f"SLIM PRESET HAS UNEXPECTED EXCLUSION: {rel}")
            expected_renderer = {
                "Android ARM64 Mobile Renderer Debug": "mobile",
                "Android ARM64 English Debug": "mobile",
                "Android ARM64 OpenGL Debug": "gl_compatibility",
            }.get(preset, "forward_plus")
            if f'command_line/extra_args="--rendering-method {expected_renderer}"' not in android:
                errors.append(f"Unexpected renderer in {preset}")

    if args.apk:
        with zipfile.ZipFile(args.apk) as apk:
            entries = set(apk.namelist())
            if "assets/assets/common/fonts/fru-cjk/OFL.txt" not in entries:
                errors.append("APK missing bundled CJK font OFL license")
            elif apk.read("assets/assets/common/fonts/fru-cjk/OFL.txt") != (root / OPEN_FONT).with_name("OFL.txt").read_bytes():
                errors.append("APK OFL notice differs from the prepared font license")
            font_digest = hashlib.md5(("res://" + OPEN_FONT).encode()).hexdigest()
            font_entries = {name for name in entries if name.lower().endswith(".fontdata")}
            expected_fonts = {name for name in font_entries if font_digest in name
                              and Path(name).name.startswith("FRU-CJK-UI.otf-")}
            if len(expected_fonts) != 1:
                errors.append("APK must contain exactly one imported OFL font payload")
            for name in sorted(font_entries - expected_fonts):
                errors.append(f"APK CONTAINS UNAPPROVED IMPORTED FONT: {name}")
            for name in sorted(entries):
                raw = name.removesuffix(".import").removesuffix(".remap")
                if Path(raw).suffix.lower() in FONT_EXT - {".fontdata"} and raw != "assets/" + OPEN_FONT:
                    errors.append(f"APK CONTAINS UNAPPROVED FONT: {name}")
            print(f"APK font audit: {len(expected_fonts)} approved OFL payload(s), "
                  f"{len(font_entries - expected_fonts)} unapproved imported payload(s)")
            missing_apk = []
            for rel in sorted(expanded_reachable):
                if rel == "project.godot":
                    if "assets/project.binary" not in entries:
                        missing_apk.append(rel)
                    continue
                direct = f"assets/{rel}"
                if direct in entries:
                    continue
                # Imported images/fonts and compiled scenes/scripts are
                # represented by a sidecar whose paths point at packed data.
                sidecars = [name for name in (direct + ".remap", direct + ".import") if name in entries]
                if not sidecars:
                    missing_apk.append(rel)
                    continue
                paths = set()
                for sidecar in sidecars:
                    paths.update(m.decode("utf-8") for m in re.findall(
                        rb'(?m)^path(?:\.[\w]+)?="res://([^"\r\n]+)"', apk.read(sidecar)))
                if not paths or not any(f"assets/{p}" in entries for p in paths):
                    missing_apk.append(rel)
            print(f"APK release closure: {len(expanded_reachable)} files checked, {len(missing_apk)} absent/unresolved")
            errors.extend(f"APK MISSING ACTIVE FILE: {rel}" for rel in missing_apk)
            if args.slim:
                # Godot 4.3 identifies exported binary/imported data by MD5 of
                # its resource path. Also audit possible compiled scripts and
                # remap/import sidecars, not just original source filenames.
                compiled = {m.group(1) for n in entries if n.startswith(("assets/.godot/exported/", "assets/.godot/imported/"))
                            for m in re.finditer(r"-([0-9a-f]{32})(?:[.-])", n)}
                retained = []
                for rel in sorted(slim_excluded):
                    direct = f"assets/{rel}"
                    names = {direct, direct + ".remap", direct + ".import"}
                    if rel.endswith(".gd"):
                        names.add(direct + "c")
                    digest = hashlib.md5(("res://" + rel).encode()).hexdigest()
                    if names & entries or digest in compiled:
                        retained.append(rel)
                print(f"APK slim exclusions: {len(slim_excluded)} checked, {len(retained)} still packaged")
                errors.extend(f"APK STILL CONTAINS UNUSED RESOURCE: {rel}" for rel in retained)

    # Static check that both the option and its mechanism branches remain intact.
    expected = {
        "scenes/p4/p4_ct_main.tscn": [b'text = "Y Knockback"', b"y_knockback_check_button.gd"],
        "scenes/p4/y_knockback_check_button.gd": [b'p4_y_knockback', b'button_pressed'],
        "scripts/autoload/saved_variables.gd": [b'"p4_y_knockback": false'],
        "scenes/p4/sequences/crystal_time_seq.gd": [b'p4_y_knockback', b'if y_knockback:'],
    }
    for relative, patterns in expected.items():
        data = (root / relative).read_bytes()
        for pattern in patterns:
            if pattern not in data:
                errors.append(f"Missing Y Knockback evidence: {relative} {pattern!r}")
    print("Y Knockback static wiring: " + ("FAIL" if any("Y Knockback evidence" in e for e in errors) else "PASS"))
    other_options = {
        "scenes/p3/p3_apoc_main.tscn": b'popup/item_4/text = "HangingRabbit"',
        "scenes/p3/sequences/apoc_seq.gd": b"enum Strat {NAUR, LPDU, MUR, MANA, HR}",
        "scenes/p4/p4_dd_main.tscn": b'popup/item_5/text = "MMW"',
        "scenes/p4/p4_ct_main.tscn": b'popup/item_2/text = "MMW"',
        "scenes/p4/sequences/crystal_time_seq.gd": b"MMW_WE_PRIO",
    }
    for relative, pattern in other_options.items():
        if pattern not in (root / relative).read_bytes():
            errors.append(f"Missing fork option evidence: {relative} {pattern!r}")
    print("HangingRabbit and MMW static wiring: " + ("FAIL" if any("fork option evidence" in e for e in errors) else "PASS"))
    for error in errors:
        print(error, file=sys.stderr)
    return bool(errors)


if __name__ == "__main__":
    sys.exit(main())
