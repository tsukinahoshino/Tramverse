extends TvSignalApi
## Signale und Sicherung: Weichenlagen mit Auffahren und Rückfallweichen, Reservierung von Weichen, Gleiskreuzungen und
## eingleisigen Abschnitten, Ampeltakt und Vorrang an Kreuzungen, Weichen- und Abfahrtsignale.
##
## Die Sicherung wirkt auch ohne sichtbare Signale. Ein Signal zeigt nur an, was hier entschieden wird.

## So nah an der Weichenspitze lässt sich eine Weiche nicht mehr stellen. Annahme für den Sperrkreis.
const LOCK_M := 3.0
## Zwei Wagen kommen erst aneinander vorbei, wenn die Gleisachsen so weit auseinander liegen. Annahme zu 2,30 bis 2,65 m Wagenbreite.
const CLEARANCE_M := 2.8
const MAX_FOUL_M := 40.0

const PROCEED := ["proceed", "proceed_straight", "proceed_right", "proceed_left", "proceed_limited"]
const STOP := ["stop"]
## Köpfe mit eigenem Leuchtfeld neben dem Fahrsignal: Kopf -> Schlüssel aus Junctions.lamps(). Was darin leuchtet, sagen die Daten.
const LAMPS := {"anforderung": "request", "abfertigung": "doors"}

const SingleTrack := preload("res://systems/signals/single_track.gd")
const Junctions := preload("res://systems/signals/junctions.gd")

var _track: TvTrackApi
## Segmentindex -> [from_node, to_node].
var _nodes := {}
## "Signal/Kopf" -> Begriff. Eine neue Lage steht in einem neuen Dictionary, damit frühere Snapshots gültig bleiben.
var _aspects: Dictionary[StringName, String] = {}
var _initial := {}
var _effects := {}
## Signal -> {Kopf: Begriffe}.
var _heads := {}
var _signals_on := {}
## Signal -> Art seiner Steuerung.
var _controlled_by := {}
var _sides: Dictionary[StringName, StringName] = {}
## Weiche -> {tip: Ende, legs: {Seite: Ende}, drive, locked, default}. Ende: Segmentindex * 2, am to_node plus 1.
var _switches := {}
var _by_end := {}
var _damaged := {}
var _occupied: Dictionary[StringName, PackedFloat64Array] = {}
## Kurs -> {Weiche: Seite}, über die das Fahrzeug gerade steht.
var _standing_on := {}
## Element -> {kind, intervals: [[Segment, von, bis]]}
var _elements := {}
## Segment -> [[von, bis, Element]]
var _on_segment := {}
## Weiche oder Kreuzung -> Kurs.
var _holder := {}
## Kurs -> {Weiche oder Kreuzung: true, sobald befahren}.
var _claims := {}
var _blocks := SingleTrack.new()
var _junctions := Junctions.new()
## Steuerung -> {kind, target, signals, section, entry_of: {Signal: Knoten}, mode}
var _controllers := {}
## Übergang -> Steuerung, die ihn sichert.
var _guarded := {}
## Signal -> [Segment, Meter, gilt vorwärts].
var _signal_at := {}
## Segment -> Meldepunkte.
var _detectors := {}
## Kurs -> [Segment, Meter] der Spitze im letzten Tick.
var _fronts := {}
## Steuerung -> {course, segment, offset, timer}: laufende Abfertigung.
var _departures := {}
var _road: Dictionary[StringName, StringName] = {}
var _clock := 0.0


func setup(city: TvCityPackage, track: TvTrackApi) -> Error:
	_track = track
	for row in city.rows("SELECT idx, from_node, to_node FROM segment ORDER BY idx"):
		_nodes[row.idx] = [StringName(row.from_node), StringName(row.to_node)]
	_load_switches(city)
	_load_signals(city)
	_load_elements(city)
	_load_controllers(city)
	_update()
	return OK


func _load_switches(city: TvCityPackage) -> void:
	for row in city.rows("SELECT id, tip_segment, tip_end, drive, locked, default_side FROM switch ORDER BY id"):
		var id := StringName(row.id)
		var legs := {}
		for leg in city.rows("SELECT side, segment_id, segment_end FROM switch_branch WHERE switch_id = ? ORDER BY CASE side WHEN 'left' THEN 0 WHEN 'straight' THEN 1 ELSE 2 END", [row.id]):
			legs[StringName(leg.side)] = _end(leg.segment_id, leg.segment_end)
		var tip := _end(row.tip_segment, row.tip_end)
		_switches[id] = {"tip": tip, "legs": legs, "drive": row.drive, "locked": row.locked == 1, "default": StringName(row.default_side) if row.default_side != null else &""}
		for end: int in [tip] + legs.values():
			_by_end[end] = id
		_sides[id] = _start_side(id)


