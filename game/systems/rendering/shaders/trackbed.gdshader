shader_type spatial;
// Schotterbett mit Betonschwellen. UV: quer in m ab Gleismitte, längs in m. Die Bauart ist nicht belegt, reine Darstellung.
#include "common.gdshaderinc"

uniform sampler2D schotter_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D schotter_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beton_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beton_relief : filter_linear_mipmap_anisotropic, repeat_enable;

const float STEP = 0.65;
const vec2 SLEEPER = vec2(1.20, 0.125);      // halbe Länge und halbe Breite

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float edge = 1.42 - 0.16 * tv_noise(p * 3.1) - 0.10 * tv_noise(p * 11.0);
	if (abs(UV.x) > edge) {
		discard;
	}
	vec3 colour = texture(schotter_farbe, p / 1.1).rgb;
	vec4 relief = texture(schotter_relief, p / 1.1);
	// Zweite, größere Lage gegen sichtbare Wiederholung
	colour = mix(colour, texture(schotter_farbe, p.yx / 1.7 + 0.37).rgb, smoothstep(0.35, 0.65, tv_noise(p * 0.7)));
	colour *= 0.78 + 0.42 * tv_noise(p * 0.35);
	// Rost und Bremsstaub neben den Schienen, Öl in der Mitte
	float dirt = smoothstep(0.32, 0.0, abs(abs(UV.x) - 0.62)) * 0.55;
	colour = mix(colour, colour * vec3(0.78, 0.56, 0.42), dirt);
	vec2 slope = (relief.rg * 2.0 - 1.0) * 1.3;
	float rough = 0.95;
	float hollow = relief.a;

	float row = UV.y / STEP;
	float turn = tv_hash(vec2(floor(row), 3.0));
	vec2 q = vec2(UV.x, (fract(row) - 0.5) * STEP + (turn - 0.5) * 0.02);
	vec2 soft = max(fwidth(UV) * 0.7, vec2(0.006));
	// Schottersteine greifen ungleichmäßig über den Rand der Schwelle.
	vec2 rim = SLEEPER - 0.035 * tv_noise(p * 26.0);
	float sleeper = smoothstep(rim.x + soft.x, rim.x - soft.x, abs(q.x)) * smoothstep(rim.y + soft.y, rim.y - soft.y, abs(q.y));
	sleeper *= 1.0 - smoothstep(0.25, 0.6, soft.y);
	vec3 stone = texture(beton_farbe, p / 1.3 + turn).rgb * (0.52 + 0.22 * turn) * vec3(1.0, 0.96, 0.89);
	stone = mix(stone, stone * vec3(0.72, 0.54, 0.42), dirt * 1.3);
	colour = mix(colour * mix(0.62, 1.0, smoothstep(0.0, 0.07, abs(abs(q.y) - SLEEPER.y)) + step(SLEEPER.x, abs(q.x))), stone, sleeper);
	slope = mix(slope, (texture(beton_relief, p / 1.3).rg * 2.0 - 1.0) * 0.5, sleeper);
	hollow = mix(hollow, 1.0, sleeper);

	float fade = 1.0 - smoothstep(30.0, 90.0, length(VERTEX));
	vec3 n = normalize(vec3(slope.x * fade, 1.0, slope.y * fade));
	float spec = 0.12;
	tv_weather(colour, rough, spec, n, world_pos, 1.0 - hollow, 0.5, false, TIME, fade);
	ALBEDO = colour;
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = hollow;
	AO_LIGHT_AFFECT = 0.5;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
