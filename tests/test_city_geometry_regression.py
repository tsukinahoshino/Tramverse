"""Reale Geometrie-Regressionsstellen – Spielmesh, keine Aussage über vermessene Infrastruktur."""
import functools
import json
import pathlib
import sys

import numpy as np
import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from tramverse.geoimport import scene
from tramverse.geoimport.mesh import read


def city_geometry(city):
    package = ROOT / "packages-src" / f"{city}-current"
    if not package.is_dir():
        pytest.skip(f"Quellpaket {city} wurde nicht importiert")
    track = json.loads((package / "track.json").read_text())
    origin = json.loads((package / "package.json").read_text())["spatial"]["origin"]
    offset = np.array([origin["easting_m"], origin["northing_m"]])

    @functools.lru_cache(maxsize=32)
    def triangles(x, y, filename):
        path = package / "geometry" / "chunks" / f"ch-{x}-{y}" / filename
        if not path.exists():
            return []
        rows = []
        for mat, vertices, _, indices in read(path):
            if filename == "gleis.res.tvm" and mat != "belag":
                continue
            tri = vertices[indices].astype(float)[:, :, [0, 2, 1]]
            tri[:, :, 1] *= -1
            tri[:, :, :2] += np.array([x * 250, y * 250]) - offset
            a, b, c = np.moveaxis(tri, 1, 0)
            ab, ac = b - a, c - a
            den = ab[:, 0] * ac[:, 1] - ab[:, 1] * ac[:, 0]
            m = np.abs(den) > 1e-9
            if m.any():
                rows.append((a[m], ab[m], ac[m], den[m], tri[m, :, :2].min(axis=1), tri[m, :, :2].max(axis=1)))
        return rows

    def top(point, filename):
        x, y = np.floor((point + offset) / 250).astype(int)
        xy = (point + offset) % 250
        xs = [x] + ([x - 1] if xy[0] < 15 else []) + ([x + 1] if xy[0] > 235 else [])
        ys = [y] + ([y - 1] if xy[1] < 15 else []) + ([y + 1] if xy[1] > 235 else [])
        result = -np.inf
        for xx in xs:
            for yy in ys:
                for a, ab, ac, den, lo, hi in triangles(xx, yy, filename):
                    m = np.flatnonzero(((lo <= point + 1e-6) & (hi >= point - 1e-6)).all(axis=1))
                    if not len(m):
                        continue
                    r = point - a[m, :2]
                    u = (r[:, 0] * ac[m, 1] - r[:, 1] * ac[m, 0]) / den[m]
                    v = (ab[m, 0] * r[:, 1] - ab[m, 1] * r[:, 0]) / den[m]
                    hit = (u >= -1e-5) & (v >= -1e-5) & (u + v <= 1.00001)
                    if hit.any():
                        result = max(result, float(np.max((a[m, 2] + u * ab[m, 2] + v * ac[m, 2])[hit])))
        return result

    return track, scene._axis(track, origin), top


@pytest.mark.parametrize(("city", "platform_id"), [
    ("brandenburg-havel", "pf-karl-marx-strasse"),
    ("brandenburg-havel", "pf-fontanestrasse"),
    ("brandenburg-havel", "pf-fontanestrasse-2"),
    ("potsdam", "pf-glienicker-bruecke"),
    ("potsdam", "pf-kirschallee"),
    ("cottbus", "pf-cottbus-stadtring"),
])
def test_real_model_platform_continuous(city, platform_id):
    track, at, top = city_geometry(city)
    p = next(p for p in track["platforms"] if p["id"] == platform_id)
    side = (1 if p["side"] == "left" else -1) * (-1 if p["travel"] == "backward" else 1)
    height = (p["height_mm"]["value"] or 200) / 1000
    for span in p["spans"]:
        row = scene.platform_sections(at, span)
        for a, b in zip(row, row[1:]):
            middle = (a[0] + b[0]) / 2 + (a[1] + b[1]) / 2 * side * 1.40
            deck = top(middle, "bahnsteige.res.tvm")
            assert deck == pytest.approx((a[2] + b[2]) / 2 + height, abs=0.04), p["id"]
            # Die Kante darf nicht unter einem Gelände- oder Bettungsdreieck verschwinden.
            assert max(top(middle, "terrain0.res.tvm"), top(middle, "gleis.res.tvm")) <= deck + .0051, p["id"]


@pytest.mark.parametrize(("city", "segment_id", "metre"), [
    ("erfurt", "sg-o2317489564-o312721255", 87.045),
    ("erfurt", "sg-o33177301-o2317923007", 7.700),
    ("erfurt", "sg-o33177301-o2317923007", 11.048),
    ("erfurt", "sg-o1224106327-o13602978933", 27.417),
    ("brandenburg-havel", "sg-o469441862-o8851888097", 239.164),
    ("potsdam", "sg-o1456265529-o4205966989", 1497.675),
    ("potsdam", "sg-o30622603-o5453965147", 50.886),
    ("cottbus", "sg-o1902554033-o1405728240", 38.144),
])
def test_real_model_track_head_not_covered(city, segment_id, metre):
    track, at, top = city_geometry(city)
    gauge = track["gauge_mm"]["value"] / 1000
    # Fünf-Zentimeter-Stichproben an beiden Köpfen um die bekannte Stelle.
    for m in np.arange(metre - 0.4, metre + 0.401, 0.05):
        pos, left, h = at(segment_id, float(m))
        for side in (-1, 1):
            q = pos + left * side * (gauge / 2 + 0.028)
            heads = h + .040
            for filename in ("terrain0.res.tvm", "gleis.res.tvm", "bahnsteige.res.tvm"):
                assert top(q, filename) <= heads + .0051, (city, segment_id, m, side, filename)


@pytest.mark.parametrize(("platform_id", "from_m", "to_m"), [
    ("pf-fontanestrasse", 383.5, 454.0),
    ("pf-fontanestrasse-2", 233.5, 304.5),
])
def test_fontanestrasse_double_stop_model(platform_id, from_m, to_m):
    """Luftbildbasierte Modellgrenzen, keine Aussage über zugelassene Nutzlänge."""
    track, at, top = city_geometry("brandenburg-havel")
    p = next(p for p in track["platforms"] if p["id"] == platform_id)
    assert len(p["spans"]) == 1
    span = p["spans"][0]
    assert span["from_m"] == pytest.approx(from_m)
    assert span["to_m"] == pytest.approx(to_m)
    side = (1 if p["side"] == "left" else -1) * (-1 if p["travel"] == "backward" else 1)
    height = (p["height_mm"]["value"] or 200) / 1000
    for a, b in zip(scene.platform_sections(at, span), scene.platform_sections(at, span)[1:]):
        middle = (a[0] + b[0]) / 2 + (a[1] + b[1]) / 2 * side * 3.15
        assert top(middle, "bahnsteige.res.tvm") == pytest.approx((a[2] + b[2]) / 2 + height, abs=.04)
