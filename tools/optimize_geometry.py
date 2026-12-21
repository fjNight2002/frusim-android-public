#!/usr/bin/env python3
"""Offline, deterministic Godot 4.3 visual-mesh optimization.

The source and output are text resources. No collision, timeline, or game
logic is generated. The base positions/indices/attributes are verified
before rewriting packed ArrayMesh surfaces.
"""

import argparse
import base64
from collections import Counter
import math
from pathlib import Path
import re
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
RING_SCENE = ROOT / "scenes/common/enemies/hitbox_ring.tscn"
RING_MESH = RING_SCENE.with_name("hitbox_ring_mesh.tres")
ARENA_SCENE = ROOT / "scenes/p2/arena/p_2_trimmed.tscn"
SURFACE = re.compile(r'(?ms)\{\n"aabb":.*?\n\}')
PACKED = r'PackedByteArray\("([A-Za-z0-9+/=]+)"\)'
POSITION_FORMAT = 0x800001001
TEXTURED_FORMAT = 0x800001017


def resource_block(text, resource_type, ident):
    pattern = rf'(?ms)^\[sub_resource type="{resource_type}" id="{ident}"\]\n(.+?)(?=^\[)'
    match = re.search(pattern, text)
    if not match:
        raise ValueError(f"Missing {resource_type} {ident}")
    return match


def data_fields(text):
    return [(name, value) for name, value in re.findall(r'"(index_data|vertex_data|attribute_data|skin_data)": ' + PACKED, text)]


def bare_geometry(text):
    return re.sub(r'(?m)^(?:resource_local_to_scene = true\n|"material": SubResource\("[^"]+"\),\n)', '', text)


def dedupe_ring():
    if RING_MESH.exists():
        raise ValueError("Shared ring already exists")
    original = RING_SCENE.read_text()
    shadow = resource_block(original, "ArrayMesh", "ArrayMesh_pbux4")
    face = resource_block(original, "ArrayMesh", "ArrayMesh_qwbij")
    shared = ('[gd_resource type="ArrayMesh" load_steps=2 format=4]\n\n'
              '[sub_resource type="ArrayMesh" id="ArrayMesh_pbux4"]\n' + bare_geometry(shadow[1]) +
              '[resource]\n' + bare_geometry(face[1]))
    changes = []
    for path in sorted((ROOT / "scenes").rglob("*.tscn")):
        text = path.read_text()
        if '[sub_resource type="ArrayMesh" id="ArrayMesh_qwbij"]' not in text:
            continue
        a = resource_block(text, "ArrayMesh", "ArrayMesh_pbux4")
        b = resource_block(text, "ArrayMesh", "ArrayMesh_qwbij")
        # Check the complete packed geometry and original LODs, not names.
        for baseline, candidate in ((shadow[1], a[1]), (face[1], b[1])):
            if data_fields(baseline) != data_fields(candidate) or re.findall(r'"lods": (.*)', baseline) != re.findall(r'"lods": (.*)', candidate):
                raise ValueError(f"Nonidentical ring geometry: {path}")
        text = text[:b.start()] + text[b.end():]
        text = text[:a.start()] + text[a.end():]
        text = re.sub(r'(?m)^(\[gd_scene load_steps=)(\d+)', lambda m: m[1] + str(int(m[2]) - 1), text, count=1)
        refs = list(re.finditer(r'(?m)^\[ext_resource .*\]$', text))
        last = refs[-1].end()
        text = text[:last] + '\n[ext_resource type="ArrayMesh" path="res://scenes/common/enemies/hitbox_ring_mesh.tres" id="shared_hitbox_mesh"]' + text[last:]
        old = 'mesh = SubResource("ArrayMesh_qwbij")'
        if text.count(old) != 1:
            raise ValueError(f"Unexpected ring references in {path}")
        text = text.replace(old, 'mesh = ExtResource("shared_hitbox_mesh")\nmaterial_override = SubResource("StandardMaterial3D_ee3td")')
        # The animated ring material must remain local per instance, while
        # the vertex/index buffers are shared. Animation timings stay intact.
        text = text.replace('Trace:mesh:surface_0/material:albedo_color', 'Trace:material_override:albedo_color')
        if 'SubResource("ArrayMesh_pbux4")' in text or 'SubResource("ArrayMesh_qwbij")' in text:
            raise ValueError(f"Unexpected old mesh reference in {path}")
        changes.append((path, text))
    if len(changes) < 5:
        raise ValueError("Expected all published and legacy copies")
    RING_MESH.write_text(shared)
    for path, text in changes:
        path.write_text(text)
        print("Shared ring:", path.relative_to(ROOT))


