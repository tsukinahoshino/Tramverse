"""Liest network.sqlite zurück in die JSON-Form. Nur für den Test, dass beim Übersetzen nichts verloren geht."""
import json
import sqlite3
from pathlib import Path


def _drop(d):
    return {k: v for k, v in d.items() if v is not ...}


def read_back(path):
    db = sqlite3.connect(Path(path).resolve().as_uri() + "?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    q = lambda sql, *a: db.execute(sql, a).fetchall()
    info = {r["key"]: r["value"] for r in q("SELECT * FROM package")}
    head = lambda name: {"format": f"tramverse.{name}", "format_version": info["contract"], "package_id": info["package_id"]}
    num = lambda v, m: {"value": v, "meta": m}
    opt = lambda r, k: r[k] if r[k] is not None else ...

    prov = {**head("provenance"),
            "licenses": [{**{k: r[k] for k in ("id", "spdx", "name", "url", "attribution", "redistribution", "commercial_use")}, "share_alike": bool(r["share_alike"])} for r in q("SELECT * FROM license")],
            "sources": [_drop({**{k: r[k] for k in ("id", "kind", "title", "publisher", "reference", "license_id", "source_date", "retrieved_on")},
                               "crs": {"horizontal": r["crs_horizontal"], "vertical": r["crs_vertical"]} if r["crs_horizontal"] else None, "file_sha256": opt(r, "file_sha256"), "note": opt(r, "note")}) for r in q("SELECT * FROM source")],
            "metas": [_drop({**{k: r[k] for k in ("id", "evidence", "captured_on", "valid_from", "valid_to", "quality", "workflow")},
                             "source_ids": [s["source_id"] for s in q("SELECT * FROM meta_source WHERE meta_id=? ORDER BY seq", r["id"])],
                             "claims": [{"statement": c["statement"], "source_id": c["source_id"]} for c in q("SELECT * FROM meta_claim WHERE meta_id=? ORDER BY seq", r["id"])] or ...,
                             "reviewed_by": opt(r, "reviewed_by"), "note": opt(r, "note")}) for r in q("SELECT * FROM meta")]}

    def element(e):
        if e["kind"] == "line":
            return {"kind": "line", "length_m": e["length_m"]}
        if e["kind"] == "arc":
            return {"kind": "arc", "length_m": e["length_m"], "radius_m": e["radius_start_m"], "turn": e["turn"]}
        return {k: e[k] for k in ("kind", "length_m", "radius_start_m", "radius_end_m", "turn")}

    rows = lambda table, sid, keys, order="seq": [{k: r[k] for k in keys} for r in q(f"SELECT * FROM {table} WHERE segment_id=? ORDER BY {order}", sid)]
    gauge = q("SELECT * FROM track_info")[0]
    segs = []
    for r in q("SELECT * FROM segment ORDER BY idx"):
        sid = r["id"]
        segs.append(_drop({
            **{k: r[k] for k in ("id", "from_node", "to_node", "start_azimuth_deg", "direction", "track_body", "surface", "status")}, "meta": r["meta_id"],
            "alignment": [element(e) for e in q("SELECT * FROM alignment WHERE segment_id=? ORDER BY seq", sid)],
            "gradient": rows("gradient", sid, ("from_m", "to_m", "start_permille", "end_permille"), "from_m"),
            "cant": rows("cant", sid, ("from_m", "to_m", "start_mm", "end_mm"), "from_m") or ...,
            "speed": [{**{k: v[k] for k in ("from_m", "to_m", "direction", "limit_kmh", "basis")}, "meta": v["meta_id"]} for v in q("SELECT * FROM speed WHERE segment_id=? ORDER BY seq", sid)],
            "overhead": [{**{k: o[k] for k in ("from_m", "to_m", "kind", "feeding_section_id")}, "contact_wire_height_m": num(o["wire_height_m"], o["wire_height_meta"]) if o["wire_height_meta"] else None}
                         for o in q("SELECT * FROM overhead WHERE segment_id=? ORDER BY seq", sid)]}))
    span = lambda r: {"segment_id": r["segment_id"], "from_m": r["from_m"], "to_m": r["to_m"]}
    track = {**head("track-graph"), "gauge_mm": num(gauge["gauge_mm"], gauge["gauge_meta"]),
             "nodes": [{"id": r["id"], "kind": r["kind"], "position": [r["east_m"], r["north_m"], r["height_m"]], "meta": r["meta_id"]} for r in q("SELECT * FROM node")], "segments": segs,
             "switches": [{"id": r["id"], "node_id": r["node_id"], "tip": {"segment_id": r["tip_segment"], "end": r["tip_end"]}, "drive": r["drive"], "locked": None if r["locked"] is None else bool(r["locked"]),
                           "default_side": r["default_side"], "meta": r["meta_id"],
                           "branches": [{"segment_id": b["segment_id"], "end": b["segment_end"], "side": b["side"], "max_speed_kmh": b["max_speed_kmh"]} for b in q("SELECT * FROM switch_branch WHERE switch_id=? ORDER BY seq", r["id"])]}
                          for r in q("SELECT * FROM switch")],
             "crossings": [{"id": r["id"], "kind": r["kind"], "protection": r["protection"], "meta": r["meta_id"], "tracks": [span(s) for s in q("SELECT * FROM crossing_track WHERE crossing_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM crossing")],
             "single_track_sections": [{"id": r["id"], "protection": r["protection"], "meta": r["meta_id"], "segment_ids": [s["segment_id"] for s in q("SELECT * FROM single_track_segment WHERE section_id=? ORDER BY seq", r["id"])],
                                        "entries": [{"node_id": e["node_id"], "signal_id": e["signal_id"]} for e in q("SELECT * FROM single_track_entry WHERE section_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM single_track_section")],
             "stops": [{"id": r["id"], "name": r["name"], "external_ids": {"dhid": r["dhid"], "gtfs": json.loads(r["gtfs_ids"])}, "meta": r["meta_id"]} for r in q("SELECT * FROM stop")],
             "platforms": [{"id": r["id"], "stop_id": r["stop_id"], "label": r["label"], "side": r["side"], "travel": r["travel"], "usable_length_m": num(r["usable_length_m"], r["usable_length_meta"]),
                            "height_mm": num(r["height_mm"], r["height_meta"]), "stop_point": {"segment_id": r["stop_segment"], "at_m": r["stop_at_m"]}, "meta": r["meta_id"],
                            "spans": [span(s) for s in q("SELECT * FROM platform_span WHERE platform_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM platform")],
             "feeding_sections": [{"id": r["id"], "nominal_voltage_v": num(r["nominal_voltage_v"], r["voltage_meta"]), "meta": r["meta_id"]} for r in q("SELECT * FROM feeding_section")],
             "masts": [{**{k: r[k] for k in ("id", "shape", "support", "partner_id", "lamp", "number", "position_claim")}, "position": [r["east_m"], r["north_m"], r["height_m"]], "height_m": num(r["top_m"], r["top_meta"]), "weights": bool(r["weights"]), "meta": r["meta_id"],
                        "tracks": [{"segment_id": x["segment_id"], "at_m": x["at_m"]} for x in q("SELECT * FROM mast_track WHERE mast_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM mast")]}

    def heads(sid):
        out = {}
        for r in q("SELECT * FROM signal_aspect WHERE signal_id=? ORDER BY head_id, seq", sid):
            h = out.setdefault(r["head_id"], {"id": r["head_id"], "aspects": []})
            h["aspects"].append(r["code"])
            if r["is_initial"]:
                h["initial"] = r["code"]
        return list(out.values())

    signals = {**head("signals"), "rulebook_id": info["rulebook_id"],
               "placements": [{**{k: r[k] for k in ("id", "segment_id", "at_m", "applies_to", "mount", "side", "value_kmh", "controller_id", "position_claim")}, "offset_m": num(r["offset_m"], r["offset_meta"]), "height_m": num(r["height_m"], r["height_meta"]), "meta": r["meta_id"], "heads": heads(r["id"])}
                              for r in q("SELECT * FROM signal")],
               "detectors": [{**{k: r[k] for k in ("id", "segment_id", "at_m", "applies_to", "kind")}, "meta": r["meta_id"]} for r in q("SELECT * FROM detector")],
               "controllers": [{**{k: r[k] for k in ("id", "kind", "target_id", "program_claim")}, "program": json.loads(r["program"]), "meta": r["meta_id"],
                                "signal_ids": [s["signal_id"] for s in q("SELECT * FROM controller_signal WHERE controller_id=? ORDER BY seq", r["id"])],
                                "detector_ids": [s["detector_id"] for s in q("SELECT * FROM controller_detector WHERE controller_id=? ORDER BY seq", r["id"])], **({"crossing_ids": more} if (more := [s["crossing_id"] for s in q("SELECT * FROM controller_crossing WHERE controller_id=? ORDER BY seq", r["id"])]) else {})} for r in q("SELECT * FROM controller")]}
    days = lambda sid, runs: [r["date"] for r in q("SELECT date FROM service_exception WHERE service_id=? AND runs=? ORDER BY date", sid, runs)]
    timetable = {**head("timetable"), "timezone": info["timezone"],
                 "services": [{"id": r["id"], "label": r["label"], "weekdays": [c == "1" for c in r["weekdays"]], "valid_from": r["valid_from"], "valid_to": r["valid_to"], "added": days(r["id"], 1), "removed": days(r["id"], 0), "meta": r["meta_id"]} for r in q("SELECT * FROM service")],
                 "lines": [{"id": r["id"], "number": r["number"], "meta": r["meta_id"]} for r in q("SELECT * FROM line")],
                 "patterns": [{"id": r["id"], "line_id": r["line_id"], "destination": r["destination"], "meta": r["meta_id"], "platform_ids": [p["platform_id"] for p in q("SELECT * FROM pattern_platform WHERE pattern_id=? ORDER BY seq", r["id"])],
                               "route": [{"segment_id": p["segment_id"], "travel": p["travel"]} for p in q("SELECT * FROM pattern_leg WHERE pattern_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM pattern")],
                 "trips": [{"id": r["id"], "pattern_id": r["pattern_id"], "service_id": r["service_id"], "calls": [[c["arrival_s"], c["departure_s"]] for c in q("SELECT * FROM call WHERE trip_id=? ORDER BY seq", r["id"])], "meta": r["meta_id"]} for r in q("SELECT * FROM trip")],
                 "courses": [{"id": r["id"], "number": r["number"], "service_id": r["service_id"], "claim": r["claim"], "meta": r["meta_id"], "trip_ids": [t["trip_id"] for t in q("SELECT * FROM course_trip WHERE course_id=? ORDER BY seq", r["id"])],
                              "vehicle_ids": [t["vehicle_id"] for t in q("SELECT * FROM course_vehicle WHERE course_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM course")]}
    asset = lambda r: {"kind": r["kind"], "lod": r["lod"], "path": r["path"], "triangles": r["triangles"], "surfaces": r["surfaces"], "texture_bytes": r["texture_bytes"], "metas": json.loads(r["meta_ids"])}
    city = {**head("city"), "grid": json.loads(info["grid"]),
            "chunks": [{"id": r["id"], "height_min_m": r["height_min_m"], "height_max_m": r["height_max_m"], "assets": [asset(a) for a in q("SELECT * FROM chunk_asset WHERE chunk_id=? ORDER BY seq", r["id"])],
                        "instances": [{"prototype_id": i["prototype_id"], "count": i["count"], "path": i["path"], "position_claim": i["position_claim"], "meta": i["meta_id"]} for i in q("SELECT * FROM instance_set WHERE chunk_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM chunk")],
            "clusters": [{"id": r["id"], "chunk_ids": [c["chunk_id"] for c in q("SELECT * FROM cluster_chunk WHERE cluster_id=? ORDER BY chunk_id", r["id"])], "asset": asset(r)} for r in q("SELECT * FROM cluster")],
            "prototypes": [{**{k: r[k] for k in ("id", "kind", "path", "triangles", "visible_to_m")}, "meta": r["meta_id"]} for r in q("SELECT * FROM prototype")],
            "buildings": [{"id": r["id"], "chunk_id": r["chunk_id"], "source_object_id": r["source_object_id"], "name": r["name"], "footprint": json.loads(r["footprint"]), "ground_height_m": r["ground_height_m"], "lod1": {"height_m": r["lod1_height_m"]},
                           "lod2": {"asset_path": r["lod2_path"], "roof_type": r["roof_type"]} if r["lod2_path"] else None, "meta": r["meta_id"]} for r in q("SELECT * FROM building")],
            "visibility": [{"segment_id": r["segment_id"], "from_m": r["from_m"], "to_m": r["to_m"], "chunks": [[c["chunk_id"], c["lod"]] for c in q("SELECT * FROM visibility_chunk WHERE visibility_id=? ORDER BY chunk_id", r["id"])],
                            "clusters": [c["cluster_id"] for c in q("SELECT * FROM visibility_cluster WHERE visibility_id=? ORDER BY cluster_id", r["id"])]} for r in q("SELECT * FROM visibility ORDER BY id")]}
    roads = [{**{k: r[k] for k in ("id", "kind", "speed_kmh", "claim")}, "both_ways": bool(r["both_ways"]), "points": json.loads(r["points"]), "meta": r["meta_id"],
              "crossings": [{k: c[k] for k in ("crossing_id", "from_m", "to_m")} for c in q("SELECT * FROM road_crossing WHERE road_id=? ORDER BY seq", r["id"])]} for r in q("SELECT * FROM road")]
    for road in roads:
        links = [{k: x[k] for k in ("leaves_at", "to_road_id", "enters_at", "junction", "control")} for x in q("SELECT * FROM road_link WHERE road_id=? ORDER BY seq", road["id"])]
        if links:
            road["links"] = links
    out = {"provenance": prov, "track": track, "signals": signals, "timetable": timetable, "city": city}
    if roads:
        out["roads"] = {**head("roads"), "roads": roads}
    if "depot" in info:
        out["depot"] = {**head("depot"), **json.loads(info["depot"])}
    db.close()
    return out


def by_id(value):
    """Reihenfolge von Listen mit Kennungen ist ohne Bedeutung, außer bei Segmenten."""
    if isinstance(value, dict):
        return {k: by_id(v) for k, v in value.items()}
    if isinstance(value, list):
        items = [by_id(v) for v in value]
        return sorted(items, key=lambda v: v["id"]) if items and all(isinstance(v, dict) and "id" in v for v in items) else items
    return value
