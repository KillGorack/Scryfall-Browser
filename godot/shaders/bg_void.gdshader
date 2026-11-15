// VOID: near-black with two slow neon clouds. The calm one.
shader_type canvas_item;
#include "res://shaders/neon.gdshaderinc"

uniform vec4 sky_top : source_color;
uniform vec2 aspect = vec2(1.6, 1.0);

void fragment() {
	vec2 p = UV * aspect;
	float t = ui_time * 0.03;
	float a = fbm(p * 1.2 + vec2(t, 0.0));
	float b = fbm(p * 1.4 + vec2(5.0, -t));
	vec3 col = sky_top.rgb;
	col += neon_b.rgb * smoothstep(0.55, 0.9, a) * 0.35;
	col += neon_a.rgb * smoothstep(0.6, 0.95, b) * 0.25;
	COLOR = vec4(vignette_grain(col, UV), 1.0);
}
