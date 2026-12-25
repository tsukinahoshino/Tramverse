extends TvSignalApi
## Weichenlagen, Belegung und unsichtbare Sicherung eingleisiger Abschnitte.
##
## Signale zeigen bis Phase 3 ihren Grundbegriff, Steuerungen laufen noch nicht. Solange das so ist, sichert may_enter() allein.

## So nah an der Weichenspitze lässt sich eine Weiche nicht mehr stellen. Annahme für den Sperrkreis.
const LOCK_M := 3.0

var _track: TvTrackApi
var _aspects: Dictionary[StringName, String] = {}
var _effects := {}
var _signals_on := {}
var _sides: Dictionary[StringName, StringName] = {}
## Weiche -> {tip: [Segment, am Ende?], legs: {Seite: [Segment, am Ende?]}, drive, locked, default}.
var _switches := {}
## Segmentende (Index * 2 + 1 am Ende) -> Weichen, die dort liegen.
var _by_end := {}
var _damaged := {}
var _occupied: Dictionary[StringName, PackedFloat64Array] = {}
## Kurs -> {Weiche: Seite}, über die das Fahrzeug gerade steht.
var _standing_on := {}
var _sections := {}


func setup(city: TvCityPackage, track: TvTrackApi) -> Error:
	_track = track
	for row in city.rows("SELECT id, tip_segment, tip_end, drive, locked, default_side FROM switch ORDER BY id"):
		var id := StringName(row.id)
		var legs := {}
		for leg in city.rows("SELECT side, segment_id, segment_end FROM switch_branch WHERE switch_id = ? ORDER BY CASE side WHEN 'left' THEN 0 WHEN 'straight' THEN 1 ELSE 2 END", [row.id]):
			legs[StringName(leg.side)] = _end(leg.segment_id, leg.segment_end)
		var tip := _end(row.tip_segment, row.tip_end)
		_switches[id] = {"tip": tip, "legs": legs, "drive": row.drive, "locked": row.locked == 1, "default": StringName(row.default_side) if row.default_side != null else &""}
		for end: int in [tip] + legs.values():
			_by_end[end] = id
		# Ohne bekannte Grundstellung liegt die Weiche geradeaus.
		var start: StringName = _switches[id].default
		_sides[id] = start if legs.has(start) else &"straight" if legs.has(&"straight") else legs.keys()[0]
	for row in city.rows("SELECT signal_id, head_id, code FROM signal_aspect WHERE is_initial = 1"):
		_aspects[StringName("%s/%s" % [row.signal_id, row.head_id])] = row.code
	for row in city.rows("SELECT code, effect FROM signal_type"):
		_effects[row.code] = row.effect
	for row in city.rows("SELECT id, segment_id, at_m, applies_to, value_kmh, position_claim FROM signal"):
		_signals_on.get_or_add(track.segment_index(row.segment_id), []).append(row)
	for row in city.rows("SELECT section_id, segment_id FROM single_track_segment"):
		_sections.get_or_add(StringName(row.section_id), PackedInt32Array()).append(track.segment_index(row.segment_id))
	return OK


func _end(segment: String, end: String) -> int:
	return _track.segment_index(segment) * 2 + (1 if end == "end" else 0)


func tick(_delta_s: float) -> void:
	pass


func aspects() -> Dictionary[StringName, String]:
	return _aspects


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
				for key in _aspects:
					if String(key).begins_with(row.id + "/"):
						view.aspects.append(_aspects[key])
						view.effects.append(_effects.get(_aspects[key], ""))
				out.append(view)
		var room := _track.segment_length_m(at.segment) - at.offset_m if at.facing_forward else at.offset_m
		var next := _track.advance(at, room + 1e-6, _sides)
		if next.segment == at.segment:
			break
		passed += room
		at = next
	out.sort_custom(func(a: TvSignalView, b: TvSignalView) -> bool: return a.distance_m < b.distance_m)
	return out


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


func request_switch(switch_id: StringName, side: StringName, _course_id: StringName) -> bool:
	var view := switch_view(switch_id)
	if view == null or not view.settable or not view.sides.has(side):
		return false
	_set_side(switch_id, side)
	return true


## Eine neue Lage steht in einem neuen Dictionary, damit frühere Snapshots gültig bleiben.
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


func report_vehicle(course_id: StringName, _front: TvTrackPosition, occupied: PackedFloat64Array) -> void:
	_occupied[course_id] = occupied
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
		if not on.has(id) and _switches[id].drive == "spring" and _switches[id].default != &"":
			_set_side(id, _switches[id].default)      # Rückfallweiche
	_standing_on[course_id] = on


## Auffahren: Die Räder drücken die Zungen in die andere Lage. War die Weiche verschlossen, ist sie danach beschädigt.
func _trail(switch_id: StringName, side: StringName, course_id: StringName) -> void:
	var forced: bool = _switches[switch_id].locked
	if forced:
		_damaged[switch_id] = true
	_set_side(switch_id, side)
	switch_trailed.emit(switch_id, side, course_id, forced)


func may_enter(section_id: StringName, course_id: StringName) -> bool:
	for course in _occupied:
		if course != course_id:
			var spans := _occupied[course]
			for i in range(0, spans.size(), 3):
				if _sections.get(section_id, PackedInt32Array()).has(int(spans[i])):
					return false
	return true


func save_state() -> Dictionary:
	return {"sides": _sides.duplicate(), "damaged": _damaged.keys()}


func load_state(state: Dictionary) -> Error:
	var sides: Dictionary[StringName, StringName] = {}
	for id: String in state.sides:
		if not _switches.has(StringName(id)):
			return ERR_INVALID_DATA
		sides[StringName(id)] = StringName(state.sides[id])
	_sides = sides
	_damaged = {}
	for id: String in state.damaged:
		_damaged[StringName(id)] = true
	_occupied.clear()
	_standing_on.clear()
	return OK