## Ohne bekannte Grundstellung liegt die Weiche geradeaus.
func _start_side(id: StringName) -> StringName:
	var legs: Dictionary = _switches[id].legs
	var start: StringName = _switches[id].default
	return start if legs.has(start) else &"straight" if legs.has(&"straight") else legs.keys()[0]


func _load_signals(city: TvCityPackage) -> void:
	for row in city.rows("SELECT signal_id, head_id, code, is_initial FROM signal_aspect ORDER BY signal_id, head_id, seq"):
		_heads.get_or_add(row.signal_id, {}).get_or_add(row.head_id, PackedStringArray()).append(row.code)
		if row.is_initial == 1:
			var key := StringName("%s/%s" % [row.signal_id, row.head_id])
			_aspects[key] = row.code
			_initial[key] = row.code
	for row in city.rows("SELECT code, effect FROM signal_type"):
		_effects[row.code] = row.effect
	for row in city.rows("SELECT id, segment_id, at_m, applies_to, value_kmh, position_claim, controller_id FROM signal"):
		var segment := _track.segment_index(row.segment_id)
		_signals_on.get_or_add(segment, []).append(row)
		_signal_at[StringName(row.id)] = [segment, row.at_m, row.applies_to == "forward"]


func _load_elements(city: TvCityPackage) -> void:
	for id: StringName in _switches:
		var intervals := []
		var item: Dictionary = _switches[id]
		intervals.append(_from_end(item.tip, LOCK_M))
		for side: StringName in item.legs:
			intervals.append(_from_end(item.legs[side], _fouling(id, side)))
		_add_element(id, &"switch", intervals)
	for row in city.rows("SELECT id FROM crossing WHERE kind = 'tram' ORDER BY id"):
		var intervals := []
		for span in city.rows("SELECT segment_id, from_m, to_m FROM crossing_track WHERE crossing_id = ? ORDER BY seq", [row.id]):
			intervals.append([_track.segment_index(span.segment_id), span.from_m, span.to_m])
		_add_element(StringName(row.id), &"crossing", _crossing_reach(intervals))
	# Straßen und Fußwege gehören keinem Kurs, aber die Ampel muss wissen, wann die Bahn sie räumt.
	for row in city.rows("SELECT id FROM crossing WHERE kind != 'tram' ORDER BY id"):
		var intervals := []
		for span in city.rows("SELECT segment_id, from_m, to_m FROM crossing_track WHERE crossing_id = ? ORDER BY seq", [row.id]):
			intervals.append([_track.segment_index(span.segment_id), span.from_m, span.to_m])
		_add_element(StringName(row.id), &"road", intervals)
	for row in city.rows("SELECT id FROM single_track_section ORDER BY id"):
		var segments := PackedInt32Array()
		var intervals := []
		for part in city.rows("SELECT segment_id FROM single_track_segment WHERE section_id = ?", [row.id]):
			var index := _track.segment_index(part.segment_id)
			segments.append(index)
			intervals.append([index, 0.0, _track.segment_length_m(index)])
		var entries := {}
		for entry in city.rows("SELECT node_id, signal_id FROM single_track_entry WHERE section_id = ? ORDER BY seq", [row.id]):
			entries[StringName(entry.node_id)] = entry.signal_id if entry.signal_id != null else ""
		_blocks.add(StringName(row.id), segments, entries)
		_add_element(StringName(row.id), &"section", intervals)


func _add_element(id: StringName, kind: StringName, intervals: Array) -> void:
	_elements[id] = {"kind": kind, "intervals": intervals}
	for part: Array in intervals:
		_on_segment.get_or_add(part[0], []).append([part[1], part[2], id])


func _from_end(end: int, length: float) -> Array:
	var segment := end >> 1
	var total := _track.segment_length_m(segment)
	length = minf(length, total)
	return [segment, total - length, total] if end & 1 == 1 else [segment, 0.0, length]


## Wie weit vom Weichenknoten ein Zweig die anderen noch berührt.
func _fouling(id: StringName, side: StringName) -> float:
	var legs: Dictionary = _switches[id].legs
	var own: int = legs[side]
	var distance := 1.0
	while distance < MAX_FOUL_M:
		var here := _point(own, distance)
		var clear := true
		for other: StringName in legs:
			if other != side and here.distance_to(_point(legs[other], distance)) < CLEARANCE_M:
				clear = false
		if clear:
			break
		distance += 1.0
	return maxf(distance, LOCK_M)