def integer(surface, key):
    return int(re.search(rf'"{key}": (\d+)', surface)[1])


def unpack_field(surface, key):
    return base64.b64decode(re.search(rf'"{key}": ' + PACKED, surface)[1])


def pack_bytes(data):
    return 'PackedByteArray("' + base64.b64encode(data).decode() + '")'


def indices(data, vertex_count):
    width = 2 if vertex_count <= 65536 else 4
    if len(data) % width:
        raise ValueError("Invalid index buffer length")
    result = [v[0] for v in struct.iter_unpack("<H" if width == 2 else "<I", data)]
    if not result or max(result) >= vertex_count or len(result) % 3:
        raise ValueError("Invalid triangle indices")
    return result


def pack_indices(values, vertex_count):
    code = "H" if vertex_count <= 65536 else "I"
    return struct.pack("<" + code * len(values), *values)


def positions(surface):
    count = integer(surface, "vertex_count")
    fmt = integer(surface, "format")
    vertex_data = unpack_field(surface, "vertex_data")
    if fmt not in (POSITION_FORMAT, TEXTURED_FORMAT) or len(vertex_data) != count * (12 if fmt == POSITION_FORMAT else 20):
        raise ValueError("Unsupported packed vertex layout")
    return list(struct.iter_unpack("<fff", vertex_data[:12 * count]))


def get_lods(surface):
    lods = re.search(r'"lods": \[(.*?)\],\n', surface)
    return [(float(t), base64.b64decode(data)) for t, data in re.findall(r'([0-9.e+\-]+), ' + PACKED, lods[1])] if lods else []


def replace_field(surface, key, value):
    pattern = rf'(?m)^"{key}": .*$'
    # The surface dictionary is multiline; preserve the original delimiter.
    def replace(m):
        comma = ',' if m[0].endswith(',') else ''
        return f'"{key}": {value}{comma}'
    updated, count = re.subn(pattern, replace, surface)
    if count != 1:
        raise ValueError(f"Missing or repeated field {key}")
    return updated


def compact_surface(surface, primary, later_lods):
    """Weld only byte-identical records, preserving all original UV/normal data."""
    count = integer(surface, "vertex_count")
    fmt = integer(surface, "format")
    data = unpack_field(surface, "vertex_data")
    pos = data[:count * 12]
    normals = data[count * 12:]
    attrs = unpack_field(surface, "attribute_data") if fmt == TEXTURED_FORMAT else b""
    if fmt != TEXTURED_FORMAT or len(normals) != count * 8 or len(attrs) != count * 8:
        raise ValueError("Expected original P2 packed position, normal/tangent and UV layout")
    base_indices = indices(primary, count)
    lod_indices = [(level, indices(raw, count)) for level, raw in later_lods]
    used = sorted(set(base_indices).union(*(set(v) for _, v in lod_indices)))
    mapping = {}
    seen = {}
    new_pos, new_normals, new_attrs = bytearray(), bytearray(), bytearray()
    for i in used:
        p, n, a = pos[12*i:12*i+12], normals[8*i:8*i+8], attrs[8*i:8*i+8]
        key = p + n + a
        if key not in seen:
            seen[key] = len(seen)
            new_pos.extend(p)
            new_normals.extend(n)
            new_attrs.extend(a)
        mapping[i] = seen[key]
    new_count = len(seen)
    new_indices = [mapping[i] for i in base_indices]
    # Every corner of every retained triangle preserves its exact input
    # position, packed normal/tangent and UV record after welding.
    for old, new in mapping.items():
        assert (pos[12*old:12*old+12] == new_pos[12*new:12*new+12] and
                normals[8*old:8*old+8] == new_normals[8*new:8*new+8] and
                attrs[8*old:8*old+8] == new_attrs[8*new:8*new+8])
    surface = replace_field(surface, "vertex_count", str(new_count))
    surface = replace_field(surface, "vertex_data", pack_bytes(new_pos + new_normals))
    surface = replace_field(surface, "attribute_data", pack_bytes(new_attrs))
    surface = replace_field(surface, "index_count", str(len(new_indices)))
    surface = replace_field(surface, "index_data", pack_bytes(pack_indices(new_indices, new_count)))
    if later_lods:
        value = '[' + ', '.join(f'{level:.9g}, {pack_bytes(pack_indices([mapping[i] for i in values], new_count))}' for level, values in lod_indices) + ']'
        surface = replace_field(surface, "lods", value)
    else:
        surface = re.sub(r'(?m)^"lods": .*\n', '', surface)
    return surface, len(new_indices) // 3, new_count


