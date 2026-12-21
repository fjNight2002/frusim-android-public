#!/usr/bin/env python3
"""One-time, idempotent scene migration to the licensed Noto CJK subset.

Only external FontFile declarations are changed; all resource IDs, layout,
mechanics, and local recovered original files remain untouched.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
FONT = 'assets/common/fonts/fru-cjk/FRU-CJK-UI.otf'
STYLES = {
    'axis extrabold.otf': 'bold',
    'myriadpro-bold.otf': 'bold',
    'myriadpro-boldcond.otf': 'bold_condensed',
    'myriadpro-boldcondit.otf': 'bold_condensed_italic',
    'myriadpro-boldit.otf': 'bold_italic',
    'myriadpro-cond.otf': 'condensed',
    'myriadpro-condit.otf': 'condensed_italic',
    'myriadpro-regular.otf': None,
    'myriadpro-semibold.otf': 'semibold',
    'myriadpro-semiboldit.otf': 'semibold_italic',
    'myriadpro-light.otf': None,
    'eurostarregularextended.ttf': None,
}


def main():
    total = 0
    for path in sorted((ROOT / 'scenes').rglob('*.tscn')):
        original = path.read_text()

        def replacement(match):
            nonlocal total
            name = Path(match['path']).name.lower()
            if name not in STYLES:
                return match[0]
            style = STYLES[name]
            target = f'scenes/mobile/fonts/{style}.tres' if style else FONT
            typ = 'FontVariation' if style else 'FontFile'
            if not (ROOT / target).is_file():
                raise SystemExit(f'Missing replacement: {target}')
            total += 1
            return f'[ext_resource type="{typ}" path="res://{target}" id="{match["id"]}"]'

        result = re.sub(r'(?m)^\[ext_resource type="FontFile"(?: uid="[^"]+")? '
                        r'path="res://(?P<path>[^"\n]+)" id="(?P<id>[^"\n]+)"\]$',
                        replacement, original)
        if original != result:
            path.write_text(result)
            print(f'Migrated: {path.relative_to(ROOT)}')
    print(f'Legacy font references replaced: {total}')


if __name__ == '__main__':
    main()
