"""Paketmanager Ende zu Ende: bauen, anbieten, laden, anhalten, fortsetzen, offline nutzen, entfernen.

Gebaut wird das erfundene Testfeld mit einem Wegwerfschlüssel. Die Prüfungen selbst stehen in
game/tests/package_tests.gd; hier läuft der Server, auch mit absichtlich beschädigten Fassungen.
"""
import importlib.util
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


def _fake_city(dist, name, version, text="inhalt", app_min="0.1.0"):
    """Gebauter Paketordner, so weit das Verzeichnis ihn braucht."""
    folder = dist / name / version / text
    folder.mkdir(parents=True)
    files = []
    for platform in ("android", "windows"):
        data = f"{name} {platform} {text}".encode()
        (folder / f"{platform}.pck").write_bytes(data)
        files.append({"path": f"{platform}.pck", "platform": platform, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    manifest = {"package_id": name, "version": version, "title": name, "city": {"name": name}, "epoch": {"label": "heute"}, "channel": "beta",
                "compatibility": {"contract": "1.10.0", "app_min": app_min, "app_max_exclusive": None, "godot": "4.8"}, "files": files}
    (folder / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (folder / "manifest.sig").write_bytes(b"x")


CITIES = ["brandenburg-havel-current", "cottbus-current", "erfurt-current", "frankfurt-oder-current", "potsdam-current"]


def test_keygen_never_overwrites_a_key(tmp_path):
    folder = package.keygen(tmp_path / "schluessel")
    before = {p.name: p.read_bytes() for p in folder.iterdir()}
    with pytest.raises(package.BuildError):
        package.keygen(folder)
    assert {p.name: p.read_bytes() for p in folder.iterdir()} == before
    # Schon einer der beiden reicht, auch über die Befehlszeile.
    for keep in ("private.pem", "public.pem"):
        half = tmp_path / keep.split(".")[0]
        half.mkdir()
        (half / keep).write_bytes(before[keep])
        run = subprocess.run([sys.executable, str(ROOT / "tools" / "tv.py"), "keygen", str(half)], capture_output=True, text=True)
        assert run.returncode == 1 and "gibt es schon" in run.stdout, run.stdout + run.stderr
        assert [p.name for p in half.iterdir()] == [keep] and (half / keep).read_bytes() == before[keep]
    assert os.name == "nt" or (folder / "private.pem").stat().st_mode & 0o077 == 0


def test_failed_build_keeps_the_previous_output(tmp_path):
    target = tmp_path / "stadt" / "1.0.0"
    target.mkdir(parents=True)
    (target / "manifest.json").write_text("alt", encoding="utf-8")
    with pytest.raises(RuntimeError):
        with package.replacing(target) as work:
            (work / "manifest.json").write_text("halb", encoding="utf-8")
            raise RuntimeError("Bau abgebrochen")
    assert (target / "manifest.json").read_text(encoding="utf-8") == "alt"
    assert [p.name for p in target.parent.iterdir()] == ["1.0.0"]
    with package.replacing(target) as work:
        (work / "manifest.json").write_text("neu", encoding="utf-8")
    assert (target / "manifest.json").read_text(encoding="utf-8") == "neu"
    assert [p.name for p in target.parent.iterdir()] == ["1.0.0"]
    # Abbruch mitten im Tausch: die vorige Ausgabe kommt zurück.
    target.rename(target.with_name(".1.0.0.alt"))
    package.recover(target)
    assert (target / "manifest.json").read_text(encoding="utf-8") == "neu"


def test_release_candidates_are_older_than_the_final_version():
    order = ["0.1.0-dev", "0.1.0-beta1", "0.1.0-rc4", "0.1.0-rc5", "0.1.0-rc5.1", "0.1.0-rc10", "0.1.0", "0.1.1-rc1", "0.2.0"]
    assert sorted(reversed(order), key=catalog._order) == order


def test_city_directory(tmp_path):
    keys = package.keygen(tmp_path / "schluessel")
    base = "https://beispiel.invalid/stadtdaten/"

    def build(label, previous=None, **change):
        for name in CITIES:
            _fake_city(tmp_path / label, name, **{"version": "0.1.0", **change})
        catalog.write(tmp_path / label, tmp_path / f"{label}-app", None, keys / "private.pem", base, tmp_path / f"{label}-staedte", previous)
        envelope = (tmp_path / f"{label}-staedte" / catalog.CITY_NAME).read_bytes()
        return catalog.opened(envelope, keys / "public.pem")["packages"], envelope

    first, envelope = build("eins")
    assert [p["package_id"] for p in first] == CITIES
    urls = {a["url"] for p in first for a in p["archives"].values()}
    assert len(urls) == 10 and all(u.startswith(base + "Tramverse-Stadt-") and u.endswith(".tvpaket") for u in urls)
    # verzeichnis.json der App nennt dieselben Adressen, so finden auch ältere Fassungen die Städte.
    app = json.loads((tmp_path / "eins-app" / catalog.FILE_NAME).read_text(encoding="utf-8"))
    assert {a["url"] for p in app["packages"] for a in p["archives"].values()} == urls
    assert not list((tmp_path / "eins-app").glob("*.tvpaket"))

    # Gleicher Inhalt: gleiche Namen. Neuer Inhalt: neue Namen, ältere Versionen bleiben stehen.
    assert {a["url"] for p in build("gleich", first)[0] for a in p["archives"].values()} == urls
    second, _ = build("zwei", first, version="0.2.0", text="neu")
    assert [(p["package_id"], p["version"]) for p in second] == [(c, v) for c in CITIES for v in ("0.1.0", "0.2.0")]
    assert all(old in second for old in first)
    changed, _ = build("drei", first, text="anders")
    assert len(changed) == 5 and not urls & {a["url"] for p in changed for a in p["archives"].values()}

    other = package.keygen(tmp_path / "fremd")
    with pytest.raises(ValueError):
        catalog.opened(envelope, other / "public.pem")
    for broken in (envelope[:-40], b"{}", b"kein json"):
        with pytest.raises(ValueError):
            catalog.opened(broken, keys / "public.pem")


# Stellt gh nach: die Dateien einer Veröffentlichung liegen als Ordner unter $GH_FAKE.
FAKE_GH = r"""#!/usr/bin/env python3
import hashlib, json, os, pathlib, shutil, sys
root = pathlib.Path(os.environ["GH_FAKE"])
args = sys.argv[1:]
with open(root / "aufrufe", "a") as log:
    log.write(" ".join(pathlib.Path(a).name if "/" in a and args[0] == "release" else a for a in args[:12]) + "\n")
if args[0] == "api":
    for f in sorted((root / "stadtdaten").iterdir()):
        data = f.read_bytes()
        if os.environ.get("GH_BROKEN") and f.suffix == ".tvpaket":
            data = data[:-1]
        print(f.name, len(data), "sha256:" + hashlib.sha256(data).hexdigest(), "uploaded", sep="\t")
elif args[1] == "view":
    sys.exit(0 if (root / args[2]).is_dir() else 1)
elif args[1] == "create":
    (root / args[2]).mkdir()
    for a in args[3:]:
        if os.path.isfile(a) and not a.endswith("notiz.md"):
            shutil.copy(a, root / args[2])
elif args[1] == "upload":
    for a in args[3:]:
        if a == "--clobber":
            continue
        target = root / args[2] / os.path.basename(a)
        if target.exists() and "--clobber" not in args:
            sys.exit("gibt es schon")
        shutil.copy(a, target)
"""


def test_release_version(tmp_path):
    """Jeder Bau bekommt eine neue Version, sonst sähe keine installierte App den Fix."""
    spec = importlib.util.spec_from_file_location("version", ROOT / "tools" / "release" / "version.py")
    version = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(version)
    (tmp_path / "game").mkdir()
    (tmp_path / "game" / "export_presets.cfg").write_text('version/code=11\nversion/name="0.1.1"\n', encoding="utf-8")
    (tmp_path / "game" / "project.godot").write_text('config/version="0.1.1"\n', encoding="utf-8")
    assert version.stamp(tmp_path, ["refs/tags/v0.1.0-rc5"]) == "0.1.1"
    assert version.stamp(tmp_path, ["refs/tags/v0.1.1", "refs/tags/v0.1.9", "refs/tags/v0.2.0"]) == "0.1.10"
    assert 'version/code=1010\nversion/name="0.1.10"' in (tmp_path / "game" / "export_presets.cfg").read_text(encoding="utf-8")
    assert 'config/version="0.1.10"' in (tmp_path / "game" / "project.godot").read_text(encoding="utf-8")


@pytest.mark.skipif(sys.platform == "win32", reason="Isolierter POSIX-Suchpfad mit Bash und symbolischen Links")
def test_publish_order(tmp_path):
    # Der Suchpfad enthält nur diese Werkzeuge und die Attrappe: Das echte gh ist für das Skript nicht erreichbar, und
    # die Umgebung trägt keine Zugangsdaten. So kann der Test nie etwas veröffentlichen.
    bin_folder = tmp_path / "bin"
    bin_folder.mkdir()
    for tool in ("bash", "awk", "sha256sum", "stat", "cut", "basename", "env"):
        (bin_folder / tool).symlink_to(shutil.which(tool))
    (bin_folder / "python3").symlink_to(sys.executable)
    (bin_folder / "gh").write_text(FAKE_GH)
    (bin_folder / "gh").chmod(0o755)
    remote = tmp_path / "github"
    remote.mkdir()
    files = tmp_path / "dateien"
    (files / "staedte").mkdir(parents=True)
    for name in ("Tramverse-0.1.1.apk", "Tramverse-0.1.1-Setup.exe", "Tramverse-0.1.1.msi", "verzeichnis.json", "verzeichnis.sig", "SHA256SUMS.txt"):
        (files / name).write_text(name)
    (files / "staedte" / "Tramverse-Stadt-a-0.1.0-windows-0123456789.tvpaket").write_text("stadt a")
    (files / "staedte" / "stadtverzeichnis.json").write_text("eins")

    clean = {"PATH": str(bin_folder), "HOME": str(tmp_path), "GH_FAKE": str(remote)}
    assert shutil.which("gh", path=clean["PATH"]) == str(bin_folder / "gh")

    def publish(version, **env):
        (remote / "aufrufe").unlink(missing_ok=True)
        run = subprocess.run([str(bin_folder / "bash"), str(ROOT / "tools/release/veroeffentlichen.sh"), str(files), version, "abc123"],
                             capture_output=True, text=True, env={**clean, **env}, timeout=60)
        assert (remote / "aufrufe").is_file(), run.stdout + run.stderr
        return run, (remote / "aufrufe").read_text().splitlines()

    run, calls = publish("0.1.1")
    assert run.returncode == 0, run.stderr
    writes = [c for c in calls if c.split()[1] in ("create", "upload")]
    assert writes[0].startswith("release create stadtdaten") and "--latest=false" in writes[0]
    assert writes[1].startswith("release upload stadtdaten") and "tvpaket" in writes[1]
    assert writes[2].startswith("release upload stadtdaten stadtverzeichnis.json")
    assert writes[3].startswith("release create v0.1.1") and "--prerelease" in writes[3]
    assert sorted(p.name for p in (remote / "v0.1.1").iterdir()) == sorted(p.name for p in files.iterdir() if p.is_file())

    # Zweite Veröffentlichung: Vorhandenes wird nicht ersetzt, nur das Verzeichnis.
    (files / "staedte" / "stadtverzeichnis.json").write_text("zwei")
    (files / "staedte" / "Tramverse-Stadt-b-0.1.0-windows-abcdefabcd.tvpaket").write_text("stadt b")
    run, calls = publish("0.1.2")
    assert run.returncode == 0, run.stderr
    upload, = [c for c in calls if c.startswith("release upload stadtdaten Tramverse")]
    assert "Stadt-b" in upload and "Stadt-a" not in upload
    assert (remote / "stadtdaten" / "stadtverzeichnis.json").read_text() == "zwei"

    # Kommt ein Archiv beschädigt an, bleiben Verzeichnis und App unveröffentlicht.
    (files / "staedte" / "stadtverzeichnis.json").write_text("drei")
    (files / "staedte" / "Tramverse-Stadt-c-0.1.0-windows-aaaaaaaaaa.tvpaket").write_text("stadt c")
    run, calls = publish("0.1.3", GH_BROKEN="1")
    assert run.returncode != 0
    assert (remote / "stadtdaten" / "stadtverzeichnis.json").read_text() == "zwei" and not (remote / "v0.1.3").exists()


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
def test_central_directory(tmp_path):
    keys = package.keygen(tmp_path / "schluessel")
    other = package.keygen(tmp_path / "fremd") / "private.pem"
    served = tmp_path / "angebot"
    data = served / "daten"
    Handler.requests = []
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=str(served)))
    base = f"http://127.0.0.1:{server.server_address[1]}/daten/"

    def publish(label, previous, key):
        catalog.write(tmp_path / "gebaut" / label, tmp_path / f"{label}-app", None, key, base, data, previous)
        return (data / catalog.CITY_NAME).read_bytes()

    _build(tmp_path, served, "a", "0.2.0", keys / "private.pem")
    first = publish("a", None, keys / "private.pem")
    packages = catalog.opened(first, keys / "public.pem")["packages"]
    _build(tmp_path, served, "b", "0.3.0", keys / "private.pem")
    second = publish("b", packages, keys / "private.pem")
    # Eine Fassung, die erst eine künftige App versteht, steht daneben.
    future = json.loads(json.dumps(catalog.opened(second, keys / "public.pem")["packages"][-1]))
    future["version"], future["compatibility"]["app_min"] = "9.0.0", "99.0.0"
    newer = catalog.signed({"format": "tramverse.catalog", "format_version": "2.0.0",
                            "packages": catalog.merge(catalog.opened(second, keys / "public.pem")["packages"], [future])}, keys / "private.pem")
    foreign = catalog.signed(catalog.opened(newer, keys / "public.pem"), other)
    changed = json.loads(newer)
    changed["catalog"] = json.loads(foreign)["catalog"][:-8] + "QUJDRA=="
    for name, raw in (("stadtverzeichnis.json", first), ("neu.json", newer), ("fremd.json", foreign), ("halb.json", newer[: len(newer) // 2]),
                      ("veraendert.json", json.dumps(changed).encode()), ("ohne-signatur.json", json.dumps(catalog.opened(newer, keys / "public.pem")).encode())):
        (data / name).write_bytes(raw)

    subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, text=True, timeout=300)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        _godot("zentral", base.removesuffix("daten/"), tmp_path, keys / "public.pem")
    finally:
        server.shutdown()
        server.server_close()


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

    new = _release(served / "neu", "99.0.0", key)
    old = _release(served / "alt", "0.1.0-rc4", key)
    # Die Städteablage ist kein App-Update, auch wenn ihr ein Verzeichnis beiläge.
    cities = _release(served / "staedte", "98.0.0", key, tag="stadtdaten")
    lists = {"daten.json": [cities, old], "neu.json": [old, new], "alt.json": [old], "leer.json": [], "ohne.json": [{"tag_name": "v0.2.0", "assets": [{"name": "x.apk", "browser_download_url": "x"}]}],
             "gefaelscht.json": [_release(served / "gefaelscht", "99.0.0", other)],
             "falsche-summe.json": [_release(served / "summe", "99.0.0", key, change=wrong_sum)]}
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