def projected_stats(points, idx, axes):
    selected = [points[i] for i in set(idx)]
    bounds = [(min(p[i] for p in selected), max(p[i] for p in selected)) for i in range(3)]
    u, v = axes
    area = 0.0
    for a, b, c in zip(idx[::3], idx[1::3], idx[2::3]):
        x, y, z = points[a], points[b], points[c]
        area += abs((y[u]-x[u])*(z[v]-x[v]) - (y[v]-x[v])*(z[u]-x[u])) * 0.5
    return bounds, area


def raster(points, idx, width, bounds, axes):
    """Conservative pixel-centre projection, used to compare silhouettes."""
    left, bottom, right, top = bounds
    sx, sy = width / (right-left), width / (top-bottom)
    vertices = [((p[axes[0]]-left)*sx, (p[axes[1]]-bottom)*sy) for p in points]
    mask = bytearray(width * width)
    for i, j, k in zip(idx[::3], idx[1::3], idx[2::3]):
        ax, ay = vertices[i]; bx, by = vertices[j]; cx, cy = vertices[k]
        det = (bx-ax)*(cy-ay) - (by-ay)*(cx-ax)
        if abs(det) < 1e-10:
            continue
        for y in range(max(0, math.ceil(min(ay,by,cy)-.5)), min(width-1, math.floor(max(ay,by,cy)-.5))+1):
            for x in range(max(0, math.ceil(min(ax,bx,cx)-.5)), min(width-1, math.floor(max(ax,bx,cx)-.5))+1):
                u = ((x+.5-ax)*(cy-ay)-(y+.5-ay)*(cx-ax))/det
                v = ((bx-ax)*(y+.5-ay)-(by-ay)*(x+.5-ax))/det
                if u >= -1e-7 and v >= -1e-7 and u+v <= 1.0000001:
                    mask[y*width+x] = 1
    return mask


def intersection_over_union(a, b):
    yes = sum(x and y for x, y in zip(a, b))
    total = sum(x or y for x, y in zip(a, b))
    return yes / max(total, 1)


def scanline_runs(mask, width):
    for y in range(width):
        row = mask[y*width:(y+1)*width]
        runs = []
        start = None
        for x, on in enumerate(row):
            if on and start is None:
                start = x
            elif not on and start is not None:
                runs.append((start, x))
                start = None
        if start is not None:
            runs.append((start, width))
        yield runs


def track_runs(mask, width):
    """Follow each connected horizontal strip; split/merge at junctions."""
    active, completed = [], []
    for y, runs in enumerate(scanline_runs(mask, width)):
        before = [t[-1][1:] for t in active]
        matches = [[j for j, (l,r) in enumerate(runs) if min(r,b)-max(l,a) >= 0] for a,b in before]
        reverse = [[i for i,m in enumerate(matches) if j in m] for j in range(len(runs))]
        next_active = []
        continued = set()
        for j,(l,r) in enumerate(runs):
            if len(reverse[j]) == 1 and len(matches[reverse[j][0]]) == 1:
                i = reverse[j][0]
                t = active[i]
                t.append((y,l,r))
                continued.add(i)
            else:
                t = [(y,l,r)]
            next_active.append(t)
        completed.extend(t for i,t in enumerate(active) if i not in continued)
        active = next_active
    return completed + active


