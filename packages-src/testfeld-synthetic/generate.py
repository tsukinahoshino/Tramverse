#!/usr/bin/env python3
"""Erzeugt das frei erfundene Testgelände. Nichts daran bildet einen echten Ort ab.

Aufruf: python packages-src/testfeld-synthetic/generate.py
Die Zahlen sind so gewählt, dass jede Struktur des Vertrags mindestens einmal vorkommt.
"""
import json
import math
import pathlib
import struct
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools"))
from tramverse import geometry as geo  # noqa: E402

PKG = "testfeld-synthetic"
VERSION = (HERE.parents[1] / "contracts" / "VERSION").read_text().strip()
META = "mt-testfeld"
VMETA = "mt-testbahn"
ORIGIN = {"easting_m": 500000, "northing_m": 5800000, "height_m": 30.0}
CHUNK, CLUSTER = 250, 1000


def header(name):
    return {"format": f"tramverse.{name}", "format_version": VERSION, "package_id": PKG}


def num(value, meta=META):
    return {"value": value, "meta": meta}


def r(v, digits=6):
    return round(v, digits)


# --- Gleisbau ---------------------------------------------------------------
nodes, segments = {}, []


def node(nid, kind, x, y, h):
    nodes[nid] = {"id": nid, "kind": kind, "position": [r(x), r(y), r(h)], "meta": META}


def line(length):
    return {"kind": "line", "length_m": r(length, 9)}


def arc(radius, angle_deg, turn):
    return {"kind": "arc", "length_m": r(radius * math.radians(angle_deg), 9), "radius_m": radius, "turn": turn}


def clothoid(length, r0, r1, turn):
    return {"kind": "clothoid", "length_m": length, "radius_start_m": r0, "radius_end_m": r1, "turn": turn}


def segment(sid, start, end, azimuth, alignment, *, direction, speed, feeding, gradient=None, body="separate",
            surface="grass", status="in_service", end_kind=None):
    """Legt ein Segment an und setzt den Endknoten auf die gerechnete Endlage."""
    length = geo.alignment_length(alignment)
    x, y, h = nodes[start]["position"]
    gradient = gradient or [{"from_m": 0, "to_m": r(length), "start_permille": 0, "end_permille": 0}]
    ex, ey, _, _ = geo.sample((x, y), azimuth, alignment, length)
    if end_kind:
        node(end, end_kind, ex, ey, h + geo.height_change(gradient))
    segments.append({
        "id": sid, "from_node": start, "to_node": end, "start_azimuth_deg": r(azimuth), "alignment": alignment,
        "gradient": gradient, "direction": direction, "track_body": body, "surface": surface, "status": status,
        "speed": [dict(from_m=a if a else 0, to_m=r(length if b is None else b), direction=d, limit_kmh=v, basis=basis, meta=META)
                  for a, b, d, v, basis in speed],
        "overhead": [{"from_m": 0, "to_m": r(length), "kind": "trolley_wire" if feeding else "none", "feeding_section_id": feeding,
                      "contact_wire_height_m": num(5.5) if feeding else None}],
        "meta": META})
    return length


Y_N, Y_S, GAP = 130.0, 127.0, 3.0
R_LOOP = 25.0
node("nd-w-n", "joint", 200, Y_N, 0.0)
node("nd-w-s", "joint", 200, Y_S, 0.0)

# Wendeschleife West: rechts, weit links herum, rechts
a_w = math.degrees(math.acos((R_LOOP + GAP / 2) / (2 * R_LOOP)))
L_LW = segment("sg-loop-west", "nd-w-n", "nd-w-s", 270, [arc(R_LOOP, a_w, "right"), arc(R_LOOP, 180 + 2 * a_w, "left"), arc(R_LOOP, a_w, "right")],
               direction="forward", speed=[(0, None, "forward", 15, "posted")], feeding="fd-1")

# Zweigleisiger Abschnitt, Richtung Ost auf dem Südgleis
segment("sg-s-1", "nd-w-s", "nd-s-1", 90, [line(400)], direction="forward", speed=[(0, None, "forward", 40, "posted")], feeding="fd-1", end_kind="joint")
beta = math.degrees(math.acos(1 - (GAP / 2) / (2 * 50.0)))
L_S2 = segment("sg-s-2", "nd-s-1", "nd-sw-w", 90, [arc(50.0, beta, "left"), arc(50.0, beta, "right")], direction="forward",
               speed=[(0, None, "forward", 25, "operator")], feeding="fd-2", end_kind="switch")

