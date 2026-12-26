shader_type spatial;
// Stämme und Äste. UV: um den Stamm herum und die Höhe in m.
#include "common.gdshaderinc"

uniform sampler2D rinde_farbe : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rinde_relief : filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec4 relief = texture(rinde_relief, UV);
	ALBEDO = texture(rinde_farbe, UV).rgb * mix(0.9, 0.55, tv_wetness) * vec3(1.0, 0.95, 0.88);
	ROUGHNESS = relief.b;
	SPECULAR = 0.1;
	AO = relief.a;
}
