shader_type spatial;
// Regentropfen oder Schneeflocken auf der Frontscheibe, der Scheibenwischer, der sie wegräumt, und die schwache
// Spiegelung des Pults. Glas wirft rund 8 % zurück: Am Tag fällt das kaum auf, nachts leuchten die Anzeigen darin.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth : hint_depth_texture, filter_nearest;
uniform float amount = 1.0;
uniform bool snow = false;
// Läuft der Wischer, zählt wipe_time die Sekunden seit dem Einschalten, sonst rest_time die Sekunden seit dem Aus.
uniform bool wiping = false;
uniform float wipe_time = 0.0;
uniform float rest_time = 100.0;
uniform float aspect = 2.0;
// Pultkante im Bild (0 oben), darüber spiegelt die Scheibe, was darunter liegt. Kleiner 0: keine Spiegelung.
uniform float mirror_line = -1.0;
// Ohne laufenden Wischer liegt das Blatt still, das zeigt das Modell des Wagens.
uniform bool blade_in_view = true;
global uniform float tv_night;

const float SWEEP = 0.95;          // größter Winkel aus der Senkrechten in rad
const float SPEED = 3.2;           // rad/s im Phasenraum
const vec2 PIVOT = vec2(0.0, 1.22);
const vec2 REACH = vec2(0.30, 1.12);
// Was näher liegt, gehört zum Fahrerstand. Säulen und Pult bekommen keine Tropfen.
const float CAB_M = 2.3;

float tv_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Sekunden, seit das Wischblatt zuletzt über diese Stelle gefahren ist.
float tv_age(vec2 p) {
	vec2 v = vec2(p.x, PIVOT.y - p.y);
	float r = length(v);
	float angle = atan(v.x, v.y);
	float swept = step(REACH.x, r) * step(r, REACH.y) * step(abs(angle), SWEEP);
	if (swept < 0.5) {
		return 1000.0;
	}
	if (!wiping) {
		// Nach dem Ausschalten wächst der Belag wieder.
		return rest_time < 100.0 ? rest_time + 0.6 : 1000.0;
	}
	float phase = SPEED * wipe_time;
	float a = asin(clamp(angle / SWEEP, -1.0, 1.0));
	float since = min(mod(phase - a, 6.28318), mod(phase - (3.14159 - a), 6.28318));
	return wipe_time < 6.28318 / SPEED && since > phase ? 1000.0 : since / SPEED;
}

void fragment() {
	vec4 behind_glass = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth, SCREEN_UV, 0.0).r, 1.0);
	if (length(behind_glass.xyz / behind_glass.w) < CAB_M) {
		discard;
	}
	vec2 p = vec2((UV.x - 0.5) * aspect, UV.y);
	float age = tv_age(p);
	vec4 drop = vec4(0.0);
	for (int layer = 0; layer < 2; layer++) {
		float size = layer == 0 ? 0.055 : 0.032;
		vec2 cell = floor(p / size + float(layer) * 7.0);
		vec2 f = fract(p / size + float(layer) * 7.0);
		float seed = tv_hash(cell + float(layer) * 31.0);
		float appear = tv_hash(cell + 5.0) * (snow ? 9.0 : 6.0) / max(amount, 0.05);
		if (amount <= 0.0 || seed > 0.55 || age < appear) {
			continue;
		}
		vec2 centre = vec2(tv_hash(cell + 2.0), tv_hash(cell + 3.0)) * 0.6 + 0.2;
		float radius = 0.12 + 0.22 * tv_hash(cell + 4.0);
		vec2 away = (f - centre) / radius;
		away.y *= snow ? 1.0 : 0.85;
		float d = length(away);
		if (d > 1.0) {
			continue;
		}
		if (snow) {
			drop = vec4(vec3(0.85, 0.88, 0.94) * mix(1.0, 0.12, tv_night), smoothstep(1.0, 0.3, d) * 0.85);
		} else {
			vec3 behind = textureLod(screen, SCREEN_UV + away * radius * size * vec2(0.9, 1.6), 0.0).rgb;
			float rim = smoothstep(0.55, 1.0, d);
			float shine = smoothstep(0.45, 0.0, length(away - vec2(-0.35, -0.45)));
			// Der Glanzpunkt ist nur so hell wie das, was dahinter liegt. Die Tropfen bleiben halb durchsichtig,
			// weil Lichtkegel und Scheiben im Bildspeicher dahinter fehlen.
			float light = dot(behind, vec3(0.333));
			drop = vec4(behind * (1.0 - 0.45 * rim) + vec3(shine * (0.02 + 0.7 * light)), smoothstep(1.0, 0.85, d) * 0.65);
		}
	}
	// Wischer: Arm und Blatt
	float angle = wiping ? SWEEP * sin(SPEED * wipe_time) : -SWEEP;
	vec2 way = vec2(sin(angle), -cos(angle));
	vec2 v = p - PIVOT;
	float along = dot(v, way);
	float side = abs(v.x * way.y - v.y * way.x);
	float arm = step(0.0, along) * step(along, REACH.y * 0.72) * step(side, 0.004);
	float blade = step(REACH.x, along) * step(along, REACH.y) * step(side, 0.007);
	vec4 glass = vec4(0.0);
	float above = mirror_line - SCREEN_UV.y;
	if (above > 0.0 && mirror_line + above < 1.0) {
		// Am Tag schwächer: Draußen ist es viel heller als auf dem Pult.
		// Das Auge stellt auf die Strecke scharf, die Spiegelung ist deshalb weich und nie heller als eine Lampe im Nebel.
		vec3 desk = textureLod(screen, vec2(SCREEN_UV.x, mirror_line + above), 4.0).rgb;
		glass = vec4(min(desk, vec3(0.6)), mix(0.04, 0.09, tv_night));
	}
	if (blade_in_view && max(arm, blade) > 0.0) {
		ALBEDO = blade > 0.0 ? vec3(0.008) : vec3(0.025);
		ALPHA = 1.0;
	} else if (drop.a > 0.0 || glass.a > 0.0) {
		// Tropfen liegen über der Spiegelung.
		float cover = drop.a + glass.a * (1.0 - drop.a);
		ALBEDO = (drop.rgb * drop.a + glass.rgb * glass.a * (1.0 - drop.a)) / cover;
		ALPHA = cover;
	} else {
		discard;
	}
}