# Eingleisiger Abschnitt mit Steigung und zwei Bögen samt Übergangsbögen
turn = math.degrees(15 / 80 + 20 / 80)
bend = lambda side: [clothoid(15, None, 80, side), {"kind": "arc", "length_m": 20, "radius_m": 80, "turn": side}, clothoid(15, 80, None, side)]
L_E1 = segment("sg-e-1", "nd-sw-w", "nd-e-1", 90, [line(60), *bend("left"), line(100)], direction="both",
               speed=[(0, None, "both", 40, "operator")], feeding="fd-2", end_kind="joint", surface="ballast",
               gradient=[{"from_m": 0, "to_m": 20, "start_permille": 0, "end_permille": 0}, {"from_m": 20, "to_m": 50, "start_permille": 0, "end_permille": 20},
                         {"from_m": 50, "to_m": 120, "start_permille": 20, "end_permille": 20}, {"from_m": 120, "to_m": 150, "start_permille": 20, "end_permille": 0},
                         {"from_m": 150, "to_m": 210, "start_permille": 0, "end_permille": 0}])
L_E2 = segment("sg-e-2", "nd-e-1", "nd-sw-o", 90 - turn, [line(50), *bend("right"), line(100)], direction="both",
               speed=[(0, None, "both", 40, "operator")], feeding="fd-2", end_kind="switch", surface="ballast")

# Wendeschleife Ost mit geradem Bahnsteig
S_LOOP = 30.0
a_o = math.degrees(math.acos((R_LOOP - S_LOOP / 2) / (2 * R_LOOP)))
L_LO1 = segment("sg-loop-ost-1", "nd-sw-o", "nd-loop-o", 90, [arc(R_LOOP, a_o, "right"), arc(R_LOOP, 90 + a_o, "left"), line(S_LOOP)], direction="forward",
                speed=[(0, None, "forward", 15, "posted")], feeding="fd-2", end_kind="joint")
L_LO2 = segment("sg-loop-ost-2", "nd-loop-o", "nd-sw-o", 0, [arc(R_LOOP, 90 + a_o, "left"), arc(R_LOOP, a_o, "right")], direction="forward",
                speed=[(0, None, "forward", 15, "posted")], feeding="fd-2")

# Richtung West auf dem Nordgleis, mit Abstellgleis
L_N0 = segment("sg-n-0", "nd-sw-w", "nd-n-0", 270, [arc(50.0, beta, "right"), arc(50.0, beta, "left")], direction="forward",
               speed=[(0, None, "forward", 25, "operator")], feeding="fd-2", end_kind="joint")
segment("sg-n-1", "nd-n-0", "nd-sw-d", 270, [line(300)], direction="forward", speed=[(0, None, "forward", 40, "operator")], feeding="fd-1", end_kind="switch",
        surface="paving", body="street")
segment("sg-n-2", "nd-sw-d", "nd-w-n", 270, [line(100)], direction="forward", speed=[(0, None, "forward", 40, "operator")], feeding="fd-1",
        surface="asphalt", body="street")
L_D = segment("sg-depot", "nd-sw-d", "nd-d-end", 270, [arc(30.0, 30, "right"), line(40)], direction="both", status="depot", body="independent", surface="ballast",
              speed=[(0, None, "both", 15, "operator")], feeding="fd-1", end_kind="end")

# Stillgelegtes Quergleis
node("nd-q-s", "boundary", 400, 90, 0.0)
segment("sg-quer", "nd-q-s", "nd-q-n", 0, [line(80)], direction="both", status="out_of_service", body="street", surface="asphalt",
        speed=[(0, None, "both", 15, "assumed")], feeding=None, end_kind="boundary")

pos = lambda sid, at: geo.sample(tuple(nodes[SEG[sid]["from_node"]]["position"][:2]), SEG[sid]["start_azimuth_deg"], SEG[sid]["alignment"], at)
SEG = {s["id"]: s for s in segments}
LEN = {sid: geo.alignment_length(s["alignment"]) for sid, s in SEG.items()}


def span(sid, a, b):
    return {"segment_id": sid, "from_m": a, "to_m": b}


def platform(pid, stop, label, sid, a, b, side, travel, at):
    return {"id": pid, "stop_id": stop, "label": label, "spans": [span(sid, a, b)], "side": side, "travel": travel,
            "usable_length_m": num(b - a), "height_mm": num(200), "stop_point": {"segment_id": sid, "at_m": at}, "meta": META}


def mast(mid, x, y, shape, support, *tracks, partner=None, lamp="none", weights=False, number=None):
    """tracks: (Segment, Meter), das nächste Gleis zuerst."""
    return {"id": mid, "position": [r(x), r(y), 0.0], "shape": shape, "support": support, "height_m": num(7.6), "tracks": [{"segment_id": s, "at_m": m} for s, m in tracks],
            "partner_id": partner, "weights": weights, "lamp": lamp, "number": number, "position_claim": "fictional", "meta": META}


