// CRT overlay on top of everything: faint scanlines, a slow bright band rolling down, edge vignette.
// Only darkens/lightens a touch, so text stays crisp.
shader_type canvas_item;
#include "res://shaders/neon.gdshaderinc"

uniform float strength = 1.0;

void fragment() {
	vec2 px = FRAGCOORD.xy;
	float scan = 0.5 + 0.5 * sin(px.y * 3.14159 * 0.66);
	float band = exp(-pow((fract(UV.y - ui_time * 0.05) - 0.5) * 9.0, 2.0));
	float edge = smoothstep(0.35, 0.75, length((UV - 0.5) * vec2(1.1, 1.0)));
	float dark = scan * 0.07 + edge * 0.35;
	COLOR = vec4(vec3(0.0), dark * strength);
	COLOR.rgb = mix(COLOR.rgb, neon_a.rgb, band * 0.15);
	COLOR.a += band * 0.025 * strength;
}
