shader_type spatial;
// Ausstattung an der Strecke und Figuren. Farbe in den Eckpunkten; der Alphakanal sagt, was der Teil ist:
// 1.0 Instanzfarbe übernehmen (Lack, Kleidung), 0.5 nachts leuchten (Lampen, Scheinwerfer), 0.0 unverändert.
#include "common.gdshaderinc"

uniform float roughness : hint_range(0.0, 1.0) = 0.7;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float glow = 4.0;
uniform float snow_cover = 1.0;

varying vec3 world_normal;
varying vec4 paint;
varying vec3 instance_tint;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	paint = COLOR;
	instance_tint = INSTANCE_CUSTOM.a > 0.5 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
}

void fragment() {
	float tinted = step(0.75, paint.a);
	float lamp = step(0.25, paint.a) * (1.0 - tinted);
	vec3 colour = tv_linear(paint.rgb * mix(vec3(1.0), instance_tint, tinted));
	float rough = mix(roughness, roughness * 0.5, tv_wetness);
	float snow = tv_snow * snow_cover * smoothstep(0.6, 0.9, normalize(world_normal).y) * (1.0 - lamp) * step(0.3, tv_noise(world_pos.xz * 4.0));
	colour = mix(colour, vec3(0.78, 0.81, 0.86), snow);
	ALBEDO = colour;
	ROUGHNESS = mix(rough, 0.6, snow);
	METALLIC = metallic;
	EMISSION = tv_linear(paint.rgb) * lamp * (0.05 + tv_night * glow);
}