## Kreuzende Gleise liegen bei flachem Winkel weit vor und hinter der Kreuzung noch zu dicht beieinander. Jeder Abschnitt wächst,
## bis der Abstand zu allen anderen Gleisen der Kreuzung für zwei Wagen reicht, höchstens bis zum Ende seines Segments.
func _crossing_reach(intervals: Array) -> Array:
	var lines: Array[PackedVector2Array] = []
	for part: Array in intervals:
		var places := PackedFloat64Array()
		var total := _track.segment_length_m(part[0])
		var from := maxf(part[1] - MAX_FOUL_M - 5.0, 0.0)
		var steps := ceili((minf(part[2] + MAX_FOUL_M + 5.0, total) - from))
		for i in steps + 1:
			places.append_array([part[0], minf(from + i, total)])
		var row := _track.sample(places)
		var width := row.size() / (steps + 1)
		var line := PackedVector2Array()
		for i in steps + 1:
			line.append(Vector2(row[i * width], row[i * width + 1]))
		lines.append(line)
	var out: Array = []
	for i in intervals.size():
		var part: Array = intervals[i]
		var total := _track.segment_length_m(part[0])
		var reach := [part[1], part[2]]
		for way in 2:
			var step := 1.0 if way == 1 else -1.0
			while absf(reach[way] - part[1 + way]) < MAX_FOUL_M and reach[way] > 0.0 and reach[way] < total:
				var row := _track.sample(PackedFloat64Array([part[0], reach[way]]))
				var here := Vector2(row[0], row[1])
				var clear := true
				for k in lines.size():
					for m in lines[k].size() - 1 if k != i else 0:
						if here.distance_to(Geometry2D.get_closest_point_to_segment(here, lines[k][m], lines[k][m + 1])) < CLEARANCE_M:
							clear = false
							break
				if clear:
					break
				reach[way] = clampf(reach[way] + step, 0.0, total)
		out.append([part[0], reach[0], reach[1]])
	return out


func _point(end: int, distance: float) -> Vector2:
	var segment := end >> 1
	var total := _track.segment_length_m(segment)
	var at := clampf(total - distance if end & 1 == 1 else distance, 0.0, total)
	var row := _track.sample(PackedFloat64Array([segment, at]))
	return Vector2(row[0], row[1])


func _load_controllers(city: TvCityPackage) -> void:
	_junctions.setup(_effects)
	var more := {}
	if not city.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'controller_crossing'").is_empty():
		for row in city.rows("SELECT controller_id, crossing_id FROM controller_crossing ORDER BY controller_id, seq"):
			more.get_or_add(row.controller_id, []).append(StringName(row.crossing_id))
	for row in city.rows("SELECT id, kind, target_id, program FROM controller ORDER BY id"):
		var id := StringName(row.id)
		var signals: Array[StringName] = []
		for item in city.rows("SELECT signal_id FROM controller_signal WHERE controller_id = ? ORDER BY seq", [row.id]):
			signals.append(StringName(item.signal_id))
			_controlled_by[item.signal_id] = StringName(row.kind)
		var program: Dictionary = JSON.parse_string(row.program)
		var c := {"kind": StringName(row.kind), "target": StringName(row.target_id) if row.target_id != null else &"", "signals": signals, "program": program, "entry_of": {}}
		_controllers[id] = c
		match c.kind:
			&"single_track":
				if _blocks.sections.has(c.target):
					var section: SingleTrack.Section = _blocks.sections[c.target]
					section.release_s = program.get("release_delay_s", SingleTrack.RELEASE_S)
					for node: StringName in section.entries:
						if section.entries[node] != "":
							c.entry_of[StringName(section.entries[node])] = node
			&"road_intersection", &"level_crossing":
				var crossings: Array[StringName] = [c.target]
				crossings.append_array(more.get(row.id, []))
				for crossing in crossings:
					_guarded[crossing] = id
				_junctions.add(id, crossings, signals, program)
	var graph := _node_graph()
	for row in city.rows("SELECT d.id, d.segment_id, d.at_m, d.applies_to, d.kind, c.controller_id FROM detector d JOIN controller_detector c ON c.detector_id = d.id ORDER BY d.id"):
		var segment := _track.segment_index(row.segment_id)
		var detector := {"at": row.at_m, "forward": row.applies_to == "forward", "kind": StringName(row.kind), "controller": StringName(row.controller_id), "entry": &""}
		var c: Dictionary = _controllers[detector.controller]
		if c.kind == &"single_track" and detector.kind == &"request" and _blocks.sections.has(c.target):
			detector.entry = _entry_from(graph, segment, detector.forward, _blocks.sections[c.target].segments)
		_detectors.get_or_add(segment, []).append(detector)


## Knoten -> anschließende Segmentenden.
func _node_graph() -> Dictionary:
	var ends := {}
	for index: int in _nodes:
		ends.get_or_add(_nodes[index][0], PackedInt32Array()).append(index * 2)
		ends.get_or_add(_nodes[index][1], PackedInt32Array()).append(index * 2 + 1)
	return ends


## Enden, an denen es von end aus weitergeht: an einer Weiche von der Spitze in alle Zweige, sonst zur Spitze.
func _continue(graph: Dictionary, end: int) -> PackedInt32Array:
	var node: StringName = _nodes[end >> 1][end & 1]
	var out := PackedInt32Array()
	if _by_end.has(end):
		var item: Dictionary = _switches[_by_end[end]]
		if item.tip == end:
			for side: StringName in item.legs:
				out.append(item.legs[side])
		else:
			out.append(item.tip)
		return out
	for other: int in graph[node]:
		if other != end:
			out.append(other)
	return out


