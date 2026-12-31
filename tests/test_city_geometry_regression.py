"""Reale Geometrie-Regressionsstellen – Spielmesh, keine Aussage über vermessene Infrastruktur."""
import functools
import json
import pathlib
import sys
import struct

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


def test_erfurt_visual_grass_sections():
    """Die neuen Rasengleis-Intervalle sind nur im Nah-/Fernmesh, nicht im Fahrgraph."""
    package = ROOT / "packages-src" / "erfurt-current"
    track, at, top = city_geometry("erfurt")
    origin = json.loads((package / "package.json").read_text())["spatial"]["origin"]
    offset = np.array([origin["easting_m"], origin["northing_m"]])
    spans = json.loads((package / "review" / "grass-spans.json").read_text())
    assert len(spans) == 6
    segments = {s["id"]: s for s in track["segments"]}

    @functools.lru_cache(maxsize=32)
    def grass_triangles(x, y, filename):
        tile = package / "geometry" / "chunks" / f"ch-{x}-{y}" / filename
        if not tile.exists():
            return np.empty((0, 3, 2))
        raw = tile.read_bytes()
        cursor = 8 + struct.unpack_from("<I", raw, 4)[0]
        rows = []
        for surface in json.loads(raw[8:cursor])["surfaces"]:
            n = surface["vertices"]
            vertices = np.frombuffer(raw, "<f4", n * 3, cursor).reshape(-1, 3)
            cursor += n * (32 if surface["uv"] else 24)
            colors = np.frombuffer(raw, "u1", n * 4, cursor).reshape(-1, 4)
            cursor += n * 4
            indices = np.frombuffer(raw, "<i4", surface["indices"], cursor).reshape(-1, 3)
            cursor += surface["indices"] * 4
            if surface["material"] != "belag":
                continue
            mask = (colors[indices, :3] == np.array(scene.BED["grass"])).all(axis=(1, 2))
            tri = vertices[indices[mask]].astype(float)[:, :, [0, 2]]
            tri[:, :, 1] *= -1
            tri += np.array([x * 250, y * 250]) - offset
            rows.append(tri)
        return np.concatenate(rows) if rows else np.empty((0, 3, 2))

    def has_grass(q, filename):
        x, y = np.floor((q + offset) / 250).astype(int)
        for xx in range(x - 1, x + 2):
            for yy in range(y - 1, y + 2):
                tri = grass_triangles(xx, yy, filename)
                if not len(tri):
                    continue
                a, b, c = np.moveaxis(tri, 1, 0)
                ab, ac, r = b-a, c-a, q-a
                den = ab[:,0]*ac[:,1] - ab[:,1]*ac[:,0]
                valid = np.abs(den) > 1e-9
                if not valid.any():
                    continue
                u = (r[valid,0]*ac[valid,1] - r[valid,1]*ac[valid,0]) / den[valid]
                v = (ab[valid,0]*r[valid,1] - ab[valid,1]*r[valid,0]) / den[valid]
                if ((u >= -1e-5) & (v >= -1e-5) & (u+v <= 1.00001)).any():
                    return True
        return False

    for span in spans:
        sid, f, t = span["segment_id"], span["from_m"], span["to_m"]
        assert segments[sid]["surface"] == "unknown"
        for m in np.linspace(f+0.5, t-0.5, 5):
            q, left, h = at(sid, float(m))
            for name in ("gleis.res.tvm", "gleis-fern.res.tvm"):
                assert has_grass(q, name), (sid,m,name)
                gauge = track["gauge_mm"]["value"]/1000
                for side in (-1,1):
                    assert top(q+left*side*(gauge/2+.028), name) <= h+.0451
        for m in (f-1, t+1):
            q, _, _ = at(sid, m)
            for name in ("gleis.res.tvm", "gleis-fern.res.tvm"):
                assert not has_grass(q, name), (sid,m,name)
