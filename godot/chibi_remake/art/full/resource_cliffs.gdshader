shader_type canvas_item;
render_mode unshaded;

// The mask is anchored in world space. One R8 texel covers four columns
// and two rows. Its low nibble belongs to the upper row.
uniform sampler2D cliff_bits : filter_nearest, repeat_disable;
varying vec2 world_position;
void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}
void fragment() {
	ivec2 p = ivec2(floor(world_position));
	ivec2 cell = p / ivec2(4, 2);
	if (all(greaterThanEqual(p, ivec2(0))) && all(lessThan(cell, textureSize(cliff_bits, 0)))) {
		int bits = int(round(texelFetch(cliff_bits, cell, 0).r * 255.0));
		int offset = (p.x & 3) + 4 * (p.y & 1);
		if ((bits & (1 << offset)) != 0) discard;
	}
}
