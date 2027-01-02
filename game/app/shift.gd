class_name TvShift
extends RefCounted
## Ein Dienst: Fahrten, Wagen, Störungen, Krankmeldungen, Ablösung und Abrechnung. Reine Spiellogik ohne Oberfläche.
##
## Fahrten und Zeiten kommen aus dem Fahrplan des Pakets. Alles andere ist Spielregel: Dienstzuschnitt, Wagenzuteilung, Dauer der
## Arbeiten, Häufigkeit von Störungen und Krankmeldungen. Zwischen zwei Fahrten springt die Uhr zur nächsten Abfahrt, weil das Paket
## nur einen Ausschnitt der Linie enthält.

const LENGTH_NAMES := ["Kurz", "Mittel", "Voll"]
const LENGTH_S := [0, 7200, 28800]
const SHORT_TRIPS := 2
const LEAD_S := 900
## Spielregel: zum Einrichten des IBIS und zum Fahrgastwechsel steht der Wagen am Start bis zu drei Minuten bereit.
const PLATFORM_LEAD_S := 180
## Wendezeit bis zur nächsten eigenen Fahrt und Pause im vollen Dienst.
const TURN_S := 120
const LONGEST_GAP_S := 2700
const BREAK_AFTER_S := 14400
const BREAK_S := 1800
## Dauer der Arbeiten in der Halle.
const INSPECT_S := 45
const FALSE_ALARM_S := 120
const REPAIR_S := {&"door-jam": 480, &"door-sensor": 120, &"sand-empty": 180, &"headlight-out": 240, &"indicator-out": 240, &"bell-out": 300, &"wiper-out": 300,
	&"battery-weak": 420, &"motor-out": 1500, &"brake-weak": 1200, &"flat-wheel": 1500, &"pantograph-worn": 600, &"deadman-out": 600, &"converter-out": 720}
const SWAP_S := 360
## Was ein gespeicherter Dienst enthalten muss, Muster für TvSafeFile.fits(). SAVED_LATER darf in älteren Ständen fehlen.
const SAVED := {"format": 0, "date": "", "line": "", "length": 0, "trouble": 0, "trips": [""], "index": 0, "vehicle": "", "vehicle_name": "", "car": 0,
	"faults": [{"id": "", "part": 0, "bypassed": false}], "damage": 0.0, "reported": {}, "missed": [""], "false_alarms": 0, "repaired": [""], "clock": 0, "hall": false, "sick": 0,
	"cancelled": [""], "relief_late": 0, "extra": "", "extra_state": 0, "reports": [{}], "crashes": 0, "swaps": 0, "broken_down": 0, "handed_over": false, "rng": "", "seed": ""}
const SAVED_LATER := {"wish": "", "real": false, "signed_on": ""}
## Rundgang um den Wagen. Je Stelle [Störung, die hier auffällt, Beobachtung ohne Mangel].
const PLACES: Array = [
	[&"front", "Front", [[&"headlight-out", "Beide Scheinwerfer leuchten."], [&"indicator-out", "Beide Blinker blinken gleichmäßig."], [&"wiper-out", "Das Wischerblatt liegt an, der Arm sitzt fest."]]],
	[&"doors", "Türen", [[&"door-jam", "Alle Türblätter laufen frei und schließen dicht."], [&"door-sensor", "Die Lichtschranken sind sauber."]]],
	[&"running-gear", "Fahrwerke", [[&"brake-weak", "Die Bremsbeläge sind weit über der Marke."], [&"flat-wheel", "Die Laufflächen sind rund und glatt."], [&"sand-empty", "Die Sandkästen sind voll."], [&"motor-out", "Die Fahrmotoren sind trocken und riechen nach nichts."]]],
	[&"roof", "Dach", [[&"pantograph-worn", "Das Schleifstück ist ganz, der Bügel federt."]]],
	[&"interior", "Innenraum", [[&"", "Sitze, Haltestangen und Feuerlöscher sind in Ordnung."], [&"", "Es liegt nichts herum, der Boden ist trocken."]]]]
