shader_type canvas_item;

// Rally World — procedural telemetry grid used as the stage-select backdrop.
// Resolution independent: the grid is derived from FRAGCOORD so lines stay
// exactly 1px at 1080p, 1440p and 4K.

uniform vec4 top_color : source_color = vec4(0.0588, 0.0902, 0.1647, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.0235, 0.0392, 0.0784, 1.0);
uniform vec4 line_color : source_color = vec4(0.2, 0.2549, 0.3294, 1.0);
uniform vec4 accent_color : source_color = vec4(0.0784, 0.7216, 0.651, 1.0);
uniform float cell : hint_range(16.0, 256.0) = 72.0;
uniform float line_strength : hint_range(0.0, 1.0) = 0.32;

void fragment() {
	vec2 grid = FRAGCOORD.xy / cell;
	vec2 dist = abs(fract(grid - 0.5) - 0.5) / max(fwidth(grid), vec2(0.0001));
	float line = 1.0 - min(min(dist.x, dist.y), 1.0);

	vec3 base = mix(top_color.rgb, bottom_color.rgb, clamp(UV.y, 0.0, 1.0));
	base += line_color.rgb * line * line_strength;

	// Diagonal accent wash from the lower right.
	vec2 c = UV - vec2(0.75, 0.85);
	float wash = smoothstep(0.85, 0.0, length(c * vec2(1.0, 1.6)));
	base += accent_color.rgb * wash * 0.05;

	float vig = smoothstep(1.05, 0.2, distance(UV, vec2(0.5)));
	COLOR = vec4(base * mix(0.7, 1.0, vig), 1.0);
}
