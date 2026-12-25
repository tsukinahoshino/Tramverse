extends TvTrackApi
## Platzhalter: ein gerades Gleis von 1000 m nach Osten.

const LENGTH_M := 1000.0


func setup(_city: TvCityPackage) -> Error:
	return OK


func segment_count() -> int:
	return 1


func segment_index(id: StringName) -> int:
	return 0 if id == &"sg-stub" else -1


func segment_id(_index: int) -> StringName:
	return &"sg-stub"


func segment_length_m(_index: int) -> float:
	return LENGTH_M


func sample(positions: PackedFloat64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	@warning_ignore("integer_division")
	var count := positions.size() / 2
	out.resize(count * SAMPLE_STRIDE)
	for i in count:
		out[i * SAMPLE_STRIDE] = positions[i * 2 + 1]
		out[i * SAMPLE_STRIDE + 3] = 90.0
	return out


func advance(from: TvTrackPosition, distance_m: float, _switch_sides: Dictionary[StringName, StringName]) -> TvTrackPosition:
	var step := distance_m if from.facing_forward else -distance_m
	return TvTrackPosition.new(from.segment, clampf(from.offset_m + step, 0.0, LENGTH_M), from.facing_forward)


func speed_limit_kmh(_at: TvTrackPosition) -> float:
	return 40.0


func objects_ahead(from: TvTrackPosition, distance_m: float, _switch_sides: Dictionary[StringName, StringName]) -> Array[TvTrackObject]:
	var rest := LENGTH_M - from.offset_m if from.facing_forward else from.offset_m
	return [TvTrackObject.new(&"end", &"", rest)] if rest <= distance_m else []
