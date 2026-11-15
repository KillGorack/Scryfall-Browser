// CHROME: liquid iridescent metal, slow and glossy. The vaporwave statue-lobby option.
shader_type canvas_item;
#include "res://shaders/neon.gdshaderinc"

uniform vec4 sky_top : source_color;
uniform vec2 aspect = vec2(1.6, 1.0);

void fragment() {
	vec2 p = UV * aspect * 1.6;
	float t = ui_time * 0.06;
	vec2 q = vec2(fbm(p + t), fbm(p + vec2(3.1, 1.7) - t));
	vec2 r = vec2(fbm(p + 3.0 * q + vec2(1.7, 9.2)), fbm(p + 3.0 * q + vec2(8.3, 2.8) + t));
	float n = fbm(p + 3.5 * r);
	vec3 iri = 0.5 + 0.5 * cos(6.2831 * (n * 1.6 + vec3(0.0, 0.33, 0.67) + ui_time * 0.03));
	vec3 metal = mix(neon_b.rgb, neon_a.rgb, smoothstep(0.3, 0.8, n)) * iri;
	float spec = pow(smoothstep(0.55, 0.95, r.x), 6.0);
	vec3 col = mix(sky_top.rgb, metal, 0.5) * 0.6 + vec3(1.0, 0.9, 1.0) * spec * (1.2 + beat);
	COLOR = vec4(vignette_grain(col, UV), 1.0);
}
