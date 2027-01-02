shader_type spatial;
// Fahrgastraum der Wagen. Indirektes Licht und die Deckenleuchten werden nicht gerechnet, deshalb gibt jede Fläche
// einen Teil ihrer eigenen Farbe selbst ab. So bleiben Sitze, Boden und Wände auch nachts zu unterscheiden.
#include "common.gdshaderinc"

uniform float day_glow = 0.25;
uniform float night_glow = 0.75;
uniform float power = 1.0;
// Verkleidung im Fahrerraum (CAB_LINING und CAB_LINING_LIGHT in tools/godot/model_vehicle.gd). Dort brennt nachts kein Licht.
const vec3 CAB_LINING = vec3(0.290, 0.275, 0.314);
const vec3 CAB_LINING_LIGHT = vec3(0.788, 0.784, 0.769);

void fragment() {
	vec3 colour = tv_linear(COLOR.rgb);
	ALBEDO = colour;
	ROUGHNESS = 0.95;
	SPECULAR = 0.0;
	float cab = 1.0 - step(0.02, min(distance(COLOR.rgb, CAB_LINING), distance(COLOR.rgb, CAB_LINING_LIGHT)));
	EMISSION = colour * mix(day_glow, night_glow * (1.0 - cab) * power, tv_night) * vec3(1.0, 0.93, 0.80);
}
