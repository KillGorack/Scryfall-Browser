// PLAIN: a quiet vertical gradient. Used by the calm palettes (Graphite, Paper), whatever background is picked.
shader_type canvas_item;

uniform vec4 sky_top : source_color;
uniform vec4 sky_mid : source_color;

void fragment() {
	COLOR = vec4(mix(sky_top.rgb, sky_mid.rgb, smoothstep(0.0, 1.0, UV.y)), 1.0);
}
