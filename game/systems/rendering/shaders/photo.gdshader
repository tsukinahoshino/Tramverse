shader_type spatial;
// Gelände und Dächer mit dem Luftbild des Pakets. Das Bild gibt aus der Ferne die Farbe vor, aus der Nähe kommen die
// Fototexturen für Asphalt und Rasen dazu. Tief liegende dunkle Flächen werden Wasser, schräge Flächen Ziegeldächer.
#include "common.gdshaderinc"

uniform sampler2D photo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D asphalt_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rasen_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rasen_relief : filter_linear_mipmap_anisotropic, repeat_enable;

const float ASPHALT_MEAN = 0.105;
const float GRASS_MEAN = 0.085;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 colour = texture(photo, UV).rgb * 0.66;
	// Im Luftbild sind die Schatten vom Aufnahmetag eingebrannt. Sie werden aufgehellt und entbläut, sonst
	// liegen sie doppelt unter den gerechneten Schatten.
	float luma = dot(colour, vec3(0.2126, 0.7152, 0.0722));
	float shaded = exp(-luma * 26.0);
	float away = length(VERTEX);
	vec2 p = world_pos.xz;
	vec3 n = normalize(world_normal);
	float flat_ground = smoothstep(0.93, 0.98, n.y);
	float green = smoothstep(0.0, 0.016, colour.g - max(colour.r * 1.02, colour.b * 1.05));
	float water = smoothstep(-0.15, -0.35, world_pos.y) * smoothstep(0.075, 0.035, luma) * (1.0 - smoothstep(0.004, 0.02, colour.g - colour.r)) * flat_ground;
	colour = mix(colour, vec3(luma), 0.45 * shaded) * (1.0 + 3.0 * shaded * (1.0 - water));
	// Tonwerte zusammenrücken: Boden liegt in Wirklichkeit selten unter 8 % Rückstrahlung. Ohne das wirken dunkle Stellen
	// des Bildes wie Löcher, erst recht unter den gerechneten Schatten.
	colour = mix(pow(colour, vec3(0.78)) * 0.72, colour, water);
	luma = dot(colour, vec3(0.2126, 0.7152, 0.0722));
	// Das Bild hat einen Stich ins Violette. Wege und Plätze werden fast grau, Grünes bekommt die Farbe echten Rasens.
	vec3 paved = mix(colour, luma * vec3(0.97, 1.02, 0.9), 0.94);
	// Dächer behalten ihr Rot.
	paved = mix(paved, colour, smoothstep(1.35, 1.8, colour.r / max(colour.g, 0.001)) * (1.0 - flat_ground * 0.4));
	vec3 lawn = mix(colour, luma * vec3(0.94, 1.12, 0.42), 0.55) * 0.92;
	colour = mix(paved, lawn, green);

	float near = 1.0 - smoothstep(35.0, 170.0, away);
	float fade = (1.0 - smoothstep(25.0, 75.0, away)) * flat_ground;
	float rough = 0.95;
	float spec = 0.08;
	float cavity = 0.0;
	if (near > 0.0 && flat_ground > 0.0) {
		// Je Bildpunkt wird nur die Textur gelesen, die gebraucht wird. Am Übergang entscheidet die Mehrheit.
		vec2 dx = dFdx(p);
		vec2 dy = dFdy(p);
		float patches = tv_noise(p * 0.31);
		vec3 grain;
		if (green > 0.5) {
			grain = textureGrad(rasen_farbe, p / 1.7, dx / 1.7, dy / 1.7).rgb;
#if CURRENT_RENDERER != RENDERER_MOBILE
			grain = mix(grain, textureGrad(rasen_farbe, p.yx / 2.9 + 0.23, dx.yx / 2.9, dy.yx / 2.9).rgb, smoothstep(0.38, 0.62, patches));
#endif
			grain /= GRASS_MEAN * vec3(1.15, 1.0, 1.0);
		} else {
			grain = textureGrad(asphalt_farbe, p / 2.4, dx / 2.4, dy / 2.4).rgb;
#if CURRENT_RENDERER != RENDERER_MOBILE
			grain = mix(grain, textureGrad(asphalt_farbe, p.yx / 3.7 + 0.41, dx.yx / 3.7, dy.yx / 3.7).rgb, smoothstep(0.38, 0.62, patches));
#endif
			grain = vec3(dot(grain, vec3(0.333))) / ASPHALT_MEAN;
		}
		colour *= mix(vec3(1.0), grain * (0.86 + 0.28 * patches), near * flat_ground * (1.0 - water));
	}
	if (fade > 0.0) {
		vec2 dx = dFdx(p);
		vec2 dy = dFdy(p);
		vec4 relief = green > 0.5 ? textureGrad(rasen_relief, p / 1.7, dx / 1.7, dy / 1.7) : textureGrad(asphalt_relief, p / 2.4, dx / 2.4, dy / 2.4);
		vec2 slope = (relief.rg * 2.0 - 1.0) * fade * mix(0.9, 1.4, green) * (1.0 - water);
		n = normalize(vec3(n.x + slope.x, n.y, n.z + slope.y));
		cavity = (1.0 - relief.a) * fade;
		rough = mix(rough, relief.b, fade * 0.6);
	}
	if (flat_ground < 1.0 && n.y > 0.25) {
		// Ziegelreihen auf geneigten Dächern, längs zur Traufe
		vec2 down = normalize(world_normal.xz + vec2(0.0001));
		float along = dot(p, vec2(-down.y, down.x));
		float row = world_pos.y / (0.34 * sqrt(max(1.0 - n.y * n.y, 0.04)));
		float sharp = 1.0 - smoothstep(25.0, 110.0, away);
		float tile = smoothstep(0.0, 0.16, fract(row)) * (0.75 + 0.25 * sin((along / 0.3 + 0.5 * floor(row)) * 6.2832));
		float one = tv_hash(vec2(floor(row), floor(along / 0.3 + 0.5 * floor(row))));
		colour *= mix(1.0, (0.62 + 0.40 * tile) * (0.88 + 0.24 * one), sharp * (1.0 - flat_ground));
		rough = 0.82;
	}
	tv_weather(colour, rough, spec, n, world_pos, cavity, green > 0.5 ? 0.35 : 0.6, green < 0.5 && water < 0.5, TIME, fade);
	if (water > 0.0) {
		vec2 wave = vec2(tv_noise(p * 0.9 + TIME * vec2(0.5, 0.2)) - tv_noise(p * 0.9 + vec2(0.6, 0.0) + TIME * vec2(0.5, 0.2)),
			tv_noise(p * 1.3 - TIME * vec2(0.3, 0.4)) - tv_noise(p * 1.3 + vec2(0.0, 0.6) - TIME * vec2(0.3, 0.4)));
		n = normalize(mix(n, vec3(wave.x * 0.16, 1.0, wave.y * 0.16), water * (1.0 - smoothstep(60.0, 400.0, away) * 0.7)));
		colour = mix(colour, vec3(0.012, 0.022, 0.020), water);
		rough = mix(rough, 0.06, water);
		spec = mix(spec, 0.6, water);
	}
	ALBEDO = colour;
	ROUGHNESS = rough;
	SPECULAR = spec;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
