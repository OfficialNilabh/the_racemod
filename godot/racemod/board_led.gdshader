shader_type spatial;
// The race clock: one round lamp per pixel of a tiny picture. From afar the lamps melt together by themselves.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D lamps : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 count = vec2(240.0, 20.0);
uniform float power = 2.6;

void fragment() {
	vec2 cell = UV * count;
	vec2 step_ = fwidth(cell);
	float foot = max(step_.x, step_.y);						// lamps per screen pixel
	float r = length(fract(cell) - 0.5);
	float soft = clamp(foot, 0.04, 0.5);
	float dot_ = 1.0 - smoothstep(0.40 - soft * 0.5, 0.40 + soft * 0.5, r);
	float far = smoothstep(0.35, 0.8, foot);
	vec3 lamp = textureLod(lamps, (floor(cell) + 0.5) / count, 0.0).rgb * dot_;
	vec3 blend = texture(lamps, UV).rgb * 0.5;
	ALBEDO = mix(vec3(0.008), vec3(0.035), dot_ * (1.0 - far));
	EMISSION = mix(lamp, blend, far) * power;
	ROUGHNESS = mix(0.75, 0.35, dot_ * (1.0 - far));
	SPECULAR = 0.35;
}