loop_o_start = LEN["sg-loop-ost-1"] - S_LOOP
track = {
    **header("track-graph"), "gauge_mm": num(1000), "nodes": list(nodes.values()), "segments": segments,
    "switches": [
        {"id": "sw-w", "node_id": "nd-sw-w", "tip": {"segment_id": "sg-e-1", "end": "start"}, "drive": "spring", "locked": False, "default_side": "right", "meta": META,
         "branches": [{"segment_id": "sg-n-0", "end": "start", "side": "right", "max_speed_kmh": 15}, {"segment_id": "sg-s-2", "end": "end", "side": "left", "max_speed_kmh": 15}]},
        {"id": "sw-o", "node_id": "nd-sw-o", "tip": {"segment_id": "sg-e-2", "end": "end"}, "drive": "spring", "locked": False, "default_side": "right", "meta": META,
         "branches": [{"segment_id": "sg-loop-ost-1", "end": "start", "side": "right", "max_speed_kmh": 15}, {"segment_id": "sg-loop-ost-2", "end": "end", "side": "left", "max_speed_kmh": 15}]},
        {"id": "sw-d", "node_id": "nd-sw-d", "tip": {"segment_id": "sg-n-1", "end": "end"}, "drive": "electric", "locked": True, "default_side": "straight", "meta": META,
         "branches": [{"segment_id": "sg-n-2", "end": "start", "side": "straight", "max_speed_kmh": 40}, {"segment_id": "sg-depot", "end": "start", "side": "right", "max_speed_kmh": 15}]}],
    "crossings": [
        {"id": "cx-quer", "kind": "tram", "protection": "none", "meta": META, "tracks": [span("sg-quer", 35, 42), span("sg-s-1", 198, 202), span("sg-n-1", 198, 202)]},
        {"id": "cx-strasse", "kind": "road", "protection": "signals", "meta": META, "tracks": [span("sg-s-1", 145, 155), span("sg-n-1", 245, 255)]},
        {"id": "cx-nord", "kind": "road", "protection": "signals", "meta": META, "tracks": [span("sg-s-1", 320, 330), span("sg-n-1", 70, 80)]},
        {"id": "cx-steg", "kind": "pedestrian", "protection": "none", "meta": META, "tracks": [span("sg-s-1", 293, 297), span("sg-n-1", 103, 107)]}],
    "single_track_sections": [
        {"id": "ss-mitte", "segment_ids": ["sg-e-1", "sg-e-2"], "protection": "signals", "meta": META,
         "entries": [{"node_id": "nd-sw-w", "signal_id": "sl-w-ein"}, {"node_id": "nd-sw-o", "signal_id": "sl-o-ein"}]}],
    "stops": [{"id": i, "name": n, "external_ids": {"dhid": None, "gtfs": []}, "meta": META} for i, n in
              (("hs-west", "Testschleife West"), ("hs-mitte", "Testplatz"), ("hs-quer", "Querweg"), ("hs-ost", "Testschleife Ost"))],
    "platforms": [
        platform("pf-west", "hs-west", None, "sg-s-1", 10, 50, "right", "forward", 48),
        platform("pf-mitte-o", "hs-mitte", "Richtung Ost", "sg-s-1", 250, 290, "right", "forward", 288),
        platform("pf-mitte-w", "hs-mitte", "Richtung West", "sg-n-1", 110, 150, "right", "forward", 148),
        platform("pf-quer-o", "hs-quer", "Richtung Ost", "sg-e-2", 5, 45, "right", "forward", 43),
        platform("pf-quer-w", "hs-quer", "Richtung West", "sg-e-2", 5, 45, "left", "backward", 7),
        platform("pf-ost", "hs-ost", None, "sg-loop-ost-1", r(loop_o_start), r(loop_o_start + S_LOOP), "right", "forward", r(loop_o_start + S_LOOP - 1))],
    "feeding_sections": [{"id": "fd-1", "nominal_voltage_v": num(600), "meta": META}, {"id": "fd-2", "nominal_voltage_v": num(600), "meta": META}],
    "masts": [
        mast("ms-a", 280, Y_S - 2.7, "tube", "bracket", ("sg-s-1", 80), ("sg-n-2", 20), lamp="away", number="12"),
        mast("ms-b", 310, Y_S - 2.7, "polygon", "cross_span", ("sg-s-1", 110), ("sg-n-1", 290), partner="ms-c"),
        mast("ms-c", 310, Y_N + 2.7, "polygon", "cross_span", ("sg-n-1", 290), ("sg-s-1", 110), partner="ms-b", lamp="track"),
        mast("ms-d", 370, Y_S - 2.7, "spun_concrete", "unknown", ("sg-s-1", 170), weights=True)],
}


# --- Signale ----------------------------------------------------------------
def signal(sid, seg, at, travel, aspects, *, value=None, controller=None, mount="mast", side="right"):
    return {"id": sid, "segment_id": seg, "at_m": r(at), "applies_to": travel, "mount": mount, "side": side,
            "offset_m": num(0.0 if side == "above" else 2.2), "height_m": num(5.5 if side == "above" else 2.5),
            "heads": [{"id": "h1", "aspects": aspects, "initial": aspects[0]}], "value_kmh": value, "controller_id": controller,
            "position_claim": "fictional", "meta": META}


