shader_type spatial;
// Leuchtfeld eines Signals. glyph wie in contracts/catalogs/signals.*.json, die Zahl vergibt signal_view.gd.
render_mode unshaded;

uniform int glyph = 0;
uniform bool blink = false;

float tv_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;
	float lamp = 0.0;
	vec3 colour = vec3(1.0, 0.97, 0.90);
	if (glyph == 1) {                                   // Balken waagerecht
		lamp = step(tv_segment(p, vec2(-0.62, 0.0), vec2(0.62, 0.0)), 0.14);
	} else if (glyph == 2) {                            // Balken senkrecht
		lamp = step(tv_segment(p, vec2(0.0, -0.62), vec2(0.0, 0.62)), 0.14);
	} else if (glyph == 3) {                            // Balken nach rechts geneigt
		lamp = step(tv_segment(p, vec2(-0.45, -0.45), vec2(0.45, 0.45)), 0.14);
	} else if (glyph == 4) {                            // Balken nach links geneigt
		lamp = step(tv_segment(p, vec2(0.45, -0.45), vec2(-0.45, 0.45)), 0.14);
	} else if (glyph == 5) {                            // Punkt
		lamp = step(length(p), 0.24);
	} else if (glyph == 6) {                            // Dreieck, Spitze unten
		lamp = step(abs(p.x), (p.y + 0.55) * 0.6) * step(p.y, 0.45) * step(-0.55, p.y);
	} else if (glyph == 7) {                            // Buchstabe T
		lamp = max(step(tv_segment(p, vec2(-0.45, 0.45), vec2(0.45, 0.45)), 0.11), step(tv_segment(p, vec2(0.0, 0.45), vec2(0.0, -0.55)), 0.11));
	} else if (glyph == 8) {                            // weiße Leuchte
		lamp = step(length(p), 0.45);
	} else if (glyph == 9) {                            // Ring
		lamp = step(abs(length(p) - 0.45), 0.10);
	} else if (glyph == 10) {                           // rotes Licht
		lamp = step(length(p), 0.55);
		colour = vec3(1.0, 0.10, 0.06);
	} else if (glyph == 11) {                           // grünes Licht
		lamp = step(length(p), 0.55);
		colour = vec3(0.10, 1.0, 0.45);
	} else if (glyph >= 12 && glyph <= 15) {            // Winkel der Weichensignale: oben, rechts, links, unten
		vec2 q = glyph == 13 ? vec2(-p.y, p.x) : (glyph == 14 ? vec2(p.y, -p.x) : (glyph == 15 ? -p : p));
		lamp = step(min(tv_segment(q, vec2(-0.48, -0.15), vec2(0.0, 0.40)), tv_segment(q, vec2(0.48, -0.15), vec2(0.0, 0.40))), 0.12);
	} else if (glyph == 16) {                           // zwei Leuchten übereinander (V- und H-Signale)
		float a = step(length(p - vec2(0.0, 0.42)), 0.28);
		float b = step(length(p - vec2(0.0, -0.42)), 0.28);
		lamp = max(a, b);
		colour = a > 0.0 ? vec3(0.10, 1.0, 0.45) : vec3(1.0, 0.75, 0.10);
	} else if (glyph == 17) {                           // Buchstabe A
		lamp = max(step(min(tv_segment(p, vec2(-0.40, -0.55), vec2(0.0, 0.50)), tv_segment(p, vec2(0.40, -0.55), vec2(0.0, 0.50))), 0.11), step(tv_segment(p, vec2(-0.21, -0.12), vec2(0.21, -0.12)), 0.10));
	}
	if (glyph >= 112) {                                 // Winkel mit Balken: verschlossene Weiche
		int base = glyph - 100;
		vec2 q = base == 13 ? vec2(-p.y, p.x) : (base == 14 ? vec2(p.y, -p.x) : (base == 15 ? -p : p));
		lamp = step(min(tv_segment(q, vec2(-0.45, -0.02), vec2(0.0, 0.50)), tv_segment(q, vec2(0.45, -0.02), vec2(0.0, 0.50))), 0.11);
		lamp = max(lamp, step(tv_segment(q, vec2(-0.45, -0.45), vec2(0.45, -0.45)), 0.10));
	}
	if (blink && fract(TIME) > 0.5) {
		lamp = 0.0;
	}
	ALBEDO = mix(vec3(0.010, 0.010, 0.012), colour * 2.4, lamp);
}