## Einfahrtsknoten, den ein Fahrzeug ab dem Meldepunkt zuerst erreicht.
func _entry_from(graph: Dictionary, segment: int, forward: bool, section: PackedInt32Array) -> StringName:
	var queue := [segment * 2 + int(forward)]
	var seen := {}
	while not queue.is_empty() and seen.size() < 64:
		var end: int = queue.pop_front()
		for next in _continue(graph, end):
			if section.has(next >> 1):
				return _nodes[next >> 1][next & 1]
			var leave := next ^ 1
			if not seen.has(leave):
				seen[leave] = true
				queue.append(leave)
	return &""


func _end(segment: String, end: String) -> int:
	return _track.segment_index(segment) * 2 + (1 if end == "end" else 0)


func tick(delta_s: float) -> void:
	_clock += delta_s
	_blocks.tick(delta_s)
	_junctions.tick(delta_s)
	for id: StringName in _departures.keys():
		var state: Dictionary = _departures[id]
		if state.timer >= 0.0:
			state.timer -= delta_s
			if state.timer < 0.0:
				_departures.erase(id)
	_update()


func aspects() -> Dictionary[StringName, String]:
	return _aspects


func road_states() -> Dictionary[StringName, StringName]:
	return _road


## Signalbilder und Querverkehr aus dem Zustand der Sicherung.
func _update() -> void:
	var road: Dictionary[StringName, StringName] = {}
	for id: StringName in _controllers:
		var c: Dictionary = _controllers[id]
		match c.kind:
			&"single_track":
				for signal_id: StringName in c.signals:
					if c.entry_of.has(signal_id):
						_show(signal_id, PROCEED if _blocks.proceed(c.target, c.entry_of[signal_id]) else STOP)
			&"road_intersection", &"level_crossing":
				var state := _junctions.road(id, _clock)
				for crossing: StringName in _junctions.junctions[id].crossings:
					road[crossing] = state
				var phase := _junctions.phase_aspects(id, _clock)
				for key: String in phase:
					var parts := key.split("/")
					for head: String in _heads.get(parts[0], {}):
						if (parts.size() == 1 or parts[1] == head) and _heads[parts[0]][head].has(phase[key]):
							_set_aspect(StringName("%s/%s" % [parts[0], head]), phase[key])
				if phase.is_empty():
					for signal_id: StringName in c.signals:
						var state_of := _junctions.signal_state(id, signal_id)
						var lamp := _junctions.lamps(id, signal_id)
						var way: Array = PROCEED if lamp.turn == &"" else ["proceed_" + String(lamp.turn)] + PROCEED
						_show(signal_id, way if state_of == &"proceed" else ["expect_stop", "stop"] if state_of == &"expect_stop" else STOP)
						# Ein Geber je Richtung: Nur der passende zeigt Fahrt, die anderen Halt.
						if state_of == &"proceed" and lamp.turn != &"":
							_stop_other_ways(signal_id, "proceed_" + String(lamp.turn))
						for head: String in LAMPS:
							for code: String in _heads.get(String(signal_id), {}).get(head, []):
								if code != "dunkel":
									_set_aspect(StringName("%s/%s" % [signal_id, head]), code if lamp[LAMPS[head]] else "dunkel")
			&"switch":
				if _switches.has(c.target):
					var side: StringName = _sides[c.target]
					var fixed: bool = _switches[c.target].locked or _damaged.has(c.target) or _holder.has(c.target) or _is_occupied(c.target)
					var wanted := ["switch_%s_locked" % side, "switch_%s" % side]
					if not fixed:
						wanted.reverse()
					for signal_id: StringName in c.signals:
						_show(signal_id, wanted)
						# Zeigt das Signal nicht jede Lage an, bleibt es sonst dunkel.
						for head: String in _heads.get(String(signal_id), {}):
							var codes: PackedStringArray = _heads[String(signal_id)][head]
							if codes.has("dunkel") and not Array(codes).any(func(code: String) -> bool: return wanted.has(_effects.get(code, ""))):
								_set_aspect(StringName("%s/%s" % [signal_id, head]), "dunkel")
			&"departure":
				for signal_id: StringName in c.signals:
					if _departures.has(id):
						_show(signal_id, ["depart"])
					else:
						for head: String in _heads.get(String(signal_id), {}):
							var key := StringName("%s/%s" % [signal_id, head])
							_set_aspect(key, _initial[key])
	if road != _road:
		_road = road


