shader_type spatial;
render_mode unshaded, cull_disabled;
// Fahrdraht: liegendes und stehendes Band aus dem Stadtpaket, der Draht steckt in der Textur. Bei Frost liegt ein heller, ungleich dicker
// Eismantel darum, am stehenden Band hängen kurze Zapfen.
#include "common.gdshaderinc"

uniform sampler2D cross_section : source_color, filter_linear_mipmap, repeat_disable;
const float BAND_M = 0.15;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 wire = texture(cross_section, UV);
	vec3 colour = vec3(0.010, 0.010, 0.011);
	float alpha = wire.a;
	if (tv_frost > 0.001) {
		vec2 side = abs(world_normal.y) > 0.7 ? vec2(1.0, 0.7) : vec2(-world_normal.z, world_normal.x);
		float along = dot(world_pos.xz, side);
		// Dicker Mantel: dieselbe Textur, breiter gezogen.
		float thick = mix(0.50, 0.30, tv_noise(vec2(along * 2.3, 3.0)));
		float coat = texture(cross_section, vec2(0.5 + (UV.x - 0.5) * thick, UV.y)).a;
		float ice = 0.0;
		if (abs(world_normal.y) < 0.7) {
			float cell = floor(along * 14.0);
			float reach = 0.012 + 0.055 * pow(tv_hash(vec2(cell, 5.0)), 2.0);
			float down = (0.5 - UV.x) * BAND_M;
			float slim = 0.34 * (1.0 - clamp(down / reach, 0.0, 1.0));
			float near = 1.0 - smoothstep(0.10, 0.45, fwidth(along * 14.0));
			ice = step(0.0, down) * smoothstep(slim, slim * 0.5, abs(fract(along * 14.0) - 0.5)) * step(down, reach) * near;
		}
		float cover = max(coat * 0.95, ice * 0.85) * tv_frost;
		float glint = 0.80 + 0.35 * tv_noise(vec2(along * 31.0, UV.x * 9.0));
		colour = mix(colour, vec3(0.66, 0.76, 0.88) * glint * mix(1.0, 0.10, tv_night), clamp(cover * 1.2, 0.0, 1.0));
		alpha = max(alpha, cover);
	}
	ALBEDO = colour;
	ALPHA = alpha;
}
