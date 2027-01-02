"""Übersetzt eine geprüfte Paketquelle in network.sqlite."""
import json
import pathlib
import sqlite3

from . import geometry as geo
from .contracts import CONTRACTS, signal_asset, signal_types


def _json(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def compile_network(data, path):
    path = pathlib.Path(path)
    path.unlink(missing_ok=True)
    db = sqlite3.connect(path)
    try:
        db.executescript((CONTRACTS / "sql" / "network.sql").read_text(encoding="utf-8"))
        db.execute("PRAGMA foreign_keys = ON")
        with db:
            _package(db, data)
            _provenance(db, data["provenance"])
            _track(db, data["track"], data["signals"])
            _timetable(db, data["timetable"])
            _roads(db, data.get("roads"))
            _city(db, data["city"])
        broken = db.execute("PRAGMA foreign_key_check").fetchall()
        state = db.execute("PRAGMA integrity_check").fetchone()[0]
        if broken or state != "ok":
            raise RuntimeError(f"Datenbank fehlerhaft: {broken[:3]} {state}")
        db.execute("ANALYZE")
        db.execute("VACUUM")
    finally:
        db.close()
    return path


def _put(db, table, rows):
    rows = list(rows)
    if rows:
        db.executemany(f"INSERT INTO {table} VALUES ({','.join('?' * len(rows[0]))})", rows)


def _package(db, data):
    p = data["package"]
    keys = {"package_id": p["package_id"], "version": p["version"], "contract": p["compatibility"]["contract"], "city": p["city"], "epoch": p["epoch"], "spatial": p["spatial"],
            "rulebook_id": data["signals"]["rulebook_id"], "timezone": data["timetable"]["timezone"], "grid": data["city"]["grid"]}
    if "depot" in data:          # Halle des Schichtdiensts, liest nur die Darstellung
        keys["depot"] = {k: v for k, v in data["depot"].items() if k not in ("format", "format_version", "package_id")}
    _put(db, "package", ((k, v if isinstance(v, str) else _json(v)) for k, v in keys.items()))


def _provenance(db, prov):
    _put(db, "license", ((l["id"], l["spdx"], l["name"], l["url"], l["attribution"], int(l["share_alike"]), l["redistribution"], l["commercial_use"]) for l in prov["licenses"]))
    _put(db, "source", ((s["id"], s["kind"], s["title"], s["publisher"], s["reference"], s["license_id"], s["source_date"], s["retrieved_on"],
                         (s["crs"] or {}).get("horizontal"), (s["crs"] or {}).get("vertical"), s.get("file_sha256"), s.get("note")) for s in prov["sources"]))
    _put(db, "meta", ((m["id"], m["evidence"], m["captured_on"], m["valid_from"], m["valid_to"], m["quality"], m["workflow"], m.get("reviewed_by"), m.get("note")) for m in prov["metas"]))
    _put(db, "meta_source", ((m["id"], i, s) for m in prov["metas"] for i, s in enumerate(m["source_ids"])))
    _put(db, "meta_claim", ((m["id"], i, c["statement"], c["source_id"]) for m in prov["metas"] for i, c in enumerate(m.get("claims", []))))


def _track(db, t, sig):
    _put(db, "track_info", [(t["gauge_mm"]["value"], t["gauge_mm"]["meta"])])
    _put(db, "node", ((n["id"], n["kind"], *n["position"], n["meta"]) for n in t["nodes"]))
    _put(db, "segment", ((i, s["id"], s["from_node"], s["to_node"], s["start_azimuth_deg"], geo.alignment_length(s["alignment"]), s["direction"], s["track_body"], s["surface"], s["status"], s["meta"])
                         for i, s in enumerate(t["segments"])))
    _put(db, "alignment", ((s["id"], i, e["kind"], e["length_m"], e.get("radius_start_m", e.get("radius_m")), e.get("radius_end_m", e.get("radius_m")), e.get("turn")) for s in t["segments"] for i, e in enumerate(s["alignment"])))
    _put(db, "gradient", ((s["id"], g["from_m"], g["to_m"], g["start_permille"], g["end_permille"]) for s in t["segments"] for g in s["gradient"]))
    _put(db, "cant", ((s["id"], c["from_m"], c["to_m"], c["start_mm"], c["end_mm"]) for s in t["segments"] for c in s.get("cant", [])))
    _put(db, "speed", ((s["id"], i, v["from_m"], v["to_m"], v["direction"], v["limit_kmh"], v["basis"], v["meta"]) for s in t["segments"] for i, v in enumerate(s["speed"])))
    _put(db, "feeding_section", ((f["id"], f["nominal_voltage_v"]["value"], f["nominal_voltage_v"]["meta"], f["meta"]) for f in t["feeding_sections"]))
    _put(db, "overhead", ((s["id"], i, o["from_m"], o["to_m"], o["kind"], o["feeding_section_id"], (o["contact_wire_height_m"] or {}).get("value"), (o["contact_wire_height_m"] or {}).get("meta"))
                          for s in t["segments"] for i, o in enumerate(s["overhead"])))
    _put(db, "mast", ((m["id"], *m["position"], m["shape"], m["support"], m["height_m"]["value"], m["height_m"]["meta"], m["partner_id"], int(m["weights"]), m["lamp"], m["number"], m["position_claim"], m["meta"]) for m in t.get("masts", [])))
    _put(db, "mast_track", ((m["id"], i, r["segment_id"], r["at_m"]) for m in t.get("masts", []) for i, r in enumerate(m["tracks"])))
    _put(db, "switch", ((w["id"], w["node_id"], w["tip"]["segment_id"], w["tip"]["end"], w["drive"], None if w["locked"] is None else int(w["locked"]), w["default_side"], w["meta"]) for w in t["switches"]))
    _put(db, "switch_branch", ((w["id"], b["side"], i, b["segment_id"], b["end"], b["max_speed_kmh"]) for w in t["switches"] for i, b in enumerate(w["branches"])))
    _put(db, "crossing", ((c["id"], c["kind"], c["protection"], c["meta"]) for c in t["crossings"]))
    _put(db, "crossing_track", ((c["id"], i, p["segment_id"], p["from_m"], p["to_m"]) for c in t["crossings"] for i, p in enumerate(c["tracks"])))
    _put(db, "single_track_section", ((s["id"], s["protection"], s["meta"]) for s in t["single_track_sections"]))
    _put(db, "single_track_segment", ((s["id"], i, g) for s in t["single_track_sections"] for i, g in enumerate(s["segment_ids"])))
    _put(db, "stop", ((s["id"], s["name"], s["external_ids"]["dhid"], _json(s["external_ids"]["gtfs"]), s["meta"]) for s in t["stops"]))
    _put(db, "platform", ((p["id"], p["stop_id"], p["label"], p["side"], p["travel"], p["usable_length_m"]["value"], p["usable_length_m"]["meta"], p["height_mm"]["value"], p["height_mm"]["meta"],
                           p["stop_point"]["segment_id"], p["stop_point"]["at_m"], p["meta"]) for p in t["platforms"]))
    _put(db, "platform_span", ((p["id"], i, s["segment_id"], s["from_m"], s["to_m"]) for p in t["platforms"] for i, s in enumerate(p["spans"])))
    _put(db, "controller", ((c["id"], c["kind"], c["target_id"], c["program_claim"], _json(c["program"]), c["meta"]) for c in sig["controllers"]))
    _put(db, "signal", ((s["id"], s["segment_id"], s["at_m"], s["applies_to"], s["mount"], s["side"], s["offset_m"]["value"], s["offset_m"]["meta"], s["height_m"]["value"], s["height_m"]["meta"], s["value_kmh"], s["controller_id"], s["position_claim"], s["meta"])
                        for s in sig["placements"]))
    known, used = signal_types(sig["rulebook_id"]), sorted({a for s in sig["placements"] for h in s["heads"] for a in h["aspects"]})
    _put(db, "signal_type", ((a, *(known[a][k] for k in ("form", "effect", "image", "meaning")), signal_asset(a), known[a].get("glyph")) for a in used))
    _put(db, "signal_aspect", ((s["id"], h["id"], i, a, int(a == h["initial"])) for s in sig["placements"] for h in s["heads"] for i, a in enumerate(h["aspects"])))
    _put(db, "single_track_entry", ((s["id"], e["node_id"], i, e["signal_id"]) for s in t["single_track_sections"] for i, e in enumerate(s["entries"])))
    _put(db, "detector", ((d["id"], d["segment_id"], d["at_m"], d["applies_to"], d["kind"], d["meta"]) for d in sig["detectors"]))
    _put(db, "controller_signal", ((c["id"], i, s) for c in sig["controllers"] for i, s in enumerate(c["signal_ids"])))
    _put(db, "controller_crossing", ((c["id"], i, x) for c in sig["controllers"] for i, x in enumerate(c.get("crossing_ids", []))))
    _put(db, "controller_detector", ((c["id"], i, s) for c in sig["controllers"] for i, s in enumerate(c["detector_ids"])))


def _timetable(db, tt):
    _put(db, "service", ((s["id"], s["label"], "".join("1" if d else "0" for d in s["weekdays"]), s["valid_from"], s["valid_to"], s["meta"]) for s in tt["services"]))
    _put(db, "service_exception", ((s["id"], day, runs) for s in tt["services"] for key, runs in (("added", 1), ("removed", 0)) for day in s[key]))
    _put(db, "line", ((l["id"], l["number"], l["meta"]) for l in tt["lines"]))
    _put(db, "pattern", ((p["id"], p["line_id"], p["destination"], p["meta"]) for p in tt["patterns"]))
    _put(db, "pattern_platform", ((p["id"], i, x) for p in tt["patterns"] for i, x in enumerate(p["platform_ids"])))
    _put(db, "pattern_leg", ((p["id"], i, x["segment_id"], x["travel"]) for p in tt["patterns"] for i, x in enumerate(p["route"])))
    _put(db, "trip", ((t["id"], t["pattern_id"], t["service_id"], t["calls"][0][1], t["calls"][-1][0], t["meta"]) for t in tt["trips"]))
    _put(db, "call", ((t["id"], i, a, d) for t in tt["trips"] for i, (a, d) in enumerate(t["calls"])))
    _put(db, "course", ((c["id"], c["number"], c["service_id"], c["claim"], c["meta"]) for c in tt["courses"]))
    _put(db, "course_trip", ((c["id"], i, t) for c in tt["courses"] for i, t in enumerate(c["trip_ids"])))
    _put(db, "course_vehicle", ((c["id"], i, v) for c in tt["courses"] for i, v in enumerate(c["vehicle_ids"])))


def _roads(db, roads):
    if not roads:
        return
    _put(db, "road", ((r["id"], r["kind"], r["speed_kmh"], int(r["both_ways"]), r["claim"], _json(r["points"]), r["meta"]) for r in roads["roads"]))
    _put(db, "road_lane", ((r["id"], r["lane_geometry"]["width_m"], r["lane_geometry"]["forward_m"], r["lane_geometry"]["reverse_m"]) for r in roads["roads"] if "lane_geometry" in r))
    _put(db, "road_crossing", ((r["id"], i, c["crossing_id"], c["from_m"], c["to_m"]) for r in roads["roads"] for i, c in enumerate(r["crossings"])))
    _put(db, "road_link", ((r["id"], i, k["leaves_at"], k["to_road_id"], k["enters_at"], k["junction"], k["control"]) for r in roads["roads"] for i, k in enumerate(r.get("links", []))))


def _city(db, city):
    grid = lambda key: tuple(int(v) for v in key.split("-")[1:])
    asset = lambda a: (a["triangles"], a["surfaces"], a["texture_bytes"], _json(a["metas"]))
    _put(db, "chunk", ((c["id"], *grid(c["id"]), c["height_min_m"], c["height_max_m"]) for c in city["chunks"]))
    _put(db, "cluster", ((c["id"], c["asset"]["path"], c["asset"]["kind"], c["asset"]["lod"], *asset(c["asset"])) for c in city["clusters"]))
    _put(db, "cluster_chunk", ((c["id"], x) for c in city["clusters"] for x in c["chunk_ids"]))
    _put(db, "chunk_asset", ((c["id"], i, a["kind"], a["lod"], a["path"], *asset(a)) for c in city["chunks"] for i, a in enumerate(c["assets"])))
    _put(db, "prototype", ((p["id"], p["kind"], p["path"], p["triangles"], p["visible_to_m"], p["meta"]) for p in city["prototypes"]))
    _put(db, "instance_set", ((c["id"], i, s["prototype_id"], s["count"], s["path"], s["position_claim"], s["meta"]) for c in city["chunks"] for i, s in enumerate(c["instances"])))
    _put(db, "building", ((b["id"], b["chunk_id"], b["source_object_id"], b["name"], _json(b["footprint"]), b["ground_height_m"], b["lod1"]["height_m"],
                           (b["lod2"] or {}).get("asset_path"), (b["lod2"] or {}).get("roof_type"), b["meta"]) for b in city["buildings"]))
    _put(db, "visibility", ((i, v["segment_id"], v["from_m"], v["to_m"]) for i, v in enumerate(city["visibility"])))
    _put(db, "visibility_chunk", ((i, c, lod) for i, v in enumerate(city["visibility"]) for c, lod in v["chunks"]))
    _put(db, "visibility_cluster", ((i, c) for i, v in enumerate(city["visibility"]) for c in v["clusters"]))