def simplify_track(track, tolerance):
    # Approximate both edges together with a linear segment. The independent
    # ends of every track use half-pixel caps so junctions remain closed.
    if len(track) <= 2:
        return track
    a, b = track[0], track[-1]
    err, at = 0.0, 0
    for i,(y,l,r) in enumerate(track[1:-1], 1):
        t = (y-a[0])/(b[0]-a[0])
        e = max(abs(l-(a[1]+t*(b[1]-a[1]))), abs(r-(a[2]+t*(b[2]-a[2]))))
        if e > err:
            err,at = e,i
    if err <= tolerance:
        return [a,b]
    return simplify_track(track[:at+1], tolerance)[:-1] + simplify_track(track[at:], tolerance)


def ring_plane(revision=None):
    original = (subprocess.check_output(['git', 'show', f'{revision}:{RING_MESH.relative_to(ROOT)}'], cwd=ROOT, text=True)
                if revision else RING_MESH.read_text())
    surface = SURFACE.findall(original.split('[resource]', 1)[1])[0]
    points = positions(surface)
    count = integer(surface, "vertex_count")
    idx = indices(unpack_field(surface, "index_data"), count)
    bounds = (-2.15,-2.15,2.15,2.15)
    width = 2048
    original_mask = raster(points, idx, width, bounds, (1,2))
    tracks = track_runs(original_mask, width)
    new_positions, new_indices = [], []
    step = (bounds[2]-bounds[0])/width
    for track in tracks:
        simplified = simplify_track(track, 0.72)
        # Original ring's visible top side is x=+.006; its trace transform
        # places this face just above the ground, at the same original height.
        path = [(simplified[0][0], simplified[0][1], simplified[0][2])] + [(y+.5,l,r) for y,l,r in simplified] + [(simplified[-1][0]+1,simplified[-1][1],simplified[-1][2])]
        first = len(new_positions)
        for row,l,r in path:
            new_positions.append((.006, bounds[0]+l*step, bounds[1]+row*step))
            new_positions.append((.006, bounds[0]+r*step, bounds[1]+row*step))
        for k in range(len(path)-1):
            a = first+2*k
            new_indices.extend((a,a+2,a+1,a+1,a+2,a+3))
    mesh_mask = raster(new_positions, new_indices, width, bounds, (1,2))
    overlap = intersection_over_union(original_mask, mesh_mask)
    if overlap < .96 or len(new_indices)//3 > 12000:
        raise ValueError(f"Ring visual projection failed: IoU {overlap:.4f}, {len(new_indices)//3} triangles")
    # A flat face requires a normal/tangent record. Use the exact packed
    # normal/tangent from a front-facing original vertex at the top face.
    old_data = unpack_field(surface, "vertex_data")
    candidates = Counter(old_data[12*count+i*8:12*count+i*8+8] for i,p in enumerate(points) if p[0] > .00599)
    normal = candidates.most_common(1)[0][0]
    pos_data = b''.join(struct.pack('<fff', *p) for p in new_positions)
    uv_data = b''.join(struct.pack('<ff', (y-bounds[0])/(bounds[2]-bounds[0]), (z-bounds[1])/(bounds[3]-bounds[1])) for _,y,z in new_positions)
    fields = [f'"aabb": AABB(-0.00600009, -2.02981, -2.08047, 0.0120002, 3.7232, 3.9419)',
              f'"attribute_data": {pack_bytes(uv_data)}', f'"format": {TEXTURED_FORMAT}',
              f'"index_count": {len(new_indices)}', f'"index_data": {pack_bytes(pack_indices(new_indices, len(new_positions)))}',
              '"name": "Material.001"', '"primitive": 3', '"uv_scale": Vector4(0, 0, 0, 0)',
              f'"vertex_count": {len(new_positions)}', f'"vertex_data": {pack_bytes(pos_data+normal*len(new_positions))}']
    output = '[gd_resource type="ArrayMesh" format=4]\n\n[resource]\nresource_name = "target_circle_Trace"\n_surfaces = [{\n' + ',\n'.join(fields) + '\n}]\nblend_shape_mode = 0\n'
    # Validate at a different raster size to avoid checking only the build grid.
    ref = raster(points, idx, 720, bounds, (1,2))
    test = raster(new_positions, new_indices, 720, bounds, (1,2))
    coarse = intersection_over_union(ref, test)
    if coarse < .93:
        raise ValueError(f"Ring independent projection IoU {coarse:.4f}")
    RING_MESH.write_text(output)
    print(f"Ring: {len(idx)//3:,} -> {len(new_indices)//3:,} triangles; projection IoU {overlap:.4f} (2048), {coarse:.4f} (720)")


