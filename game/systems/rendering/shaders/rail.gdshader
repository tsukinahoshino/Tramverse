shader_type spatial;
// Schienen: blanke Fahrfläche (helle Eckpunktfarbe) und rostig-dunkle Flanken und Rille (dunkle Farbe).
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
	float bright = smoothstep(0.35, 0.6, tone.r);
	vec3 colour = tv_linear(tone);
	float rough = mix(0.75, 0.32, bright);
	float metal = mix(0.35, 0.9, bright);
	rough = mix(rough, rough * 0.35, tv_wetness);
	vec3 n = normalize(world_normal);
	// Züge halten die Fahrfläche frei, in Rille und Flanken bleibt Schnee liegen.
	float snow = tv_snow * (1.0 - bright) * smoothstep(0.5, 0.9, n.y) * step(0.35, tv_noise(world_pos.xz * 6.0));
	colour = mix(colour, vec3(0.75, 0.78, 0.83), snow);
	ALBEDO = colour;
	ROUGHNESS = mix(rough, 0.6, snow);
	METALLIC = metal * (1.0 - snow);
	SPECULAR = 0.5;
}
