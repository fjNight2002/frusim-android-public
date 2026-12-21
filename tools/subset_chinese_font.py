#!/usr/bin/env python3
"""Generate a redistributable Noto CJK UI subset and prove glyph coverage."""

import argparse
import hashlib
from pathlib import Path
import shutil

from fontTools import subset
from fontTools.ttLib import TTFont


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("font", type=Path)
    parser.add_argument("license", type=Path)
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    target = project / "assets/common/fonts/fru-cjk"
    target.mkdir(parents=True, exist_ok=True)
    # All printable text used in authored Godot resources, including the
    # Chinese localization table and composed messages. Keep ASCII as well.
    wanted = set(range(32, 127))
    for folder in ("scenes", "scripts"):
        for path in (project / folder).rglob("*"):
            if path.suffix.lower() not in {".gd", ".tscn", ".tres"}:
                continue
            with path.open(encoding="utf-8") as stream:
                for line in stream:
                    wanted.update(ord(ch) for ch in line if ch.isprintable())
    # In addition to ASCII, require every authored Chinese glyph and East
    # Asian punctuation, including fullwidth forms. Other Unicode symbols
    # (e.g. emoji in source comments) are included if supported.
    required = {c for c in wanted if c < 127 or 0x3400 <= c <= 0x9FFF
                or 0xF900 <= c <= 0xFAFF or 0x3000 <= c <= 0x303F
                or 0xFF01 <= c <= 0xFF60 or c in {0x00B7, 0x2026, 0x2212}}
    font = TTFont(args.font, recalcTimestamp=False)
    source_chars = set(font.getBestCmap())
    missing = required - source_chars
    if missing:
        raise SystemExit("Source font lacks required glyphs: " + " ".join(f"U+{c:04X}" for c in sorted(missing)))
    if "SIL OPEN FONT LICENSE" not in args.license.read_text(encoding="utf-8"):
        raise SystemExit("Expected Noto's SIL Open Font License text")
    options = subset.Options()
    options.name_IDs = ["*"]
    options.name_languages = ["*"]
    options.name_legacy = True
    options.layout_features = ["*"]
    job = subset.Subsetter(options=options)
    job.populate(unicodes=sorted(wanted & source_chars))
    job.subset(font)
    # This is a modified font: use an independent family/PostScript name,
    # while retaining the upstream copyright and OFL metadata.
    names = {1: "FRU CJK UI", 2: "Regular", 3: "FRU-CJK-UI-Regular", 4: "FRU CJK UI Regular",
             6: "FRU-CJK-UI-Regular", 16: "FRU CJK UI", 17: "Regular", 18: "FRU CJK UI Regular",
             21: "FRU CJK UI", 22: "Regular"}
    for rec in list(font["name"].names):
        if rec.nameID in names:
            font["name"].setName(names[rec.nameID], rec.nameID, rec.platformID, rec.platEncID, rec.langID)
    if "CFF " in font:
        cff = font["CFF "].cff
        cff.fontNames = ["FRU-CJK-UI-Regular"]
        top = cff.topDictIndex[0]
        top.FullName = "FRU CJK UI Regular"
        top.FamilyName = "FRU CJK UI"
    output = target / "FRU-CJK-UI.otf"
    font.save(output)
    with TTFont(output) as result:
        missing = required - set(result.getBestCmap())
        if missing:
            raise SystemExit("Subset has missing required glyphs: " + " ".join(f"U+{c:04X}" for c in sorted(missing)))
    shutil.copyfile(args.license, target / "OFL.txt")
    print(f"FRU CJK font: {len(required)} required codepoints; {output.stat().st_size:,} bytes")
    print(f"Source SHA-256: {hashlib.sha256(args.font.read_bytes()).hexdigest()}")
    print(f"Subset SHA-256: {hashlib.sha256(output.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
