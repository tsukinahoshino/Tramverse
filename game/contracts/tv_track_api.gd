@abstract
class_name TvTrackApi
extends RefCounted
## Gleisnetz eines Pakets, nach dem Laden unveränderlich. Lieferant: Agent C.

## Spalten je Stelle in sample(): Ost, Nord, Höhe, Azimut in Grad, Neigung in Promille, Krümmung in 1/m (links positiv), Überhöhung in mm.
const SAMPLE_STRIDE := 7

@abstract func setup(city: TvCityPackage) -> Error
@abstract func segment_count() -> int
## -1, wenn es das Segment nicht gibt.
@abstract func segment_index(id: StringName) -> int
@abstract func segment_id(index: int) -> StringName
@abstract func segment_length_m(index: int) -> float
## Viele Stellen auf einmal. positions enthält abwechselnd Segmentindex und Meter.
@abstract func sample(positions: PackedFloat64Array) -> PackedFloat64Array
## Bewegt eine Position in Blickrichtung. switch_sides: Weichenkennung -> left, straight oder right. Am Netzende bleibt sie stehen.
@abstract func advance(from: TvTrackPosition, distance_m: float, switch_sides: Dictionary[StringName, StringName]) -> TvTrackPosition
@abstract func speed_limit_kmh(at: TvTrackPosition) -> float
## Alles, was in Blickrichtung auf dem Weg liegt, den die Weichenlagen vorgeben: Halteplätze, Weichen, Tempowechsel, Netzende. Nächstes zuerst.
@abstract func objects_ahead(from: TvTrackPosition, distance_m: float, switch_sides: Dictionary[StringName, StringName]) -> Array[TvTrackObject]
