extends RefCounted
## Dreiwegeweichen: zwei Weichen dicht hintereinander, die das Pult als eine mit drei Wegen zeigt und zusammen stellt.
## Einzeln ginge es nicht: Hinter der ersten ist die zweite schon besetzt.

## So kurz ist das Gleis zwischen den beiden Weichen höchstens.
const REACH_M := 5.0
const ORDER: Array[StringName] = [&"left", &"straight", &"right"]

## Erste Weiche -> {Weg: [Seite der ersten, zweite Weiche oder leer, Seite der zweiten]}.
var ways: Dictionary[StringName, Dictionary] = {}


## rows: id, tip_segment, side, segment_id je Schenkel.
func setup(rows: Array, track: TvTrackApi) -> void:
	ways.clear()
	var tips := {}
	var legs := {}
	for row: Dictionary in rows:
		tips[row.tip_segment] = StringName(row.id)
		legs.get_or_add(StringName(row.id), {})[StringName(row.side)] = row.segment_id
	for first: StringName in legs:
		for side: StringName in legs[first]:
			var leg: String = legs[first][side]
			var second: StringName = tips.get(leg, &"")
			if second == &"" or second == first or track.segment_length_m(track.segment_index(leg)) > REACH_M:
				continue
			var out := {}
			for near in ORDER:
				if not legs[first].has(near):
					continue
				if near != side:
					out[ORDER[out.size()]] = [near, &"", &""]
					continue
				for far in ORDER:
					if legs[second].has(far):
						out[ORDER[out.size()]] = [near, second, far]
			ways[first] = out


## Fasst die Ansicht der ersten Weiche mit der zweiten zusammen. wanted: Weiche -> Seite nach dem Fahrweg.
func merge(view: TvSwitchView, signals: TvSignalApi, wanted: Dictionary[StringName, StringName]) -> void:
	if not ways.has(view.switch_id):
		return
	var near := view.side
	view.side = &""
	view.wanted = &""
	view.sides.clear()
	for way: StringName in ways[view.switch_id]:
		var plan: Array = ways[view.switch_id][way]
		view.sides.append(way)
		var second := signals.switch_view(plan[1]) if plan[1] != &"" else null
		if second != null and view.reason == &"":
			view.reason = second.reason
		if near == plan[0] and (second == null or second.side == plan[2]):
			view.side = way
		if wanted.get(view.switch_id, &"") == plan[0] and (second == null or wanted.get(plan[1], &"") == plan[2]):
			view.wanted = way
	view.settable = view.reason == &""


func request(switch_id: StringName, way: StringName, signals: TvSignalApi, course: StringName) -> bool:
	if not ways.has(switch_id):
		return signals.request_switch(switch_id, way, course)
	var plan: Array = ways[switch_id].get(way, [])
	if plan.is_empty() or plan[1] != &"" and not signals.request_switch(plan[1], plan[2], course):
		return false
	return signals.request_switch(switch_id, plan[0], course)
