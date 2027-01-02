#!/usr/bin/env python3
"""Geodaten-Import für Tramverse. Lädt selbst nichts herunter, sondern liest Dateien, die schon da sind.

  run       Konfiguration und Datenordner -> Paketquelle
  depot     nur die Halle des Betriebshofs in eine fertige Paketquelle schreiben
  tiles     welche 1×1-km-Kacheln ein Ausschnitt braucht
  overpass  Abfrage für den OSM-Auszug eines Ausschnitts
"""
import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from tramverse import contracts, rules  # noqa: E402
from tramverse.geoimport import run as importer  # noqa: E402
from tramverse.geoimport.common import GeoImportError  # noqa: E402
from tramverse.geoimport.crs import Projector  # noqa: E402


def tiles(config):
    projector = Projector(config["crs"]["horizontal"])
    w, s, e, n = config["bbox"]
    xs, ys = projector.wgs84([w, e, e, w], [s, s, n, n])
    zone = config["crs"]["horizontal"][-2:]
    return [f"{zone}{x}-{y}" for x in range(int(min(xs) // 1000), int(max(xs) // 1000) + 1)
            for y in range(int(min(ys) // 1000), int(max(ys) // 1000) + 1)]


def overpass(config):
    w, s, e, n = config["bbox"]
    box = f"{s},{w},{n},{e}"
    return (f'[out:json][timeout:90];\n(\n  way["railway"="tram"]({box});\n);\n(._;>;);\nout body;\n'
            f'(\n  node["railway"="tram_stop"]({box});\n  node["public_transport"="stop_position"]["tram"="yes"]({box});\n);\nout body;\n')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("run", "depot"):
        one = sub.add_parser(name)
        one.add_argument("config")
        one.add_argument("--data", required=True, help="Ordner mit den heruntergeladenen Dateien")
        one.add_argument("--out", required=True, help="Zielordner der Paketquelle")
    for name in ("tiles", "overpass"):
        sub.add_parser(name).add_argument("config")
    args = parser.parse_args(argv)
    try:
        config = importer.load_config(args.config)
        if args.command == "tiles":
            print("\n".join(tiles(config)))
            return 0
        if args.command == "overpass":
            print(overpass(config), end="")
            return 0
        report = (importer.depot if args.command == "depot" else importer.run)(args.config, args.data, args.out)
    except (GeoImportError, OSError, ValueError, KeyError) as problem:
        print(f"Import abgebrochen: {type(problem).__name__}: {problem}", file=sys.stderr)
        return 2
    for key, value in report.stats.items():
        print(f"{key}: {value}")
    for text in report.warnings:
        print(f"Warnung: {text}")
    data, found = contracts.load_source(pathlib.Path(args.out))
    if data is not None:
        found = rules.check(data, None)
    errors = [f for f in found if f.level == "Fehler"]
    for finding in errors[:20]:
        print(finding)
    print(f"Vertragsprüfung: {len(errors)} Fehler, {len(found) - len(errors)} Warnungen. Bericht: {args.out}/review/import-report.md")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