## Aufrüsten in dieser Reihenfolge: Kennung, Aufgabe, Störung, die den Schritt verhindert.
const STEPS: Array = [
	[&"battery", "Batterie einschalten", &""], [&"voltage", "Batteriespannung prüfen: mindestens 22 V", &"battery-weak"], [&"key", "Fahrerstand einschalten", &""],
	[&"pantograph", "Stromabnehmer heben", &""], [&"ready", "Auf „Bereit“ warten", &"converter-out"], [&"light", "Fahrlicht einschalten", &""], [&"indicators", "Beide Blinker prüfen", &"indicator-out"],
	[&"bell", "Klingel prüfen", &"bell-out"], [&"sand", "Sander prüfen", &"sand-empty"], [&"doors", "Türen freigeben, schließen, Türschleife prüfen", &"door-jam"], [&"reverser", "Fahrtrichtung vorwärts", &""],
	[&"parking", "Feststellbremse lösen", &""], [&"deadman", "Totmann halten und loslassen: erst Ton, dann Bremse", &"deadman-out"], [&"brake", "Bremsprobe: Gefahrbremse und wieder lösen", &""],
	[&"sign", "Linie und Ziel einstellen", &""]]

var date := ""
var line := ""
var length := 0
var trouble := 1
## Fahrten in Reihenfolge und die Nummer der nächsten.
var trip_ids: Array[StringName] = []
var index := 0
var vehicle := &""
var vehicle_name := ""
## Alle Fahrgastwagen, aus denen zugeteilt wird, als [Kennung, Name].
var pool: Array = []
## Gewünschte Bauart aus pool. Leer: Der Zufall teilt zu.
var wish := &""
## Nummer am Wagen. Steht keine im Profil, ist sie eine Spielnummer.
var car_number := 0
## Gewünschte Nummer, 0 für irgendeine.
var wish_number := 0
var real_number := false
var faults: Array[TvFault] = []
var damage := 0.0
## Vom Spieler gemeldete Störungen: Kennung -> gemeldet in der Halle, unterwegs oder bei der Übergabe.
var reported := {}
var missed: Array[StringName] = []
var false_alarms := 0
var repaired: Array[StringName] = []
## Uhr der Schicht in Sekunden des Betriebstags.
var clock := 0
var starts_in_hall := true
var sick := 0
var cancelled: Array[StringName] = []
## Sekunden, um die die Ablösung zu spät kommt, weil dort jemand fehlt.
var relief_late_s := 0
## Zusatzfahrt, um die die Leitstelle bittet, sonst leer. extra_state: 0 offen, 1 zugesagt, 2 abgelehnt.
var extra := &""
var extra_state := 0
## Je Fahrt der Bericht der Simulation, dazu fault, crash und tapped.
var reports: Array[Dictionary] = []
var crashes := 0
var swaps := 0
var broken_down := 0
var handed_over := false
## Kurs, mit dem der jetzige Wagen am IBIS angemeldet ist.
var signed_on := &""
var _rng := RandomNumberGenerator.new()


## Stellt einen Dienst zusammen. trips: Fahrten des Tages nach Abfahrt, from_s: frühester Beginn. false, wenn keine Fahrt passt.
func plan(p_date: String, trips: Array[TvTrip], p_line: String, from_s: int, p_length: int, p_trouble: int, p_pool: Array, seed_value: int, p_wish := &"", p_number := 0) -> bool:
	date = p_date
	line = p_line
	length = clampi(p_length, 0, LENGTH_NAMES.size() - 1)
	trouble = p_trouble
	pool = p_pool
	wish = p_wish
	wish_number = p_number
	_rng.seed = seed_value
	var mine := trips.filter(func(t: TvTrip) -> bool: return t.line == line and t.platform_ids.size() > 1)
	var chain := _chain(mine, from_s)
	if chain.is_empty() or pool.is_empty():
		return false
	trip_ids.assign(chain.map(func(t: TvTrip) -> StringName: return t.trip_id))
	starts_in_hall = _rng.randf() < 0.75
	clock = (chain[0] as TvTrip).start_s - LEAD_S
	_assign()
	_call_in_sick(mine, chain)
	return true


