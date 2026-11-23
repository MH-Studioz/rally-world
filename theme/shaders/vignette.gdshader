shader_type canvas_item;

// Rally World — menu vignette. Darkens screen edges and the left third so the
// left-aligned navigation stack stays legible over the live 3D garage.

uniform vec4 tint : source_color = vec4(0.0588, 0.0902, 0.1647, 1.0);
uniform float edge_strength : hint_range(0.0, 1.0) = 0.85;
uniform float left_strength : hint_range(0.0, 1.0) = 0.55;
uniform float grain : hint_range(0.0, 0.1) = 0.025;
uniform float top_glow : hint_range(0.0, 1.0) = 0.18;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;

	float d = distance(uv, vec2(0.52, 0.46)) * 1.32;
	float edge = smoothstep(0.22, 0.95, d) * edge_strength;
	float left = smoothstep(0.62, 0.0, uv.x) * left_strength * 0.75;
	float top = smoothstep(0.0, 0.35, uv.y) * top_glow * 0.25;

	float alpha = clamp(edge + left + top, 0.0, 0.94);

	vec3 col = tint.rgb;
	col += (hash(uv * vec2(1920.0, 1080.0) + vec2(TIME * 3.0, TIME)) - 0.5) * grain;

	COLOR = vec4(col, alpha);
}
