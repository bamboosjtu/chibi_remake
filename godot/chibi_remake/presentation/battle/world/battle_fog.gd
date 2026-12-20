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
	scale = Vector2(22, 11)
	z_index = 4095
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# Sample only the display copy. Targeting, saved exploration and minimap
	# use the original cell mask. Anchor the CD-style stipple to world pixels.
	if DisplayServer.get_name() != "headless":
		var edge_shader := Shader.new()
		edge_shader.code = """shader_type canvas_item;
void fragment() {
    vec2 d = TEXTURE_PIXEL_SIZE * 0.55;
    float a = texture(TEXTURE, UV).a * 0.40;
    a += (texture(TEXTURE, UV + vec2(d.x, 0.0)).a +
          texture(TEXTURE, UV - vec2(d.x, 0.0)).a +
          texture(TEXTURE, UV + vec2(0.0, d.y)).a +
          texture(TEXTURE, UV - vec2(0.0, d.y)).a) * 0.15;
    vec2 tile = floor(UV / TEXTURE_PIXEL_SIZE * vec2(22.0, 11.0));
    float stipple = mod(tile.x + tile.y, 2.0) - 0.5;
    float alpha = smoothstep(0.04, 0.96, a);
    COLOR = vec4(0.0, 0.0, 0.0, alpha + 2.6 * stipple * alpha * (1.0 - alpha));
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
	var pixels := PackedByteArray()
	pixels.resize(state.width * state.height * 4)
	for i in range(state.current.size()):
		pixels[i * 4 + 3] = 0 if state.current[i] else (165 if state.explored[i] else 255)
	var mask := Image.create_from_data(state.width, state.height, false, Image.FORMAT_RGBA8, pixels)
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
void fragment() {
    float visible = step(0.5 / 255.0, texture(current_mask, UV).r);
    float known = step(0.5 / 255.0, texture(explored_mask, UV).r);
    COLOR = vec4(0.0, 0.0, 0.0, (1.0 - visible) * mix(1.0, 165.0 / 255.0, known));
}"""
		var mask_material:=ShaderMaterial.new();mask_material.shader=shader;_quad.material=mask_material
		_target.add_child(_quad)
	if _current_texture==null or _target.size!=dimensions:
		_target.size=dimensions;_quad.size=Vector2(dimensions)
		_current_texture=ImageTexture.create_from_image(current);_explored_texture=ImageTexture.create_from_image(explored)
		(_quad.material as ShaderMaterial).set_shader_parameter("current_mask",_current_texture)
		(_quad.material as ShaderMaterial).set_shader_parameter("explored_mask",_explored_texture)
	else:
		_current_texture.update(current);_explored_texture.update(explored)
	texture=_target.get_texture()
	_target.render_target_update_mode=SubViewport.UPDATE_ONCE