## Kette von Fahrten: nach dem Ende die nächste Abfahrt derselben Linie, am liebsten in Gegenrichtung.
func _chain(trips: Array, from_s: int) -> Array:
	var out: Array = []
	var at := from_s
	var limit: int = LENGTH_S[length]
	var rested := false
	while true:
		var best: TvTrip = null
		for trip: TvTrip in trips:
			if trip.start_s < at or best != null and trip.start_s > best.start_s + 600:
				continue
			if best == null or out.size() > 0 and best.destination == out[-1].destination and trip.destination != best.destination:
				best = trip
		if best == null or not out.is_empty() and best.start_s > out[-1].end_s + (BREAK_S + LONGEST_GAP_S):
			break
		if not out.is_empty() and (length == 0 and out.size() >= SHORT_TRIPS or length > 0 and best.end_s - out[0].start_s > limit):
			break
		out.append(best)
		at = best.end_s + TURN_S
		if not rested and best.end_s - out[0].start_s > BREAK_AFTER_S:
			at += BREAK_S
			rested = true
	return out


## Anderer Wunsch, solange der Dienst noch nicht begonnen hat.
func choose(p_wish: StringName, p_number := 0) -> void:
	wish = p_wish
	wish_number = p_number
	_assign()


## Zufälliger Wagen mit zufälligem Zustand, auf Wunsch aus einer bestimmten Bauart. Ein Ersatz ist dann ein anderer Wagen derselben Bauart.
func _assign(other_than := &"") -> void:
	var from := pool.filter(func(entry: Array) -> bool: return StringName(entry[0]) == wish)
	if from.is_empty():
		from = pool.filter(func(entry: Array) -> bool: return StringName(entry[0]) != other_than and not _special(entry))
	if from.is_empty():
		from = pool.filter(func(entry: Array) -> bool: return not _special(entry))
	if from.is_empty():
		from = pool
	# Jede bekannte Wagennummer ist ein Los. Bauarten ohne Nummern im Profil bekommen vier.
	var lots := []
	for entry: Array in from:
		var numbers: Array = entry[2].get("numbers", []) if entry.size() > 2 else []
		for n in 4 if numbers.is_empty() else numbers.size():
			lots.append([entry, 0 if numbers.is_empty() else numbers[n]])
	if other_than != &"":
		var others := lots.filter(func(row: Array) -> bool: return StringName(row[0][0]) != vehicle or row[1] == 0 or row[1] != car_number)
		if not others.is_empty():
			lots = others
	elif wish_number > 0:
		var wanted := lots.filter(func(row: Array) -> bool: return StringName(row[0][0]) == wish and row[1] == wish_number)
		if not wanted.is_empty():
			lots = wanted
	var lot: Array = lots[_rng.randi_range(0, lots.size() - 1)]
	var pick: Array = lot[0]
	vehicle = StringName(pick[0])
	signed_on = &""
	vehicle_name = pick[1]
	real_number = lot[1] > 0
	car_number = lot[1] if real_number else _rng.randi_range(1, 40)
	damage = 0.0
	reported.clear()
	missed.clear()
	repaired.clear()
	faults = _wear(pick[2] if pick.size() > 2 else {}, [0, 1, 2][trouble], other_than != &"")


## Sonderwagen bekommt nur, wer sie ausdrücklich wählt.
static func _special(entry: Array) -> bool:
	return entry.size() > 2 and entry[2].get("special", false)


## Störungen eines Wagens am Morgen. parts: mögliche Teile aus dem Profil, siehe parts_of().
func _wear(parts: Dictionary, level: int, spare: bool) -> Array[TvFault]:
	var out: Array[TvFault] = []
	var roll := _rng.randf()
	var count := 0
	if level == 1:
		count = 0 if roll < (0.6 if spare else 0.3) else 1 if roll < 0.75 else 2
	elif level == 2:
		count = 1 if roll < 0.3 else 2 if roll < 0.7 else 3
	var kinds: Array = parts.get("faults", TvFault.CATALOG.keys())
	for i in count:
		var id: StringName = kinds[_rng.randi_range(0, kinds.size() - 1)]
		if not out.any(func(f: TvFault) -> bool: return f.id == id):
			out.append(TvFault.new(id, _part(id, parts)))
	return out


func _part(id: StringName, parts: Dictionary) -> int:
	match id:
		&"door-jam", &"door-sensor":
			return _rng.randi_range(0, maxi(int(parts.get("doors", 1)) - 1, 0))
		&"motor-out":
			var driven: Array = parts.get("driven", [0])
			return int(driven[_rng.randi_range(0, driven.size() - 1)])
		&"indicator-out":
			return _rng.randi_range(0, 1)
	return -1


