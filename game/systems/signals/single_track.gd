extends RefCounted
## Richtungsfreigabe eingleisiger Abschnitte: nur eine Richtung zugleich. Folgefahrten derselben Richtung dürfen mit,
## solange niemand aus der Gegenrichtung wartet. Wartende kommen in der Reihenfolge ihrer Anfragen dran, dadurch
## verhungert keine Richtung. Ein Kurs wartet immer vor dem Abschnitt, nie darin, deshalb gibt es keine Verklemmung.

## Ohne Steuerung bleibt die Gegenrichtung nach dem Räumen so lange gesperrt. Annahme.
const RELEASE_S := 3.0
## Jemand steht ohne Freigabe im Abschnitt: Bis er ihn verlassen hat, bekommt niemand eine neue.
const UNKNOWN := &"?"


class Section:
	var segments := PackedInt32Array()
	## Einfahrtsknoten -> Signal oder leer.
	var entries := {}
	var release_s := RELEASE_S
	## Einfahrtsknoten der freigegebenen Richtung, leer wenn der Abschnitt frei ist.
	var direction := &""
	## Kurs -> true, sobald er darin war.
	var members := {}
	## Wartende als [Kurs, Einfahrtsknoten].
	var queue: Array = []
	var cooldown := 0.0
	var last := &""


var sections: Dictionary[StringName, Section] = {}


func add(id: StringName, segments: PackedInt32Array, entries: Dictionary) -> Section:
	var section := Section.new()
	section.segments = segments
	section.entries = entries
	sections[id] = section
	return section


func free_for(id: StringName, course: StringName, entry: StringName) -> bool:
	var s := sections[id]
	if s.members.has(course):
		return true
	if s.direction == &"":
		if s.cooldown > 0.0 and entry != s.last:
			return false
		return s.queue.is_empty() or s.queue[0][1] == entry
	return s.direction == entry and s.queue.all(func(q: Array) -> bool: return q[1] == entry)


func grant(id: StringName, course: StringName, entry: StringName) -> void:
	var s := sections[id]
	if not s.members.has(course):
		s.direction = entry
		s.members[course] = false
		_dequeue(s, course)


func wait(id: StringName, course: StringName, entry: StringName) -> void:
	var s := sections[id]
	if not s.members.has(course) and not s.queue.any(func(q: Array) -> bool: return q[0] == course):
		s.queue.append([course, entry])


## Der Kurs fährt doch nicht hinein. Steht er schon darin, bleibt er eingetragen.
func leave(id: StringName, course: StringName) -> void:
	var s := sections[id]
	_dequeue(s, course)
	if s.members.has(course) and not s.members[course]:
		s.members.erase(course)
		_settle(s)


func forget(course: StringName) -> void:
	for s: Section in sections.values():
		_dequeue(s, course)
		s.members.erase(course)
		_settle(s)


## Belegung eines Kurses: touching sind die Elemente, die er gerade berührt.
func occupy(course: StringName, touching: Dictionary) -> void:
	for id: StringName in sections:
		var s := sections[id]
		if touching.has(id):
			if not s.members.has(course):
				# Hinein ohne Freigabe.
				s.direction = UNKNOWN
				_dequeue(s, course)
			s.members[course] = true
		elif s.members.get(course, false):
			s.members.erase(course)
			_settle(s)


func _dequeue(s: Section, course: StringName) -> void:
	for i in range(s.queue.size() - 1, -1, -1):
		if s.queue[i][0] == course:
			s.queue.remove_at(i)


func _settle(s: Section) -> void:
	if s.members.is_empty() and s.direction != &"":
		s.last = s.direction
		s.direction = &""
		s.cooldown = 0.0 if s.last == UNKNOWN else s.release_s


func tick(delta_s: float) -> void:
	for s: Section in sections.values():
		if s.cooldown > 0.0:
			s.cooldown = maxf(0.0, s.cooldown - delta_s)
		if s.direction == &"" and s.cooldown == 0.0 and not s.queue.is_empty():
			var entry: StringName = s.queue[0][1]
			s.direction = entry
			for i in range(s.queue.size() - 1, -1, -1):
				if s.queue[i][1] == entry:
					s.members[s.queue[i][0]] = false
					s.queue.remove_at(i)


## Zeigt die Einfahrt Fahrt? Solange ein freigegebener Kurs noch davor steht.
func proceed(id: StringName, entry: StringName) -> bool:
	var s := sections[id]
	return s.direction == entry and s.members.values().has(false)


## Darf der Kurs jetzt hinein, ohne es anzumelden?
func may_enter(id: StringName, course: StringName) -> bool:
	var s := sections[id]
	if s.members.has(course):
		return true
	return s.direction == &"" and s.members.is_empty() and (s.queue.is_empty() or s.queue[0][0] == course)


func reset() -> void:
	for s: Section in sections.values():
		s.direction = &""
		s.members.clear()
		s.queue.clear()
		s.cooldown = 0.0
		s.last = &""


func save() -> Dictionary:
	var out := {}
	for id in sections:
		var s := sections[id]
		if s.direction != &"" or not s.queue.is_empty() or s.cooldown > 0.0:
			out[String(id)] = {"direction": String(s.direction), "members": s.members.duplicate(), "queue": s.queue.duplicate(true), "cooldown": s.cooldown, "last": String(s.last)}
	return out


func restore(state: Dictionary) -> Error:
	reset()
	for key: String in state:
		if not sections.has(StringName(key)):
			return ERR_INVALID_DATA
		var s := sections[StringName(key)]
		var saved: Dictionary = state[key]
		s.direction = StringName(saved.direction)
		for course: String in saved.members:
			s.members[StringName(course)] = bool(saved.members[course])
		for q: Array in saved.queue:
			s.queue.append([StringName(q[0]), StringName(q[1])])
		s.cooldown = saved.cooldown
		s.last = StringName(saved.last)
	return OK
