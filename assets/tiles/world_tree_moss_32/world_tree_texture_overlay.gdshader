shader_type canvas_item;

uniform sampler2D overlay_tex : repeat_enable, filter_nearest;
uniform float overlay_scale = 0.001953125; // 1.0 / 512.0
uniform vec2 overlay_offset = vec2(0.0, 0.0);
uniform vec4 overlay_tint : source_color = vec4(1.0);
uniform float mask_threshold = 0.55;
uniform float mask_softness = 0.04;

varying vec2 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 snapped_uv = (floor(UV / TEXTURE_PIXEL_SIZE) + vec2(0.5)) * TEXTURE_PIXEL_SIZE;
	vec4 base = texture(TEXTURE, snapped_uv);

	float red_dominance = base.r - max(base.g, base.b);
	float is_red_mask = smoothstep(mask_threshold, mask_threshold + mask_softness, red_dominance) * base.a;

	vec2 pixel_world = floor(world_position) + vec2(0.5);
	vec4 overlay = texture(overlay_tex, pixel_world * overlay_scale + overlay_offset) * overlay_tint;
	vec4 filled = vec4(overlay.rgb, base.a * overlay.a);

	COLOR = mix(base, filled, is_red_mask);
}
