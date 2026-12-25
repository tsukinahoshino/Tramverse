"""Gemeinsames: Fehler, Bericht, sicheres Einlesen, Kennungen."""
import glob
import hashlib
import io
import pathlib
import re
import zipfile

MAX_MEMBER = 1 << 30       # 1 GiB je Datei in einem Archiv
MAX_ARCHIVE = 4 << 30      # 4 GiB entpackt je Archiv


class GeoImportError(RuntimeError):
    pass


class Report:
    """Sammelt, was geprüft, übersprungen oder angenommen wurde."""

    def __init__(self):
        self.notes = []
        self.warnings = []
        self.stats = {}

    def note(self, text):
        if text not in self.notes:
            self.notes.append(text)

    def warn(self, text):
        if text not in self.warnings:
            self.warnings.append(text)

    def count(self, key, step=1):
        self.stats[key] = self.stats.get(key, 0) + step


def slug(text, fallback="x"):
    text = text.lower()
    for letter, plain in (("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")):
        text = text.replace(letter, plain)
    return re.sub(r"[^a-z0-9]+", "-", text).strip("-") or fallback


def unique(wanted, used):
    name, number = wanted, 2
    while name in used:
        name = f"{wanted}-{number}"
        number += 1
    used.add(name)
    return name


def expand(patterns, folder):
    """Dateimuster relativ zum Datenordner auflösen. Reihenfolge ist fest."""
    found = []
    for pattern in patterns:
        hits = sorted(glob.glob(str(pathlib.Path(folder) / pattern)))
        if not hits:
            raise GeoImportError(f"Keine Datei passt zu {pattern} in {folder}")
        found += [pathlib.Path(h) for h in hits]
    return found


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def members(path, suffixes):
    """(Name, Datenstrom) je passender Datei. Archive werden im Speicher gelesen, nie ausgepackt."""
    path = pathlib.Path(path)
    if path.suffix.lower() != ".zip":
        if path.suffix.lower() not in suffixes:
            raise GeoImportError(f"{path.name}: erwartet wird {', '.join(suffixes)} oder .zip")
        with open(path, "rb") as handle:
            yield path.name, handle
        return
    with zipfile.ZipFile(path) as archive:
        infos = [i for i in archive.infolist() if not i.is_dir() and pathlib.PurePosixPath(i.filename).suffix.lower() in suffixes]
        if not infos:
            raise GeoImportError(f"{path.name}: enthält keine Datei mit {', '.join(suffixes)}")
        if any(i.file_size > MAX_MEMBER for i in infos) or sum(i.file_size for i in infos) > MAX_ARCHIVE:
            raise GeoImportError(f"{path.name}: entpackt unplausibel groß, Archiv prüfen")
        for info in sorted(infos, key=lambda i: i.filename):
            yield pathlib.PurePosixPath(info.filename).name, io.BytesIO(archive.read(info))
