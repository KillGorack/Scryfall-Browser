// Frosted glass panel: blurs whatever is behind it (the background), tints it dark, and draws an animated
// gradient border that glows (HDR) and breathes on the beat. The node is larger than the panel by `margin`
// on every side so the outer glow has room.
shader_type canvas_item;
#include "res://shaders/neon.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform vec2 box_size = vec2(200.0, 100.0);
uniform float margin = 24.0;
uniform float radius = 14.0;
uniform vec4 tint : source_color = vec4(0.05, 0.02, 0.14, 1.0);
uniform float tint_amount = 0.6;
uniform float blur = 4.0;
uniform float border = 1.3;
uniform float glow = 1.0;          // overall border brightness
uniform float hover = 0.0;         // 0..1, focus / hover boost
uniform float seed = 0.0;

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 full = box_size + 2.0 * margin;
	vec2 px = UV * full - full * 0.5;
	float d = sd_round_box(px, box_size * 0.5, radius);

	// border colour sweeps around the panel
	float ang = atan(px.y / box_size.y, px.x / box_size.x);
	float g = 0.5 + 0.5 * sin(ang * 2.0 + ui_time * 0.7 + seed);
	vec3 edge = mix(neon_a.rgb, neon_b.rgb, g);
	float bright = glow * (1.25 + 0.5 * beat + 1.2 * hover);

	vec3 col = vec3(0.0);
	float a = 0.0;
	if (d < 1.0) {
		vec3 behind = min(textureLod(screen, SCREEN_UV, blur).rgb, vec3(1.0));
		col = mix(behind, tint.rgb, tint_amount);
		float top = clamp((px.y + box_size.y * 0.5) / 80.0, 0.0, 1.0);
		col += vec3(0.06, 0.05, 0.09) * (1.0 - top);                  // a little sheen along the top
		col += (hash12(px + fract(ui_time) * 31.0) - 0.5) * 0.02 * fx;    // frost grain (neon palettes only)
		a = 1.0 - smoothstep(-0.5, 0.5, d);
	}
	if (d > 0.0) {
		float halo = exp(-d / (5.0 + 5.0 * hover)) * (0.22 + 0.18 * beat + 0.45 * hover) * glow;
		halo *= 1.0 - smoothstep(margin * 0.45, margin - 2.0, d);    // reach zero before the node's edge: no hard cut
		halo *= fx;
		col = mix(col, edge * 1.4, 1.0 - a);
		a = max(a, halo);
	}
	float line = 1.0 - smoothstep(0.0, border, abs(d + border * 0.5));
	col = mix(col, mix(edge * 0.85, edge * bright * 1.6, fx), line);
	a = max(a, line);
	COLOR = vec4(col, a);
}