def detector(did, seg, at, travel, kind):
    return {"id": did, "segment_id": seg, "at_m": r(at), "applies_to": travel, "kind": kind, "meta": META}


road = ["F 0", "F 4", "F 1"]
signals = {
    **header("signals"), "rulebook_id": "de-bostrab-1987",
    "placements": [
        signal("sl-w-ein", "sg-s-1", 395, "forward", ["F 0", "F 1"], controller="ct-ss"),
        signal("sl-o-ein", "sg-loop-ost-2", LEN["sg-loop-ost-2"] - 5, "forward", ["F 0", "F 1"], controller="ct-ss"),
        signal("sl-str-o", "sg-s-1", 140, "forward", road, controller="ct-str"),
        signal("sl-str-w", "sg-n-1", 240, "forward", road, controller="ct-str"),
        signal("sl-sw-d", "sg-n-1", 295, "forward", ["W 11", "W 12"], controller="ct-sw-d", mount="overhead", side="above"),
        signal("sl-ab-west", "sg-s-1", 49, "forward", ["dunkel", "A 2 b"], controller="ct-ab-west"),
        signal("sl-g2-west", "sg-loop-west", 0, "forward", ["G 2 a"], value=15),
        signal("sl-g4-west", "sg-s-1", 0, "forward", ["G 4"], value=40),
        signal("sl-g2-ost", "sg-loop-ost-1", 0, "forward", ["G 2 a"], value=15),
        signal("sl-g3-ost", "sg-loop-ost-2", LEN["sg-loop-ost-2"], "forward", ["G 3"]),
        signal("sl-st7-s", "sg-s-1", 400, "forward", ["St 7"], mount="overhead", side="above"),
        signal("sl-st7-n", "sg-n-1", 0, "forward", ["St 7"], mount="overhead", side="above"),
        signal("sl-sh7-ost", "sg-loop-ost-1", loop_o_start + S_LOOP - 1, "forward", ["Sh 7"]),
        signal("sl-vor-o", "sg-s-1", 312, "forward", road, controller="ct-vorrang"),
        signal("sl-vor-w", "sg-n-1", 62, "forward", road, controller="ct-vorrang")],
    "detectors": [
        detector("dt-w-req", "sg-s-1", 340, "forward", "request"), detector("dt-w-rel", "sg-n-0", 10, "forward", "release"),
        detector("dt-o-req", "sg-loop-ost-2", 10, "forward", "request"), detector("dt-o-rel", "sg-loop-ost-1", 20, "forward", "release"),
        detector("dt-sw-d", "sg-n-1", 260, "forward", "switch_request"),
        # Vorrang: Anmeldung beim Abfahren vom Halt Testplatz, Abmeldung hinter der Querung
        detector("dt-vor-o-req", "sg-s-1", 289, "forward", "request"), detector("dt-vor-o-rel", "sg-s-1", 330, "forward", "release"),
        detector("dt-vor-w-req", "sg-n-0", 5, "forward", "request"), detector("dt-vor-w-rel", "sg-n-1", 110, "forward", "release")],
    "controllers": [
        {"id": "ct-ss", "kind": "single_track", "target_id": "ss-mitte", "signal_ids": ["sl-w-ein", "sl-o-ein"], "detector_ids": ["dt-w-req", "dt-w-rel", "dt-o-req", "dt-o-rel"],
         "program_claim": "generic", "program": {"mode": "on_request", "release_delay_s": 3}, "meta": META},
        {"id": "ct-sw-d", "kind": "switch", "target_id": "sw-d", "signal_ids": ["sl-sw-d"], "detector_ids": ["dt-sw-d"],
         "program_claim": "generic", "program": {"mode": "on_request", "release_delay_s": 2}, "meta": META},
        {"id": "ct-ab-west", "kind": "departure", "target_id": "pf-west", "signal_ids": ["sl-ab-west"], "detector_ids": [],
         "program_claim": "generic", "program": {"mode": "on_request", "release_delay_s": 0}, "meta": META},
        {"id": "ct-str", "kind": "road_intersection", "target_id": "cx-strasse", "signal_ids": ["sl-str-o", "sl-str-w"], "detector_ids": [], "program_claim": "generic",
         "program": {"mode": "fixed_cycle", "phases": [
             {"duration_s": 25, "aspects": {"sl-str-o": "F 0", "sl-str-w": "F 0"}}, {"duration_s": 30, "aspects": {"sl-str-o": "F 1", "sl-str-w": "F 1"}},
             {"duration_s": 5, "aspects": {"sl-str-o": "F 4", "sl-str-w": "F 4"}}]}, "meta": META},
        {"id": "ct-vorrang", "kind": "road_intersection", "target_id": "cx-nord", "crossing_ids": ["cx-steg"], "signal_ids": ["sl-vor-o", "sl-vor-w"],
         "detector_ids": ["dt-vor-o-req", "dt-vor-o-rel", "dt-vor-w-req", "dt-vor-w-rel"], "program_claim": "generic",
         "program": {"mode": "priority", "min_green_s": 12, "amber_s": 3, "clearance_s": 2}, "meta": META}],
}

