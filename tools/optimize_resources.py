#!/usr/bin/env python3
"""Deduplicate verified texture assets and refresh Android export exclusions.

Recovered source files remain untouched: they are ignored in Git and are
needed to reproduce old commits. Only scene references and the export
inventory change. The baseline APK proves identical imported payloads.
"""

import argparse
from collections import defaultdict
import hashlib
from pathlib import Path
import re
import subprocess
import sys
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
P2_ARENA = 'scenes/p2/arena/p_2_trimmed.tscn'
FLAT_ARENAS = ['scenes/p3/arena/p3_green_detail.tscn', 'scenes/p3/arena/p3_purple_detail.tscn',
               'scenes/p3/arena/p3_purple_apoc.tscn', 'scenes/p5/arena/p5_arena.tscn']


def digest(data):
    return hashlib.sha256(data).digest()


def texture_duplicates(apk):
    active = defaultdict(list)
    with ZipFile(apk) as z:
        for item in z.infolist():
            if not item.filename.endswith('.png.import'):
                continue
            paths = re.findall(rb'"res://([^"\r\n]+\.ctex)"', z.read(item))
            if len(paths) != 1:
                continue
            packed = 'assets/' + paths[0].decode()
            original = item.filename.removeprefix('assets/').removesuffix('.import')
            src = ROOT / original
            sidecar = src.with_name(src.name + '.import')
            if not src.is_file() or not sidecar.is_file():
                raise ValueError(f'Missing baseline source {original}')
            meta = sidecar.read_text()
            uid = re.search(r'(?m)^uid="([^"]+)"$', meta)[1]
            # All three fingerprints must agree. This is exact byte-level
            # deduplication, not perceptual matching or texture degradation.
            key = digest(z.read(packed)), digest(src.read_bytes()), meta.split('[params]', 1)[1]
            active[key].append((original, uid, z.getinfo(packed).compress_size))
    mapping = {}
    size = 0
    for entries in active.values():
        if len(entries) < 2:
            continue
        canonical = sorted(entries)[0]
        for name, uid, nbytes in sorted(entries)[1:]:
            mapping[name] = (canonical[0], canonical[1])
            size += nbytes
    print(f'{len(mapping)} exact duplicate source textures; potential APK savings {size / 2**20:.2f} MiB')
    return mapping


def rewrite_refs(mapping):
    pattern = re.compile(r'"res://([^"\n]+)"')
    count = 0
    for folder in ('scenes', 'scripts', 'assets'):
        for path in (ROOT / folder).rglob('*'):
            if not path.is_file() or path.suffix not in ('.tscn', '.gd', '.tres', '.gdshader'):
                continue
            original = path.read_text()
            def redirect(m):
                return '"res://' + mapping[m[1]][0] + '"' if m[1] in mapping else m[0]
            def ext_resource(m):
                line = m[0]
                match = pattern.search(line)
                if match and match[1] in mapping:
                    dest, uid = mapping[match[1]]
                    line = re.sub(r'uid="[^"]+"', f'uid="{uid}"', line)
                return line
            text = re.sub(r'(?m)^\[ext_resource .*\]$', ext_resource, original)
            text = pattern.sub(redirect, text)
            if text != original:
                if folder == 'assets':
                    # Ignored recovered assets must never silently change.
                    raise ValueError(f'Duplicate reference inside an ignored recovered asset: {path}')
                path.write_text(text)
                count += 1
    print(f'Redirected exact duplicate textures in {count} scene/script files')


def clean_unused_normals():
    removed = set()
    for name in [P2_ARENA, *FLAT_ARENAS]:
        path = ROOT / name
        text = path.read_text()
        ids = set()
        def strip(m):
            block = m[0]
            normal = re.search(r'(?m)^normal_texture = ExtResource\("([^"]+)"\)$', block)
            if not normal:
                return block
            # Explicit zero strength on P2, or a disabled normal map on
            # the simple cylinder arenas; do not touch working normal maps.
            zero = bool(re.search(r'(?m)^normal_scale = 0(?:\.0+)?$', block))
            disabled = 'normal_enabled = true' not in block
            if not (zero or disabled):
                return block
            ids.add(normal[1])
            return re.sub(r'(?m)^(?:normal_enabled|normal_scale|normal_texture) = .*\n', '', block)
        text = re.sub(r'(?ms)^\[sub_resource type="StandardMaterial3D"[^\n]+\]\n.*?(?=^\[)', strip, text)
        for ident in ids:
            if f'ExtResource("{ident}")' in text:
                continue
            match = re.search(r'(?m)^\[ext_resource .*path="res://([^"\n]+)" id="' + re.escape(ident) + r'"\]\n', text)
            if not match:
                raise ValueError(f'Cannot find inactive texture {ident} in {name}')
            removed.add(match[1])
            text = text[:match.start()] + text[match.end():]
            text = re.sub(r'(?m)^(\[gd_scene load_steps=)(\d+)', lambda m: m[1] + str(int(m[2])-1), text, count=1)
        path.write_text(text)
    print('Removed inactive arena normal map references:', *sorted(removed), sep='\n  ')
    return removed


def refresh_android_exclusions(extra_full=()):
    result = subprocess.run([sys.executable, str(ROOT / 'tools/audit_project.py'), '--print-slim-exclusions'],
                            capture_output=True, text=True)
    line = next(line for line in result.stdout.splitlines() if line.startswith('SLIM_EXPORT_FILES='))
    inventory = line.removeprefix('SLIM_EXPORT_FILES=')
    unused = set(re.findall(r'"res://([^"\n]+)"', inventory))
    path = ROOT / 'export_presets.cfg'
    text = path.read_text()
    sections = re.split(r'(?m)(^\[preset\.\d+\]\n)', text)
    for i in range(2, len(sections), 2):
        section = sections[i]
        if 'platform="Android"' not in section:
            continue
        if 'name="Android ARM64 Debug"' in section:
            old = re.search(r'(?m)^export_files=PackedStringArray\(([^\n]*)\)$', section)[1]
            old_paths = set(re.findall(r'"res://([^"\n]+)"', old))
            # Only exclude copies that truly left the active closure.
            full = old_paths | (set(extra_full) & unused)
            new_inventory = 'PackedStringArray(' + ', '.join('"res://' + p + '"' for p in sorted(full)) + ')'
        else:
            new_inventory = inventory
        sections[i] = re.sub(r'(?m)^export_files=PackedStringArray\([^\n]*\)$', 'export_files=' + new_inventory, section)
    path.write_text(''.join(sections))
    print(f'Android slim inventory: {len(unused)} excluded resources')
    subprocess.run([sys.executable, str(ROOT / 'tools/audit_project.py'), '--slim'], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apk', type=Path, default=ROOT / 'build/android/fru-sim-1.7.1-arm64-mobile-renderer.apk')
    args = parser.parse_args()
    mapping = texture_duplicates(args.apk)
    rewrite_refs(mapping)
    unused = clean_unused_normals()
    refresh_android_exclusions(set(mapping) | unused)


if __name__ == '__main__':
    main()