## Hat ein Signal mehrere Fahrtgeber, zeigen die ohne die gewünschte Richtung Halt, sofern einer sie hat.
func _stop_other_ways(signal_id: StringName, wanted: String) -> void:
	var heads: Dictionary = _heads.get(String(signal_id), {})
	var other: Array[String] = []
	var found := false
	for head: String in heads:
		var effects := Array(heads[head]).map(func(code: String) -> String: return _effects.get(code, ""))
		if effects.has(wanted):
			found = true
		elif effects.has("stop"):
			other.append(head)
	for head in other if found else ([] as Array[String]):
		for code: String in heads[head]:
			if _effects.get(code, "") == "stop":
				_set_aspect(StringName("%s/%s" % [signal_id, head]), code)


## Je Kopf der erste Begriff, dessen Wirkung in wanted zuerst vorkommt. Hat der Kopf keinen, bleibt er.
func _show(signal_id: StringName, wanted: Array) -> void:
	var heads: Dictionary = _heads.get(String(signal_id), {})
	for head: String in heads:
		var found := ""
		for effect: String in wanted:
			for code: String in heads[head]:
				if _effects.get(code, "") == effect:
					found = code
					break
			if found != "":
				break
		if found != "":
			_set_aspect(StringName("%s/%s" % [signal_id, head]), found)


func _set_aspect(key: StringName, code: String) -> void:
	if _aspects.get(key) == code:
		return
	_aspects = _aspects.duplicate()
	_aspects[key] = code
	var parts := String(key).split("/")
	aspect_changed.emit(StringName(parts[0]), StringName(parts[1]), code)


func ahead(from: TvTrackPosition, distance_m: float) -> Array[TvSignalView]:
	var out: Array[TvSignalView] = []
	var at := from
	var passed := 0.0
	while passed <= distance_m:
		var way := 1 if at.facing_forward else -1
		for row: Dictionary in _signals_on.get(at.segment, []):
			var gap: float = (row.at_m - at.offset_m) * way
			if gap >= 0.0 and passed + gap <= distance_m and row.applies_to == ("forward" if way > 0 else "backward"):
				var view := TvSignalView.new()
				view.signal_id = row.id
				view.distance_m = passed + gap
				view.value_kmh = row.value_kmh if row.value_kmh != null else 0.0
				view.position_claim = StringName(row.position_claim)
				view.controller_kind = _controlled_by.get(row.id, &"")
				for head: String in _heads.get(row.id, {}):
					var code: String = _aspects[StringName("%s/%s" % [row.id, head])]
					view.aspects.append(code)
					view.effects.append(_effects.get(code, ""))
				# Zeigt ein Geber Fahrt, gilt das Halt der Geber für andere Richtungen diesem Kurs nicht.
				if Array(view.effects).any(func(effect: String) -> bool: return effect.begins_with("proceed")):
					for i in view.effects.size():
						if view.effects[i] == "stop":
							view.effects[i] = "none"
				out.append(view)
		var room := _track.segment_length_m(at.segment) - at.offset_m if at.facing_forward else at.offset_m
		var next := _track.advance(at, room + 1e-6, _sides)
		if next.segment == at.segment:
			break
		passed += room
		at = next
	out.sort_custom(func(a: TvSignalView, b: TvSignalView) -> bool: return a.distance_m < b.distance_m)
	return out


func elements_ahead(from: TvTrackPosition, distance_m: float, sides: Dictionary[StringName, StringName]) -> Array[TvRouteElement]:
	var out: Array[TvRouteElement] = []
	var open := {}
	# Abschnitte, in denen die Spitze schon steht.
	var inside := {}
	for part: Array in _on_segment.get(from.segment, []):
		if _elements[part[2]].kind == &"section":
			inside[part[2]] = true
	var at := from
	var passed := 0.0
	while passed <= distance_m:
		var forward := at.facing_forward
		var room := _track.segment_length_m(at.segment) - at.offset_m if forward else at.offset_m
		var here := {}
		for part: Array in _on_segment.get(at.segment, []):
			var id: StringName = part[2]
			var kind: StringName = _elements[id].kind
			var near: float = part[0] - at.offset_m if forward else at.offset_m - part[1]
			var far: float = part[1] - at.offset_m if forward else at.offset_m - part[0]
			if far < 0.0 or kind == &"road" and not _guarded.has(id):
				continue
			here[id] = true
			if inside.has(id):
				continue
			var item: TvRouteElement = open.get(id)
			if item != null and passed + near <= item.to_m + 1.0:
				item.to_m = maxf(item.to_m, passed + far)
				continue
			item = TvRouteElement.new()
			item.id = id
			item.kind = kind
			if kind == &"road":
				item.announce_m = _controllers[_guarded[id]].program.get("announce_m", 0.0)
			item.from_m = passed + near
			item.to_m = passed + far
			if kind == &"section":
				item.entry = _nodes[at.segment][0 if forward else 1]
			elif kind == &"switch":
				_orient(item, at.segment, forward, sides)
			elif kind == &"road":
				item.entry = _guarded[id]
				item.signalled = not _controllers[_guarded[id]].signals.is_empty()
			open[id] = item
			out.append(item)
		for id: StringName in inside.keys():
			if not here.has(id):
				inside.erase(id)
		var next := _track.advance(at, room + 1e-6, sides)
		if next.segment == at.segment:
			break
		passed += room
		at = next
	out = out.filter(func(item: TvRouteElement) -> bool: return item.from_m <= distance_m)
	out.sort_custom(func(a: TvRouteElement, b: TvRouteElement) -> bool: return a.from_m < b.from_m)
	return out


