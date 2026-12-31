#!/usr/bin/env python3
"""Tramverse-Werkzeug.

  python tools/tv.py validate packages-src/testfeld-synthetic [--channel stable]
  python tools/tv.py keygen ~/.tramverse-keys
  python tools/tv.py build packages-src/testfeld-synthetic --key ~/.tramverse-keys/private.pem --godot godot
  python tools/tv.py build packages-src/brandenburg-havel-current --key ~/.tramverse-keys/private.pem --godot godot --bundle
  python tools/tv.py catalog dist --out angebot    # Archive und verzeichnis.json für den Paket-Manager der App
  python tools/tv.py serve angebot --port 8000        # im eigenen Netz anbieten, mit Fortsetzen
"""
import argparse
import pathlib
import re
import shutil
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from tramverse import catalog, contracts, package, rules  # noqa: E402


def validate(args):
    data, found = contracts.load_source(args.source)
    if data is not None:
        found = rules.check(data, args.channel)
    for item in found:
        print(item)
    errors = sum(f.level == "Fehler" for f in found)
    print(f"{errors} Fehler, {len(found) - errors} Warnungen")
    return 1 if errors else 0


def keygen(args):
    try:
        print(package.keygen(args.folder))
    except package.BuildError as error:
        print(error)
        return 1
    return 0


def build(args):
    try:
        folder = package.build(args.source, args.out, args.godot, args.key, args.channel, args.platform or ("android", "windows"))
    except package.BuildError as error:
        print(error)
        return 1
    if args.bundle:      # der App beilegen: ohne Versionsordner, zusammen mit dem passenden Prüfschlüssel
        target = contracts.ROOT / "game" / "packages" / folder.parent.name
        with package.replacing(target) as work:
            shutil.copytree(folder, work, dirs_exist_ok=True)
        (contracts.ROOT / "game" / "core" / "paket-schluessel.pub").write_bytes(package.public_pem(args.key))
        known = sorted(p.parent.name for p in target.parent.glob("*/manifest.json") if not p.parent.name.startswith("."))
        (target.parent / "pakete.txt").write_text("\n".join(known) + "\n", encoding="utf-8")
        folder = target
    print(folder)
    return 0


def write_catalog(args):
    app = None
    if args.app:
        if not args.key:
            print("--app braucht --key, sonst nimmt keine App das Update an")
            return 1
        presets = (contracts.ROOT / "game" / "export_presets.cfg").read_text(encoding="utf-8")
        app = catalog.app_entry(args.app, re.search(r'version/name="([^"]+)"', presets)[1], int(re.search(r"version/code=([0-9]+)", presets)[1]))
    previous = None
    if args.previous:
        # Nur ein Verzeichnis mit gültiger Signatur wird fortgeschrieben, sonst ginge Fremdes mit unserer Unterschrift hinaus.
        previous = catalog.opened(pathlib.Path(args.previous).read_bytes(), args.public_key)["packages"]
    print(catalog.write(args.dist, args.out, app, args.key, args.cities_url, args.cities_out, previous))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("validate", help="Paketquelle gegen Schemas und Regeln prüfen")
    p.add_argument("source")
    p.add_argument("--channel", choices=("dev", "beta", "stable"))
    p.set_defaults(run=validate)
    p = commands.add_parser("keygen", help="Schlüsselpaar für Paketsignaturen erzeugen")
    p.add_argument("folder")
    p.set_defaults(run=keygen)
    p = commands.add_parser("build", help="Paket bauen und signieren")
    p.add_argument("source")
    p.add_argument("--out", default="dist")
    p.add_argument("--key", required=True, help="privater Schlüssel (PEM)")
    p.add_argument("--godot", default="godot", help="Pfad zu Godot 4.8")
    p.add_argument("--channel", choices=("dev", "beta", "stable"))
    p.add_argument("--bundle", action="store_true", help="fertiges Paket nach game/packages legen und den Prüfschlüssel der App setzen")
    p.add_argument("--platform", action="append", choices=("android", "windows"), help="nur für diese Plattform, sonst beide")
    p.set_defaults(run=build)
    p = commands.add_parser("catalog", help="Ladbare Archive und Verzeichnis über alle gebauten Pakete schreiben")
    p.add_argument("dist")
    p.add_argument("--out", help="Zielordner, sonst dist")
    p.add_argument("--app", help="Ordner mit APK, Setup und MSI: nimmt diese App-Fassung als Update auf")
    p.add_argument("--key", help="privater Schlüssel (PEM) für verzeichnis.sig, nötig mit --app")
    p.add_argument("--cities-url", default="", help="Adresse der Städteablage; erzeugt dazu das signierte stadtverzeichnis.json")
    p.add_argument("--cities-out", help="Ordner für Stadtarchive und stadtverzeichnis.json, sonst --out")
    p.add_argument("--previous", help="bisheriges stadtverzeichnis.json, dessen Einträge erhalten bleiben")
    p.add_argument("--public-key", default=str(pathlib.Path(__file__).resolve().parents[1] / "game/core/paket-schluessel.pub"),
                   help="Prüfschlüssel für --previous")
    p.set_defaults(run=write_catalog)
    p = commands.add_parser("serve", help="Ordner mit Paketen über HTTP anbieten")
    p.add_argument("dist")
    p.add_argument("--port", type=int, default=8000)
    p.set_defaults(run=lambda a: catalog.server(a.dist, a.port).serve_forever())
    args = parser.parse_args()
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main())
