shader_type sky;
// Himmel mit Sonne, Mond, Wolken und Sternen. Die Werte setzt atmosphere.gd aus Sonnenstand und Wetter.

uniform vec3 zenith : source_color = vec3(0.25, 0.45, 0.80);
uniform vec3 horizon : source_color = vec3(0.75, 0.83, 0.90);
uniform vec3 below : source_color = vec3(0.40, 0.43, 0.38);
uniform vec3 sun_colour : source_color = vec3(1.0, 0.95, 0.85);
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform float sun_strength = 1.0;
uniform vec3 moon_direction = vec3(0.5, 0.6, 0.62);
uniform float moon_strength = 0.0;
uniform float cloudiness = 0.2;
uniform vec3 cloud_colour : source_color = vec3(1.0);
uniform float stars = 0.0;
uniform float drift = 0.0;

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

float tv_fbm(vec2 p) {
	float total = 0.0;
	float weight = 0.55;
	for (int i = 0; i < 5; i++) {
		total += tv_noise(p) * weight;
		p = p * 2.07 + vec2(11.3, 7.9);
		weight *= 0.5;
	}
	return total;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 colour = mix(horizon, zenith, pow(clamp(h, 0.0, 1.0), 0.55));
	colour = mix(colour, below, smoothstep(0.0, -0.10, h));
	float s = max(dot(d, sun_direction), 0.0);
	colour += sun_colour * sun_strength * (smoothstep(0.99980, 0.99992, s) * 24.0 + pow(s, 600.0) * 0.8 + pow(s, 10.0) * 0.14);
	if (moon_strength > 0.0) {
		float m = dot(d, moon_direction);
		colour += vec3(0.85, 0.88, 0.95) * moon_strength * (smoothstep(0.99985, 0.99993, m) * 1.6 + pow(max(m, 0.0), 300.0) * 0.08);
	}
	if (stars > 0.0 && h > 0.0) {
		vec2 grid = floor(d.xz / (h + 0.35) * 220.0);
		colour += vec3(step(0.9972, tv_hash(grid)) * stars * smoothstep(0.02, 0.25, h) * (0.35 + 0.65 * tv_hash(grid + 3.0)));
	}
	if (h > 0.0 && cloudiness > 0.0) {
		vec2 p = d.xz / (h + 0.11) * 1.15 + vec2(drift, drift * 0.37);
		float density = tv_fbm(p);
		float cover = smoothstep(0.92 - cloudiness, 1.16 - cloudiness * 0.75, density) * smoothstep(0.0, 0.10, h);
		vec3 cloud = cloud_colour * (0.78 + 0.45 * tv_fbm(p * 2.2 + 5.0));
		colour = mix(colour, cloud, cover);
	}
	COLOR = colour;
}
