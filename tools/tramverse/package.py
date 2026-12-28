"""Baut aus einer geprüften Paketquelle den fertigen Paketordner samt signiertem Manifest."""
import datetime as dt
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa

from . import contracts, network_db, rules

TOOL_VERSION = "1.0.0"
ASSET_PACK = re.compile(r"assets\.(android|windows)(?:\.[a-z0-9-]+)?\.pck")  # Hauptpack und je Quadratkilometer eins: assets.android.cl-500-5800.pck
OPTIONAL = "luftbild"  # scharfes Luftbild, darf in einer installierten Fassung fehlen: assets.android.cl-500-5800-luftbild.pck
FORBIDDEN = {".gd", ".gdc", ".cs", ".so", ".dll", ".dylib", ".dex", ".jar", ".apk", ".aar", ".gdextension", ".exe", ".sh", ".bat", ".py"}


class BuildError(RuntimeError):
    pass


def keygen(folder):
    """Erzeugt ein RSA-Schlüsselpaar. Der private Teil gehört nie ins Repository."""
    folder = pathlib.Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    key = rsa.generate_private_key(public_exponent=65537, key_size=3072)
    private = folder / "private.pem"
    private.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption()))
    private.chmod(0o600)
    (folder / "public.pem").write_bytes(key.public_key().public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo))
    return folder


def public_pem(private_pem):
    """Öffentlicher Teil eines privaten Schlüssels."""
    key = serialization.load_pem_private_key(pathlib.Path(private_pem).read_bytes(), password=None)
    return key.public_key().public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo)


def sign(data, private_pem):
    key = serialization.load_pem_private_key(pathlib.Path(private_pem).read_bytes(), password=None)
    return key.sign(data, padding.PKCS1v15(), hashes.SHA256())


def verify_signature(data, signature, public_pem_path):
    key = serialization.load_pem_public_key(pathlib.Path(public_pem_path).read_bytes())
    try:
        key.verify(signature, data, padding.PKCS1v15(), hashes.SHA256())
    except InvalidSignature:
        return False
    return True


def _assets(source, target, godot, platform):
    with tempfile.TemporaryDirectory() as work:
        project = pathlib.Path(work) / "bau"
        shutil.copytree(contracts.ROOT / "tools" / "godot", project, ignore=shutil.ignore_patterns(".godot"))
        # Ein erster Lauf legt die Klassennamen der Hilfsskripte an.
        subprocess.run([godot, "--headless", "--path", str(project), "--import"], capture_output=True, text=True, timeout=600)
        run = subprocess.run([godot, "--headless", "--path", str(project), "--script", "res://build_assets.gd", "--",
                              str(source.resolve()), str(target.resolve()), platform], capture_output=True, text=True, timeout=1800)
    problems = [line for line in (run.stderr + run.stdout).splitlines() if "ERROR" in line or "enthält" in line or "nicht" in line]
    if run.returncode or not target.is_file() or problems:
        raise BuildError("Asset-Bau fehlgeschlagen: " + "; ".join(problems[:5] or [f"Code {run.returncode}"]))


def _commit():
    run = subprocess.run(["git", "-C", str(contracts.ROOT), "rev-parse", "HEAD"], capture_output=True, text=True)
    return run.stdout.strip() if run.returncode == 0 else None


def build(source, out, godot, private_pem, channel=None, platforms=("android",)):
    source = pathlib.Path(source)
    data, found = contracts.load_source(source)
    if data is not None:
        found = rules.check(data, channel)
    errors = [f for f in found if f.level == "Fehler"]
    if errors:
        raise BuildError("\n".join(map(str, errors[:20])))
    package = data["package"]
    folder = pathlib.Path(out) / package["package_id"] / package["version"]
    if folder.exists():
        shutil.rmtree(folder)
    folder.mkdir(parents=True)
    network_db.compile_network(data, folder / "network.sqlite")
    for kind in ("vehicles", "cabs"):
        (folder / kind).mkdir()
        for key, item in data[kind].items():
            (folder / kind / f"{key}.json").write_text(json.dumps(item, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    for platform in platforms:
        _assets(source, folder / f"assets.{platform}.pck", godot, platform)

    files = []
    for path in sorted(p for p in folder.rglob("*") if p.is_file()):
        name = path.relative_to(folder).as_posix()
        if path.suffix in FORBIDDEN:
            raise BuildError(f"{name}: ausführbare Dateien sind in Paketen verboten")
        pack = ASSET_PACK.fullmatch(name)
        role, platform = ("assets", pack[1]) if pack else ({"network.sqlite": "network", "vehicles": "vehicle", "cabs": "cab"}[name.split("/")[0]], "all")
        raw = path.read_bytes()
        files.append({"path": name, "role": role, "platform": platform, "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest(),
                      **({"part": OPTIONAL} if pack and path.stem.endswith(OPTIONAL) else {})})
    size = lambda platform: sum(f["bytes"] for f in files if f["platform"] in ("all", platform))
    stamp = dt.datetime.fromtimestamp(int(os.environ.get("SOURCE_DATE_EPOCH", dt.datetime.now().timestamp())), dt.timezone.utc)
    used = {s["license_id"] for s in data["provenance"]["sources"]}
    manifest = {**package, "format": "tramverse.package-manifest", "channel": channel or package["channel"], "files": files,
                "sizes": {"android_bytes": size("android"), "windows_bytes": size("windows")},
                "attribution": [l["attribution"] for l in data["provenance"]["licenses"] if l["id"] in used and l["attribution"]],
                "build": {"tool_version": TOOL_VERSION, "source_commit": _commit(), "built_at": stamp.strftime("%Y-%m-%dT%H:%M:%SZ")}}
    problems = contracts.schema_findings(manifest, "manifest.json")
    if problems:
        raise BuildError("\n".join(map(str, problems)))
    raw = json.dumps(manifest, ensure_ascii=False, indent=1).encode("utf-8")
    (folder / "manifest.json").write_bytes(raw)
    (folder / "manifest.sig").write_bytes(sign(raw, private_pem))
    return folder
