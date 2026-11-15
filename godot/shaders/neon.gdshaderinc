// Shared by every NEON//GRID shader: the beat clock, palette globals, noise, finishing.
global uniform float beat;          // 140 BPM kick envelope (1 on the hit, decays)
global uniform float ui_time;       // seconds; pauses with the app
global uniform float fx;            // 1 = neon palettes, 0 = the calm ones (no glow)
global uniform vec4 neon_a : source_color;
global uniform vec4 neon_b : source_color;
global uniform vec4 neon_c : source_color;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
	           mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.03;
		a *= 0.5;
	}
	return v;
}

// A crisp anti-aliased line where `v` crosses a whole number.
float grid_line(float v, float width) {
	float d = abs(fract(v + 0.5) - 0.5);
	float w = fwidth(v) * width;
	return 1.0 - smoothstep(0.0, max(w, 1e-4), d);
}

vec3 vignette_grain(vec3 col, vec2 uv) {
	float vig = smoothstep(1.3, 0.3, length((uv - 0.5) * vec2(1.25, 1.0)));
	col *= mix(0.55, 1.0, vig);
	col += (hash12(uv * 1931.7 + fract(ui_time * 7.0) * 113.0) - 0.5) * 0.025;
	return col;
}
