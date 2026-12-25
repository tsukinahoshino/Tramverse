"""Paketverzeichnis für die App und ein kleiner Server, der abgebrochene Downloads fortsetzen lässt.

Das Verzeichnis selbst ist nicht signiert: Es zeigt nur auf Pakete. Die App prüft jedes Manifest gegen ihren Schlüssel
und jede Datei gegen ihre SHA-256-Summe.
"""
import functools
import hashlib
import http.server
import json
import pathlib
import re

FILE_NAME = "verzeichnis.json"


def _order(version: str):
    core = version.split("-")[0].split(".")
    return tuple(int(part) if part.isdigit() else 0 for part in core)


def write(dist, out=None):
    """Schreibt das Verzeichnis über alle gebauten Pakete unter dist/<Paket>/<Version>/. Je Paket zählt die neueste Version."""
    dist = pathlib.Path(dist)
    newest = {}
    for path in sorted(dist.glob("*/*/manifest.json")):
        manifest = json.loads(path.read_text(encoding="utf-8"))
        key = manifest["package_id"]
        if key not in newest or _order(manifest["version"]) > _order(newest[key][0]["version"]):
            newest[key] = (manifest, path)
    packages = []
    for key, (manifest, path) in sorted(newest.items()):
        folder = path.parent.relative_to(dist).as_posix()
        packages.append({
            "package_id": key, "version": manifest["version"], "title": manifest["title"], "city": manifest["city"]["name"],
            "epoch": manifest["epoch"]["label"], "channel": manifest["channel"], "compatibility": manifest["compatibility"],
            "sizes": manifest["sizes"], "base_url": folder + "/", "manifest_sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
    target = pathlib.Path(out) if out else dist / FILE_NAME
    target.write_text(json.dumps({"format": "tramverse.catalog", "format_version": "1.0.0", "packages": packages}, ensure_ascii=False, indent=1), encoding="utf-8")
    return target


class RangeHandler(http.server.SimpleHTTPRequestHandler):
    """Wie der Dateiserver von Python, aber mit Range: bytes=n- zum Fortsetzen."""

    def send_head(self):
        requested = re.fullmatch(r"bytes=(\d+)-", self.headers.get("Range", ""))
        path = pathlib.Path(self.translate_path(self.path))
        if not requested or not path.is_file():
            return super().send_head()
        start, size = int(requested[1]), path.stat().st_size
        if start >= size:
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{size}")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return None
        source = path.open("rb")
        source.seek(start)
        self.send_response(206)
        self.send_header("Content-Type", self.guess_type(str(path)))
        self.send_header("Content-Range", f"bytes {start}-{size - 1}/{size}")
        self.send_header("Content-Length", str(size - start))
        self.end_headers()
        return source

    def log_message(self, *args):
        pass


def server(folder, port=8000, host=""):
    """Server über folder, noch nicht gestartet (serve_forever). port 0 wählt einen freien."""
    return http.server.ThreadingHTTPServer((host, port), functools.partial(RangeHandler, directory=str(folder)))
