shader_type canvas_item;

// Authoring-only parameter surface for the runtime vegetation_impostor shader.
// ShrubLayer supplies the actual body shader and consumes these values through
// MaterialSyncHub. This small shader keeps the Material Studio uniform list
// aligned with the parameters used by ordinary vegetation batches.
uniform float ground_ao_strength : hint_range(0.0, 1.0, 0.01) = 0.10;
uniform float ground_ao_radius : hint_range(0.1, 8.0, 0.01) = 1.05;
uniform float floor_shadow_strength : hint_range(0.0, 2.0, 0.01) = 0.72;
uniform float floor_shadow_length : hint_range(0.0, 3.0, 0.02) = 1.0;
uniform float floor_shadow_radius : hint_range(0.2, 2.5, 0.02) = 1.0;
uniform float contact_ao_strength : hint_range(0.0, 1.0, 0.01) = 0.48;

void fragment() {
	COLOR = vec4(1.0);
}
