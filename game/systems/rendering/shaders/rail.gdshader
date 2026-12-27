shader_type spatial;
// Schienen: blanke Fahrfläche (helle Eckpunktfarbe), matte Leitlippe und rostige Flanken und Rille (dunkle Farbe).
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
	float bright = smoothstep(0.55, 0.72, tone.r);
	float worn = smoothstep(0.35, 0.5, tone.r) * (1.0 - bright);
	// Feine Schleifspuren längs und Flecken, damit der Stahl nicht wie ein Spiegel wirkt.
	float grain = tv_noise(world_pos.xz * vec2(41.0, 37.0)) * 0.5 + tv_noise(world_pos.xz * 5.0) * 0.5;
	vec3 colour = tv_linear(tone) * (0.75 + 0.5 * grain);
	colour = mix(colour, vec3(0.42, 0.405, 0.385) * (0.85 + 0.3 * grain), bright);
	colour = mix(colour, mix(vec3(0.15, 0.10, 0.07), vec3(0.24, 0.225, 0.21), grain), worn);
	float rough = mix(0.88, 0.30 + 0.18 * grain, bright);
	rough = mix(rough, rough * 0.4, tv_wetness);
	// Voll metallisch würde der Kopf nur den blauen Himmel zeigen.
	float metal = 0.55 * bright + 0.15 * worn;
	vec3 n = normalize(world_normal);
	// Züge halten die Fahrfläche frei, in Rille und Flanken bleibt Schnee liegen.
	float snow = tv_snow * (1.0 - bright) * smoothstep(0.5, 0.9, n.y) * step(0.35, tv_noise(world_pos.xz * 6.0));
	snow = max(snow, tv_frost * (1.0 - bright) * 0.45);
	colour = mix(colour, vec3(0.75, 0.78, 0.83), snow);
	ALBEDO = colour;
	ROUGHNESS = mix(rough, 0.6, snow);
	METALLIC = metal * (1.0 - snow);
	SPECULAR = 0.4;
}
