#!/usr/bin/env python3
"""Vergibt die Version eines Baus: die aus game/export_presets.cfg, oder die nächste freie, wenn sie schon veröffentlicht ist.

    python3 tools/release/version.py < Tags        (eine Zeile je Tag, etwa refs/tags/v0.1.1)

Schreibt sie nach game/export_presets.cfg und game/project.godot und gibt sie aus. Die Paketnummer für Android und Windows ist
Haupt * 1000000 + Neben * 1000 + Korrektur und wächst damit mit jeder Version. Nur die ersten drei Stellen zählen, deshalb sieht
auch eine ältere App jede neue Fassung.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def choose(current, tags):
    major, minor, patch = map(int, re.match(r"(\d+)\.(\d+)\.(\d+)", current).groups())
    used = [int(hit[1]) for tag in tags if (hit := re.search(rf"(?:^|/)v{major}\.{minor}\.(\d+)$", tag.strip()))]
    return major, minor, max([patch] + [number + 1 for number in used])


def stamp(root, tags):
    presets = root / "game" / "export_presets.cfg"
    project = root / "game" / "project.godot"
    text = presets.read_text(encoding="utf-8")
    major, minor, patch = choose(re.search(r'version/name="([^"]+)"', text)[1], tags)
    version = f"{major}.{minor}.{patch}"
    code = major * 1000000 + minor * 1000 + patch
    text = re.sub(r'version/name="[^"]*"', f'version/name="{version}"', text)
    presets.write_text(re.sub(r"version/code=\d+", f"version/code={code}", text), encoding="utf-8")
    project.write_text(re.sub(r'config/version="[^"]*"', f'config/version="{version}"', project.read_text(encoding="utf-8")), encoding="utf-8")
    return version


if __name__ == "__main__":
    print(stamp(ROOT, sys.stdin))
