"""Verzeichnis für die App: Stadtpakete zum Laden und die neueste App-Fassung. Dazu ein kleiner Server für das eigene Netz.

Je Stadt und Plattform entsteht eine Datei .tvpaket: Kopf, Manifest, Signatur, dann die Dateien in der Reihenfolge von
ordered(). Was man weglassen darf, steht am Ende. Die App liest den Anfang und holt per HTTP-Range nur, was ihr fehlt.

Pakete schützt ihr signiertes Manifest. Den Teil über die App schützt verzeichnis.sig, ohne sie nimmt die App kein Update an.
"""
import functools
import hashlib
import http.server
import json
import pathlib
import re
import shutil
import struct

from . import package

FILE_NAME = "verzeichnis.json"
SIGNATURE_NAME = "verzeichnis.sig"
MAGIC = b"TVPAKET1"
PLATFORMS = ("android", "windows")


def _order(version: str):
    core = version.split("-")[0].split(".")
    return tuple(int(part) if part.isdigit() else 0 for part in core)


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
    with open(target, "wb") as out:
        out.write(MAGIC + struct.pack("<II", len(raw), len(signature)) + raw + signature)
        for entry in ordered(json.loads(raw), platform):
            with open(folder / entry["path"], "rb") as source:
                shutil.copyfileobj(source, out, 1 << 20)
    return target


def write(dist, out=None, app=None, key=None):
    """Schreibt Archive und Verzeichnis über alle Pakete unter dist nach out. Je Paket zählt die neueste Version.

    app: Angaben zur App-Fassung (siehe app_entry), key: privater Schlüssel für verzeichnis.sig.
    """
    dist = pathlib.Path(dist)
    out = pathlib.Path(out) if out else dist
    out.mkdir(parents=True, exist_ok=True)
    newest = {}
    for path in sorted(dist.rglob("manifest.json")):
        manifest = json.loads(path.read_text(encoding="utf-8"))
        name = manifest["package_id"]
        if name not in newest or _order(manifest["version"]) > _order(newest[name][0]["version"]):
            newest[name] = (manifest, path.parent)
    packages = []
    for name, (manifest, folder) in sorted(newest.items()):
        archives = {}
        for platform in PLATFORMS:
            files = ordered(manifest, platform)
            if not any(f["platform"] == platform for f in files):
                continue
            target = archive(folder, platform, out / f"Tramverse-Stadt-{name}-{manifest['version']}-{platform}.tvpaket")
            archives[platform] = {"url": target.name, "bytes": sum(f["bytes"] for f in files), "base_bytes": sum(f["bytes"] for f in files if "part" not in f),
                                  "content": content(manifest, platform)}
        packages.append({
            "package_id": name, "version": manifest["version"], "title": manifest["title"], "city": manifest["city"]["name"],
            "epoch": manifest["epoch"]["label"], "channel": manifest["channel"], "compatibility": manifest["compatibility"], "archives": archives})
    raw = json.dumps({"format": "tramverse.catalog", "format_version": "2.0.0", **({"app": app} if app else {}), "packages": packages}, ensure_ascii=False, indent=1).encode()
    target = out / FILE_NAME
    target.write_bytes(raw)
    if key:
        (out / SIGNATURE_NAME).write_bytes(package.sign(raw, key))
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
