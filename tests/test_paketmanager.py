"""Paketmanager Ende zu Ende: bauen, anbieten, laden, anhalten, fortsetzen, offline nutzen, entfernen.

Gebaut wird das erfundene Testfeld mit einem Wegwerfschlüssel. Die Prüfungen selbst stehen in
game/tests/package_tests.gd; hier läuft der Server, auch mit absichtlich beschädigten Fassungen.
"""
import functools
import http.server
import json
import os
import pathlib
import shutil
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
    return package.build(source, served / name, os.environ["GODOT"], key, None, ("android", "windows"))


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
    catalog.write(served / "ok")
    shutil.copytree(served / "ok", served / "slow")
    for name in ("broken", "forged"):
        shutil.copytree(served / "ok", served / name)
    for pack in (served / "broken" / ID / "0.2.0").glob("assets.*.pck"):
        data = bytearray(pack.read_bytes())
        data[len(data) // 2] ^= 1
        pack.write_bytes(bytes(data))
    manifest = served / "forged" / ID / "0.2.0" / "manifest.json"
    manifest.write_bytes(manifest.read_bytes().replace(b"Testfeld", b"Testfelt", 1))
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
    assert all(path.startswith("/ok/") and wanted.startswith("bytes=") for path, wanted in resumed)

    # Ab hier gibt es keinen Server mehr.
    _godot("offline", "-", tmp_path, keys / "public.pem")
    _godot("entfernen", "-", tmp_path, keys / "public.pem")
