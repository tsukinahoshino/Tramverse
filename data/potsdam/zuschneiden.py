"""Amtliche Daten der LGB auf den Potsdamer Ausschnitt zuschneiden.

    python data/potsdam/zuschneiden.py luftbild
    python data/potsdam/zuschneiden.py gelaende <dgm_33367-5806.zip> …
    python data/potsdam/zuschneiden.py gebaeude <lod2_33367-5806.zip> …

luftbild lädt je 250 m eine Kachel vom WMS DOP20c, höchstens vier zugleich, vorhandene Kacheln bleiben. gelaende behält das
1-m-Raster im Rechteck, gebaeude alle Gebäude, die es berühren. Werte werden nicht verändert.
Quelle: © GeoBasis-DE/LGB, dl-de/by-2-0, https://data.geobasis-bb.de
"""
import concurrent.futures
import io
import pathlib
import sys
import urllib.parse
import urllib.request
import zipfile

import numpy as np
from lxml import etree
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
WEST, SOUTH, EAST, NORTH = 367500, 5806000, 368750, 5807500
WMS = "https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms?"
GML = "{http://www.opengis.net/gml}"


def photo(east, north):
    path = HERE / "luftbild" / f"{east}_{north}.jpg"
    if path.exists():
        return
    query = {"SERVICE": "WMS", "VERSION": "1.3.0", "REQUEST": "GetMap", "LAYERS": "bebb_dop20c", "STYLES": "", "CRS": "EPSG:25833",
             "BBOX": f"{east},{north},{east + 250},{north + 250}", "WIDTH": 976, "HEIGHT": 976, "FORMAT": "image/jpeg"}
    with urllib.request.urlopen(WMS + urllib.parse.urlencode(query), timeout=60) as answer:
        raw = answer.read()
    if Image.open(io.BytesIO(raw)).size != (976, 976):
        raise SystemExit(f"{path.name}: unerwartete Antwort")
    path.write_bytes(raw)


def zipped(path, name, data):
    info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))      # fester Zeitstempel, damit gleiche Daten gleiche Dateien geben
    with zipfile.ZipFile(path, "w", zipfile.ZIP_LZMA) as target:
        target.writestr(info, data, zipfile.ZIP_LZMA)


def terrain(paths):
    rows = []
    for path in paths:
        with zipfile.ZipFile(path) as z:
            data = np.loadtxt(z.open(next(n for n in z.namelist() if n.endswith(".xyz"))))
        inside = (data[:, 0] > WEST) & (data[:, 0] < EAST) & (data[:, 1] > SOUTH) & (data[:, 1] < NORTH)
        rows.append(data[inside])
    data = np.concatenate(rows)
    data = data[np.lexsort((data[:, 0], -data[:, 1]))]
    text = "\n".join("%.2f %.2f %.2f" % tuple(row) for row in data) + "\n"
    zipped(HERE / "gelaende" / "dgm1-ausschnitt.zip", "dgm1-ausschnitt.xyz", text)
    print(len(data), "Höhenpunkte")


def buildings(paths):
    for path in sorted(map(pathlib.Path, paths)):
        with zipfile.ZipFile(path) as z:
            tree = etree.parse(z.open(next(n for n in z.namelist() if n.endswith(".gml"))))
        root, kept = tree.getroot(), 0
        for member in list(root):
            if etree.QName(member).localname != "cityObjectMember":
                continue
            points = np.concatenate([np.array(p.text.split(), dtype=float).reshape(-1, 3)[:, :2] for p in member.iter(GML + "posList")] or [np.zeros((0, 2))])
            low, high = (points.min(axis=0), points.max(axis=0)) if len(points) else (np.full(2, np.inf), np.full(2, -np.inf))
            if low[0] < EAST and high[0] > WEST and low[1] < NORTH and high[1] > SOUTH:
                kept += 1
            else:
                root.remove(member)
        name = path.stem
        zipped(HERE / "gebaeude" / f"{name}-ausschnitt.zip", f"{name}-ausschnitt.gml", etree.tostring(tree, encoding="UTF-8", xml_declaration=True))
        print(name, kept, "Gebäude")


if __name__ == "__main__":
    task, files = sys.argv[1] if len(sys.argv) > 1 else "", sys.argv[2:]
    folder = {"luftbild": "luftbild", "gelaende": "gelaende", "gebaeude": "gebaeude"}.get(task)
    if folder is None:
        sys.exit(__doc__)
    (HERE / folder).mkdir(exist_ok=True)
    if task == "luftbild":
        tiles = [(e, n) for e in range(WEST, EAST, 250) for n in range(SOUTH, NORTH, 250)]
        with concurrent.futures.ThreadPoolExecutor(4) as pool:
            print(len(list(pool.map(lambda t: photo(*t), tiles))), "Kacheln")
    else:
        terrain(files) if task == "gelaende" else buildings(files)