# --- Fahrplan ---------------------------------------------------------------
fwd = lambda *ids: [{"segment_id": i, "travel": "forward"} for i in ids]
back = lambda *ids: [{"segment_id": i, "travel": "backward"} for i in ids]
east = [[0, 0], [45, 65], [125, 145], [220, 220]]
west = [[0, 0], [75, 95], [165, 185], [300, 300]]


def trip(tid, pattern, start, calls):
    return {"id": tid, "pattern_id": pattern, "service_id": "sv-taeglich", "calls": [[start + a, start + d] for a, d in calls], "meta": META}


T0 = 5 * 3600
timetable = {
    **header("timetable"), "timezone": "Europe/Berlin",
    "services": [{"id": "sv-taeglich", "label": "täglich", "weekdays": [True] * 7, "valid_from": "2026-01-01", "valid_to": "2026-12-31", "added": [], "removed": [], "meta": META}],
    "lines": [{"id": "ln-t", "number": "T", "meta": META}],
    "patterns": [
        {"id": "pt-ost", "line_id": "ln-t", "destination": "Testschleife Ost", "platform_ids": ["pf-west", "pf-mitte-o", "pf-quer-o", "pf-ost"],
         "route": fwd("sg-s-1", "sg-s-2", "sg-e-1", "sg-e-2", "sg-loop-ost-1"), "meta": META},
        {"id": "pt-west", "line_id": "ln-t", "destination": "Testschleife West", "platform_ids": ["pf-ost", "pf-quer-w", "pf-mitte-w", "pf-west"],
         "route": [*fwd("sg-loop-ost-1", "sg-loop-ost-2"), *back("sg-e-2", "sg-e-1"), *fwd("sg-n-0", "sg-n-1", "sg-n-2", "sg-loop-west", "sg-s-1")], "meta": META}],
    "trips": [trip("tr-1", "pt-ost", T0, east), trip("tr-2", "pt-west", T0 + 300, west), trip("tr-3", "pt-ost", T0 + 660, east), trip("tr-4", "pt-ost", T0 + 360, east), trip("tr-5", "pt-west", T0 + 660, west)],
    "courses": [
        {"id": "co-1", "number": "1", "service_id": "sv-taeglich", "trip_ids": ["tr-1", "tr-2", "tr-3"], "vehicle_ids": ["vh-testbahn"], "claim": "assumed", "meta": META},
        {"id": "co-2", "number": "2", "service_id": "sv-taeglich", "trip_ids": ["tr-4", "tr-5"], "vehicle_ids": ["vh-testbahn"], "claim": "assumed", "meta": META}],
}

# --- Fahrzeug und Fahrerstand ------------------------------------------------
v = lambda value: num(value, VMETA)
curve = lambda pts: {"points": pts, "meta": VMETA}
vehicle = {
    "format": "tramverse.vehicle", "format_version": VERSION, "id": "vh-testbahn", "type_name": "Testbahn (Platzhalter)", "manufacturer": None, "build_years": None,
    "reconstruction": {"level": 5, "license_id": "lic-projekt", "rights_holder": None, "permission_reference": None, "meta": VMETA},
    "gauge_mm": v(1000), "length_m": v(27), "width_m": v(2.3), "height_m": v(3.4), "mass_empty_kg": v(32000), "mass_max_kg": v(44000), "rotating_mass_factor": v(1.1),
    "capacity": {"seated": v(60), "standing": v(90)}, "max_speed_kmh": v(70),
    "bodies": [{"id": "a", "length_m": v(9), "mass_share": 0.35}, {"id": "b", "length_m": v(9), "mass_share": 0.3}, {"id": "c", "length_m": v(9), "mass_share": 0.35}],
    "bogies": [{"id": "d1", "body_id": "a", "offset_m": v(2.5), "wheelbase_m": v(1.8), "wheel_diameter_mm": v(650), "powered": True, "load_share": 0.26},
               {"id": "d2", "body_id": "a", "offset_m": v(9), "wheelbase_m": v(1.8), "wheel_diameter_mm": v(650), "powered": False, "load_share": 0.24},
               {"id": "d3", "body_id": "b", "offset_m": v(18), "wheelbase_m": v(1.8), "wheel_diameter_mm": v(650), "powered": False, "load_share": 0.24},
               {"id": "d4", "body_id": "c", "offset_m": v(24.5), "wheelbase_m": v(1.8), "wheel_diameter_mm": v(650), "powered": True, "load_share": 0.26}],
    "joints": [{"id": "g1", "front_body_id": "a", "rear_body_id": "b", "kind": "jacobs", "max_yaw_deg": v(35), "max_pitch_deg": v(4)},
               {"id": "g2", "front_body_id": "b", "rear_body_id": "c", "kind": "jacobs", "max_yaw_deg": v(35), "max_pitch_deg": v(4)}],
    "traction": {"control": "inverter", "power_continuous_kw": v(300), "effort": curve([[0, 45], [25, 45], [40, 27], [55, 19], [70, 15]]), "auxiliary_kw": v(30)},
    "brakes": [{"id": "eb", "kind": "electrodynamic", "effort": curve([[0, 0], [5, 45], [40, 45], [70, 28]]), "response_s": v(0.4), "used_in": ["service", "emergency"]},
               {"id": "rb", "kind": "friction", "effort": curve([[0, 60], [70, 60]]), "response_s": v(0.8), "used_in": ["service", "emergency"]},
               {"id": "mb", "kind": "magnetic_track", "effort": curve([[0, 40], [70, 30]]), "response_s": v(0.2), "used_in": ["emergency"]},
               {"id": "fb", "kind": "spring_applied", "effort": curve([[0, 50], [70, 50]]), "response_s": v(1.0), "used_in": ["parking"]}],
    "resistance": {"a_n": v(1500), "b_n_per_kmh": v(12), "c_n_per_kmh2": v(0.45), "curve_n_m_per_kg": v(4)},
    "pantographs": [{"id": "sa", "offset_m": v(12), "working_height_min_m": v(4.0), "working_height_max_m": v(6.0)}],
    "doors": [{"id": f"t{i}", "body_id": b, "side": "right", "offset_m": v(o), "width_m": v(1.3)} for i, (b, o) in enumerate((("a", 4.5), ("a", 7.5), ("b", 13.5), ("c", 20.0)), 1)],
    "cabs": [{"cab_id": "cb-testbahn-a", "position": "front"}],
    "operation": {"deadman": "lever", "doors": "request", "failures": ["door-jam", "sand-empty", "motor-out"], "meta": VMETA},
    "visual": {"scene": "vehicles/vh-testbahn/model.scn", "body_nodes": {"a": "BodyA", "b": "BodyB", "c": "BodyC"}, "bogie_nodes": {"d1": "BogieD1", "d2": "BogieD2", "d3": "BogieD3", "d4": "BogieD4"}},
    "meta": VMETA,
}


