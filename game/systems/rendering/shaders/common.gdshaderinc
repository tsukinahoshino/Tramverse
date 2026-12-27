// Gemeinsames für die Shader der Stadt: Wetter und Rauschen.
global uniform float tv_wetness;
global uniform float tv_snow;
global uniform float tv_night;
global uniform float tv_frost;

float tv_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float tv_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(tv_hash(i), tv_hash(i + vec2(1.0, 0.0)), f.x), mix(tv_hash(i + vec2(0.0, 1.0)), tv_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec3 tv_linear(vec3 srgb) {
	return mix(pow((srgb + vec3(0.055)) / 1.055, vec3(2.4)), srgb / 12.92, lessThan(srgb, vec3(0.04045)));
}

// Ringe von Regentropfen als Neigung in der waagerechten Ebene.
vec2 tv_ripples(vec2 p, float time) {
	vec2 slope = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		vec2 q = p * (i == 0 ? 2.3 : 3.1) + float(i) * 17.3;
		vec2 cell = floor(q);
		vec2 away = fract(q) - (vec2(tv_hash(cell + 1.3), tv_hash(cell + 7.1)) * 0.5 + 0.25);
		float d = length(away);
		float phase = fract(time * 1.1 + tv_hash(cell));
		float ring = phase * 0.45;
		slope += away / max(d, 0.001) * sin((d - ring) * 55.0) * smoothstep(0.07, 0.0, abs(d - ring)) * (1.0 - phase);
	}
	return slope * 0.3;
}

// Nässe, Pfützen und Schnee. n ist die Normale in Weltkoordinaten, cavity 0..1 die Tiefe im Relief,
// porosity wie stark die Oberfläche nass nachdunkelt, puddles nur auf ebenem Boden.
void tv_weather(inout vec3 albedo, inout float rough, inout float spec, inout vec3 n, vec3 world, float cavity, float porosity, bool puddles, float time, float fade) {
	if (tv_wetness > 0.001) {
		albedo *= 1.0 - 0.45 * porosity * tv_wetness;
		rough = mix(rough, 0.28, tv_wetness * 0.75);
		spec = mix(spec, 0.45, tv_wetness);
		if (puddles && n.y > 0.97) {
			float low = tv_noise(world.xz * 0.23) * 0.65 + tv_noise(world.xz * 1.1) * 0.35 + cavity * 0.3;
			float puddle = smoothstep(0.60, 0.66, low) * smoothstep(0.35, 1.0, tv_wetness);
			if (puddle > 0.0) {
				vec2 slope = tv_ripples(world.xz, time) * fade;
				n = normalize(mix(n, normalize(vec3(-slope.x, 1.0, -slope.y)), puddle));
				albedo *= 1.0 - 0.35 * puddle;
				rough = mix(rough, 0.02, puddle);
				spec = mix(spec, 0.9, puddle);
			}
		}
	}
	// Raureif: überall ein Hauch, oben und in Vertiefungen mehr.
	if (tv_frost > 0.001) {
		float rime = tv_frost * clamp(0.10 + 0.42 * smoothstep(0.2, 0.95, n.y) * (0.45 + 0.75 * tv_noise(world.xz * 2.1)) + cavity * 0.15, 0.0, 0.7);
		albedo = mix(albedo, vec3(0.74, 0.79, 0.86), rime);
		rough = mix(rough, 0.5, rime);
	}
	float snow = tv_snow * smoothstep(0.55, 0.85, n.y);
	if (snow > 0.001) {
		float patchy = tv_noise(world.xz * 0.9) * 0.55 + tv_noise(world.xz * 5.0) * 0.45;
		float cover = clamp((snow * 1.55 - patchy * 0.75 + cavity * 0.25) * 2.0, 0.0, 1.0);
		albedo = mix(albedo, vec3(0.78, 0.81, 0.86), cover);
		rough = mix(rough, 0.55, cover);
		spec = mix(spec, 0.3, cover);
		n = normalize(mix(n, vec3(0.0, 1.0, 0.0), cover * 0.7));
	}
}