## Zweig und Richtung einer Weiche, deren Bereich auf dem Segment liegt: voraus durch die Spitze oder einen Zweig,
## oder schon hinter der Spitze im Zweig.
func _orient(item: TvRouteElement, segment: int, forward: bool, sides: Dictionary[StringName, StringName]) -> void:
	var data: Dictionary = _switches[item.id]
	var ahead_end := segment * 2 + int(forward)
	var behind_end := segment * 2 + int(not forward)
	item.side = sides.get(item.id, _sides[item.id])
	if ahead_end == data.tip:
		item.facing = true
		return
	for side: StringName in data.legs:
		if data.legs[side] == ahead_end:
			item.side = side
			return
		if data.legs[side] == behind_end:
			item.side = side
			item.facing = true
			return


func reserve(course_id: StringName, ids: Array[StringName], entries: Dictionary) -> bool:
	var free := true
	for id in ids:
		if not _elements.has(id):
			continue
		if _elements[id].kind == &"road":
			if _guarded.has(id):
				free = _junctions.request(_guarded[id], course_id, &"", id) and free
		elif _elements[id].kind == &"section":
			free = free and _blocks.free_for(id, course_id, entries.get(id, &""))
		else:
			free = free and _holder.get(id, course_id) == course_id
	for id in ids:
		if not _elements.has(id) or _elements[id].kind == &"road":
			continue
		var section: bool = _elements[id].kind == &"section"
		if free and section:
			_blocks.grant(id, course_id, entries.get(id, &""))
		elif free:
			_holder[id] = course_id
			_claims.get_or_add(course_id, {}).get_or_add(id, false)
		elif section:
			_blocks.wait(id, course_id, entries.get(id, &""))
	return free


func release(course_id: StringName, ids: Array[StringName]) -> void:
	var claims: Dictionary = _claims.get(course_id, {})
	var touching := _touching(_occupied.get(course_id, PackedFloat64Array()))
	for id in ids:
		if _signal_at.has(id):
			for controller: StringName in _controllers:
				if _controllers[controller].signals.has(id):
					_junctions.withdraw(controller, course_id, id, &"")
			continue
		if touching.has(id) or not _elements.has(id):
			continue
		if _elements[id].kind == &"road":
			_junctions.withdraw(_guarded.get(id, &""), course_id, &"", id)
			continue
		if _elements[id].kind == &"section":
			_blocks.leave(id, course_id)
		elif _holder.get(id, &"") == course_id:
			_holder.erase(id)
			claims.erase(id)


func holds(course_id: StringName, id: StringName) -> bool:
	if _blocks.sections.has(id):
		return _blocks.sections[id].members.has(course_id)
	if _guarded.has(id):
		return _junctions.tram_open(_guarded[id], course_id)
	return _holder.get(id, &"") == course_id


func holder(course_id: StringName, id: StringName) -> StringName:
	if _blocks.sections.has(id):
		for other: StringName in _blocks.sections[id].members:
			if other != course_id:
				return other
		return &""
	var other: StringName = _holder.get(id, &"")
	return &"" if other == course_id else other


func request_signal(signal_id: StringName, course_id: StringName, turn := &"", doors_open := false) -> void:
	for id: StringName in _controllers:
		var c: Dictionary = _controllers[id]
		if not c.signals.has(signal_id):
			continue
		if c.kind == &"single_track" and c.entry_of.has(signal_id):
			reserve(course_id, [c.target] as Array[StringName], {c.target: c.entry_of[signal_id]})
		elif c.kind == &"road_intersection" or c.kind == &"level_crossing":
			_junctions.request(id, course_id, signal_id, &"", turn, doors_open)


func report_departure(platform_id: StringName, course_id: StringName) -> void:
	var changed := false
	for id: StringName in _controllers:
		var c: Dictionary = _controllers[id]
		if c.kind == &"departure" and c.target == platform_id and not _departures.has(id) and _fronts.has(course_id):
			_departures[id] = {"course": course_id, "segment": _fronts[course_id][0], "offset": _fronts[course_id][1], "timer": -1.0}
			changed = true
	if changed:
		_update()


func switch_sides() -> Dictionary[StringName, StringName]:
	return _sides


