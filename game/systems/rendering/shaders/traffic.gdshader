shader_type spatial;
// Straßenfahrzeuge. Farbe in den Eckpunkten; der Alphakanal nennt den Teil in Zwanzigsteln:
// 20 Lack in Instanzfarbe, 0 unverändert matt, 2 Glas, 4 fester Lack, 6 Bremslicht, 7 Blinker links, 8 Blinker rechts, 10 Scheinwerfer,
// 12 und 13 Blaulicht im Wechsel. INSTANCE_CUSTOM: Lackfarbe und 1 + Lichter wie in TvSnapshot (LIGHT_…).
#include "common.gdshaderinc"

varying vec3 world_normal;
varying vec4 paint;
varying flat vec3 tint;
varying flat int lights;
varying flat float phase;

void vertex() {
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	paint = COLOR;
	tint = INSTANCE_CUSTOM.rgb;
	lights = int(INSTANCE_CUSTOM.a + 0.5) - 1;
	phase = fract(float(INSTANCE_ID) * 0.37);
}

void fragment() {
	int part = int(paint.a * 20.0 + 0.5);
	vec3 colour = tv_linear(paint.rgb * (part == 20 ? tint : vec3(1.0)));
	bool lacquer = part == 20 || part == 4;
	float rough = lacquer ? 0.28 : part == 2 ? 0.08 : 0.75;
	vec3 glow = vec3(0.0);
	float blink = step(0.5, fract(TIME * 1.4 + phase));
	if (part == 10) {
		glow = colour * (0.05 + tv_night * 5.0);
	} else if (part == 6) {
		glow = colour * (tv_night * 0.9 + ((lights & 2) != 0 ? 3.5 : 0.0));
	} else if (part == 7) {
		glow = (lights & 4) != 0 ? colour * blink * 5.0 : vec3(0.0);
	} else if (part == 8) {
		glow = (lights & 8) != 0 ? colour * blink * 5.0 : vec3(0.0);
	} else if (part == 12 || part == 13) {
		// Doppelblitz, die beiden Seiten abwechselnd
		float t = fract(TIME * 2.0 + (part == 13 ? 0.5 : 0.0));
		float flash = step(t, 0.10) + step(0.18, t) * step(t, 0.28);
		glow = (lights & 1) != 0 ? vec3(0.05, 0.22, 1.0) * flash * 14.0 : vec3(0.0);
	}
	float snow = tv_snow * smoothstep(0.6, 0.9, normalize(world_normal).y) * (part == 0 || lacquer ? 0.8 : 0.0);
	ALBEDO = mix(colour, vec3(0.78, 0.81, 0.86), snow);
	ROUGHNESS = mix(mix(rough, rough * 0.5, tv_wetness), 0.6, snow);
	METALLIC = part == 20 ? 0.15 : 0.0;
	SPECULAR = 0.5;
	EMISSION = glow;
}
