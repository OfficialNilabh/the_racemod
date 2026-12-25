shader_type spatial;
// A flag's race highlight (owner 2026-12-19: "for the flags instead of the indicator being a rectangle highlight the
// cloth edge of the flag like the edges of the gates (only in racing in track builder keep it a rectangle)"): the
// same bright band as checkpoint.gdshader draws inside a gate's opening, here along the inside of the cloth's own
// outline; owner 2026-12-19: only the cloth's free edge (away from the pole), not the top, foot or pole side.
// sdf = distance (metres) from each point of the cloth to its free edge, built from the flag's mesh by catalog.gd
// flag_outline().
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D sdf : filter_linear, repeat_disable;
uniform float line = 0.04;
uniform bool finish = false;
uniform vec3 color : source_color = vec3(0.05, 0.85, 1.0);

void fragment() {
	float d = texture(sdf, UV).r;
	float aa = fwidth(d) + 1e-4;
	float band = 1.0 - smoothstep(line - aa, line + aa, d);
	if (band <= 0.001) {
		discard;
	}
	vec3 col = color;
	if (finish) {
		vec2 cell = floor(UV * vec2(4.0, 40.0));
		col = mix(vec3(0.02), vec3(1.0), mod(cell.x + cell.y, 2.0));
	}
	ALBEDO = col * 2.2;
	ALPHA = band * 0.95;
}
