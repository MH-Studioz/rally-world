shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Paint picks up mud over a stage. `mud_amount` is driven by the car's grime
// accumulator, so the splatter creeps up from the sills as the run goes on.

uniform vec4 paint_color : source_color = vec4(0.12, 0.25, 0.85, 1.0);
uniform vec4 mud_color : source_color = vec4(0.24, 0.17, 0.11, 1.0);
uniform float paint_metallic : hint_range(0.0, 1.0) = 0.32;
uniform float paint_roughness : hint_range(0.0, 1.0) = 0.26;
uniform float mud_amount : hint_range(0.0, 1.0) = 0.0;
uniform float mud_noise_scale : hint_range(1.0, 40.0) = 9.0;

varying vec3 local_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i + vec2(0.0, 0.0)), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	// Splash climbs from the sills: 1.0 at the floor, 0.0 at the roof.
	float height_bias = clamp(1.25 - local_pos.y * 0.95, 0.0, 1.0);
	float splatter = noise(local_pos.xz * mud_noise_scale) * 0.55
		+ noise(local_pos.xy * mud_noise_scale * 2.3) * 0.45;
	// Coverage grows with mud_amount instead of switching on late: the noise
	// threshold drops with grime, and drops much faster down at the sills.
	float threshold = 1.0 - mud_amount * 1.25 * pow(height_bias, 1.6);
	float mask = smoothstep(threshold - 0.08, threshold + 0.08, splatter);
	mask = clamp(mask, 0.0, 1.0);

	ALBEDO = mix(paint_color.rgb, mud_color.rgb, mask);
	METALLIC = mix(paint_metallic, 0.02, mask);
	ROUGHNESS = mix(paint_roughness, 0.92, mask);
	RIM = mix(0.28, 0.0, mask);
	RIM_TINT = 0.3;
}
