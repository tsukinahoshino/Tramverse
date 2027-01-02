extends RefCounted
## Ein Spieler zu Fuß für die Ablauftests: Er benutzt Laufstick, Wischen und Handlungstaste von TvStrollPad.

var app: Node3D


func _init(p_app: Node3D) -> void:
	app = p_app


## Setzt sich sofort auf den Fahrersitz, ohne Rundgang. Die App fragt einmal nach.
func sit_down() -> void:
	app._pad.acted.emit(&"sit", -1)
	if app._pad:
		app._pad.acted.emit(&"sit", -1)


## Läuft mit Laufstick und Wischen zu einem Punkt der Halle. false, wenn er nicht ankommt.
func walk_to(goal: Vector3, near := 0.25) -> bool:
	for i in 3000:
		var at: RefCounted = app.systems.rendering._stroll
		if at == null:
			return false
		var to := Vector2(goal.x - at.feet.x, goal.z - at.feet.z)
		if to.length() < near:
			app._pad._stick = Vector2.ZERO
			return true
		var turn := rad_to_deg(wrapf(atan2(-to.x, -to.y) - at.yaw, -PI, PI))
		app._pad._turn = Vector2(-clampf(turn, -15.0, 15.0), 0) / app._pad.look_speed
		app._pad._stick = Vector2(0, -clampf(to.length(), 0.3, 1.0))
		app._process(1.0 / 60.0)
	app._pad._stick = Vector2.ZERO
	return false


## Schaut quer zum Wagen und drückt die Handlungstaste, wenn sie das Erwartete anbietet.
func use(action: StringName, yaw: float, seconds := 1.6) -> bool:
	app.systems.rendering._stroll.yaw = yaw
	app._process(1.0 / 60.0)
	if app._pad._view.action != action or not app._pad._act.visible:
		return false
	app._pad._act.pressed.emit()
	for i in roundi(seconds * 60.0):
		app._process(1.0 / 60.0)
	return true
