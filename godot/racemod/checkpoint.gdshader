shader_type spatial;
// Highlight of the opening to fly through next: a thin bright band along the inside edges of the frame, nothing
// inside it. Seen from behind it is red (wrong way); chequered on the last gate.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec2 opening = vec2(1.5, 1.5);
uniform bool round_shape = false;
uniform bool arch_shape = false;
uniform bool wrong_way = false;
uniform bool finish = false;
uniform vec3 color : source_color = vec3(0.1, 0.9, 1.0);
uniform vec3 wrong_color : source_color = vec3(1.0, 0.12, 0.1);

// Signed distance (metres, negative inside) to the opening's outline.
float outline_distance(vec2 p) {
	vec2 half_size = opening * 0.5;
	if (round_shape) {
		// Ellipse, close enough for an outline a few centimetres wide.
		float r = min(half_size.x, half_size.y);
		return (length(p / half_size) - 1.0) * r;
	}
	if (arch_shape) {
		// Flat bottom, semicircle top.
		float r = half_size.x;
		float shoulder = half_size.y - r;
		if (p.y > shoulder && shoulder > -half_size.y) {
			return length(vec2(p.x, p.y - shoulder)) - r;
		}
	}
	vec2 d = abs(p) - half_size;
	return max(d.x, d.y);
}

void fragment() {
	vec2 p = (UV - 0.5) * opening;
	p.y = -p.y;
	float d = outline_distance(p);
	if (d > 0.0) {
		discard;
	}
	// Only a bright band along the inside edges of the opening: nothing moves and the opening itself stays clear.
	float scale = min(opening.x, opening.y);
	float line = scale * 0.035;
	float aa = fwidth(d) + 1e-4;
	float border = 1.0 - smoothstep(line - aa, line + aa, -d);
	if (border <= 0.001) {
		discard;
	}
	vec3 col = wrong_way ? wrong_color : color;
	if (finish && !wrong_way) {
		// Last gate of the race: the band is chequered.
		vec2 cell = floor(p / (scale * 0.07));
		col = mix(vec3(0.02), vec3(1.0), mod(cell.x + cell.y, 2.0));
	}
	ALBEDO = col * 2.2;
	ALPHA = border * 0.95;
}
