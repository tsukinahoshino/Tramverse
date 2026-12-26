"""Amtliches Gelände, Gebäude und Luftbild für den Gleisstreifen einer Stadt laden und zuschneiden.

    python tools/geodaten.py <stadt> <zwischenspeicher> [luftbild] [gelaende] [gebaeude]

Liest configs/import/<stadt>-current.json und die Gleise daraus. Geladen wird nur, was Kacheln im Abstand corridor_m vom Gleis berührt,
höchstens vier Dateien zugleich, Vorhandenes bleibt. Ganze Kacheln landen im Zwischenspeicher, der Zuschnitt in data/<stadt>. Werte
werden nicht verändert.
Quellen: Brandenburg © GeoBasis-DE/LGB, dl-de/by-2-0, https://data.geobasis-bb.de · Thüringen © GDI-Th, https://geoportal.thueringen.de
"""
import collections
import concurrent.futures
import io
import json
import pathlib
import sys
import urllib.parse
import urllib.request
import zipfile

import numpy as np
from lxml import etree
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from tramverse.geoimport import corridor, osm  # noqa: E402
from tramverse.geoimport.common import Report, expand  # noqa: E402
from tramverse.geoimport.crs import Projector  # noqa: E402
from tramverse.geoimport.dgm import read_tiles  # noqa: E402

GML = "{http://www.opengis.net/gml}"
RESERVE_M = 25.0        # Die Glättung verschiebt Gleise leicht, der Import darf keine Kachel vermissen.
PIXELS = 976
BB = "https://data.geobasis-bb.de/geobasis/daten"
TH = "https://opengeodata.thueringen.de"
SERVICES = {
    "EPSG:25833": {"lod2": (1, lambda e, n: f"{BB}/3d_gebaeude/lod2_gml/lod2_33{e}-{n}.zip"), "dgm": (1, lambda e, n: f"{BB}/dgm/tif/dgm_33{e}-{n}.zip"),
                   "wms": "https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms?", "layer": "bebb_dop20c"},
    "EPSG:25832": {"lod2": (2, lambda e, n: f"{TH}/3dgebaeude/LoD2/LoD2_32_{e}_{n}_2_TH.zip"),
                   "dgm": (1, lambda e, n: f"{TH}/hoehendaten/DGM/dgm_2020-2025/dgm1_32_{e}_{n}_1_th_2020-2025.zip"),
                   "wms": "https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP20?", "layer": "th_dop"},
}


def fetch(url, path):
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(url, timeout=120) as answer:
            raw = answer.read()
        part = path.with_suffix(".teil")
        part.write_bytes(raw)
        part.rename(path)
    return path


def zipped(path, name, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))      # fester Zeitstempel, damit gleiche Daten gleiche Dateien geben
    with zipfile.ZipFile(path, "w", zipfile.ZIP_LZMA) as target:
        target.writestr(info, data, zipfile.ZIP_LZMA)


def wanted(config, folder):
    extract = osm.Extract()
    for entry in config["inputs"]:
        if entry["type"] == "osm":
            for path in expand(entry["files"], folder):
                for part in osm.read_osm(path):
                    extract.merge(part, path.stem)
    west, south, east, north = config["bbox"]
    projector = Projector(config["crs"]["horizontal"])
    points = []
    for nodes, tags in extract.ways.values():
        nodes = [extract.nodes[n] for n in nodes if n in extract.nodes]
        if tags.get("railway") != "tram" or len(nodes) < 2:
            continue
        xs, ys = projector.wgs84([n[0] for n in nodes], [n[1] for n in nodes])
        inside = [west <= n[0] <= east and south <= n[1] <= north for n in nodes]
        for i in range(len(nodes) - 1):
            if inside[i] or inside[i + 1]:
                points += corridor.along([(float(xs[i]), float(ys[i])), (float(xs[i + 1]), float(ys[i + 1]))])
    x, y = projector.wgs84([west, east, east, west], [south, south, north, north])
    points = [p for p in points if min(x) <= p[0] <= max(x) and min(y) <= p[1] <= max(y)]
    return corridor.cells(points, config["corridor_m"] + RESERVE_M)


