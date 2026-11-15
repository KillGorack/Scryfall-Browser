// GRID: the synthwave sunset. Striped sun, wireframe-edged mountains, a neon floor rolling toward you,
// stars, a horizon haze. The floor and the sun throb on the beat.
shader_type canvas_item;
#include "res://shaders/neon.gdshaderinc"

uniform vec4 sky_top : source_color;
uniform vec4 sky_mid : source_color;
uniform vec4 horizon : source_color;
uniform vec4 sun_top : source_color;
uniform vec4 sun_bottom : source_color;
uniform vec4 grid_color : source_color;
uniform vec2 aspect = vec2(1.6, 1.0);
uniform float horizon_y = 0.58;

void fragment() {
	vec2 uv = UV;
	float t = ui_time;
	float hz = horizon_y;
	vec2 p = vec2(uv.x * aspect.x, uv.y);
	vec2 sun_c = vec2(0.5 * aspect.x, hz - 0.13);
	float sun_r = 0.25;
	vec3 col;

	if (uv.y < hz) {
		// sky
		float k = uv.y / hz;
		col = mix(sky_top.rgb, sky_mid.rgb, smoothstep(0.0, 0.75, k));
		col = mix(col, horizon.rgb * 0.8, smoothstep(0.6, 1.0, k) * 0.85);
		// stars, fading toward the horizon
		vec2 sp = p * 120.0;
		float h = hash12(floor(sp));
		if (h > 0.986) {
			float tw = 0.5 + 0.5 * sin(t * (1.5 + h * 4.0) + h * 80.0);
			col += vec3(1.3) * smoothstep(0.18, 0.0, length(fract(sp) - 0.5)) * tw * (1.0 - k);
		}
		// sun: vertical gradient, horizontal cuts in its lower half that drift down
		float d = length(p - sun_c);
		float sy = clamp((uv.y - (sun_c.y - sun_r)) / (2.0 * sun_r), 0.0, 1.0);
		vec3 sun = mix(sun_top.rgb, sun_bottom.rgb, smoothstep(0.1, 0.9, sy));
		float zone = smoothstep(0.42, 0.48, sy);
		float stripes = fract(sy * 16.0 - t * 0.35);
		float gap = mix(0.08, 0.6, clamp((sy - 0.45) / 0.55, 0.0, 1.0));
		float cut = zone * step(stripes, gap);
		float body = smoothstep(sun_r, sun_r - 0.003, d) * (1.0 - cut);
		col = mix(col, sun * (1.25 + 0.35 * beat), body);
		col += sun_bottom.rgb * exp(-max(d - sun_r, 0.0) * 9.0) * (0.45 + 0.25 * beat) * (1.0 - body);
		// mountains: low in the middle so the sun shows, a neon ridge line, faint wireframe inside
		float side = smoothstep(0.08, 0.5, abs(uv.x - 0.5));
		float ridge = hz - (0.015 + (0.05 + 0.14 * side) * fbm(vec2(p.x * 2.6, 3.7)));
		if (uv.y > ridge) {
			float depth = (uv.y - ridge) / max(hz - ridge, 1e-3);
			vec3 rock = mix(sky_top.rgb * 0.7, sky_mid.rgb * 0.35, depth);
			float wire = grid_line(p.x * 28.0 + depth * 6.0, 1.0) * 0.12 + grid_line(depth * 5.0, 1.0) * 0.08;
			col = rock + neon_a.rgb * wire * (1.0 - depth);
		}
		col += neon_a.rgb * 2.2 * exp(-abs(uv.y - ridge) * 650.0) * step(uv.y, hz);
	} else {
		// floor: perspective grid, scrolling toward the viewer
		float y = uv.y - hz;
		float z = 0.16 / max(y, 1e-4);
		float x = (uv.x - 0.5) * aspect.x * z * 1.6;
		float zz = z * 1.0 + t * 2.2;
		float lines = max(grid_line(x, 1.4), grid_line(zz, 1.4));
		float far = smoothstep(55.0, 4.0, z);
		vec3 ground = mix(horizon.rgb * 0.25, sky_top.rgb * 0.5, smoothstep(0.0, 0.25, y));
		col = ground + grid_color.rgb * lines * far * (1.5 + 1.6 * beat);
		// the sun reflected on the floor, and the horizon glow
		col += sun_bottom.rgb * exp(-abs(p.x - sun_c.x) * 7.0) * exp(-y * 9.0) * 0.45;
		col += horizon.rgb * exp(-y * 70.0) * (1.4 + 0.6 * beat);
	}
	COLOR = vec4(vignette_grain(col, uv), 1.0);
}