def button(cid, function, order, key, widget="button", zone="right"):
    return {"id": cid, "function": function, "element": "button", "node": f"Desk/{cid}", "motion": {"kind": "slide", "axis": "y", "min": 0, "max": -0.004}, "positions": [],
            "returns_to": 0, "mapping": [[0, 0], [1, 1]], "touch": {"widget": widget, "zone": zone, "order": order}, "keys": {"press": key}, "meta": VMETA}


cab = {
    "format": "tramverse.cab", "format_version": VERSION, "id": "cb-testbahn-a", "vehicle_id": "vh-testbahn", "scene": "vehicles/vh-testbahn/cab.scn",
    "eye": {"position_m": [1.3, 0.0, 2.1], "yaw_limit_deg": 110, "pitch_limit_deg": 45},
    "controls": [
        {"id": "fahrhebel", "function": "drive-brake", "element": "lever", "node": "Desk/fahrhebel", "motion": {"kind": "rotate", "axis": "x", "min": -40, "max": 40},
         "positions": [{"value": -1, "label": "B4"}, {"value": -0.5, "label": "B2"}, {"value": 0, "label": "0"}, {"value": 0.5, "label": "F2"}, {"value": 1, "label": "F4"}],
         "returns_to": None, "mapping": [[-1, -1], [0, 0], [1, 1]], "touch": {"widget": "slider_vertical", "zone": "left", "order": 0}, "keys": {"increase": "W", "decrease": "S"}, "meta": VMETA},
        button("notbremse", "emergency-brake", 1, "Backspace", zone="left"), button("glocke", "bell", 0, "Space", widget="hold_button"),
        button("tuer-frei", "doors-release", 1, "F"), button("tuer-zu", "doors-close", 2, "G"),
        button("blinker-l", "indicator-left", 0, "Q", widget="toggle", zone="bottom"), button("blinker-r", "indicator-right", 1, "E", widget="toggle", zone="bottom"),
        button("weiche-g", "switch-straight", 2, "Up", zone="bottom"), button("weiche-r", "switch-right", 3, "Right", zone="bottom")],
    "instruments": [
        {"id": "tacho", "function": "speed", "element": "needle", "node": "Desk/tacho", "range": [0, 80], "unit": "km/h", "meta": VMETA},
        {"id": "spannung", "function": "line-voltage", "element": "digital", "node": "Desk/spannung", "range": [0, 900], "unit": "V", "meta": VMETA},
        {"id": "tueren", "function": "doors-closed", "element": "lamp", "node": "Desk/tueren", "range": None, "unit": None, "meta": VMETA}],
    "meta": VMETA,
}

