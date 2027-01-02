"""Verträge laden: Schemas, Kataloge und Paketquellen."""
import json
import pathlib
from typing import NamedTuple

from jsonschema import Draft202012Validator, FormatChecker
from referencing import Registry, Resource

ROOT = pathlib.Path(__file__).resolve().parents[2]
CONTRACTS = ROOT / "contracts"
VERSION = (CONTRACTS / "VERSION").read_text().strip()

SCHEMA_BY_FORMAT = {
    "tramverse.package-source": "package-source", "tramverse.package-manifest": "package-manifest", "tramverse.provenance": "provenance",
    "tramverse.track-graph": "track-graph", "tramverse.signals": "signals", "tramverse.timetable": "timetable", "tramverse.city": "city",
    "tramverse.vehicle": "vehicle", "tramverse.cab": "cab", "tramverse.signal-catalog": "signal-catalog", "tramverse.roads": "roads", "tramverse.depot": "depot",
}
PACKAGE_FILES = {"package": "package.json", "track": "track.json", "signals": "signals.json", "timetable": "timetable.json", "city": "city.json"}
# Dürfen fehlen, dann hat das Paket diesen Teil nicht.
OPTIONAL_FILES = {"roads": "roads.json", "depot": "depot.json"}


class Finding(NamedTuple):
    code: str
    level: str  # "Fehler" oder "Warnung"
    where: str
    text: str

    def __str__(self):
        return f"{self.level:7} {self.code:4} {self.where}: {self.text}"


def read_json(path):
    return json.loads(pathlib.Path(path).read_text(encoding="utf-8"))


def _registry():
    schemas = [read_json(p) for p in sorted((CONTRACTS / "schemas").glob("*.schema.json"))]
    return Registry().with_resources((s["$id"], Resource.from_contents(s)) for s in schemas)


REGISTRY = _registry()


def catalog(name):
    return read_json(CONTRACTS / "catalogs" / name)


# Lichtsignale können auch nichts zeigen, zum Beispiel ein Abfahrsignal. Diesen Begriff kennt jeder Katalog.
DARK = {"code": "dunkel", "group": "", "form": "light", "effect": "none", "image": "kein Licht", "meaning": "zeigt nichts an", "value": None}


def rulebook(rulebook_id):
    return next((b for b in catalog("rulebooks.json")["rulebooks"] if b["id"] == rulebook_id), None)


def signal_types(rulebook_id):
    """Signalbegriffe eines Regelwerks nach Kürzel, dazu dunkel. Leer, wenn der Katalog fehlt."""
    book = rulebook(rulebook_id)
    return {s["code"]: s for s in (*catalog(book["catalog"])["signals"], DARK)} if book and book["catalog"] else {}


def signal_asset(code):
    """Pfad des Signalbilds im Asset-Pack. Dieselbe Regel steht in tools/godot/build_assets.gd."""
    slug = code.lower()
    for letter, plain in (("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"), (" ", "-")):
        slug = slug.replace(letter, plain)
    return f"signals/{slug}.res"


def schema_findings(data, where):
    """Prüft ein Dokument gegen das Schema, das zu seinem Feld format gehört."""
    name = SCHEMA_BY_FORMAT.get(data.get("format") if isinstance(data, dict) else None)
    if name is None:
        return [Finding("X1", "Fehler", where, "unbekanntes oder fehlendes Feld format")]
    validator = Draft202012Validator({"$ref": f"urn:tramverse:contracts:1:{name}"}, registry=REGISTRY, format_checker=FormatChecker())
    found = []
    for error in sorted(validator.iter_errors(data), key=lambda e: list(map(str, e.absolute_path))):
        path = "/".join(str(p) for p in error.absolute_path) or "(Wurzel)"
        found.append(Finding("X1", "Fehler", f"{where} {path}", error.message[:200]))
    return found


def _merge_provenance(folder, found):
    """Fasst provenance/*.json zusammen, damit jede Rolle ihre eigene Datei pflegt.

    Dieselbe Lizenz oder Quelle darf in mehreren Dateien stehen, wenn der Eintrag gleich ist.
    """
    merged = None
    for path in sorted(folder.glob("*.json")):
        part = read_json(path)
        problems = schema_findings(part, f"provenance/{path.name}")
        found += problems
        if problems:
            continue
        if merged is None:
            merged = {**part, "licenses": [], "sources": [], "metas": []}
        if part["package_id"] != merged["package_id"]:
            found.append(Finding("X2", "Fehler", f"provenance/{path.name}", f"gehört zu {part['package_id']}"))
        for key in ("licenses", "sources", "metas"):
            known = {item["id"]: item for item in merged[key]}
            for item in part[key]:
                if item["id"] not in known:
                    merged[key].append(item)
                elif known[item["id"]] != item:
                    found.append(Finding("X3", "Fehler", item["id"], "steht mit verschiedenem Inhalt in mehreren Dateien"))
    if merged is None and not found:
        found.append(Finding("X1", "Fehler", "provenance", "Ordner ist leer oder fehlt"))
    return merged


def load_source(folder):
    """Lädt eine Paketquelle. Gibt (Daten, Befunde) zurück. Bei Schemafehlern sind die Daten None."""
    folder = pathlib.Path(folder)
    data, found = {"vehicles": {}, "cabs": {}}, []
    data["provenance"] = _merge_provenance(folder / "provenance", found)
    paths = {key: folder / name for key, name in PACKAGE_FILES.items()}
    for key, path in paths.items():
        if not path.is_file():
            found.append(Finding("X1", "Fehler", path.name, "Datei fehlt"))
            continue
        data[key] = read_json(path)
        found += schema_findings(data[key], path.name)
    for key, name in OPTIONAL_FILES.items():
        if (folder / name).is_file():
            data[key] = read_json(folder / name)
            found += schema_findings(data[key], name)
    for key in ("vehicles", "cabs"):
        for path in sorted((folder / key).glob("*.json")):
            item = read_json(path)
            problems = schema_findings(item, f"{key}/{path.name}")
            if not problems and item["id"] != path.stem:
                problems = [Finding("X1", "Fehler", f"{key}/{path.name}", f"Dateiname passt nicht zur Kennung {item['id']}")]
            found += problems
            if not problems:
                data[key][item["id"]] = item
    return (None if found else data), found
