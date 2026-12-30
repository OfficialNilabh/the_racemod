shader_type spatial;
// Racing line: a thin, sharp camera-facing ribbon along the path through the gates, with small chevrons running in
// the direction of flight. No wide glow: it is a line, not a tube. White (owner 2026-12-30: "on smaller tracks the race line is
// a different color keep it consistent white"), but on a light floor it keeps the lap gradient in a dark outline (same day: "lets
// just keep the old line when over light background").
// Mesh (guide.gd): two vertices per sample, both ON the path. NORMAL = path direction, UV.x = metres along the
// lap (0 at the first gate, negative on the run-up from the start pad), UV.y = -1 / +1 for the two sides,
// COLOR = lap gradient (drawn on light floors), its alpha the cover.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, world_vertex_coords;

uniform float half_width = 0.045;
// Half width on screen in pixels at 1080p: never thinner than min_pixels, never wider than max_pixels.
uniform float min_pixels = 1.1;
uniform float max_pixels = 4.0;
uniform float intensity = 2.2;
uniform float near_fade_begin = 0.6;
uniform float near_fade_end = 2.2;
uniform float dash_period = 2.0;
uniform float dash_speed = 5.0;
// Progress in metres along the lap: the stretch being flown runs from active_from to active_from + leg_length,
// and the line is drawn up to active_from + window_length. preview = 1 shows the whole lap (menu, editor).
uniform float active_from = 0.0;
uniform float leg_length = 10.0;
uniform float window_length = 30.0;
uniform float loop_length = 0.0;
uniform float preview = 1.0;
uniform float fade_length = 2.0;
// 1 on a court with a light floor (zones "pale"): the line gets a dark outline, the coloured core keeps its width.
uniform float pale = 0.0;
const float OUTLINE = 2.2;
// Seconds the chevrons go by; below 0 the time of the game (a replay runs them on its own).
uniform float clock = -1.0;

varying float v_dist;
varying float v_thin;

float along(float s) {
	float rel = s - active_from;
	if (loop_length > 0.0 && s >= 0.0 && active_from >= 0.0) {
		rel = mod(rel, loop_length);
	}
	return rel;
}

float window(float s) {
	if (preview > 0.5) {
		return 1.0;
	}
	float rel = along(s);
	if (rel < 0.0) {
		return 0.0;
	}
	return smoothstep(0.0, fade_length * 0.5, rel) * (1.0 - smoothstep(window_length - fade_length, window_length, rel));
}

void vertex() {
	vec3 tangent = normalize(NORMAL);
	vec3 to_camera = CAMERA_POSITION_WORLD - VERTEX;
	float dist = max(length(to_camera), 1e-4);
	// Orthographic view (editor, numpad 5): every point looks along the camera's axis and a pixel is the same size
	// everywhere, so face the view direction instead of the camera position.
	bool ortho = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 view_dir = ortho ? normalize(INV_VIEW_MATRIX[2].xyz) : to_camera / dist;
	vec3 side = cross(tangent, view_dir);
	float side_length = length(side);
	if (side_length > 1e-3) {
		side /= side_length;
	} else {
		side = normalize(cross(tangent, abs(tangent.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	}
	float pixel = (ortho ? 1.0 : dist) * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float res = max(VIEWPORT_SIZE.y / 1080.0, 1.0);
	float drawn = clamp(half_width, pixel * min_pixels * res, pixel * max_pixels * res) * mix(1.0, OUTLINE, pale);
	if ((!ortho && dist < near_fade_begin) || window(UV.x) <= 0.001) {
		drawn = 0.0;
	}
	VERTEX += side * drawn * UV.y;
	v_dist = dist;
	v_thin = min(half_width * mix(1.0, OUTLINE, pale) / max(drawn, 1e-6), 1.0);
}

void fragment() {
	float w = window(UV.x);
	if (w <= 0.001) {
		discard;
	}
	float across = abs(UV.y);
	float aa = fwidth(across) + 1e-4;
	// Sharp edge, one anti-aliased pixel wide.
	float body = 1.0 - smoothstep(1.0 - 2.0 * aa, 1.0, across);
	float core = 1.0 - smoothstep(0.38 - aa, 0.38 + aa, across);

	float rel = along(UV.x);
	float current = preview > 0.5 ? 1.0 : 1.0 - smoothstep(leg_length, leg_length + fade_length, rel);

	// Chevrons: the centre leads the edges, so they point along the direction of flight.
	float phase = (UV.x + across * dash_period * 0.18 - (clock >= 0.0 ? clock : TIME) * dash_speed) / dash_period;
	float fw = fwidth(phase);
	float band = fract(phase);
	float chevron = smoothstep(0.0, 0.5, band) * (1.0 - smoothstep(0.5, 0.54 + fw, band));
	float dash_visible = 1.0 - smoothstep(0.2, 0.45, fw);
	float flow = mix(1.0, 0.45 + 0.55 * chevron, dash_visible * mix(0.35, 0.8, current));

	vec3 color = vec3(mix(0.5, 1.0, core));
	float level = mix(0.5, 1.0, current);
	float fade = smoothstep(near_fade_begin, near_fade_end, v_dist);
	float cover = body * w * fade * mix(sqrt(v_thin), 1.0, preview) * COLOR.a;
	ALBEDO = color * (intensity * level * flow * cover);
	// Mostly additive, with enough cover in the core that it still reads against a bright sky.
	ALPHA = clamp(core * 0.55 * level * cover, 0.0, 1.0);
	if (pale > 0.5) {
		float inner = 1.0 - smoothstep(1.0 / OUTLINE - 0.6 * aa, 1.0 / OUTLINE + 0.4 * aa, across);
		vec3 dark = vec3(0.012, 0.018, 0.05);
		vec3 lit = mix(COLOR.rgb, vec3(1.0), 0.06) * (0.62 * level * flow);
		float solid = clamp(cover * mix(0.8, 1.0, current), 0.0, 1.0);
		ALBEDO = mix(dark, lit, inner) * solid;
		ALPHA = solid;
	}
}