# --- Stadt --------------------------------------------------------------------
E0, N0 = ORIGIN["easting_m"], ORIGIN["northing_m"]
chunk_id = lambda x, y: f"ch-{int((E0 + x) // CHUNK)}-{int((N0 + y) // CHUNK)}"
cluster_id = lambda x, y: f"cl-{int((E0 + x) // CLUSTER)}-{int((N0 + y) // CLUSTER)}"
buildings = []
for i in range(24):
    x = 215 + (i % 12) * 88
    south = i >= 12
    y = 60 if south else 235
    w, d, h = 22 + 4 * (i % 3), 12, 8 + 3 * (i % 4)
    buildings.append({"id": f"bd-{i + 1:03d}", "chunk_id": chunk_id(x + w / 2, y + d / 2), "source_object_id": None, "name": None,
                      "footprint": [[x, y], [x + w, y], [x + w, y + d], [x, y + d]], "ground_height_m": 0.0, "lod1": {"height_m": h}, "lod2": None, "meta": META})
used = sorted({chunk_id(x, y) for x in range(0, 1300, 125) for y in (100, 200)} | {b["chunk_id"] for b in buildings})
blocks = {c: [b for b in buildings if b["chunk_id"] == c] for c in used}
tri = lambda bs: sum(2 * len(b["footprint"]) + len(b["footprint"]) - 2 for b in bs)
chunks = []
for c in used:
    assets = [{"kind": "terrain", "lod": lod, "path": f"chunks/{c}/terrain.res", "triangles": 2, "surfaces": 1, "texture_bytes": 0, "metas": [META]} for lod in (0, 1, 2)]
    if blocks[c]:
        assets += [{"kind": "buildings", "lod": lod, "path": f"chunks/{c}/blocks.res", "triangles": tri(blocks[c]), "surfaces": 1, "texture_bytes": 0, "metas": [META]} for lod in (0, 1, 2)]
        assets.append({"kind": "occluder", "lod": 0, "path": f"chunks/{c}/occluder.res", "triangles": tri(blocks[c]), "surfaces": 0, "texture_bytes": 0, "metas": [META]})
    chunks.append({"id": c, "height_min_m": 0.0, "height_max_m": max([2.0] + [b["lod1"]["height_m"] for b in blocks[c]]), "assets": assets, "instances": []})
masts = {}
for x in range(230, 600, 30):
    masts.setdefault(chunk_id(x, 128.5), []).append((x, 128.5))
for c in chunks:
    if c["id"] in masts:
        c["instances"].append({"prototype_id": "pr-mast", "count": len(masts[c["id"]]), "path": f"chunks/{c['id']}/masts.bin", "position_claim": "fictional", "meta": META})
clusters = {}
for c in used:
    cx, cy = (int(v) for v in c[3:].split("-"))
    clusters.setdefault(f"cl-{cx // 4}-{cy // 4}", []).append(c)
corner = lambda c: (int(c[3:].split("-")[0]) * CHUNK - E0, int(c[3:].split("-")[1]) * CHUNK - N0)


def distance(x, y, c):
    cx, cy = corner(c)
    return math.hypot(max(cx - x, 0, x - cx - CHUNK), max(cy - y, 0, y - cy - CHUNK))


visibility = []
for sid, s in SEG.items():
    if s["status"] != "in_service":
        continue
    steps = max(1, round(LEN[sid] / 50))
    for i in range(steps):
        a, b = LEN[sid] * i / steps, LEN[sid] * (i + 1) / steps
        px, py, _, _ = pos(sid, (a + b) / 2)
        seen = [[c, 0 if d <= 150 else 1 if d <= 450 else 2] for c in used if (d := distance(px, py, c)) <= 900]
        visibility.append({"segment_id": sid, "from_m": r(a), "to_m": r(b), "chunks": seen, "clusters": []})
city = {
    **header("city"), "grid": {"chunk_size_m": CHUNK, "cluster_size_m": CLUSTER, "crs": "EPSG:25833"}, "chunks": chunks,
    "clusters": [{"id": k, "chunk_ids": sorted(v), "asset": {"kind": "far", "lod": 3, "path": f"clusters/{k}/far.res", "triangles": sum(tri(blocks[c]) for c in v), "surfaces": 1, "texture_bytes": 0, "metas": [META]}} for k, v in sorted(clusters.items())],
    "prototypes": [{"id": "pr-mast", "kind": "overhead_mast", "path": "prototypes/mast.res", "triangles": 12, "visible_to_m": 300, "meta": META}],
    "buildings": buildings, "visibility": visibility,
}

# --- Straßen ------------------------------------------------------------------
def road(rid, kind, x, y0, y1, crossing, speed):
    """Gerade Nord-Süd-Achse bei x. Der Gleisbereich reicht 1,5 m über die beiden Gleisachsen hinaus."""
    return {"id": rid, "kind": kind, "points": [[x, y0, 0.0], [x, y1, 0.0]], "speed_kmh": speed, "both_ways": True,
            "crossings": [{"crossing_id": crossing, "from_m": Y_S - 1.5 - y0, "to_m": Y_N + 1.5 - y0}], "claim": "fictional", "meta": META}


