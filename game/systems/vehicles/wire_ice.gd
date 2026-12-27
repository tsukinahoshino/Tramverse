extends RefCounted
## Eis am Fahrdraht bei Frost. Es liegt streckenweise unterschiedlich dick, jede Bahn schabt etwas ab, eine Bahn mit warmer Enteisung
## macht den Draht für einige Zeit frei. Verteilung, Zeiten und Wirkung sind Spielregel, gemessene Werte liegen nicht vor.

const CELL_M := 22.0
## Anteil, den das Schleifstück einer Bahn ohne Enteisung übrig lässt.
const SCRAPED := 0.6
## Nach dem Enteisen bleibt der Draht so lange frei, danach wächst das Eis so lange wieder an.
const FREE_S := 900.0
const GROW_S := 900.0

var on := false
var _seconds := 0.0
## [Segment, Abschnitt] -> [Rest des Eises 0 bis 1, Zeitpunkt]
var _worn := {}


func tick(delta: float) -> void:
	_seconds += delta


func clear() -> void:
	_worn.clear()


## Eisdicke von 0 bis 1 an einer Stelle.
func at(segment: int, metre: float) -> float:
	if not on:
		return 0.0
	var cell := floori(metre / CELL_M)
	var natural := smoothstep(0.42, 0.85, lerpf(_noise(segment, cell), _noise(segment, cell + 1), smoothstep(0.0, 1.0, metre / CELL_M - cell)))
	var worn: Array = _worn.get(Vector2i(segment, cell), [1.0, 0.0])
	return natural * lerpf(worn[0], 1.0, clampf((_seconds - worn[1] - FREE_S) / GROW_S, 0.0, 1.0))


## Eine Bahn verlässt den Abschnitt before. warm: Ihre Enteisung wirkt.
func leave(before: Vector2i, warm: bool) -> void:
	if on:
		var rest: float = _worn[before][0] if _worn.has(before) and _seconds - _worn[before][1] < FREE_S else 1.0
		_worn[before] = [0.0 if warm else rest * SCRAPED, _seconds]


static func cell(segment: int, metre: float) -> Vector2i:
	return Vector2i(segment, floori(metre / CELL_M))


static func _noise(segment: int, number: int) -> float:
	return (hash(Vector2i(segment, number)) & 0xffff) / 65535.0


func save() -> Dictionary:
	var rows := []
	for key: Vector2i in _worn:
		rows.append([key.x, key.y, _worn[key][0], _worn[key][1]])
	return {"on": on, "seconds": _seconds, "worn": rows}


func restore(state: Dictionary) -> void:
	on = state.get("on", false)
	_seconds = state.get("seconds", 0.0)
	_worn.clear()
	for row: Array in state.get("worn", []):
		_worn[Vector2i(int(row[0]), int(row[1]))] = [float(row[2]), float(row[3])]
