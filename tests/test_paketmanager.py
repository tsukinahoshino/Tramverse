"""Paketmanager Ende zu Ende: bauen, anbieten, laden, anhalten, fortsetzen, offline nutzen, entfernen.

Gebaut wird das erfundene Testfeld mit einem Wegwerfschlüssel. Die Prüfungen selbst stehen in
game/tests/package_tests.gd; hier läuft der Server, auch mit absichtlich beschädigten Fassungen.
"""
import functools
import hashlib
import http.server
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import threading
import time

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from tramverse import catalog, package  # noqa: E402

GAME = ROOT / "game"
ID = "testfeld-synthetic"


class Handler(catalog.RangeHandler):
    """Merkt sich die Anfragen und liefert unter /slow/ langsam, damit sich ein Download anhalten lässt."""

    requests = []

    def send_head(self):
        Handler.requests.append((self.path, self.headers.get("Range")))
        return super().send_head()

    def copyfile(self, source, outputfile):
        if not self.path.startswith("/slow/"):
            return super().copyfile(source, outputfile)
        try:
            while chunk := source.read(4096):
                outputfile.write(chunk)
                outputfile.flush()
                time.sleep(0.03)
        except (BrokenPipeError, ConnectionResetError):
            pass          # die App hat angehalten


def _build(work, served, name, version, key):
    source = work / f"quelle-{version}"
    shutil.copytree(ROOT / "packages-src" / ID, source)
    meta = json.loads((source / "package.json").read_text(encoding="utf-8"))
    meta["version"] = version
    (source / "package.json").write_text(json.dumps(meta, ensure_ascii=False, indent=1), encoding="utf-8")
    return package.build(source, work / "gebaut" / name, os.environ["GODOT"], key, None, ("android", "windows"))


def _godot(part, base, work, key):
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--script", "res://tests/package_tests.gd",
                          "--", part, base, str(work / "nutzer"), str(key)], capture_output=True, text=True, timeout=300)
    output = run.stdout + run.stderr
    assert run.returncode == 0 and " 0 Fehler" in run.stdout, output[-3000:]
    assert "SCRIPT ERROR" not in output, output[-3000:]
    print(part, run.stdout.strip().splitlines()[-1])


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
def test_download_resume_offline_and_remove(tmp_path):
    keys = package.keygen(tmp_path / "schluessel")
    served = tmp_path / "angebot"
    good = _build(tmp_path, served, "ok", "0.2.0", keys / "private.pem")
    _build(tmp_path, served, "old", "0.1.0", keys / "private.pem")
    for name in ("ok", "old"):
        catalog.write(tmp_path / "gebaut" / name, served / name)
    shutil.copytree(served / "ok", served / "slow")
    for name in ("broken", "forged"):
        shutil.copytree(served / "ok", served / name)
    for path in (served / "broken").glob("*.tvpaket"):
        data = bytearray(path.read_bytes())
        data[-len(data) // 3] ^= 1
        path.write_bytes(bytes(data))
    for path in (served / "forged").glob("*.tvpaket"):
        path.write_bytes(path.read_bytes().replace(b"Testfeld", b"Testfelt", 1))
    assert good.is_dir()

    subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, text=True, timeout=300)
    Handler.requests = []
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=str(served)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        _godot("laden", f"http://127.0.0.1:{server.server_address[1]}/", tmp_path, keys / "public.pem")
    finally:
        server.shutdown()
        server.server_close()
    resumed = [(path, wanted) for path, wanted in Handler.requests if wanted]
    assert resumed, f"kein Fortsetzen mit Range: {Handler.requests}"
    # Nach dem Anhalten beginnt die Anfrage hinter dem, was schon da ist.
    starts = [int(re.fullmatch(r"bytes=(\d+)-\d+", wanted)[1]) for path, wanted in resumed if path.startswith("/ok/")]
    assert any(start > 0 for start in starts), resumed

    files = tmp_path / "dateien"
    files.mkdir()
    windows, = (served / "ok").glob("*-windows.tvpaket")
    android, = (served / "ok").glob("*-android.tvpaket")
    shutil.copy(windows, files / "gut.tvpaket")
    # Das Testfeld hat keine Texturen und ist für beide Plattformen gleich. Ein echtes Android-Archiv ist anders groß.
    (files / "android.tvpaket").write_bytes(android.read_bytes() + b"mehr Texturen")
    shutil.copy(served / "broken" / windows.name, files / "kaputt.tvpaket")
    (files / "halb.tvpaket").write_bytes(windows.read_bytes()[:-1000])
    (files / "text.tvpaket").write_text("Das ist nur Text und kein Paket.", encoding="utf-8")
    _godot("datei", str(files), tmp_path, keys / "public.pem")

    # Ab hier gibt es keinen Server mehr.
    _godot("offline", "-", tmp_path, keys / "public.pem")
    _godot("entfernen", "-", tmp_path, keys / "public.pem")


