"""Verzeichnis für die App: Stadtpakete zum Laden und die neueste App-Fassung. Dazu ein kleiner Server für das eigene Netz.

Je Stadt und Plattform entsteht eine Datei .tvpaket: Kopf, Manifest, Signatur, dann die Dateien in der Reihenfolge von
ordered(). Was man weglassen darf, steht am Ende. Die App liest den Anfang und holt per HTTP-Range nur, was ihr fehlt.

Pakete schützt ihr signiertes Manifest. Den Teil über die App schützt verzeichnis.sig, ohne sie nimmt die App kein Update an.

Die offiziellen Städte liegen in der festen Veröffentlichung "stadtdaten", unabhängig von der App-Version. Ihr Verzeichnis
stadtverzeichnis.json trägt Inhalt und Signatur in einer Datei, damit sich beides nur gemeinsam ändern kann. Archive heißen
dort nach Version und Inhalt und werden nie überschrieben; ältere Einträge bleiben für ältere Apps stehen.
"""
import base64
import functools
import hashlib
import http.server
import json
import os
import pathlib
import re
import shutil
import struct

from . import package

FILE_NAME = "verzeichnis.json"
SIGNATURE_NAME = "verzeichnis.sig"
CITY_NAME = "stadtverzeichnis.json"
MAGIC = b"TVPAKET1"
PLATFORMS = ("android", "windows")


def _order(version: str):
    """Wie ReleaseSource in der App: dev < beta < rc < fertig, dahinter die Zahlen der Vorabstufe."""
    core, _, suffix = version.partition("-")
    numbers = [int(part) if part.isdigit() else 0 for part in core.split(".")]
    stage = 3 if not suffix else 2 if suffix.startswith("rc") else 1 if suffix.startswith("beta") else 0
    rest = [int(hit) for hit in re.findall(r"[0-9]+", suffix)]
    while rest and not rest[-1]:
        rest.pop()          # rc und rc0 sind wie in der App gleich
    return (*numbers, stage, *rest)


def ordered(manifest, platform):
    """Dateien einer Plattform, wie sie im Archiv liegen: erst das Nötige, dann das Weglassbare."""
    files = [f for f in manifest["files"] if f["platform"] in ("all", platform)]
    return [f for f in files if "part" not in f] + [f for f in files if "part" in f]


def content(manifest, platform):
    """Kennzahl über den Inhalt. Sie bleibt gleich, solange sich keine Datei ändert, auch bei neuem Baudatum."""
    lines = sorted(f"{f['path']} {f['sha256']}\n" for f in ordered(manifest, platform))
    return hashlib.sha256("".join(lines).encode()).hexdigest()


def archive(folder, platform, target):
    """Schreibt das Archiv eines gebauten Paketordners."""
    folder = pathlib.Path(folder)
    raw, signature = ((folder / name).read_bytes() for name in ("manifest.json", "manifest.sig"))
    target = pathlib.Path(target)
    work = target.with_name(f".{target.name}.neu")
    try:
        with open(work, "wb") as out:
            out.write(MAGIC + struct.pack("<II", len(raw), len(signature)) + raw + signature)
            for entry in ordered(json.loads(raw), platform):
                with open(folder / entry["path"], "rb") as source:
                    shutil.copyfileobj(source, out, 1 << 20)
        os.replace(work, target)          # ein Abbruch lässt das bisherige Archiv stehen
    finally:
        work.unlink(missing_ok=True)
    return target


def _stamp(manifest, platform):
    """Kurze Kennung für den Archivnamen: ändert sich mit dem Inhalt oder den Anforderungen an die App."""
    needs = json.dumps(manifest["compatibility"], sort_keys=True)
    return hashlib.sha256((content(manifest, platform) + needs).encode()).hexdigest()[:10]


def signed(catalog, key):
    """Inhalt und Signatur in einer Datei."""
    raw = json.dumps(catalog, ensure_ascii=False, indent=1).encode()
    return json.dumps({"format": "tramverse.signed-catalog", "catalog": base64.b64encode(raw).decode(),
                       "signature": base64.b64encode(package.sign(raw, key)).decode()}).encode()


def opened(envelope, public_key):
    """Inhalt eines signierten Verzeichnisses. ValueError, wenn die Signatur nicht passt."""
    try:
        data = json.loads(envelope)
        raw, signature = (base64.b64decode(data[name], validate=True) for name in ("catalog", "signature"))
    except (KeyError, TypeError, json.JSONDecodeError, ValueError) as error:
        raise ValueError(f"kein signiertes Verzeichnis: {error}") from error
    if data.get("format") != "tramverse.signed-catalog" or not package.verify_signature(raw, signature, public_key):
        raise ValueError("die Signatur des Verzeichnisses stimmt nicht")
    return json.loads(raw)


def merge(old, new):
    """Neue Einträge zu den vorhandenen: Je Paket, Version und Anforderungen gilt der neue, alles andere bleibt."""
    def which(entry):
        return entry["package_id"], entry["version"], json.dumps(entry["compatibility"], sort_keys=True)
    replaced = {which(entry) for entry in new}
    kept = [entry for entry in old if which(entry) not in replaced]
    return sorted(kept + new, key=lambda entry: (entry["package_id"], _order(entry["version"])))