def tiles(cells, size):
    """Kilometerkacheln der Größe size, die eine der 250-m-Kacheln berühren."""
    out = collections.defaultdict(set)
    for e, n in cells:
        out[e // 4 // size * size, n // 4 // size * size].add((e, n))
    return out


def photo(service, crs, folder, cell):
    path = folder / "luftbild" / f"{cell[0] * 250}_{cell[1] * 250}.jpg"
    if path.exists():
        return
    query = {"SERVICE": "WMS", "VERSION": "1.3.0", "REQUEST": "GetMap", "LAYERS": service["layer"], "STYLES": "", "CRS": crs,
             "BBOX": f"{cell[0] * 250},{cell[1] * 250},{cell[0] * 250 + 250},{cell[1] * 250 + 250}", "WIDTH": PIXELS, "HEIGHT": PIXELS, "FORMAT": "image/jpeg"}
    with urllib.request.urlopen(service["wms"] + urllib.parse.urlencode(query), timeout=90) as answer:
        raw = answer.read()
    if Image.open(io.BytesIO(raw)).size != (PIXELS, PIXELS):
        raise SystemExit(f"{path.name}: unerwartete Antwort")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(raw)


def terrain(raw, folder, tile, cells):
    grid = next(iter(read_tiles(raw, None, Report())))        # Thüringen packt dieselben Höhen als TIF und als XYZ
    rows, cols = grid.values.shape
    x, y = grid.x0 + np.arange(cols) * grid.step, grid.y0 - np.arange(rows) * grid.step
    keep = np.zeros(grid.values.shape, dtype=bool)
    for e, n in cells:              # Punkte auf der Kante zählen zu beiden Kacheln
        keep |= np.outer((y >= n * 250 - 1) & (y <= n * 250 + 251), (x >= e * 250 - 1) & (x <= e * 250 + 251))
    keep &= ~np.isnan(grid.values)
    r, c = np.nonzero(keep)
    text = "\n".join(f"{a:.2f} {b:.2f} {h:.2f}" for a, b, h in zip(x[c], y[r], grid.values[r, c])) + "\n"
    zipped(folder / "gelaende" / f"dgm1_{tile[0]}-{tile[1]}-ausschnitt.zip", f"dgm1_{tile[0]}-{tile[1]}-ausschnitt.xyz", text)
    return len(r)


def buildings(raw, folder, tile, cells):
    count = 0
    with zipfile.ZipFile(raw) as z:
        names = [n for n in z.namelist() if n.lower().endswith((".gml", ".xml", ".citygml"))]
        for number, name in enumerate(names):
            tree = etree.parse(z.open(name), etree.XMLParser(resolve_entities=False, no_network=True, huge_tree=True))
            root, kept = tree.getroot(), 0
            for member in list(root):
                if etree.QName(member).localname != "cityObjectMember":
                    continue
                points = [np.array(p.text.split(), dtype=float).reshape(-1, 3)[:, :2] for p in member.iter(GML + "posList")]
                points = np.concatenate(points) if points else None
                # Der Import ordnet ein Gebäude nach seinem Schwerpunkt zu, der liegt in seinem Rechteck.
                if points is not None and any((e, n) in cells for e in range(int(points[:, 0].min() // 250), int(points[:, 0].max() // 250) + 1)
                                              for n in range(int(points[:, 1].min() // 250), int(points[:, 1].max() // 250) + 1)):
                    kept += 1
                else:
                    root.remove(member)
            if kept:
                stem = f"lod2_{tile[0]}-{tile[1]}" + (f"-{number}" if len(names) > 1 else "")
                zipped(folder / "gebaeude" / f"{stem}-ausschnitt.zip", f"{stem}-ausschnitt.gml", etree.tostring(tree, encoding="UTF-8", xml_declaration=True))
            count += kept
    return count


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    city, store = sys.argv[1], pathlib.Path(sys.argv[2])
    tasks = sys.argv[3:] or ["luftbild", "gelaende", "gebaeude"]
    config = json.loads((ROOT / "configs" / "import" / f"{city}-current.json").read_text(encoding="utf-8"))
    folder, crs = ROOT / "data" / city, config["crs"]["horizontal"]
    service, cells = SERVICES[crs], wanted(config, folder)
    print(city, len(cells), "Kacheln zu 250 m, Kilometerkacheln", len(tiles(cells, 1)))
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        if "luftbild" in tasks:
            list(pool.map(lambda c: photo(service, crs, folder, c), sorted(cells)))
            print("Luftbilder fertig")
        jobs = {}
        for task, kind in (("gelaende", "dgm"), ("gebaeude", "lod2")):
            if task in tasks:
                size, address = service[kind]
                for tile in sorted(tiles(cells, size)):
                    url = address(*tile)
                    jobs[task, tile] = pool.submit(fetch, url, store / kind / url.rsplit("/", 1)[1])
        with concurrent.futures.ProcessPoolExecutor(4) as cutters:
            cuts = {}
            for (task, tile), job in jobs.items():
                size = service["dgm" if task == "gelaende" else "lod2"][0]
                cuts[task, tile] = cutters.submit(terrain if task == "gelaende" else buildings, job.result(), folder, tile, tiles(cells, size)[tile])
            for (task, tile), cut in cuts.items():
                print(task, tile, cut.result(), flush=True)


if __name__ == "__main__":
    main()
