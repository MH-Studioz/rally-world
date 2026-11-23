shader_type canvas_item;
render_mode unshaded;

// Rally World — blurred pause / result backdrop.
// Requires a BackBufferCopy (COPY_MODE_VIEWPORT) drawn immediately before the
// ColorRect that uses this material. The mip-mapped screen texture gives a cheap
// wide blur; the 5x5 kernel smooths the LOD steps so no visible banding appears.

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform float blur_lod : hint_range(0.0, 5.0) = 2.4;
uniform float blur_radius : hint_range(0.0, 10.0) = 3.0;
uniform vec4 tint_color : source_color = vec4(0.0588, 0.0902, 0.1647, 1.0);
uniform float tint_strength : hint_range(0.0, 1.0) = 0.55;
uniform float saturation : hint_range(0.0, 1.5) = 0.55;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.6;

void fragment() {
	vec2 step_px = SCREEN_PIXEL_SIZE * blur_radius;
	vec3 acc = vec3(0.0);
	float weight_sum = 0.0;

	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			float fx = float(x);
			float fy = float(y);
			float w = exp(-(fx * fx + fy * fy) * 0.30);
			vec2 uv = SCREEN_UV + vec2(fx, fy) * step_px;
			acc += textureLod(screen_texture, uv, blur_lod).rgb * w;
			weight_sum += w;
		}
	}

	vec3 col = acc / weight_sum;

	// Drop saturation so the frozen frame reads as "paused".
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(luma), col, saturation);

	// Slate tint + vignette keep the result sheet legible.
	col = mix(col, tint_color.rgb, tint_strength);
	float d = distance(UV, vec2(0.5));
	col *= 1.0 - smoothstep(0.18, 0.98, d) * vignette_strength;

	COLOR = vec4(col, 1.0);
}
