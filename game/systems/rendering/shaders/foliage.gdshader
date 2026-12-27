shader_type spatial;
render_mode cull_disabled;
// Laub und Gras: Karten mit Blattbild. Die Normalen zeigen aus der Krone heraus, so wirkt sie als Ganzes beleuchtet.
#include "common.gdshaderinc"

uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float sway_m = 0.06;

varying vec3 tone;
varying vec3 world_normal;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// COLOR.a: wie weit die Karte im Wind geht. COLOR.r: Verschattung im Inneren.
	float gust = sin(TIME * 1.3 + root.x * 0.21 + root.z * 0.17) * 0.6 + sin(TIME * 3.1 + world.x * 1.7 + world.y) * 0.4;
	VERTEX.x += gust * sway_m * COLOR.a;
	VERTEX.z += gust * sway_m * 0.6 * COLOR.a;
	float own = tv_hash(floor(root.xz * 3.0));
	tone = mix(vec3(0.98, 1.02, 0.80), vec3(1.30, 1.18, 1.00), own) * mix(COLOR.r, 1.0, 0.25) * (0.85 + 0.3 * tv_hash(floor(root.zx * 5.0)));
}

void fragment() {
	vec4 leaf = texture(picture, UV);
	vec3 colour = leaf.rgb * tone;
	float snow = tv_snow * smoothstep(0.1, 0.8, normalize(world_normal).y) * step(0.35, tv_noise(UV * 22.0));
	snow = max(snow, tv_frost * (0.35 + 0.35 * tv_noise(UV * 17.0)));
	colour = mix(colour, vec3(0.78, 0.81, 0.86), snow);
	ALBEDO = colour;
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ROUGHNESS = mix(0.72, 0.4, tv_wetness);
	SPECULAR = 0.2;
	BACKLIGHT = colour * 0.75;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_normal, 0.0)).xyz);
}
