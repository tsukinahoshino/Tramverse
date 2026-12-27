"""Was der Import für ganze Netze braucht: Streifen am Gleis, Gleishöhe, Dreiwegeweiche, Gegenhalt, Tempozonen. Alles erfunden."""
import copy
import math

import pytest

from test_geoimport import HALT, errors, fx, geo, imported, run_plan  # noqa: F401
from tramverse.geoimport import corridor, grades, timetable
from tramverse.geoimport.common import Report
from tramverse.geoimport.tracks import single_track_groups


def test_corridor_takes_cells_near_the_track():
    assert corridor.cells([(125, 125)], 100) == {(0, 0)}
    assert corridor.cells([(240, 125)], 20) == {(0, 0), (1, 0)}
    assert (1, 1) not in corridor.cells([(240, 240)], 12)      # die Ecke liegt 14 m weg
    parts = corridor.clip([(-100.0, 10.0), (600.0, 10.0)], {(0, 0), (2, 0)}, (0.0, 0.0))
    assert [[tuple(round(v, 6) for v in p) for p in part] for part in parts] == [[(0, 10), (250, 10)], [(500, 10), (600, 10)]]


def test_stops_in_the_same_minute_are_spread():
    assert timetable.spread([60, 60, 60, 120, 180, 180]) == [60, 80, 100, 120, 180, 210]


def test_long_hop_gets_its_share_of_the_minute():
    assert timetable.by_distance([0, 30, 60], [0, 300, 600], 13.9) == [0, 30, 60]          # passt schon
    assert timetable.by_distance([0, 30, 60], [0, 440, 600], 13.9) == [0, 44, 60]
    assert timetable.by_distance([0, 30, 180], [0, 440, 600], 13.9)[0] == 0


def test_course_ends_where_the_car_cannot_turn():
    trips = [{"id": "a", "first": "X", "last": "Y", "start": 0, "end": 600, "from": "x", "to": "y1"},
             {"id": "b", "first": "Y", "last": "X", "start": 900, "end": 1500, "from": "y2", "to": "x"}]
    assert timetable.courses(trips, ["Y"], 60, 1800) == [["a", "b"]]
    assert timetable.courses(trips, ["Y"], 60, 1800, lambda last, following: last["to"] == following["from"]) == [["a"], ["b"]]


def _line(levels, step=10.0):
    """Drei Segmente hintereinander, levels sind die Höhen alle step Meter."""
    third = (len(levels) - 1) // 3
    track = {"nodes": [{"id": f"n{i}", "position": [i * third * step, 0.0, levels[i * third]]} for i in range(4)], "segments": []}
    for i in range(3):
        part = levels[i * third:(i + 1) * third + 1]
        slopes = [(b - a) / step * 1000 for a, b in zip(part, part[1:])]
        track["segments"].append({"id": f"s{i}", "from_node": f"n{i}", "to_node": f"n{i + 1}",
                                  "gradient": [{"from_m": k * step, "to_m": (k + 1) * step, "start_permille": g, "end_permille": g} for k, g in enumerate(slopes)]})
    return track


def _profile(track):
    height, out = {n["id"]: n["position"][2] for n in track["nodes"]}, []
    for s in track["segments"]:
        length = s["gradient"][-1]["to_m"]
        assert height[s["from_node"]] + geo.height_change(s["gradient"], length) == pytest.approx(height[s["to_node"]], abs=1e-3)
        out += [height[s["from_node"]] + geo.height_change(s["gradient"], p["from_m"]) for p in s["gradient"]]
    return out + [height[track["segments"][-1]["to_node"]]]


def _where(track):
    start = {n["id"]: n["position"][0] for n in track["nodes"]}
    first = {s["id"]: start[s["from_node"]] for s in track["segments"]}
    return lambda sid, metre: (first[sid] + metre, 0.0)


def test_drivable_heights_stay_untouched():
    track = _line([0.0, 0.5, 1.0, 1.4, 1.2, 1.0, 0.9])
    before = copy.deepcopy(track)
    grades.level(track, {"s1"}, [], _where(track), Report())
    assert track == before