def write(dist, out=None, app=None, key=None, base="", archives_to=None, previous=None):
    """Schreibt Archive und Verzeichnis über alle Pakete unter dist nach out. Je Paket zählt die neueste Version.

    app: Angaben zur App-Fassung (siehe app_entry), key: privater Schlüssel für verzeichnis.sig.
    base: Adresse der Städteablage (endet mit /). Dann heißen die Archive nach ihrem Inhalt, liegen unter archives_to und
    das Verzeichnis nennt ihre volle Adresse. Zusätzlich entsteht dort stadtverzeichnis.json; previous sind die Pakete des
    bisherigen Verzeichnisses, die erhalten bleiben.
    """
    dist = pathlib.Path(dist)
    out = pathlib.Path(out) if out else dist
    out.mkdir(parents=True, exist_ok=True)
    newest = {}
    for path in sorted(dist.rglob("manifest.json")):
        if any(part.startswith(".") for part in path.relative_to(dist).parts):
            continue          # Arbeitsordner eines abgebrochenen Baus
        manifest = json.loads(path.read_text(encoding="utf-8"))
        name = manifest["package_id"]
        if name not in newest or _order(manifest["version"]) > _order(newest[name][0]["version"]):
            newest[name] = (manifest, path.parent)
    store = pathlib.Path(archives_to) if archives_to else out
    store.mkdir(parents=True, exist_ok=True)
    packages = []
    for name, (manifest, folder) in sorted(newest.items()):
        archives = {}
        for platform in PLATFORMS:
            files = ordered(manifest, platform)
            if not any(f["platform"] == platform for f in files):
                continue
            stamp = f"-{_stamp(manifest, platform)}" if base else ""
            target = archive(folder, platform, store / f"Tramverse-Stadt-{name}-{manifest['version']}-{platform}{stamp}.tvpaket")
            archives[platform] = {"url": base + target.name, "bytes": sum(f["bytes"] for f in files), "base_bytes": sum(f["bytes"] for f in files if "part" not in f),
                                  "content": content(manifest, platform)}
        packages.append({
            "package_id": name, "version": manifest["version"], "title": manifest["title"], "city": manifest["city"]["name"],
            "epoch": manifest["epoch"]["label"], "channel": manifest["channel"], "compatibility": manifest["compatibility"], "archives": archives})
    raw = json.dumps({"format": "tramverse.catalog", "format_version": "2.0.0", **({"app": app} if app else {}), "packages": packages}, ensure_ascii=False, indent=1).encode()
    target = out / FILE_NAME
    target.write_bytes(raw)
    if key:
        (out / SIGNATURE_NAME).write_bytes(package.sign(raw, key))
        if base:
            cities = {"format": "tramverse.catalog", "format_version": "2.0.0", "packages": merge(previous or [], packages)}
            (store / CITY_NAME).write_bytes(signed(cities, key))
    return target


def app_entry(folder, version, code):
    """Angaben zu APK, Setup und MSI einer App-Fassung aus dem Ordner mit den fertigen Dateien."""
    names = {"android-arm64": f"Tramverse-{version}.apk", "windows-x64-setup": f"Tramverse-{version}-Setup.exe", "windows-x64-msi": f"Tramverse-{version}.msi"}
    files = {}
    for kind, name in names.items():
        path = pathlib.Path(folder) / name
        with open(path, "rb") as source:
            files[kind] = {"url": name, "bytes": path.stat().st_size, "sha256": hashlib.file_digest(source, "sha256").hexdigest()}
    channel = "stable" if "-" not in version else "rc" if "-rc" in version else "beta"
    return {"version": version, "code": code, "channel": channel, "files": files}


class RangeHandler(http.server.SimpleHTTPRequestHandler):
    """Wie der Dateiserver von Python, aber mit Range: bytes=n- und bytes=n-m."""

    left = None

    def send_head(self):
        self.left = None
        requested = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        path = pathlib.Path(self.translate_path(self.path))
        if not requested or not path.is_file():
            return super().send_head()
        start, size = int(requested[1]), path.stat().st_size
        end = min(int(requested[2]), size - 1) if requested[2] else size - 1
        if start >= size or end < start:
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{size}")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return None
        source = path.open("rb")
        source.seek(start)
        self.left = end - start + 1
        self.send_response(206)
        self.send_header("Content-Type", self.guess_type(str(path)))
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(self.left))
        self.end_headers()
        return source

    def copyfile(self, source, outputfile):
        if self.left is None:
            return super().copyfile(source, outputfile)
        while self.left > 0 and (chunk := source.read(min(self.left, 1 << 16))):
            outputfile.write(chunk)
            self.left -= len(chunk)

    def log_message(self, *args):
        pass


def server(folder, port=8000, host=""):
    """Server über folder, noch nicht gestartet (serve_forever). port 0 wählt einen freien."""
    return http.server.ThreadingHTTPServer((host, port), functools.partial(RangeHandler, directory=str(folder)))