## „Wagen 110“, bei einem getauften Wagen mit seinem Namen.
func car_title() -> String:
	for entry: Array in pool:
		if StringName(entry[0]) == vehicle and entry.size() > 2 and entry[2].get("names", {}).has(car_number):
			return "Wagen %d „%s“" % [car_number, entry[2].names[car_number]]
	return "Wagen %d" % car_number


## Was an einem Fahrzeugprofil ausfallen kann: Zahl der Türen, Triebdrehgestelle und Störungsarten.
static func parts_of(profile: Dictionary) -> Dictionary:
	var driven := []
	for i: int in profile.bogies.size():
		if profile.bogies[i].powered:
			driven.append(i)
	var kinds: Array = profile.get("operation", {}).get("failures", []).map(func(id: String) -> StringName: return StringName(id))
	if kinds.is_empty():
		kinds = TvFault.CATALOG.keys()
	if driven.size() < 2:      # ohne zweites Triebdrehgestell bliebe der Wagen einfach stehen
		kinds = kinds.filter(func(id: StringName) -> bool: return id != &"motor-out")
	var numbers: Array = profile.get("operation", {}).get("fleet_numbers", {}).get("value", [])
	var names := {}
	for entry: Dictionary in profile.get("operation", {}).get("fleet_names", []):
		names[int(entry.number)] = entry.name
	return {"names": names, "doors": profile.doors.size(), "driven": driven if not driven.is_empty() else [0], "faults": kinds, "numbers": numbers.map(func(n: Variant) -> int: return int(n)),
		"special": profile.get("operation", {}).get("assignment") == "special"}


## Kolleg:innen melden sich krank: Fahrten anderer fallen aus, eine davon kann die Zusatzfahrt werden, die Ablösung kommt später.
func _call_in_sick(trips: Array, chain: Array) -> void:
	sick = 0 if trouble == 0 else [0, 1, 1, 2, 2, 3][_rng.randi_range(0, 5)] + (trouble - 1)
	if sick == 0:
		return
	var last: TvTrip = chain[-1]
	var others := trips.filter(func(t: TvTrip) -> bool: return not trip_ids.has(t.trip_id) and t.start_s > chain[0].start_s - 600 and t.start_s < last.end_s + 3600)
	for i in mini(sick * 2, others.size()):
		var trip: TvTrip = others[_rng.randi_range(0, others.size() - 1)]
		if not cancelled.has(trip.trip_id):
			cancelled.append(trip.trip_id)
	if _rng.randf() < 0.6:
		for trip: TvTrip in others:
			if trip.start_s >= last.end_s + TURN_S and trip.start_s < last.end_s + LONGEST_GAP_S:
				extra = trip.trip_id
				if not cancelled.has(extra):
					cancelled.append(extra)
				break
	if _rng.randf() < 0.5:
		relief_late_s = _rng.randi_range(4, 14) * 60


# --- Halle ---------------------------------------------------------------------------------------------------------------

## Beobachtungen an einer Stelle als [Text, Störung oder leer].
func observations(place: StringName) -> Array:
	var out := []
	for row: Array in PLACES:
		if row[0] == place:
			for check: Array in row[2]:
				var fault := find(check[0])
				out.append([TvFault.CATALOG[fault.id].sign if fault else check[1], fault.id if fault else &""])
	return out


func find(id: StringName) -> TvFault:
	for fault in faults:
		if fault.id == id:
			return fault
	return null


## Rundgang an einer Stelle abschließen. marked: Nummern der Beobachtungen, die der Spieler als Mangel meldet.
func inspect(place: StringName, marked: Array) -> void:
	clock += INSPECT_S
	var seen := observations(place)
	for i in seen.size():
		var id: StringName = seen[i][1]
		if marked.has(i) and id != &"":
			report(id, &"hall")
		elif marked.has(i):
			false_alarms += 1
			clock += FALSE_ALARM_S


## Störung beim Aufrüsten gemeldet. true, wenn dort wirklich etwas fehlt.
func complain(step: int) -> bool:
	var id: StringName = STEPS[step][2]
	if id != &"" and find(id):
		report(id, &"hall")
		return true
	false_alarms += 1
	clock += FALSE_ALARM_S
	return false


func report(id: StringName, where: StringName) -> void:
	if find(id) and not reported.has(id):
		reported[id] = where


## Gemeldete Störungen, die noch am Wagen sind.
func open_reports() -> Array[TvFault]:
	return faults.filter(func(f: TvFault) -> bool: return reported.has(f.id))