def test_underpass_ignores_the_embankment():
    """5 m Damm quer über dem Gleis: darunter läuft es gerade durch."""
    track = _line([0.0] * 10 + [2.0, 5.0, 5.0, 5.0, 2.0] + [0.0] * 10)
    grades.level(track, set(), [(80.0, -5.0, 160.0, 5.0)], _where(track), Report())
    assert max(abs(h) for h in _profile(track)) < 0.01


def test_steps_become_ramps():
    """Stufe von 3 m am Brückenende: Die Rampe hält die Grenze, weit weg bleibt die Höhe."""
    track = _line([0.0] * 16 + [3.0] * 15)
    grades.level(track, {"s2"}, [], _where(track), Report())
    slopes = [abs(p["start_permille"]) for s in track["segments"] for p in s["gradient"]]
    assert max(slopes) <= grades.MAX_PERMILLE + 0.05
    profile = _profile(track)
    assert profile[0] == 0.0 and profile[-1] == 3.0


def _angle_plan(angles, stub=200.0):
    """Ein Gleis von Westen, das sich im Punkt 2 in mehrere teilt, mit einem Halt an jedem Ende."""
    nodes = {1: (0, 500, HALT("Zu")), 2: (300, 500)}
    ways = [([1, 2], {"oneway": "yes"})]
    for i, angle in enumerate(angles):
        a = math.radians(angle)
        nodes[10 + i] = (300 + stub * math.cos(a), 500 + stub * math.sin(a), HALT(f"Weg {i}"))
        ways.append(([2, 10 + i], {"oneway": "yes"}))
    return nodes, ways


def test_three_way_switch_becomes_two(imported, tmp_path):  # noqa: F811
    nodes, ways = _angle_plan([12, 0, -14])
    data, report = run_plan(imported, tmp_path, nodes, ways,
                            routes=[{"id": f"w{i}", "label": str(i), "via": ["Zu", f"Weg {i}"]} for i in range(3)])
    switches = data["track"]["switches"]
    assert len(switches) == 2 and len({s["id"] for s in switches}) == 2
    legs = {b["segment_id"] for s in switches for b in s["branches"]}
    assert len([s for s in switches if s["tip"]["segment_id"] in legs]) == 1      # die zweite hängt an der ersten
    assert {p["id"] for p in data["timetable"]["patterns"]} >= {"pt-w0", "pt-w1", "pt-w2"}
    assert [e for e in errors(data) if e.split()[1].startswith("T")] == []


def test_opposite_stop_only_when_named(imported, tmp_path):  # noqa: F811
    nodes = {1: (0, 500), 2: (200, 500, HALT("Berg")), 3: (400, 500, HALT("Tal")), 11: (0, 503.2), 13: (400, 503.2, HALT("Tal"))}
    ways = [([1, 2, 3], {"oneway": "yes"}), ([13, 11], {"oneway": "yes"})]
    count = {}
    for wanted in ([], ["Berg"]):
        folder = tmp_path / str(len(wanted))
        folder.mkdir()
        data, _ = run_plan(imported, folder, nodes, ways, opposite_stops=wanted)
        berg = next(s["id"] for s in data["track"]["stops"] if s["name"] == "Berg")
        mine = [p for p in data["track"]["platforms"] if p["stop_id"] == berg]
        count[len(wanted)] = len(mine)
    assert count == {0: 1, 1: 2}
    assert len({p["stop_point"]["segment_id"] for p in mine}) == 2


