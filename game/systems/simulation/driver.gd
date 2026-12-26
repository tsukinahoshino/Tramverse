extends RefCounted
## KI-Straßenbahn: fährt wie ein vorsichtiger Fahrer nach der Vorschau ihres Kurses, bremst zu Halten und Haltepunkten,
## hält Abstand, bedient die Türen und fährt nicht vor der Abfahrtszeit ab.

const Run := preload("res://systems/simulation/run.gd")

## Angenommene Verzögerung, mit der die KI auf Halte und Haltepunkte zubremst.
const BRAKE_MPS2 := 0.7
## Abstand zum Fahrzeug voraus, den die KI im Stand lässt.
const KEEP_M := 8.0
## Mindeststandzeit, wenn kein Fahrplan drängt.
const DWELL_S := 6.0


## gap: freier Weg bis zum nächsten Fahrzeug voraus, sight: Sichtweite in Metern.
static func command(run: Run, now: TvVehicleState, second: float, gap: float, sight: float, wet: bool, delta: float) -> TvDriveCommand:
	var out := TvDriveCommand.new()
	out.headlight = true
	out.wiper = wet
	if second < run.broken_until:
		# Panne: Wagen steht mit Warnblinker, bis er wieder läuft.
		out.brake = 0.7
		out.hazard = true
		return out
	match run.phase:
		&"dwell":
			run.dwell += delta
			out.brake = 0.5
			out.doors_release = run.dwell > 0.6 and run.dwell < 1.2 and now.door_opening == 0.0
			var leave := _may_leave(run, second)
			out.doors_close = leave and now.doors_released
			# Ohne weitere Fahrt bleibt der Wagen stehen, bis er entfernt wird.
			if leave and run.job != null and not now.doors_open and run.dwell > 1.5:
				run.phase = &"leave"
		&"leave":
			if run.hold_distance(now) < 3.0 or gap < KEEP_M + 2.0:
				out.brake = 0.5
			else:
				out.drive = 0.6
				if now.speed_mps > 1.5:
					run.phase = &"run"
		&"run":
			var view := run.view
			var allowed := view.limit_kmh / 3.6
			if view.next_limit_kmh > 0.0:
				allowed = minf(allowed, sqrt((view.next_limit_kmh / 3.6) ** 2 + 2.0 * BRAKE_MPS2 * maxf(view.next_limit_m - 3.0, 0.0)))
			if run.target != &"":
				allowed = minf(allowed, sqrt(2.0 * BRAKE_MPS2 * maxf(run.target_at - now.travelled_m, 0.0)))
			var hold := run.hold_distance(now)
			if hold < INF:
				allowed = minf(allowed, sqrt(2.0 * BRAKE_MPS2 * maxf(hold - 2.0, 0.0)))
			if gap < INF:
				allowed = minf(allowed, sqrt(2.0 * BRAKE_MPS2 * maxf(gap - KEEP_M, 0.0)))
			# Auf Sicht: der Anhalteweg bleibt in der Sichtweite.
			if sight < 400.0:
				allowed = minf(allowed, sqrt(2.0 * BRAKE_MPS2 * maxf(sight * 0.5 - 5.0, 1.0)))
			var error := allowed - 0.3 - now.speed_mps
			out.drive = clampf(error * 0.8, 0.0, 1.0)
			out.brake = clampf(-error * 0.9, 0.0, 1.0)
			if allowed < 0.5 and now.speed_mps < 0.5:
				out.drive = 0.0
				out.brake = 0.6
			if gap < 2.0 and now.speed_mps > 1.0:
				out.emergency_brake = true
			if view.at_stop and now.speed_mps == 0.0:
				run.phase = &"dwell"
				run.dwell = 0.0
	return out


## Darf die KI den Halt verlassen? Fahrgäste sind gewechselt und die Abfahrtszeit ist erreicht.
static func _may_leave(run: Run, second: float) -> bool:
	if run.boarding or run.dwell < DWELL_S:
		return false
	return run.job == null or run.job.departure_s < 0 or second >= run.job.departure_s - 4.0
