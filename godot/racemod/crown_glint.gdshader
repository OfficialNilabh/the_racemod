shader_type canvas_item;
// A shine sweeping across the Ranked crown every few seconds, like a maxed item in a mobile game (owner 2026-12-18).

uniform float period = 2.6;
uniform bool on = true;

uniform vec4 outline_color : source_color = vec4(0.22, 0.05, 0.02, 1.0);
uniform float outline_px = 5.0;

void fragment() {
	vec4 tex = texture(TEXTURE, UV) * COLOR;
	if (on) {
		// A dark cartoon outline, so the gold crown reads in front of the fire.
		float around = 0.0;
		for (int k = 0; k < 12; k++) {
			float a = float(k) * 0.5236;
			around = max(around, texture(TEXTURE, UV + vec2(cos(a), sin(a)) * TEXTURE_PIXEL_SIZE * outline_px).a);
		}
		tex = mix(vec4(outline_color.rgb, around * COLOR.a), tex, tex.a);
		float phase = fract(TIME / period) * 2.2 - 0.6;      // the band crosses during the first half, then rests
		float band = UV.x + UV.y * 0.6 - phase;
		float shine = smoothstep(0.14, 0.0, abs(band)) * 0.85;
		tex.rgb = mix(tex.rgb, vec3(1.0, 1.0, 0.92), shine * tex.a);
	}
	COLOR = tex;
}