def _release(folder, version, key, tag=None, change=None, signed=True):
    """Stellt eine Veröffentlichung wie auf GitHub nach: Ordner mit Installationsdateien und signiertem Verzeichnis."""
    folder.mkdir(parents=True)
    for name in (f"Tramverse-{version}.apk", f"Tramverse-{version}-Setup.exe", f"Tramverse-{version}.msi"):
        (folder / name).write_bytes(f"Inhalt von {name}".encode() * 5000)
    app = catalog.app_entry(folder, version, 8)
    if change:
        change(app)
    leer = folder / "leer"
    leer.mkdir()
    catalog.write(leer, folder, app, key)
    names = [catalog.FILE_NAME, catalog.SIGNATURE_NAME] if signed else [catalog.FILE_NAME]
    base = f"BASIS{folder.name}/"
    return {"tag_name": tag or f"v{version}", "draft": False, "html_url": base, "assets": [{"name": n, "browser_download_url": base + n} for n in names]}


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
def test_app_update(tmp_path):
    key = package.keygen(tmp_path / "schluessel") / "private.pem"
    other = package.keygen(tmp_path / "fremd") / "private.pem"
    served = tmp_path / "angebot"

    def wrong_sum(app):
        for file in app["files"].values():
            file["sha256"] = "0" * 64

    new = _release(served / "neu", "0.1.0-rc5.1", key)
    old = _release(served / "alt", "0.1.0-rc4", key)
    lists = {"neu.json": [old, new], "alt.json": [old], "leer.json": [], "ohne.json": [{"tag_name": "v0.2.0", "assets": [{"name": "x.apk", "browser_download_url": "x"}]}],
             "gefaelscht.json": [_release(served / "gefaelscht", "0.1.0-rc6", other)],
             "falsche-summe.json": [_release(served / "summe", "0.1.0-rc6", key, change=wrong_sum)]}
    server = catalog.server(served, 0, "127.0.0.1")
    base = f"http://127.0.0.1:{server.server_address[1]}/"
    for name, content in lists.items():
        (served / name).write_text(json.dumps(content).replace("BASIS", base), encoding="utf-8")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        _godot("update", base, tmp_path, key.with_name("public.pem"))
    finally:
        server.shutdown()
        server.server_close()


def test_archive_layout(tmp_path):
    """Weglassbares liegt am Ende, die Kennzahl hängt nur am Inhalt."""
    files = {"network.sqlite": ("all", None), "assets.android.cl-1-luftbild.pck": ("android", "luftbild"), "assets.android.cl-1.pck": ("android", None), "assets.windows.pck": ("windows", None)}
    folder = tmp_path / "paket"
    folder.mkdir()
    entries = []
    for name, (platform, part) in files.items():
        (folder / name).write_bytes(name.encode() * 3)
        entries.append({"path": name, "platform": platform, "sha256": hashlib.sha256(name.encode() * 3).hexdigest(), "bytes": len(name) * 3, **({"part": part} if part else {})})
    manifest = {"files": entries, "build": 1}
    (folder / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (folder / "manifest.sig").write_bytes(b"s" * 384)
    raw = catalog.archive(folder, "android", tmp_path / "a.tvpaket").read_bytes()
    head, signature = struct.unpack("<II", raw[8:16])
    assert raw[:8] == b"TVPAKET1" and signature == 384 and json.loads(raw[16:16 + head]) == manifest
    assert raw[16 + head + signature:] == b"".join(n.encode() * 3 for n in ("network.sqlite", "assets.android.cl-1.pck", "assets.android.cl-1-luftbild.pck"))
    before = catalog.content(manifest, "android")
    assert catalog.content({**manifest, "build": 2}, "android") == before
    entries[1]["sha256"] = "0" * 64
    assert catalog.content(manifest, "android") != before and catalog.content(manifest, "windows") == catalog.content({"files": entries[:1] + entries[3:]}, "windows")