func repair(id: StringName) -> void:
	clock += REPAIR_S[id]
	repaired.append(id)
	faults = faults.filter(func(f: TvFault) -> bool: return f.id != id)


func swap_vehicle() -> void:
	clock += SWAP_S
	swaps += 1
	_assign(vehicle)


## Mit einer gemeldeten Störung, die den Betrieb verbietet, darf der Wagen nicht ausfahren.
func may_leave() -> bool:
	return not open_reports().any(func(f: TvFault) -> bool: return TvFault.CATALOG[f.id].unfit and not f.bypassed)


## Ausfahrt: Was niemand gemeldet hat, gilt als übersehen.
func leave() -> void:
	for fault in faults:
		if not reported.has(fault.id) and not missed.has(fault.id):
			missed.append(fault.id)


# --- Fahrten -------------------------------------------------------------------------------------------------------------

func trip_id() -> StringName:
	return trip_ids[index] if index < trip_ids.size() else &""


func done() -> bool:
	return index >= trip_ids.size()


## Beginn der nächsten Fahrt auf der Uhr. Wer in der Halle zu lange braucht, fährt verspätet los.
func start_second(trip: TvTrip) -> int:
	return maxi(trip.start_s - PLATFORM_LEAD_S, clock)


## Nach einer Fahrt. now: Zustand des Wagens, second: Uhrzeit.
func finish_trip(trip_report: Dictionary, now: TvVehicleState, second: int) -> void:
	var entry := trip_report.duplicate(true)
	entry.trip = String(trip_id())
	reports.append(entry)
	index += 1
	clock = maxi(second, clock)
	if now:
		faults = now.faults.duplicate()
		damage = now.damage
	# Verschleiß im Lauf des Tages
	if not done() and faults.size() < 3 and _rng.randf() < 0.10 * trouble:
		var parts: Dictionary = {}
		for entry_of: Array in pool:
			if StringName(entry_of[0]) == vehicle and entry_of.size() > 2:
				parts = entry_of[2]
		for fault in _wear(parts, 2, false).slice(0, 1):
			if not find(fault.id):
				faults.append(fault)


## Panne oder Unfall: Die Fahrt endet vorzeitig, ein anderer Wagen steht zur nächsten Abfahrt bereit.
func abandon(trip_report: Dictionary, second: int) -> void:
	var entry := trip_report.duplicate(true)
	entry.trip = String(trip_id())
	entry.abandoned = true
	reports.append(entry)
	index += 1
	broken_down += 1
	clock = maxi(second, clock) + SWAP_S
	_assign(vehicle)
	faults.clear()


func answer_extra(yes: bool) -> void:
	extra_state = 1 if yes else 2
	if yes:
		trip_ids.append(extra)
		cancelled.erase(extra)
		relief_late_s = 0


# --- Ablösung ------------------------------------------------------------------------------------------------------------

## Übergabe. told: Kennungen, die der Spieler nennt.
func hand_over(told: Array) -> void:
	handed_over = true
	for fault in faults:
		if told.has(fault.id):
			report(fault.id, &"relief")
			missed.erase(fault.id)
		elif not missed.has(fault.id):
			missed.append(fault.id)


## Abrechnung: score 0 bis 100 und die einzelnen Posten als [Text, Punkte].
func result() -> Dictionary:
	var lines := []
	var sum := 0.0
	for entry in reports:
		sum += float(entry.get("score", 0))
	var score := sum / maxi(reports.size(), 1)
	lines.append(["Fahrten im Schnitt", roundi(score)])
	var add := func(text: String, points: int) -> void:
		if points != 0:
			lines.append([text, points])
	add.call("Mängel gefunden: %d" % reported.size(), mini(reported.size() * 3, 9))
	add.call("Mängel übersehen: %d" % missed.size(), -mini(missed.size() * 6, 24))
	add.call("Falscher Alarm: %d" % false_alarms, -mini(false_alarms * 2, 8))
	add.call("Unfälle: %d" % crashes, -mini(crashes * 20, 60))
	add.call("Zusatzfahrt übernommen", 5 if extra_state == 1 else 0)
	add.call("Wagen ohne Übergabe verlassen", 0 if handed_over or reports.is_empty() else -5)
	var total := 0
	for row: Array in lines:
		total += row[1]
	return {"score": clampi(total, 0, 100), "lines": lines, "trips": reports.size(), "broken_down": broken_down, "swaps": swaps}


