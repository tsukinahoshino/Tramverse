shader_type spatial;
// Lichtkegel der Straßenlaternen auf dem Boden, nur nachts, additiv. Funktioniert in allen Renderern ohne Lichtgrenze.
// Ohne Nebel: additiv gemischt würde er tagsüber helle Vierecke zeichnen.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float tv_night;
uniform vec3 colour : source_color = vec3(1.0, 0.82, 0.55);

void fragment() {
	if (tv_night < 0.01) {
		discard;
	}
	float r = length(UV - vec2(0.5)) * 2.0;
	float fall = max(1.0 - r * r, 0.0);
	ALBEDO = colour * fall * fall * 0.22 * tv_night * exp(-length(VERTEX) * 0.008);
}
