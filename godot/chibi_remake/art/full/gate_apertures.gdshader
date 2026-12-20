shader_type canvas_item;
render_mode unshaded;
uniform int gate_count = 0;
// world top-left, width, height; slope follows the existing 2:1 wall face.
uniform vec4 gates[32];
uniform float slopes[32];
// Inner limits of the opaque diamonds. Continue the same HD texels over
// the staggered half-tile rim without changing the baked source images.
uniform vec4 painted_bounds = vec4(0.0);
varying vec2 world_position;
varying vec2 texels_per_world;
void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX,0.0,1.0)).xy;
	texels_per_world = 1.0 / vec2(length(MODEL_MATRIX[0].xy),length(MODEL_MATRIX[1].xy));
}
void fragment() {
	for (int i=0; i<gate_count; i++) {
		vec2 p = world_position-gates[i].xy;
		float y = p.y-p.x*slopes[i];
		if (p.x>0.0 && p.x<gates[i].z && y>0.0 && y<gates[i].w) discard;
	}
	vec2 uv = UV;
	vec2 unit_uv = texels_per_world * TEXTURE_PIXEL_SIZE;
	if (painted_bounds.z > 0.0) {
		vec2 edge = clamp(world_position, painted_bounds.xy, painted_bounds.zw);
		uv += (edge - world_position) * 2.0 * unit_uv;
	}
	COLOR = texture(TEXTURE, uv);
	// Towers may run all the way to the southern edge. Continue the material
	// at their foot with local texture variation, without doubling the silhouette.
	if (painted_bounds.w > 0.0 && world_position.y > painted_bounds.w) {
		float y = UV.y + (painted_bounds.w - 1.0 - world_position.y) * unit_uv.y;
		vec3 foot = texture(TEXTURE, vec2(uv.x, y)).rgb;
		float contrast = smoothstep(0.29, 0.49, distance(COLOR.rgb, foot));
		COLOR.rgb = mix(COLOR.rgb, clamp(COLOR.rgb, foot - 0.07, foot + 0.07), contrast);
	}
}
