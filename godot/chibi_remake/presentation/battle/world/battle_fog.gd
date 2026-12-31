extends Sprite2D
## 遮罩只消费模拟层探索数据；HUD 不受遮罩影响。
var _read_visibility: Callable
var _read_planes: Callable
var _key: Array = []
var _target: SubViewport
var _quad: ColorRect
var _current_texture: ImageTexture
var _explored_texture: ImageTexture
var upload_microseconds := 0

func _init(read_visibility: Callable, read_planes: Callable) -> void:
	_read_visibility = read_visibility
	_read_planes = read_planes
	centered = false
	z_index = 4095
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# A cell is stored as a 2x2 block, but covers a 44x22 diamond on the map.
	# Resolve the two diagonal axes before sampling. Blurring rectangular
	# mask texels would erode the clear ring, especially at its four tips.
	if DisplayServer.get_name() != "headless":
		var edge_shader := Shader.new()
		edge_shader.code = """shader_type canvas_item;
void fragment() {
    vec2 texel = UV / TEXTURE_PIXEL_SIZE;
    vec2 p = vec2(texel.x - 1.0, texel.y * 0.5 - 2.0);
    vec2 axes = floor(vec2(p.x + p.y, p.x - p.y) * 0.5 + 0.5);
    vec2 center = vec2(axes.x + axes.y + 1.0, (axes.x - axes.y + 2.0) * 2.0);
    float alpha = texture(TEXTURE, center * TEXTURE_PIXEL_SIZE).a;
    if (alpha > 0.25 && alpha < 0.9) {
        // Half of each explored tile shows terrain. Keep the 2:1 stipple
        // fixed to the terrain as the camera moves.
        vec2 pair = floor(texel * vec2(11.0, 5.5));
        alpha = mod(pair.x + pair.y, 2.0);
    }
    COLOR = vec4(0.0, 0.0, 0.0, alpha);
}"""
		var edge_material := ShaderMaterial.new()
		edge_material.shader = edge_shader
		material = edge_material

func _process(_delta: float) -> void:
	var values: Dictionary = _read_visibility.call()
	if values.is_empty() or values.key == _key: return
	var state: Dictionary = _read_planes.call(values.key)
	if state.is_empty(): return
	_key = values.key
	scale = values.cell
	var begin:=Time.get_ticks_usec()
	if DisplayServer.get_name()=="headless":
		_cpu_mask(state) # Assertion-enabled, non-rendering tests can still inspect alpha.
	else:
		_gpu_mask(state)
	upload_microseconds+=Time.get_ticks_usec()-begin

func _cpu_mask(state: Dictionary) -> void:
	# Logical (A,B) projects to two columns and two rows of display texels.
	# A logical row starts at y=2B+3, odd rows shifted by one column.
	var size: Vector2i = state.mask_size
	var pixels := PackedByteArray()
	pixels.resize(size.x * size.y * 4)
	if not state.full_reveal:
		var current: PackedByteArray = state.current
		var explored: PackedByteArray = state.explored
		var width: int = state.width
		var height: int = state.height
		for y in range(size.y):
			var row := (y - 3) >> 1
			var first := row * width
			var parity := row & 1
			for x in range(size.x):
				var column := (x - parity) >> 1
				var alpha := 255
				if row >= 0 and row < height and column >= 0 and column < width:
					var index := first + column
					alpha = 0 if current[index] else (165 if explored[index] else 255)
				pixels[(y * size.x + x) * 4 + 3] = alpha
	var mask := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels)
	# The dummy renderer does not retain update() pixels for get_image(). This
	# branch owns a CPU-inspectable test texture; rendered frames use the GPU path.
	texture = ImageTexture.create_from_image(mask)

## Upload the simulation's two byte planes directly. A small render target keeps
## the public RGBA mask shared by the battlefield and minimap; no per-cell script
## conversion runs on a rendered frame. The 0/1 bytes are normalized by R8.
func _gpu_mask(state: Dictionary) -> void:
	var dimensions:=Vector2i(state.width,state.height)
	var current:=Image.create_from_data(dimensions.x,dimensions.y,false,Image.FORMAT_R8,state.current)
	var explored:=Image.create_from_data(dimensions.x,dimensions.y,false,Image.FORMAT_R8,state.explored)
	if _target==null:
		_target=SubViewport.new();_target.disable_3d=true;_target.transparent_bg=true
		_target.gui_disable_input=true;add_child(_target)
		_quad=ColorRect.new();_quad.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var shader:=Shader.new()
		shader.code="""shader_type canvas_item;
uniform sampler2D current_mask : filter_nearest;
uniform sampler2D explored_mask : filter_nearest;
uniform vec2 mask_size;
uniform bool full_reveal;
void fragment() {
    vec2 p = floor(UV * mask_size);
    float b = floor((p.y - 3.0) * 0.5);
    vec2 cell = vec2(floor((p.x - mod(b, 2.0)) * 0.5), b);
    vec2 dims = vec2(textureSize(current_mask, 0));
    float alpha = 1.0;
    if (all(greaterThanEqual(cell, vec2(0.0))) && all(lessThan(cell, dims))) {
        vec2 sample_uv = (cell + 0.5) / dims;
        float visible = step(0.5 / 255.0, texture(current_mask, sample_uv).r);
        float known = step(0.5 / 255.0, texture(explored_mask, sample_uv).r);
        alpha = (1.0 - visible) * mix(1.0, 165.0 / 255.0, known);
    }
    COLOR = vec4(0.0, 0.0, 0.0, full_reveal ? 0.0 : alpha);
}"""
		var mask_material:=ShaderMaterial.new();mask_material.shader=shader;_quad.material=mask_material
		_target.add_child(_quad)
	if _target.size != state.mask_size or _current_texture == null:
		_target.size=state.mask_size;_quad.size=Vector2(state.mask_size)
		(_quad.material as ShaderMaterial).set_shader_parameter("mask_size",Vector2(state.mask_size))
	(_quad.material as ShaderMaterial).set_shader_parameter("full_reveal",state.full_reveal)
	if _current_texture==null or Vector2i(_current_texture.get_size())!=dimensions:
		_current_texture=ImageTexture.create_from_image(current);_explored_texture=ImageTexture.create_from_image(explored)
		(_quad.material as ShaderMaterial).set_shader_parameter("current_mask",_current_texture)
		(_quad.material as ShaderMaterial).set_shader_parameter("explored_mask",_explored_texture)
	else:
		_current_texture.update(current);_explored_texture.update(explored)
	texture=_target.get_texture()
	_target.render_target_update_mode=SubViewport.UPDATE_ONCE