func switch_view(switch_id: StringName) -> TvSwitchView:
	if not _switches.has(switch_id):
		return null
	var view := TvSwitchView.new()
	view.switch_id = switch_id
	view.side = _sides[switch_id]
	view.sides.assign(_switches[switch_id].legs.keys())
	view.reason = &"damaged" if _damaged.has(switch_id) else &"locked" if _switches[switch_id].locked else &"occupied" if _is_occupied(switch_id) else &""
	view.settable = view.reason == &""
	return view


func request_switch(switch_id: StringName, side: StringName, course_id: StringName) -> bool:
	var view := switch_view(switch_id)
	if view == null or not view.settable or not view.sides.has(side) or holder(course_id, switch_id) != &"":
		return false
	_set_side(switch_id, side)
	return true


func _set_side(switch_id: StringName, side: StringName) -> void:
	if _sides[switch_id] == side:
		return
	_sides = _sides.duplicate()
	_sides[switch_id] = side
	switch_changed.emit(switch_id, side)


func _is_occupied(switch_id: StringName) -> bool:
	var item: Dictionary = _switches[switch_id]
	var ends: Array = [item.tip] + item.legs.values()
	for spans: PackedFloat64Array in _occupied.values():
		for i in range(0, spans.size(), 3):
			for end: int in ends:
				if end >> 1 == int(spans[i]) and _gap(spans, i, end) < LOCK_M:
					return true
	return false


## Abstand eines belegten Abschnitts vom Segmentende end.
func _gap(spans: PackedFloat64Array, i: int, end: int) -> float:
	return _track.segment_length_m(end >> 1) - spans[i + 2] if end & 1 == 1 else spans[i + 1]


## Elemente, die ein Fahrzeug mit dieser Belegung berührt.
func _touching(occupied: PackedFloat64Array) -> Dictionary:
	var out := {}
	for i in range(0, occupied.size(), 3):
		for part: Array in _on_segment.get(int(occupied[i]), []):
			if occupied[i + 2] > part[0] and occupied[i + 1] < part[1]:
				out[part[2]] = true
	return out


func report_vehicle(course_id: StringName, front: TvTrackPosition, occupied: PackedFloat64Array) -> void:
	if occupied.is_empty():
		_forget(course_id)
		return
	_occupied[course_id] = occupied
	_check_points(course_id, occupied)
	var touching := _touching(occupied)
	var claims: Dictionary = _claims.get_or_add(course_id, {})
	for id: StringName in claims.keys():
		if touching.has(id):
			claims[id] = true
		elif claims[id]:
			claims.erase(id)
			if _holder.get(id, &"") == course_id:
				_holder.erase(id)
	# Wo ein Fahrzeug steht, gehört ihm, solange niemand anders es hat.
	for id: StringName in touching:
		var kind: StringName = _elements[id].kind
		if (kind == &"switch" or kind == &"crossing") and not _holder.has(id):
			_holder[id] = course_id
			claims[id] = true
	_blocks.occupy(course_id, touching)
	var passed := []
	if front != null:
		passed = _pass_detectors(course_id, front)
		_pass_signals(course_id, front)
		_fronts[course_id] = [front.segment, front.offset_m]
		_departed(course_id, front)
	_junctions.occupy(course_id, touching, passed)


## Meldepunkte, an denen die Spitze seit dem letzten Tick vorbeigefahren ist.
func _pass_detectors(course_id: StringName, front: TvTrackPosition) -> Array:
	var released := []
	if not _fronts.has(course_id):
		return released
	var last: Array = _fronts[course_id]
	for detector: Dictionary in _detectors.get(front.segment, []):
		if detector.forward != front.facing_forward:
			continue
		var at: float = detector.at
		var before: float = last[1] if last[0] == front.segment else (-INF if front.facing_forward else INF)
		var crossed := before < at and front.offset_m >= at if front.facing_forward else before > at and front.offset_m <= at
		if not crossed or last[0] != front.segment and absf(front.offset_m - at) > 2.0:
			continue
		var c: Dictionary = _controllers[detector.controller]
		if detector.kind == &"release":
			released.append(detector.controller)
		elif detector.kind == &"request":
			if c.kind == &"single_track" and detector.entry != &"":
				reserve(course_id, [c.target] as Array[StringName], {c.target: detector.entry})
			else:
				_junctions.request(detector.controller, course_id)
	return released


## Signale der Kreuzungen, die der Kurs erwartet hat und an denen seine Spitze jetzt vorbei ist.
func _pass_signals(course_id: StringName, front: TvTrackPosition) -> void:
	var last: Array = _fronts.get(course_id, [-1, 0.0])
	for item: Array in _junctions.awaited(course_id):
		var at: Array = _signal_at[item[1]]
		var behind: bool = front.offset_m > at[1] if at[2] else front.offset_m < at[1]
		if front.segment == at[0] and front.facing_forward == at[2] and behind or front.segment != at[0] and last[0] == at[0]:
			_junctions.pass_signal(item[0], course_id, item[1])


