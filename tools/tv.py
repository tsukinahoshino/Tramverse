#!/usr/bin/env python3
"""Tramverse-Werkzeug.

  python tools/tv.py validate packages-src/testfeld-synthetic [--channel stable]
  python tools/tv.py keygen ~/.tramverse-keys
  python tools/tv.py build packages-src/testfeld-synthetic --key ~/.tramverse-keys/private.pem --godot godot
  python tools/tv.py build packages-src/brandenburg-havel-current --key ~/.tramverse-keys/private.pem --godot godot --bundle
"""
import argparse
import pathlib
import shutil
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from tramverse import contracts, package, rules  # noqa: E402


def validate(args):
    data, found = contracts.load_source(args.source)
    if data is not None:
        found = rules.check(data, args.channel)
    for item in found:
        print(item)
    errors = sum(f.level == "Fehler" for f in found)
    print(f"{errors} Fehler, {len(found) - errors} Warnungen")
    return 1 if errors else 0


def build(args):
    try:
        folder = package.build(args.source, args.out, args.godot, args.key, args.channel, args.platform or ("android", "windows"))
    except package.BuildError as error:
        print(error)
        return 1
    if args.bundle:      # der App beilegen: ohne Versionsordner, zusammen mit dem passenden Prüfschlüssel
        target = contracts.ROOT / "game" / "packages" / folder.parent.name
        shutil.rmtree(target, ignore_errors=True)
        shutil.copytree(folder, target)
        (contracts.ROOT / "game" / "core" / "paket-schluessel.pub").write_bytes(package.public_pem(args.key))
        known = sorted(p.parent.name for p in target.parent.glob("*/manifest.json"))
        (target.parent / "pakete.txt").write_text("\n".join(known) + "\n", encoding="utf-8")
        folder = target
    print(folder)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("validate", help="Paketquelle gegen Schemas und Regeln prüfen")
    p.add_argument("source")
    p.add_argument("--channel", choices=("dev", "beta", "stable"))
    p.set_defaults(run=validate)
    p = commands.add_parser("keygen", help="Schlüsselpaar für Paketsignaturen erzeugen")
    p.add_argument("folder")
    p.set_defaults(run=lambda a: print(package.keygen(a.folder)))
    p = commands.add_parser("build", help="Paket bauen und signieren")
    p.add_argument("source")
    p.add_argument("--out", default="dist")
    p.add_argument("--key", required=True, help="privater Schlüssel (PEM)")
    p.add_argument("--godot", default="godot", help="Pfad zu Godot 4.8")
    p.add_argument("--channel", choices=("dev", "beta", "stable"))
    p.add_argument("--bundle", action="store_true", help="fertiges Paket nach game/packages legen und den Prüfschlüssel der App setzen")
    p.add_argument("--platform", action="append", choices=("android", "windows"), help="nur für diese Plattform, sonst beide")
    p.set_defaults(run=build)
    args = parser.parse_args()
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main())