def optimize_arena():
    text = ARENA_SCENE.read_text()
    shadow = resource_block(text, "ArrayMesh", "ArrayMesh_dhll0")
    main = resource_block(text, "ArrayMesh", "ArrayMesh_tm08o")
    surfaces = SURFACE.findall(main[1])
    if len(surfaces) != 11:
        raise ValueError("Expected all original P2 arena surfaces")
    full, lightweight = [], []
    total_full, total_light = 0,0
    for i,surface in enumerate(surfaces):
        count = integer(surface, "vertex_count")
        primary = unpack_field(surface, "index_data")
        lods = get_lods(surface)
        points = positions(surface)
        original_indices = indices(primary, count)
        high, n_high, _ = compact_surface(surface, primary, lods)
        chosen, remainder = primary, lods
        if lods:
            candidate = indices(lods[0][1], count)
            base_bounds, area = projected_stats(points, original_indices, (0,1))
            new_bounds, new_area = projected_stats(points, candidate, (0,1))
            # Preserve original extents exactly. Do not simplify surfaces
            # with substantial projected changes (thin floor markings etc.).
            if new_bounds == base_bounds and abs(new_area-area) <= max(area*.05, 1e-8):
                xy = (base_bounds[0][0]-.01, base_bounds[1][0]-.01, base_bounds[0][1]+.01, base_bounds[1][1]+.01)
                before = raster(points, original_indices, 512, xy, (0,1))
                after = raster(points, candidate, 512, xy, (0,1))
                if intersection_over_union(before, after) >= .98:
                    chosen, remainder = lods[0][1], []
        low, n_low, _ = compact_surface(surface, chosen, remainder)
        full.append(high)
        lightweight.append(low)
        total_full += n_high
        total_light += n_low
        print(f"P2 surface {i}: {n_high:,} -> {n_low:,} triangles")
    def block(ident, surfaces):
        return f'[sub_resource type="ArrayMesh" id="{ident}"]\n_surfaces = [' + ', '.join(surfaces) + ']\nblend_shape_mode = 0\n\n'
    # No phase enables a shadow-casting light; the redundant shadow mesh
    # buffer can be removed. If shadows are enabled later Godot can still
    # draw the original visible mesh in the shadow pass.
    text = text[:main.start()] + block("ArrayMesh_tm08o", full) + block("ArrayMesh_lightweight", lightweight) + text[main.end():]
    text = text[:shadow.start()] + text[shadow.end():]
    # Preserve the original node path, transform, all material resources,
    # and sibling collision. The mobile quality controller selects the mesh.
    text = text.replace('mesh = SubResource("ArrayMesh_tm08o")', 'mesh = SubResource("ArrayMesh_tm08o")\nmetadata/arena_lightweight_mesh = SubResource("ArrayMesh_lightweight")')
    ARENA_SCENE.write_text(text)
    print(f"P2: {total_full:,} -> {total_light:,} triangles (lightweight)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["dedupe-ring", "ring-plane", "arena"])
    parser.add_argument("--ring-source-revision", help="Read full shared ring from its prior Git revision instead of the working tree")
    args = parser.parse_args()
    if args.stage == 'ring-plane':
        ring_plane(args.ring_source_revision)
    else:
        {"dedupe-ring": dedupe_ring, "arena": optimize_arena}[args.stage]()
