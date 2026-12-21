#!/usr/bin/env python3
"""Validate the Godot 4.3 headless UI smoke log without hiding failures.

Godot upstream #86806 (fixed by #102261 for 4.4) reports the exact
dummy mesh-storage error during scene teardown, even with a valid scene.
Only that exact two-line diagnostic on the 4.3 headless backend is allowed,
and only with a successful smoke completion. Keep raw logs for inspection.
"""

import argparse
import json
from pathlib import Path
import re
import sys


ANSI = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]')
NULL_MESH = 'ERROR: Parameter "m" is null.'
NULL_MESH_STACK = 'at: mesh_get_surface_count (servers/rendering/dummy/storage/mesh_storage.h:120)'
SHADER_TEARDOWN = re.compile(r"ERROR: ([1-9][0-9]*) RID allocations of type 'N13RendererDummy15MaterialStorage11DummyShaderE' were leaked at exit\.")
SUCCESS = 'MOBILE_UI_SMOKE_OK'


def evaluate(raw, success_marker=SUCCESS):
    lines = [ANSI.sub('', line).strip() for line in raw.splitlines()]
    errors, notices = [], []
    engine43 = any(line.startswith('Godot Engine v4.3.stable.') for line in lines)
    devices = []
    for line in lines:
        if line.startswith('FRU_PERF_DEVICE '):
            try:
                devices.append(json.loads(line.removeprefix('FRU_PERF_DEVICE ')))
            except (TypeError, ValueError):
                errors.append('Invalid FRU_PERF_DEVICE report')
    headless43 = engine43 and bool(devices) and all(d.get('renderer') == 'unavailable (headless)' for d in devices)
    success_count = lines.count(success_marker)
    if success_count != 1:
        errors.append(f'Expected one {success_marker} marker, found {success_count}')
    # The shell also uses pipefail, so a crashed/nonzero process is rejected
    # before this parser is ever reached.
    i = 0
    after_success = False
    while i < len(lines):
        line = lines[i]
        if line == success_marker:
            after_success = True
        if headless43 and success_count == 1 and line == NULL_MESH and i + 1 < len(lines) and lines[i+1] == NULL_MESH_STACK:
            notices.append(f'line {i+1}: Godot 4.3 dummy teardown diagnostic (#86806)')
            i += 2
            continue
        # This dummy-only shutdown leak also occurred before optimization.
        # The number is nondeterministic (seen 1 and 2 across successful
        # runs). Restrict the exception to this exact dummy allocator type
        # after success; a real GPU leak or another RID class still fails.
        shader_leak = SHADER_TEARDOWN.fullmatch(line)
        if headless43 and success_count == 1 and after_success and shader_leak:
            notices.append(f'line {i+1}: Godot 4.3 dummy shader shutdown leak ({shader_leak[1]} RID allocations)')
            i += 1
            continue
        if (line.startswith(('ERROR:', 'SCRIPT ERROR:', 'FATAL:'))
                or any(token in line for token in ('Parse Error', 'MOBILE_SMOKE_FAIL', 'MOBILE_UI_SMOKE_FAILED',
                                                  'Failed to load script', 'mesh_get_surface_count'))):
            errors.append(f'line {i+1}: {line}')
        i += 1
    return errors, notices


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path)
    parser.add_argument('--success-marker', default=SUCCESS)
    args = parser.parse_args()
    errors, notices = evaluate(args.log.read_text(errors='replace'), args.success_marker)
    for notice in notices:
        print('KNOWN HEADLESS ENGINE DIAGNOSTIC:', notice)
    if errors:
        for error in errors:
            print('SMOKE FAILURE:', error, file=sys.stderr)
        return 1
    print(f'SMOKE LOG PASS: {args.log.name} ({len(notices)} documented dummy-only diagnostics; real-renderer testing still required)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
