shader_type spatial;
// Belag zwischen und neben den Schienen. Die Oberflächenart steht als Farbe in den Eckpunkten (scene.py im Import).
#include "common.gdshaderinc"

uniform sampler2D asphalt_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kopfstein_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kopfstein_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gehweg_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gehweg_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beton_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beton_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D schotter_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D schotter_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rasen_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rasen_relief : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;
// 0 Asphalt, 1 Beton, 2 Pflaster, 3 Rasen, 4 Schotter, 5 unbekannt, 6 Gehwegplatten
varying flat float kind;
varying flat vec3 tone;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	const vec3 KNOWN[8] = vec3[](vec3(92.0, 92.0, 94.0), vec3(150.0, 149.0, 145.0), vec3(126.0, 120.0, 114.0), vec3(96.0, 116.0, 72.0),
		vec3(112.0, 106.0, 100.0), vec3(108.0, 107.0, 106.0), vec3(158.0, 154.0, 148.0), vec3(122.0, 126.0, 112.0));
	float best = 1000.0;
	kind = 5.0;
	for (int i = 0; i < 8; i++) {
		float d = distance(COLOR.rgb * 255.0, KNOWN[i]);
		if (d < best) {
			best = d;
			kind = i == 7 ? 3.0 : float(i);
		}
	}
	tone = COLOR.rgb;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	vec3 colour;
	vec4 relief;
	float porosity = 0.7;
	if (kind < 0.5) {
		colour = textureGrad(asphalt_farbe, p / 3.0, dx / 3.0, dy / 3.0).rgb;
		relief = textureGrad(asphalt_relief, p / 3.0, dx / 3.0, dy / 3.0);
	} else if (kind < 1.5) {
		colour = textureGrad(beton_farbe, p / 3.0, dx / 3.0, dy / 3.0).rgb;
		relief = textureGrad(beton_relief, p / 3.0, dx / 3.0, dy / 3.0);
	} else if (kind < 2.5) {
		colour = textureGrad(kopfstein_farbe, p / 2.0, dx / 2.0, dy / 2.0).rgb;
		relief = textureGrad(kopfstein_relief, p / 2.0, dx / 2.0, dy / 2.0);
		porosity = 0.45;
	} else if (kind < 3.5) {
		colour = textureGrad(rasen_farbe, p / 2.2, dx / 2.2, dy / 2.2).rgb;
		relief = textureGrad(rasen_relief, p / 2.2, dx / 2.2, dy / 2.2);
		porosity = 0.35;
	} else if (kind < 4.5) {
		colour = textureGrad(schotter_farbe, p / 1.6, dx / 1.6, dy / 1.6).rgb;
		relief = textureGrad(schotter_relief, p / 1.6, dx / 1.6, dy / 1.6);
		porosity = 0.5;
	} else if (kind < 5.5) {
		// Unbekannte Oberfläche: neutrale, glatte Fläche in der Farbe des Pakets, keine bestimmte Bauart.
		colour = textureGrad(beton_farbe, p / 3.0, dx / 3.0, dy / 3.0).rgb * tv_linear(tone) / 0.33;
		relief = textureGrad(beton_relief, p / 3.0, dx / 3.0, dy / 3.0);
	} else {
		colour = textureGrad(gehweg_farbe, p / 1.8, dx / 1.8, dy / 1.8).rgb;
		relief = textureGrad(gehweg_relief, p / 1.8, dx / 1.8, dy / 1.8);
	}
	float fade = 1.0 - smoothstep(25.0, 80.0, length(VERTEX));
	vec2 slope = (relief.rg * 2.0 - 1.0) * fade;
	vec3 n = normalize(vec3(slope.x, 1.0, slope.y));
	float rough = relief.b;
	float spec = 0.18;
	tv_weather(colour, rough, spec, n, world_pos, 1.0 - relief.a, porosity, true, TIME, fade);
	ALBEDO = colour;
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = relief.a;
	AO_LIGHT_AFFECT = 0.4;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