def test_double_point_and_area_do_not_break_the_track(imported, tmp_path):  # noqa: F811
    """Zwei Punkte an derselben Stelle, eine Gleisfläche und getrennte Punkte zum Ein- und Aussteigen."""
    nodes = {1: (0, 500, HALT("A")), 2: (200, 500, {"railway": "signal"}), 3: (200.02, 500), 4: (400, 500, HALT("B")),
             5: (0, 600, HALT("B (Einstieg)")), 6: (200, 600, HALT("C")), 21: (50, 700), 22: (70, 700), 23: (60, 715)}
    ways = [([1, 2, 3, 4], {"oneway": "yes"}), ([5, 6], {"oneway": "yes"}), ([21, 22, 23, 21], {"landuse": "railway"})]
    data, report = run_plan(imported, tmp_path, nodes, ways, routes=[{"id": "ab", "label": "ab", "via": ["A", "B"]}, {"id": "bc", "label": "bc", "via": ["B", "C"]}])
    assert {"pt-ab", "pt-bc"} <= {p["id"] for p in data["timetable"]["patterns"]}
    assert {s["name"] for s in data["track"]["stops"]} == {"A", "B", "C"}
    assert any("Fläche statt Gleis" in note for note in report.notes)


def test_speed_zone(imported, tmp_path):  # noqa: F811
    west, south = fx.TO_WGS.transform(fx.E0 - 50, fx.N0 + 400)
    east, north = fx.TO_WGS.transform(fx.E0 + 250, fx.N0 + 600)
    nodes = {1: (0, 500, HALT("A")), 2: (240, 500, HALT("B")), 3: (260, 500), 4: (600, 500, HALT("C")), 5: (600, 560, HALT("D"))}
    data, _ = run_plan(imported, tmp_path, nodes, [([1, 2], {"oneway": "yes"}), ([3, 4], {"oneway": "yes"})], default_speed_kmh=50,
                       speed_zones=[{"bbox": [west, south, east, north], "speed_kmh": 30, "note": "Test"}])
    assert {max(p["limit_kmh"] for p in s["speed"]) for s in data["track"]["segments"]} == {30, 50}


def test_line_continues_through_the_turning_loop(imported, tmp_path):  # noqa: F811
    """Zwei Gleise enden in einer Schleife mit Überholgleis. Ohne Richtungsangaben muss der Weg hinein und wieder hinaus führen."""
    nodes = {1: (0, 500, HALT("Hin")), 2: (200, 500), 3: (400, 500), 4: (0, 503.2, HALT("Her")), 5: (200, 503.2), 6: (400, 503.2)}
    ring = []
    for k in range(9):
        a = math.radians(-120 + 30 * k)
        nodes[20 + k] = (462 + 30 * math.cos(a), 501.6 + 30 * math.sin(a), *([HALT("Schleife")] if k == 4 else []))
        ring.append(20 + k)
    ways = [([1, 2, 3, *ring, 6, 5, 4], {})]
    data, _ = run_plan(imported, tmp_path, nodes, ways, routes=[{"id": "hin", "label": "hin", "via": ["Hin", "Schleife"]}, {"id": "her", "label": "her", "via": ["Schleife", "Her"]}])
    assert {p["id"] for p in data["timetable"]["patterns"]} >= {"pt-hin", "pt-her"}


def _track(name, a, b, direction="both"):
    return {"id": "sg-" + name, "from_node": a, "to_node": b, "status": "in_service", "direction": direction}


def test_single_track_without_loop_is_one_section():
    groups = single_track_groups([_track("zu", "z", "a", "forward"), _track("eins", "a", "m"), _track("zwei", "b", "m"), _track("ab", "b", "w", "forward")])
    assert groups == [(["sg-eins", "sg-zwei"], ["a", "b"])]


def test_passing_loop_separates_sections():
    groups = single_track_groups([_track("eins", "a", "m"), _track("hin", "m", "n", "forward"), _track("her", "n", "m", "forward"), _track("zwei", "n", "b")])
    assert [g[0] for g in groups] == [["sg-eins"], ["sg-zwei"]]


def test_switch_begins_a_new_section():
    groups = single_track_groups([_track("a", "x", "y"), _track("b", "y", "z"), _track("c", "z", "x"), _track("weg", "x", "ende"), _track("zu", "q", "y", "forward")])
    assert sorted(sorted(g[0]) for g in groups) == [["sg-a"], ["sg-b", "sg-c"], ["sg-weg"]] and all(len(g[1]) == 2 for g in groups)
