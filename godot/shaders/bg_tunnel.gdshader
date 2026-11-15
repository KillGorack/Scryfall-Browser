// TUNNEL: flying down a square neon tunnel; rings flash on the beat.
shader_type canvas_item;
#include "res://shaders/neon.gdshaderinc"

uniform vec4 sky_top : source_color;
uniform vec2 aspect = vec2(1.6, 1.0);

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect.x, 1.0);
	float t = ui_time;
	p += vec2(sin(t * 0.3) * 0.05, cos(t * 0.23) * 0.04);
	float r = max(abs(p.x) * 0.8, abs(p.y));
	float z = 0.22 / max(r, 1e-3) + t * 1.6;
	float u = abs(p.x) * 0.8 > abs(p.y) ? p.y / r : p.x / r;
	float rings = grid_line(z * 0.5, 1.6);
	float rails = grid_line(u * 3.0, 1.2);
	float fog = smoothstep(0.02, 0.35, r);
	vec3 tint = mix(neon_a.rgb, neon_b.rgb, 0.5 + 0.5 * sin(z * 0.35));
	float pulse = 1.0 + 1.8 * beat * step(0.5, fract(z * 0.125));
	vec3 col = sky_top.rgb * 0.6 + tint * (rings * pulse * 1.6 + rails * 0.7) * fog;
	col += neon_b.rgb * exp(-r * 9.0) * 0.8;
	COLOR = vec4(vignette_grain(col, UV), 1.0);
}
