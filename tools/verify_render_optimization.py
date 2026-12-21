#!/usr/bin/env python3
"""Static geometric and mechanism regression against the pre-optimization revision.

For full runtime verification also run test_mobile_stage3.sh on Godot 4.3.
"""

import argparse
import hashlib
import re
import subprocess

from optimize_geometry import (ROOT, ARENA_SCENE, RING_MESH, RING_SCENE, SURFACE,
                               resource_block, positions, indices, integer,
                               unpack_field, get_lods, raster, intersection_over_union)

MODULES = ["scenes/p2/p2_lr_main.tscn", "scenes/p3/p3_ur_main.tscn",
           "scenes/p3/p3_apoc_main.tscn", "scenes/p4/p4_dd_main.tscn",
           "scenes/p4/p4_ct_main.tscn", "scenes/p5/p5_main.tscn"]


def baseline(revision, path):
    return subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=ROOT, text=True)


def corners(surface, raw):
    count = integer(surface, 'vertex_count')
    packed = unpack_field(surface, 'vertex_data')
    uv = unpack_field(surface, 'attribute_data')
    pos, normal_tangent = packed[:count*12], packed[count*12:]
    signature = hashlib.sha256()
    for i in indices(raw, count):
        signature.update(pos[12*i:12*i+12])
        signature.update(normal_tangent[8*i:8*i+8])
        signature.update(uv[8*i:8*i+8])
    return signature.digest()


def verify_arena(revision):
    old = baseline(revision, ARENA_SCENE.relative_to(ROOT))
    new = ARENA_SCENE.read_text()
    original = SURFACE.findall(resource_block(old, 'ArrayMesh', 'ArrayMesh_tm08o')[1])
    full = SURFACE.findall(resource_block(new, 'ArrayMesh', 'ArrayMesh_tm08o')[1])
    light = SURFACE.findall(resource_block(new, 'ArrayMesh', 'ArrayMesh_lightweight')[1])
    assert len(original) == len(full) == len(light) == 11
    full_triangles = 0
    light_triangles = 0
    for base, f, l in zip(original, full, light):
        original_raw = unpack_field(base, 'index_data')
        assert corners(base, original_raw) == corners(f, unpack_field(f, 'index_data'))
        assert len(get_lods(base)) == len(get_lods(f))
        for (threshold, src), (new_threshold, dst) in zip(get_lods(base), get_lods(f)):
            assert threshold == new_threshold and corners(base, src) == corners(f, dst)
        candidates = [original_raw] + [raw for _, raw in get_lods(base)]
        assert corners(l, unpack_field(l, 'index_data')) in {corners(base, raw) for raw in candidates}
        for field in ('aabb', 'material', 'name', 'primitive', 'uv_scale'):
            pattern = rf'(?m)^"{field}": (.*)$'
            assert re.findall(pattern, base) == re.findall(pattern, f) == re.findall(pattern, l)
        full_triangles += integer(f, 'index_count') // 3
        light_triangles += integer(l, 'index_count') // 3
    assert full_triangles == 160624 and light_triangles == 86292
    assert 'metadata/arena_lightweight_mesh = SubResource("ArrayMesh_lightweight")' in new
    print(f'P2 exact corner/UV/normal/LOD records: PASS ({full_triangles:,} / {light_triangles:,} triangles)')


def verify_ring(revision):
    old = baseline(revision, RING_SCENE.relative_to(ROOT))
    src = SURFACE.findall(resource_block(old, 'ArrayMesh', 'ArrayMesh_qwbij')[1])[0]
    dst = SURFACE.findall(RING_MESH.read_text())[0]
    def mask(s):
        return raster(positions(s), indices(unpack_field(s, 'index_data'), integer(s, 'vertex_count')),
                      1024, (-2.15,-2.15,2.15,2.15), (1,2))
    iou = intersection_over_union(mask(src), mask(dst))
    assert iou >= .95 and integer(dst, 'index_count') // 3 == 4896
    for name in MODULES + [str(RING_SCENE.relative_to(ROOT))]:
        text = (ROOT / name).read_text()
        assert 'ArrayMesh_qwbij' not in text and 'ArrayMesh_pbux4' not in text
    print(f'Shared ring geometry/projection: PASS ({iou:.4f} independent 1024-pixel projection)')


def blocks(text, pattern):
    return re.findall(r'(?ms)^\[' + pattern + r'[^\n]*\]\n.*?(?=^\[|\Z)', text)


def verify_mechanics(revision):
    for path in MODULES:
        old, new = baseline(revision, path), (ROOT / path).read_text()
        for pattern in (r'sub_resource type="\w*Shape3D"', r'sub_resource type="Animation"',
                        r'node[^\n]*type="(?:StaticBody3D|CollisionShape3D|Area3D)"'):
            assert blocks(old, pattern) == blocks(new, pattern), f'Changed mechanism/collision: {path}'
    changed = subprocess.check_output(['git', 'diff', '--name-only', revision], cwd=ROOT, text=True).splitlines()
    for path in changed:
        assert not re.match(r'scenes/(?:p[1-5]/sequences/|common/controllers/)', path), path
        assert not path.startswith('scenes/common/player_characters/') or path.endswith('.tscn'), path
    print('Six encounter animation timelines, collision/Area3D blocks, gameplay scripts: unchanged')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', default='969c5d4')
    # The original ring and arena only exist at the geometry baseline.
    # Diamond Dust, P5 towers and Intervene changed gameplay before the Low pass.
    parser.add_argument('--gameplay-baseline', default='b16dbf38045054831881fad6a891470e62af4bd9')
    args = parser.parse_args()
    revision = args.baseline
    verify_ring(revision)
    verify_arena(revision)
    verify_mechanics(args.gameplay_baseline)
    print('RENDER_OPTIMIZATION_STATIC_OK')


if __name__ == '__main__':
    main()
