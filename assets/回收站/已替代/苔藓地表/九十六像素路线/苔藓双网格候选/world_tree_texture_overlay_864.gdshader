shader_type canvas_item;

uniform sampler2D overlay_tex : repeat_enable, filter_nearest;
uniform float overlay_scale = 0.0011574074074074073; // 1.0 / 864.0
varying vec2 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 snapped_uv = (floor(UV / TEXTURE_PIXEL_SIZE) + vec2(0.5)) * TEXTURE_PIXEL_SIZE;
	vec4 base = texture(TEXTURE, snapped_uv);

	float is_red =
		step(0.75, base.r) *
		(1.0 - step(0.20, base.g)) *
		(1.0 - step(0.20, base.b)) *
		base.a;

	vec4 overlay = texture(overlay_tex, world_position * overlay_scale);
	COLOR = mix(base, overlay, is_red);
}
