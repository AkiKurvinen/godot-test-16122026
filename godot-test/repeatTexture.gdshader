shader_type spatial;

uniform sampler2D albedo_texture : source_color, repeat_enable;
uniform sampler2D normal_texture : hint_normal, repeat_enable;
uniform float texture_world_size = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.3;
uniform float roughness : hint_range(0.0, 1.0) = 0.6;

varying vec3 world_pos;

void vertex() {
	// Capture world position here, in the vertex shader
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Use world position for tiling - stable, not camera-relative
	vec2 tiled_uv = world_pos.xz / texture_world_size; // .xy for wall, .xz for floor

	ALBEDO = texture(albedo_texture, tiled_uv).rgb;
	NORMAL_MAP = texture(normal_texture, tiled_uv).rgb;
	METALLIC = metallic;
	ROUGHNESS = roughness;
}
