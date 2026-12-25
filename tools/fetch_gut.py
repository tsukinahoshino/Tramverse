#!/usr/bin/env python3
"""Holt GUT (MIT, https://github.com/bitwes/Gut) in der festgeschriebenen Fassung nach game/addons/gut.

Aufruf: python tools/fetch_gut.py
GUT gehört nicht zum Repository und wird nicht mit exportiert.
"""
import pathlib
import shutil
import subprocess
import tempfile

URL = "https://github.com/bitwes/Gut"
# v9.7.1, offiziell für Godot 4.7
COMMIT = "aeb5d4f3f7f0a6c9b5e178876d6c99b791fda605"
TARGET = pathlib.Path(__file__).resolve().parents[1] / "game" / "addons" / "gut"
STAMP = TARGET / ".commit"


def main():
    if STAMP.is_file() and STAMP.read_text().strip() == COMMIT:
        print(f"GUT liegt schon in {TARGET}")
        return
    with tempfile.TemporaryDirectory() as folder:
        git = lambda *args: subprocess.run(["git", "-C", folder, *args], check=True, capture_output=True, text=True).stdout.strip()
        git("init", "-q")
        git("fetch", "-q", "--depth", "1", URL, COMMIT)
        git("checkout", "-q", "FETCH_HEAD")
        if git("rev-parse", "HEAD") != COMMIT:
            raise SystemExit("Geholter Stand passt nicht zum festgeschriebenen Commit")
        shutil.rmtree(TARGET, ignore_errors=True)
        shutil.copytree(pathlib.Path(folder) / "addons" / "gut", TARGET)
    STAMP.write_text(COMMIT + "\n")
    print(f"GUT {COMMIT[:7]} nach {TARGET} geholt")


if __name__ == "__main__":
    main()