func save() -> Dictionary:
	return {"format": 1, "date": date, "line": line, "length": length, "trouble": trouble, "trips": trip_ids.map(func(id: StringName) -> String: return String(id)), "index": index,
		"wish": wish, "vehicle": vehicle, "vehicle_name": vehicle_name, "car": car_number, "real": real_number, "faults": faults.map(func(f: TvFault) -> Dictionary: return f.save()), "damage": damage,
		"reported": reported, "missed": missed, "false_alarms": false_alarms, "repaired": repaired, "clock": clock, "hall": starts_in_hall, "sick": sick,
		"cancelled": cancelled.map(func(id: StringName) -> String: return String(id)), "relief_late": relief_late_s, "extra": extra, "extra_state": extra_state, "reports": reports,
		"crashes": crashes, "swaps": swaps, "broken_down": broken_down, "handed_over": handed_over, "signed_on": signed_on, "rng": str(_rng.state), "seed": str(_rng.seed)}


## Ist ein gespeicherter Stand vollständig und in sich möglich? Ein beschädigter soll den Dienst nicht erst unterwegs beenden.
static func _whole(state: Dictionary) -> bool:
	if not TvSafeFile.fits(state, SAVED) or state.format != 1:
		return false
	for key: String in SAVED_LATER:
		if state.has(key) and not TvSafeFile.fits(state[key], SAVED_LATER[key]):
			return false
	if state.trips.is_empty() or state.index < 0 or state.index > state.trips.size() or state.trouble < 0 or state.trouble > 2:
		return false
	if state.length < 0 or state.length >= LENGTH_NAMES.size() or absf(state.clock) > 172800 or RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}$").search(state.date) == null:
		return false
	var named: Array = state.faults.map(func(fault: Dictionary) -> String: return fault.id) + state.missed + state.repaired + state.reported.keys()
	return named.all(func(id: String) -> bool: return TvFault.CATALOG.has(StringName(id))) and TvSafeFile.fits(state.reported.values(), [""]) \
		and state.reports.all(func(entry: Dictionary) -> bool: return TvSafeFile.fits(entry.get("score", 0), 0))


## null, wenn der Stand beschädigt ist oder nicht zu diesem Paket passt. p_pool wie bei plan().
static func restore(state: Dictionary, timetable: TvTimetableApi, p_pool: Array) -> TvShift:
	if not _whole(state) or not p_pool.any(func(entry: Array) -> bool: return entry[0] == state.vehicle):
		return null
	timetable.open_day(state.date)
	for id: String in state.trips + ([state.extra] if state.extra != "" else []):
		if timetable.trip(StringName(id)) == null:
			return null
	var out := TvShift.new()
	out.pool = p_pool
	out.date = state.date
	out.line = state.line
	out.length = int(state.length)
	out.trouble = int(state.trouble)
	for id: String in state.trips:
		out.trip_ids.append(StringName(id))
	out.index = int(state.index)
	out.vehicle = StringName(state.vehicle)
	out.wish = StringName(state.get("wish", ""))
	out.vehicle_name = state.vehicle_name
	out.car_number = int(state.car)
	out.real_number = state.get("real", false)
	for fault: Dictionary in state.faults:
		out.faults.append(TvFault.restore(fault))
	out.damage = state.damage
	for id: String in state.reported:
		out.reported[StringName(id)] = StringName(state.reported[id])
	for id: String in state.missed:
		out.missed.append(StringName(id))
	for id: String in state.repaired:
		out.repaired.append(StringName(id))
	out.false_alarms = int(state.false_alarms)
	out.clock = int(state.clock)
	out.starts_in_hall = state.hall
	out.sick = int(state.sick)
	for id: String in state.cancelled:
		out.cancelled.append(StringName(id))
	out.relief_late_s = int(state.relief_late)
	out.extra = StringName(state.extra)
	out.extra_state = int(state.extra_state)
	for entry: Dictionary in state.reports:
		out.reports.append(entry)
	out.crashes = int(state.crashes)
	out.swaps = int(state.swaps)
	out.broken_down = int(state.broken_down)
	out.handed_over = state.handed_over
	out.signed_on = StringName(state.get("signed_on", ""))
	out._rng.seed = int(state.seed)
	out._rng.state = int(state.rng)
	return out
