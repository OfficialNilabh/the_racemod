shader_type spatial;
// Placement ghost: a see-through tinted copy of a gate, brighter on its outline so the shape reads on any ground.
render_mode unshaded, blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 tint : source_color = vec4(0.3, 1.0, 0.55, 1.0);
uniform float fill = 0.28;
uniform float rim = 0.75;

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(1.0 - facing, 2.0);
	// Slow scan lines so a ghost is never mistaken for a placed gate.
	float scan = 0.5 + 0.5 * sin((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y * 40.0 - TIME * 3.0);
	ALBEDO = tint.rgb * (1.0 + 0.6 * edge);
	ALPHA = clamp(fill + rim * edge + 0.06 * scan, 0.0, 0.9) * tint.a;
}
