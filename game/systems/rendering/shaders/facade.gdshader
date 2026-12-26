shader_type spatial;
// Fassaden der Gebäudemodelle: Putz, Klinker oder Platte mit Fenstern und Räumen dahinter (Interior Mapping).
// UV zählt Fensterachsen und Geschosse (scene.py im Import), ein Feld ist rund 3 × 3 m. Welche Art ein Haus hat,
// ist nicht belegt; der Import teilt sie nach Größe und Zufall zu und trägt sie nur in der Farbe.
#include "common.gdshaderinc"

uniform sampler2D putz_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D putz_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D klinker_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D klinker_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D platte_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D platte_relief : filter_linear_mipmap_anisotropic, repeat_enable;
// Bis hierher werden Räume gerechnet, dahinter bleibt eine dunkle Scheibe.
uniform float interior_far_m = 110.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying flat vec3 tone;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	tone = COLOR.rgb;
}

float tv_rect(vec2 p, vec2 low, vec2 high, vec2 soft) {
	vec2 a = smoothstep(low - soft, low + soft, p) - smoothstep(high - soft, high + soft, p);
	return a.x * a.y;
}

// Farbe des Raums hinter dem Fenster. start liegt in der Fensterebene (Meter im Feld), dir zeigt nach innen (z > 0).
vec3 tv_room(vec3 start, vec3 dir, float seed) {
	float depth = 2.2 + 2.6 * tv_hash(vec2(seed, 1.0));
	vec3 size = vec3(3.0, 3.0, depth);
	vec3 t = (step(vec3(0.0), dir) * size - start) / dir;
	float reach = min(t.x, min(t.y, t.z));
	vec3 hit = start + dir * reach;
	float pick = tv_hash(vec2(seed, 2.0));
	vec3 wall = pick < 0.55 ? vec3(0.72, 0.68, 0.60) : (pick < 0.75 ? vec3(0.62, 0.66, 0.70) : (pick < 0.9 ? vec3(0.70, 0.55, 0.42) : vec3(0.55, 0.62, 0.50)));
	vec3 colour;
	if (reach == t.z) {
		colour = wall;
		// Schrank oder Bild an der Rückwand
		float wide = 0.5 + 1.2 * tv_hash(vec2(seed, 3.0));
		float left = tv_hash(vec2(seed, 4.0)) * (3.0 - wide);
		if (hit.x > left && hit.x < left + wide && hit.y < 0.6 + 1.6 * tv_hash(vec2(seed, 5.0))) {
			colour = vec3(0.28, 0.19, 0.13) + 0.2 * tv_hash(vec2(seed, 6.0));
		}
	} else if (reach == t.y) {
		colour = dir.y > 0.0 ? vec3(0.82, 0.81, 0.79) : vec3(0.30, 0.22, 0.17);
	} else {
		colour = wall * 0.82;
	}
	return colour * mix(1.0, 0.55, clamp(hit.z / depth, 0.0, 1.0));
}

