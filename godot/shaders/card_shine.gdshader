// Every card image on screen: rounded corners like a real card, so square-cornered
// JPEG scans lose their black or white corner wedges; plus the foil shine on hover, a bright band and a
// faint rainbow following the mouse. At rest (strength 0) only the corners change.
shader_type canvas_item;

uniform vec2 mouse = vec2(0.5);      // 0..1 over the card
uniform float strength = 0.0;        // 0 at rest, 1 on hover (tweened)
uniform float corner = 0.065;        // corner radius as a fraction of the card's width (a real card is ~0.047; a touch softer reads better on screen)

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	// corners, measured in card widths so the radius is the same on any image size
	float aspect = TEXTURE_PIXEL_SIZE.x / TEXTURE_PIXEL_SIZE.y;     // height / width
	vec2 p = (UV - 0.5) * vec2(1.0, aspect);
	float d = sd_round_box(p, vec2(0.5, 0.5 * aspect), corner);
	c.a *= 1.0 - smoothstep(-fwidth(d), fwidth(d), d);

	vec2 dir = normalize(vec2(1.0, 0.65));
	float band = exp(-pow(dot(UV - mouse, dir) * 5.0, 2.0));
	vec3 rainbow = 0.5 + 0.5 * cos(6.2831 * (UV.x * 0.8 + UV.y * 0.6 + mouse.x * 0.7) + vec3(0.0, 2.1, 4.2));
	c.rgb += (band * 0.30 + 0.06) * mix(vec3(1.0), rainbow, 0.45) * strength * c.a;
	COLOR = c;
}
