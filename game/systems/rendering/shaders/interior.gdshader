shader_type spatial;
// Fahrgastraum der Wagen. Indirektes Licht und die Deckenleuchten werden nicht gerechnet, deshalb gibt jede Fläche
// einen Teil ihrer eigenen Farbe selbst ab. So bleiben Sitze, Boden und Wände auch nachts zu unterscheiden.
#include "common.gdshaderinc"

uniform float day_glow = 0.25;
uniform float night_glow = 0.75;

void fragment() {
	vec3 colour = tv_linear(COLOR.rgb);
	ALBEDO = colour;
	ROUGHNESS = 0.95;
	SPECULAR = 0.0;
	EMISSION = colour * mix(day_glow, night_glow, tv_night) * vec3(1.0, 0.93, 0.80);
}
