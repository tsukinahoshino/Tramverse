"""Windows-Installationsprogramme aus dem fertigen Export bauen: Setup (.exe, NSIS) und Paket (.msi, wixl).

    python tools/installer/bauen.py <Ordner mit Tramverse.exe> <Zielordner>

Braucht unter Linux die Pakete nsis und wixl. Version und Nummer stammen aus game/export_presets.cfg. Windows vergleicht nur Zahlen, deshalb
ist die Paketnummer 0.1.<version/code>; der sichtbare Name nennt die volle Version. Die Programme sind nicht signiert.
"""
import pathlib
import re
import subprocess
import sys
import tempfile

from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    source, target = (pathlib.Path(a).resolve() for a in sys.argv[1:])
    text = (ROOT / "game" / "export_presets.cfg").read_text(encoding="utf-8")
    version = re.search(r'version/name="([^"]+)"', text)[1]
    major, minor = version.split(".")[:2]
    number = f"{major}.{minor}.{re.search(r'version/code=([0-9]+)', text)[1]}"
    core, = source.glob("libtram_core.windows.*.dll")
    target.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        icon = pathlib.Path(folder) / "tramverse.ico"
        Image.open(ROOT / "game" / "app" / "symbol" / "symbol.png").convert("RGBA").save(icon, sizes=[(n, n) for n in (16, 32, 48, 64, 128, 256)])
        values = {"VERSION": version, "NUMMER": number, "QUELLE": source, "KERN": core.name, "SYMBOL": icon}
        setup, msi = target / f"Tramverse-{version}-Setup.exe", target / f"Tramverse-{version}.msi"
        jobs = [subprocess.Popen(["makensis", "-V2", *(f"-D{k}={v}" for k, v in {**values, "ZIEL": setup}.items()), str(HERE / "tramverse.nsi")]),
                subprocess.Popen(["wixl", "-a", "x64", *(x for k, v in values.items() for x in ("-D", f"{k}={v}")), "-o", str(msi), str(HERE / "tramverse.wxs")])]
        if any([job.wait() for job in jobs]):
            sys.exit("Bau fehlgeschlagen")
    for path in (setup, msi):
        print(path.name, round(path.stat().st_size / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
