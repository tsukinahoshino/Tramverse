shader_type spatial;
// Flächen mit Farbe in den Eckpunkten: Bahnsteige, Borde, Dächer ohne Luftbild.
#include "common.gdshaderinc"

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 tone;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	tone = COLOR.rgb;
}

void fragment() {
	vec3 colour = tv_linear(tone) * (0.93 + 0.14 * tv_noise(world_pos.xz * 3.0 + world_pos.y * 7.0));
	vec3 n = normalize(world_normal);
	float rough = 0.9;
	float spec = 0.12;
	tv_weather(colour, rough, spec, n, world_pos, 0.0, 0.5, false, TIME, 0.0);
	ALBEDO = colour;
	ROUGHNESS = rough;
	SPECULAR = spec;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
