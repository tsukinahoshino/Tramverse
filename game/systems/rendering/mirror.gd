extends SubViewport
## Außenspiegel für die Abfertigung: blickt vom vorderen Türpfosten an der Bahnsteigseite nach hinten. Er rechnet nur, solange die Türen
## frei oder offen sind, und dann nur jedes zweite Bild. Das Spiegelbild ist seitenverkehrt wie im echten Spiegel; das macht der Fahrerstand.
##
## Am Handy bleibt er nachts aus: Dort flackert das Licht auf echten Geräten, solange ein zweites Bild mitgerechnet wird.

const Hall := preload("res://systems/rendering/depot_hall.gd")

## Sichtebene aller Punktlampen. Im mobilen Renderer von Godot 4.8 wirken Lampen, die nur der Spiegel sieht, im Hauptbild mit falschen Daten
## weiter: Der Scheinwerfer flackert dann in jedem zweiten Bild. Dort sieht der Spiegel deshalb keine Lampen, sondern bekommt mehr Grundlicht.
const LAMPS := 1 << 18
## Ab dieser Dunkelheit brennen die Lampen.
const DARK_FROM := 0.05
const AHEAD_M := 0.55
const ASIDE_M := 0.52
const HEIGHT_M := 2.15

var _camera := Camera3D.new()
var _on := false
var _skip := false
var _phone := RenderingServer.get_current_rendering_method() == "mobile"


func _init() -> void:
	size = Vector2i(432, 320)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	msaa_3d = Viewport.MSAA_DISABLED
	positional_shadow_atlas_size = 0
	_camera.fov = 44.0
	_camera.near = 0.1
	_camera.far = 160.0
	add_child(_camera)


## hall: Abstellhalle oder null. Dort sieht der Spiegel wie die Hauptkamera nur die Halle und ihr Licht, nicht die Stadt dahinter.
func follow(body: Node3D, profile: Dictionary, state: TvVehicleState, wanted: bool, night: float, hall: Hall = null) -> void:
	_on = wanted and not (_phone and night > DARK_FROM) and body != null and state != null and (state.doors_released or state.doors_open) and absf(state.speed_mps) < 0.3
	if not _on:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_camera.cull_mask = Hall.LAYER if hall else 0xFFFFF & ~LAMPS if _phone else 0xFFFFF
	_camera.environment = hall.air if hall else null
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
