shader_type spatial;
// Gelände und Dächer mit dem Luftbild des Pakets, aus der Nähe mit Körnung und Relief.
#include "common.gdshaderinc"

uniform sampler2D photo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D grain : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rasen_relief : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 colour = texture(photo, UV).rgb * 0.79;
	// Im Luftbild sind die Schatten vom Aufnahmetag eingebrannt. Sie werden aufgehellt und entbläut, sonst
	// liegen sie doppelt unter den gerechneten Schatten.
	float luma = dot(colour, vec3(0.2126, 0.7152, 0.0722));
	float shaded = exp(-luma * 26.0);
	colour = mix(colour, vec3(luma), 0.45 * shaded) * (1.0 + 2.2 * shaded);
	colour *= texture(grain, UV2).rgb * 1.12;
	float green = smoothstep(0.0, 0.025, colour.g - max(colour.r, colour.b));
	vec3 n = normalize(world_normal);
	float fade = 1.0 - smoothstep(20.0, 60.0, length(VERTEX));
	float cavity = 0.0;
	if (n.y > 0.97 && fade > 0.0) {
		vec4 relief = green > 0.5 ? texture(rasen_relief, world_pos.xz / 2.2) : texture(asphalt_relief, world_pos.xz / 3.0);
		vec2 slope = (relief.rg * 2.0 - 1.0) * fade;
		n = normalize(vec3(slope.x, 1.0, slope.y));
		cavity = (1.0 - relief.a) * fade;
	}
	float rough = 0.95;
	float spec = 0.08;
	tv_weather(colour, rough, spec, n, world_pos, cavity, green > 0.5 ? 0.35 : 0.6, world_pos.y < 1.0 && green < 0.5, TIME, fade);
	ALBEDO = colour;
	ROUGHNESS = rough;
	SPECULAR = spec;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
