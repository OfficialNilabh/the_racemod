shader_type spatial;
// The print of the leaderboards: the drawn picture on cloth or plates, lit like everything else in the level.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable, hint_default_white;
uniform sampler2D folds : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;	// over the whole print, seen from the front
uniform sampler2D shade : filter_linear_mipmap_anisotropic, repeat_disable, hint_default_white;	// occlusion, run-off, roughness
uniform sampler2D weave : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 size = vec2(5.4, 3.0375);
uniform float weave_size = 0.12;
uniform vec3 grime : source_color = vec3(0.30, 0.27, 0.22);

varying vec2 at;
varying float face;

void vertex() {
	at = VERTEX.xy / size + 0.5;
	face = NORMAL.z < 0.0 ? -1.0 : 1.0;
}

void fragment() {
	vec2 uv = vec2(at.x, 1.0 - at.y);
	vec2 f = texture(folds, uv).xy * 2.0 - 1.0;
	vec2 w = texture(weave, at * size / weave_size).xy * 2.0 - 1.0;
	vec3 n = normalize(vec3(f + w * 0.35 * face, sqrt(max(1.0 - dot(f, f), 0.05)))) * face;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	vec3 s = texture(shade, uv).rgb;
	vec3 ink = texture(picture, UV).rgb;
	ALBEDO = mix(ink, ink * grime + grime * 0.12, s.g * 0.55) * mix(0.62, 1.0, s.r);
	AO = s.r;
	ROUGHNESS = clamp(s.b + s.g * 0.25, 0.2, 0.95);
	SPECULAR = 0.45;
}
