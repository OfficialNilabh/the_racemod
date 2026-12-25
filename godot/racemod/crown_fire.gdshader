shader_type canvas_item;
render_mode blend_add;   // light, the way a glowing flame adds to what is behind it
// The Ranked crown's fire (owner 2026-12-18: "similar to something like maxed out coc gear", with a picture of the
// maxed level badges): a soft glowing flame licking up from behind the crown, pale yellow-white inside through gold
// to orange, fading out at its edges (no hard bands, no outline), a few faint embers and a warm glow breathing
// behind. Drawn on a rect whose bottom middle sits behind the crown.

uniform float speed = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int k = 0; k < 3; k++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

// How "hot" a point is: 1 deep in the flame, 0 at its edge, below 0 outside. Wispy tongues rise from a base
// hidden behind the crown, swaying as they climb.
float heat(vec2 q, float t) {
	float y = q.y;                                   // 0 at the bottom, 1 at the top
	float x = q.x - 0.5;
	x += (noise(vec2(y * 4.0 - t * 2.6, 1.7)) - 0.5) * 0.22 * y;
	float ax = abs(x) * 2.0;                         // 0 in the middle, 1 at the sides
	float tongue = noise(vec2(x * 9.0, t * 2.0 - y * 1.5));
	float top = mix(0.9, 0.3, ax * ax) * (0.55 + 0.45 * tongue);
	float h = min((top - y) / max(top, 0.1) * 1.3, (1.0 - ax * 1.1) * 1.6);
	h += (fbm(vec2(q.x * 6.0, y * 4.5 - t * 3.6)) - 0.5) * 0.6 * y;
	h -= smoothstep(0.08, 0.0, y) * 0.9;
	h -= smoothstep(0.7, 0.97, y);                   // tips burn out before the top of the rect
	return h;
}

void fragment() {
	float t = TIME * speed;
	vec2 q = vec2(UV.x, 1.0 - UV.y);
	float h = heat(q, t);
	// Smooth, luminous: orange at the edge, gold, then pale yellow-white in the heart.
	vec3 c = mix(vec3(1.0, 0.42, 0.06), vec3(1.0, 0.78, 0.18), smoothstep(0.05, 0.4, h));
	c = mix(c, vec3(1.0, 0.97, 0.82), smoothstep(0.5, 0.92, h));
	float a = smoothstep(0.0, 0.16, h) * 0.97;
	// A soft halo just outside the flame.
	float halo = smoothstep(-0.2, 0.0, h) * (1.0 - a) * 0.3;
	// Warm glow behind, breathing.
	float pulse = 0.75 + 0.25 * sin(t * 3.1);
	float r = length((q - vec2(0.5, 0.28)) * vec2(1.0, 0.85));
	float glow = smoothstep(0.55, 0.0, r) * 0.45 * pulse;
	// Embers: a few faint sparks drifting up.
	float spark = 0.0;
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		float period = 1.0 + hash(vec2(fi, 3.0)) * 0.8;
		float life = fract(t / period + hash(vec2(fi, 7.0)));
		vec2 p = vec2(0.5 + (hash(vec2(fi, 1.0)) - 0.5) * 0.55 + sin(life * 6.0 + fi) * 0.05 * life, 0.35 + life * 0.75);
		float size = mix(0.035, 0.012, life);
		spark = max(spark, smoothstep(size, size * 0.2, length(q - p)) * (1.0 - life) * 0.9);
	}
	vec3 under = vec3(1.0, 0.72, 0.3);
	float under_a = max(max(glow, halo), spark);
	vec3 col = mix(under, c, a);
	COLOR = vec4(col, max(a, under_a)) * vec4(1.0, 1.0, 1.0, COLOR.a);
}