roads = {**header("roads"), "roads": [
    road("rd-strasse", "car", 350, 70, 205, "cx-strasse", 50), road("rd-nord", "car", 525, 70, 205, "cx-nord", 50),
    road("rd-steg", "foot", 495, 116, 141, "cx-steg", None),
    *({"id": rid, "kind": "car", "points": [[*a, 0.0], [*b, 0.0]], "speed_kmh": 30, "both_ways": True, "crossings": [], "claim": "fictional", "meta": META}
      for rid, a, b in (("rd-quer-w", (350, 205), (440, 205)), ("rd-quer-o", (440, 205), (525, 205)), ("rd-ast", (440, 205), (440, 248)), ("rd-sued", (350, 70), (525, 70))))]}
road_of = {x["id"]: x for x in roads["roads"]}


def junction(name, control, *ends):
    """Jeder Weg führt an seinem Ende in alle anderen des Knotens. control gilt je Weg."""
    for i, (rid, end) in enumerate(ends):
        road_of[rid].setdefault("links", []).extend(
            {"leaves_at": end, "to_road_id": other, "enters_at": there, "junction": f"kn-{name}", "control": control[i]} for other, there in ends if other != rid)


junction("nordwest", ["signals", "signals"], ("rd-strasse", "end"), ("rd-quer-w", "start"))
junction("ast", ["free", "free", "yield"], ("rd-quer-w", "end"), ("rd-quer-o", "start"), ("rd-ast", "start"))
junction("nordost", ["free", "free"], ("rd-quer-o", "end"), ("rd-nord", "end"))
junction("suedwest", ["free", "free"], ("rd-strasse", "start"), ("rd-sued", "start"))
junction("suedost", ["free", "free"], ("rd-nord", "start"), ("rd-sued", "end"))

# --- Herkunft und Paket --------------------------------------------------------
LICENSE = {"id": "lic-projekt", "spdx": None, "name": "Eigene Projektdaten", "url": None, "attribution": "", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed"}
SOURCE = {"id": "src-generator", "kind": "synthetic", "title": "Generator des Testgeländes", "publisher": "Tramverse", "reference": "packages-src/testfeld-synthetic/generate.py",
          "license_id": "lic-projekt", "source_date": "2026-12-25", "retrieved_on": "2026-12-25", "crs": {"horizontal": "EPSG:25833", "vertical": "EPSG:7837"}}


def provenance(meta_id, note):
    return {**header("provenance"), "licenses": [LICENSE], "sources": [SOURCE],
            "metas": [{"id": meta_id, "source_ids": ["src-generator"], "evidence": "assumed", "captured_on": "2026-12-25", "valid_from": "2026-01-01", "valid_to": "open", "quality": 5,
                       "workflow": "accepted", "reviewed_by": "agent-f", "note": note}]}


package = {
    "format": "tramverse.package-source", "format_version": VERSION, "package_id": PKG, "version": "0.1.0", "channel": "dev", "title": "Testfeld (frei erfunden)",
    "city": {"slug": "testfeld", "name": "Testfeld", "country": "DE", "state": None, "fictional": True},
    "epoch": {"slug": "synthetic", "label": "ohne Vorbild", "valid_from": "2026-01-01", "valid_to": "2026-12-31", "reference_date": "2026-06-01", "rulebook_id": "de-bostrab-1987"},
    "spatial": {"crs_horizontal": "EPSG:25833", "crs_vertical": "EPSG:7837", "origin": ORIGIN, "extent": {"min_e": 0, "min_n": 0, "min_h": 0, "max_e": 1500, "max_n": 250, "max_h": 20}},
    "compatibility": {"contract": VERSION, "app_min": "0.1.0", "app_max_exclusive": None, "godot": "4.8"},
}

out = {"package.json": package, "provenance/gelaende.json": provenance(META, "Frei erfunden."), "provenance/fahrzeug.json": provenance(VMETA, "Frei erfundenes Fahrzeug, kein Vorbild."), "track.json": track, "signals.json": signals, "timetable.json": timetable, "city.json": city, "roads.json": roads,
       "vehicles/vh-testbahn.json": vehicle, "cabs/cb-testbahn-a.json": cab}
for name, data in out.items():
    path = HERE / name
    path.parent.mkdir(exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
for c, places in masts.items():
    # Drei Zeilen einer 3x4-Matrix je Mast, relativ zur Kachelecke: x = Ost, y = Höhe, z = -Nord
    ox, oy = corner(c)
    path = HERE / "assets" / "chunks" / c / "masts.bin"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"".join(struct.pack("<12f", 1, 0, 0, x - ox, 0, 1, 0, 3.5, 0, 0, 1, -(y - oy)) for x, y in places))
print(f"{len(nodes)} Knoten, {len(segments)} Segmente, {sum(LEN.values()):.1f} m Gleis, {len(chunks)} Kacheln, {len(buildings)} Gebäude")
