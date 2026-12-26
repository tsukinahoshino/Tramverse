extends RefCounted
## Wirkung der Störungen eines Fahrzeugs auf die Technik. Welche es gibt, steht in TvFault.CATALOG, alle Werte hier sind Spielregel.

const WEAK_BRAKE := 0.4
const WEAK_BATTERY_V := 20.0
## So lange hält eine schwache Batterie ohne Stromabnehmer.
const WEAK_BATTERY_S := 75.0
## Aussetzer am Fahrdraht: alle so viele Meter für so viele Sekunden, nur in Fahrt.
const GAP_EVERY_M := 130.0
const GAP_S := 0.35

var list: Array[TvFault] = []


func apply(p_list: Array[TvFault], doors: RefCounted) -> void:
	list = p_list
	for i in doors.opening.size():
		doors.jammed[i] = int(has(&"door-jam", i))
		doors.blind[i] = int(has(&"door-sensor", i))
		doors.lock_out(i, list.any(func(f: TvFault) -> bool: return f.bypassed and f.part == i and (f.id == &"door-jam" or f.id == &"door-sensor")))


## Wirkt die Störung? part -2: an irgendeinem Teil. Überbrückte Störungen zählen nur, wo das Bauteil danach fehlt.
func has(id: StringName, part := -2) -> bool:
	for fault in list:
		if fault.id == id and (part == -2 or fault.part == part) and (not fault.bypassed or id == &"motor-out"):
			return true
	return false


func brake_factor() -> float:
	return WEAK_BRAKE if has(&"brake-weak") else 1.0


## Hat der Stromabnehmer Kontakt?
func contact(travelled_m: float, speed_mps: float) -> bool:
	return not has(&"pantograph-worn") or absf(speed_mps) < 3.0 or fposmod(travelled_m, GAP_EVERY_M) > absf(speed_mps) * GAP_S