void fragment() {
	vec3 N = normalize(world_normal);
	vec3 T = normalize(cross(vec3(0.0, 1.0, 0.0), N));
	vec2 wall_uv = vec2(dot(world_pos, T), -world_pos.y);
	vec3 tint = tv_linear(tone);
	float style = 0.0;          // 0 Putz, 1 Klinker, 2 Platte
	float top = max(tone.r, max(tone.g, tone.b));
	float low = min(tone.r, min(tone.g, tone.b));
	if (tone.r - tone.b > 0.22) {
		style = 1.0;
	} else if (top - low < 0.075 && top < 0.766) {
		style = 2.0;
	}

	vec3 albedo;
	vec4 relief;
	if (style < 0.5) {
		albedo = texture(putz_farbe, wall_uv / 2.0).rgb * tint * 1.02;
		relief = texture(putz_relief, wall_uv / 2.0);
	} else if (style < 1.5) {
		albedo = texture(klinker_farbe, wall_uv / 1.5).rgb * mix(vec3(1.0), tint / vec3(0.305, 0.0844, 0.0513), 0.6);
		relief = texture(klinker_relief, wall_uv / 1.5);
	} else {
		albedo = texture(platte_farbe, wall_uv / 3.0).rgb * tint * 1.65;
		relief = texture(platte_relief, wall_uv / 3.0);
	}
	// Verwitterung: große Flecken, Laufspuren von oben, Schmutz und Sockel am Boden
	float stain = tv_noise(wall_uv * vec2(0.35, 0.22)) * 0.6 + tv_noise(wall_uv * vec2(2.6, 0.18)) * 0.4;
	albedo *= mix(vec3(0.74, 0.72, 0.68), vec3(1.06), smoothstep(0.15, 0.8, stain));
	float rough = relief.b;
	vec2 slope = relief.rg * 2.0 - 1.0;
	float spec = 0.15;
	float emission_day = 0.0;
	vec3 emission = vec3(0.0);

	vec2 cell = vec2(fract(UV.x), 1.0 - fract(UV.y));
	vec2 number = floor(UV);
	vec2 soft = max(fwidth(UV) * 0.6, vec2(0.002));
	vec2 opening_low = style < 0.5 ? vec2(0.31, 0.28) : (style < 1.5 ? vec2(0.33, 0.26) : vec2(0.18, 0.30));
	vec2 opening_high = style < 0.5 ? vec2(0.69, 0.80) : (style < 1.5 ? vec2(0.67, 0.80) : vec2(0.82, 0.76));
	float far_away = smoothstep(0.25, 0.6, max(soft.x, soft.y));
	float window = tv_rect(cell, opening_low, opening_high, soft);
	float glass = tv_rect(cell, opening_low + 0.028, opening_high - 0.028, soft);
	// Kreuz bzw. Mittelpfosten
	float mullion = 1.0 - smoothstep(0.008, 0.008 + soft.x, abs(cell.x - 0.5));
	if (style < 0.5) {
		mullion = max(mullion, 1.0 - smoothstep(0.008, 0.008 + soft.y, abs(cell.y - mix(opening_low.y, opening_high.y, 0.66))));
	}
	glass *= 1.0 - mullion * (1.0 - far_away);
	// Laibung: Das Fenster sitzt zurück, oben und an einer Seite liegt Schatten.
	vec2 inset = (opening_high - cell) / vec2(0.055, 0.075);
	float reveal = window * (1.0 - far_away) * (1.0 - smoothstep(0.35, 1.0, min(inset.y, min(inset.x, (cell.x - opening_low.x) / 0.03))));
	float under = tv_rect(cell, vec2(opening_low.x - 0.02, opening_low.y - 0.13), vec2(opening_high.x + 0.02, opening_low.y - 0.04), soft * 3.0) * (1.0 - far_away);
	float sill = tv_rect(cell, vec2(opening_low.x - 0.03, opening_low.y - 0.045), vec2(opening_high.x + 0.03, opening_low.y), soft);
	float lintel = style > 0.5 && style < 1.5 ? tv_rect(cell, vec2(opening_low.x - 0.02, opening_high.y), vec2(opening_high.x + 0.02, opening_high.y + 0.07), soft) : 0.0;
	float seam = style > 1.5 ? (1.0 - tv_rect(cell, vec2(0.008), vec2(0.992), soft)) * step(0.5, UV.x + UV.y) : 0.0;
	if (far_away > 0.0) {
		vec2 part = opening_high - opening_low;
		window = mix(window, part.x * part.y, far_away);
		glass = mix(glass, (part.x - 0.056) * (part.y - 0.056), far_away);
		sill *= 1.0 - far_away;
		seam *= 1.0 - far_away;
	}
	albedo = mix(albedo, albedo * vec3(0.62, 0.42, 0.36), lintel);
	albedo = mix(albedo, albedo * 0.55, seam);
	float frame = clamp(window - glass, 0.0, 1.0);
	albedo = mix(albedo, style > 1.5 ? vec3(0.42, 0.42, 0.40) : vec3(0.72, 0.71, 0.68), frame);
	albedo *= 1.0 - 0.32 * under;
	albedo = mix(albedo, vec3(0.44, 0.42, 0.39), sill);
	// Traufgesims mit Schattenkante, UV.y zählt von der Traufe nach unten.
	float eave = (1.0 - smoothstep(0.10, 0.10 + soft.y * 2.0, UV.y)) * (1.0 - far_away);
	albedo *= 1.0 - 0.30 * eave;
	albedo *= 1.0 - 0.35 * smoothstep(0.17, 0.10, UV.y) * (1.0 - eave) * (1.0 - far_away);
	rough = mix(rough, 0.55, frame);
	slope *= 1.0 - window;

	if (glass > 0.001) {
		float seed = number.x * 7.13 + number.y * 13.71 + floor(dot(N, world_pos) * 4.0) * 3.17 + floor(atan(N.x, N.z) * 40.0);
		float pane = 1.0 - smoothstep(interior_far_m * 0.6, interior_far_m, length(VERTEX));
		vec3 inside = vec3(0.12, 0.13, 0.14);
		if (pane > 0.0 && far_away < 1.0) {
			vec3 view = normalize(world_pos - CAMERA_POSITION_WORLD);
			vec3 dir = vec3(dot(view, T), view.y, max(-dot(view, N), 0.05));
			dir.x = abs(dir.x) < 0.0001 ? 0.0001 : dir.x;
			dir.y = abs(dir.y) < 0.0001 ? 0.0001 : dir.y;
			vec3 room = tv_room(vec3(cell * 3.0, 0.0), dir, seed);
			// Vorhang oder Rollo gleich hinter der Scheibe
			float dress = tv_hash(vec2(seed, 7.0));
			vec3 cloth = vec3(0.70, 0.66, 0.58) + 0.18 * (tv_hash(vec2(seed, 8.0)) - 0.5);
			float across = (cell.x - opening_low.x) / (opening_high.x - opening_low.x);
			if (dress < 0.35 && (across < 0.22 || across > 0.80)) {
				room = cloth * (0.85 + 0.15 * sin(cell.x * 160.0));
			} else if (dress > 0.82 && cell.y > opening_high.y - (opening_high.y - opening_low.y) * (0.2 + 0.6 * tv_hash(vec2(seed, 9.0)))) {
				room = cloth * 0.9;
			}
			inside = mix(inside, room, pane * (1.0 - far_away));
		}
		// Abends brennt in einem Teil der Zimmer Licht.
		float lit = step(tv_hash(vec2(seed, 10.0)), 0.42) * tv_night;
		vec3 glow = inside * mix(vec3(1.0, 0.72, 0.42), vec3(0.75, 0.82, 1.0), step(0.85, tv_hash(vec2(seed, 11.0))));
		emission = glow * lit * 1.6 * glass;
		emission_day = (1.0 - tv_night) * 0.10;
		emission += inside * emission_day * glass;
		albedo = mix(albedo, inside * 0.06, glass);
		rough = mix(rough, 0.03, glass);
		spec = mix(spec, 0.95, glass);
		albedo *= 1.0 - 0.75 * reveal;
		emission *= 1.0 - 0.75 * reveal;
		// Jede Scheibe steht ein wenig anders und spiegelt anders.
		slope = mix(slope, vec2(tv_hash(vec2(seed, 12.0)) - 0.5, tv_hash(vec2(seed, 13.0)) - 0.5) * 0.04, glass);
	}

	albedo *= 1.0 - 0.18 * tv_wetness * (1.0 - glass);
	rough = mix(rough, min(rough, 0.45), tv_wetness);
	float cap = sill * step(0.5, tv_snow);
	albedo = mix(albedo, vec3(0.80, 0.83, 0.88), cap);
	// Abdunklung zum Boden hin, ersetzt auf dem Handy die fehlenden Kontaktschatten.
	float ground = mix(0.62, 1.0, smoothstep(0.0, 2.2, world_pos.y));
	vec3 n = normalize(T * slope.x - vec3(0.0, 1.0, 0.0) * slope.y + N * sqrt(max(1.0 - dot(slope, slope), 0.2)));

	ALBEDO = albedo * mix(1.0, ground, 1.0 - glass);
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = mix(relief.a, 1.0, window) * ground * (1.0 - 0.6 * reveal);
	AO_LIGHT_AFFECT = 0.3;
	EMISSION = emission;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