func _departed(course_id: StringName, front: TvTrackPosition) -> void:
	for id: StringName in _departures:
		var state: Dictionary = _departures[id]
		if state.course == course_id and state.timer < 0.0 and (front.segment != state.segment or absf(front.offset_m - state.offset) > 4.0):
			state.timer = _controllers[id].program.get("release_delay_s", 0.0)


func _forget(course_id: StringName) -> void:
	_occupied.erase(course_id)
	_fronts.erase(course_id)
	for id: StringName in _claims.get(course_id, {}):
		if _holder.get(id, &"") == course_id:
			_holder.erase(id)
	_claims.erase(course_id)
	for id: StringName in _standing_on.get(course_id, {}):
		_spring_back(id, course_id)
	_standing_on.erase(course_id)
	_blocks.forget(course_id)
	_junctions.forget(course_id)
	for id: StringName in _departures.keys():
		if _departures[id].course == course_id:
			_departures.erase(id)


## Auffahren und Rückfallweichen.
func _check_points(course_id: StringName, occupied: PackedFloat64Array) -> void:
	var on := {}
	# Zwei aufeinanderfolgende Abschnitte, die sich an einer Weiche treffen: Das Fahrzeug steht darüber.
	for i in range(0, occupied.size() - 3, 3):
		for end: int in [int(occupied[i]) * 2, int(occupied[i]) * 2 + 1]:
			if not _by_end.has(end) or _gap(occupied, i, end) > 1e-3:
				continue
			var id: StringName = _by_end[end]
			for side: StringName in _switches[id].legs:
				var leg: int = _switches[id].legs[side]
				var other := int(occupied[i + 3])
				if leg == end and _switches[id].tip >> 1 == other or _switches[id].tip == end and leg >> 1 == other and _gap(occupied, i + 3, leg) <= 1e-3:
					on[id] = side
	var before: Dictionary = _standing_on.get(course_id, {})
	for id: StringName in on:
		if not before.has(id) and _sides[id] != on[id]:
			_trail(id, on[id], course_id)
	for id: StringName in before:
		if not on.has(id):
			_spring_back(id, course_id)
	_standing_on[course_id] = on


## Rückfallweiche: liegt nach dem Räumen wieder in der Grundstellung.
func _spring_back(id: StringName, course_id: StringName) -> void:
	for other: StringName in _standing_on:
		if other != course_id and _standing_on[other].has(id):
			return
	if _switches[id].drive == "spring" and _switches[id].default != &"":
		_set_side(id, _switches[id].default)


## Die Räder drücken die Zungen in die andere Lage. War die Weiche verschlossen, ist sie danach beschädigt.
func _trail(switch_id: StringName, side: StringName, course_id: StringName) -> void:
	var forced: bool = _switches[switch_id].locked
	if forced:
		_damaged[switch_id] = true
	_set_side(switch_id, side)
	switch_trailed.emit(switch_id, side, course_id, forced)


func may_enter(section_id: StringName, course_id: StringName) -> bool:
	return not _blocks.sections.has(section_id) or _blocks.may_enter(section_id, course_id)


func reset(service_second: float) -> void:
	_clock = service_second
	_occupied.clear()
	_fronts.clear()
	_standing_on.clear()
	_holder.clear()
	_claims.clear()
	_departures.clear()
	_damaged.clear()
	_blocks.reset()
	_junctions.reset()
	for id: StringName in _switches:
		_set_side(id, _start_side(id))
	for key: StringName in _initial:
		_set_aspect(key, _initial[key])
	_update()


func save_state() -> Dictionary:
	return {"sides": _sides.duplicate(), "damaged": _damaged.keys(), "clock": _clock, "holder": _holder.duplicate(), "claims": _claims.duplicate(true),
		"sections": _blocks.save(), "junctions": _junctions.save(), "departures": _departures.duplicate(true)}


func load_state(state: Dictionary) -> Error:
	var sides: Dictionary[StringName, StringName] = {}
	for id: String in state.sides:
		if not _switches.has(StringName(id)):
			return ERR_INVALID_DATA
		sides[StringName(id)] = StringName(state.sides[id])
	reset(state.get("clock", 0.0))
	_sides = sides
	for id: String in state.damaged:
		_damaged[StringName(id)] = true
	for id: String in state.get("holder", {}):
		_holder[StringName(id)] = StringName(state.holder[id])
	for course: String in state.get("claims", {}):
		var claims := {}
		for id: String in state.claims[course]:
			claims[StringName(id)] = bool(state.claims[course][id])
		_claims[StringName(course)] = claims
	for part: Array in [[_blocks, "sections"], [_junctions, "junctions"]]:
		var error: Error = part[0].restore(state.get(part[1], {}))
		if error != OK:
			return error
	for id: String in state.get("departures", {}):
		var saved: Dictionary = state.departures[id]
		_departures[StringName(id)] = {"course": StringName(saved.course), "segment": int(saved.segment), "offset": saved.offset, "timer": saved.timer}
	_update()
	return OK
