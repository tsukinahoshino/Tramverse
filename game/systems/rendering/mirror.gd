extends SubViewport
## Außenspiegel für die Abfertigung: blickt vom vorderen Türpfosten an der Bahnsteigseite nach hinten. Er rechnet nur, solange die Türen
## frei oder offen sind, und dann nur jedes zweite Bild. Das Spiegelbild ist seitenverkehrt wie im echten Spiegel; das macht der Fahrerstand.

const AHEAD_M := 0.55
const ASIDE_M := 0.52
const HEIGHT_M := 2.15

var _camera := Camera3D.new()
var _on := false
var _skip := false


func _init() -> void:
	size = Vector2i(432, 320)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	msaa_3d = Viewport.MSAA_DISABLED
	positional_shadow_atlas_size = 0
	_camera.fov = 44.0
	_camera.near = 0.1
	_camera.far = 160.0
	add_child(_camera)


func follow(body: Node3D, profile: Dictionary, state: TvVehicleState, wanted: bool) -> void:
	_on = wanted and body != null and state != null and (state.doors_released or state.doors_open) and absf(state.speed_mps) < 0.3
	if not _on:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	var right: bool = profile.doors.is_empty() or profile.doors[0].side == "right"
	var side := 1.0 if right else -1.0
	var at := Vector3(side * (profile.width_m.value / 2.0 + ASIDE_M), HEIGHT_M, AHEAD_M)
	var to := Vector3(side * (profile.width_m.value / 2.0 + 0.55), 1.05, 16.0)
	_camera.global_transform = body.global_transform * Transform3D(Basis.IDENTITY, at).looking_at(to, Vector3.UP)
	_skip = not _skip
	if not _skip:
		render_target_update_mode = SubViewport.UPDATE_ONCE


func picture() -> Texture2D:
	return get_texture() if _on else null
