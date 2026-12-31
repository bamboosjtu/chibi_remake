extends Node2D
## Recessed double gate through the curtain wall, on the original MED footing.
const Textures = preload("res://presentation/battle/resources/runtime_textures.gd")
const MATERIALS := "res://art/full/buildings/gate-materials-v6.png"
const DRAW_WIDTH := 65.7488555908203
const DRAW_HEIGHT := 87.0
const SOURCE_WIDTH := 659.0
const SOURCE_HEIGHT := 872.0
const LEGACY_WIDTH := 268.0*DRAW_WIDTH/SOURCE_WIDTH
const WIDTH := LEGACY_WIDTH*1.30
const HEIGHT := 348.0*DRAW_HEIGHT/SOURCE_HEIGHT
const FOOT_DEPTH := 10.0
const PASSAGE_HEIGHT := 47.0
const PIER_WIDTH := 7.0
const WALL_DEPTH := 44.0
const LINTEL := 5.0
# Visible masonry spans the 55 px face and two rows of 22 px cap tiles.
# Occlusion must include the back edge of the cap, beyond the inner lintel.
const WALL_PROFILE_HEIGHT := 55.0 + 2.0 * 22.0
static var material_texture: Texture2D
var panel: Polygon2D
var aperture := PackedVector2Array()
var recess: Node2D
var frame: Node2D
var foundation_drop := 0.0

static func slope(unit_id: int) -> float:
	return 0.5 if unit_id == 16 else -0.5

static func base_origin(unit_id: int) -> Vector2:
	var p := Vector2(22.1255722045898+246.0*DRAW_WIDTH/SOURCE_WIDTH,389.0*DRAW_HEIGHT/SOURCE_HEIGHT)
	return Vector2(88.0-p.x-LEGACY_WIDTH,p.y-LEGACY_WIDTH*absf(slope(unit_id))) if unit_id == 16 else p

static func origin(unit_id: int, foundation := 0.0, width := WIDTH, floor_center := Vector2.INF) -> Vector2:
	var shift := (LEGACY_WIDTH-width)*0.5
	var p := base_origin(unit_id)+Vector2(shift,HEIGHT+FOOT_DEPTH+foundation-PASSAGE_HEIGHT+shift*slope(unit_id))
	if floor_center.is_finite():
		# Resolve the offset in the two isometric ground axes. Slide along
		# the curtain; keep the original wall baseline and aperture height.
		var wall := Vector2(1,slope(unit_id))
		var delta := floor_center - (p+wall*width*0.5+Vector2(0,PASSAGE_HEIGHT))
		p += wall * (0.5 * (delta.x + delta.y/wall.y))
	return p

static func passage_height(_foundation: float) -> float:
	return PASSAGE_HEIGHT

static func depth_vector(unit_id: int) -> Vector2:
	return Vector2(WALL_DEPTH,-WALL_DEPTH*0.5) if unit_id == 16 else Vector2(-WALL_DEPTH,-WALL_DEPTH*0.5)

func _init(unit_id: int, foundation := 0.0, width := WIDTH, platform_tiles := 0, floor_center := Vector2.INF) -> void:
	foundation_drop = foundation
	if material_texture == null:
		var image := Textures.load_texture(MATERIALS,ResourceLoader.CACHE_MODE_REUSE,"formal").get_image()
		image.generate_mipmaps()
		material_texture = ImageTexture.create_from_image(image)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var p := origin(unit_id,foundation,width,floor_center)
	var along := Vector2(1,slope(unit_id))
	var edge := along*width
	var down := Vector2(0,PASSAGE_HEIGHT)
	var depth := depth_vector(unit_id)
	aperture = PackedVector2Array([p,p+edge,p+edge+down,p+down])
	if platform_tiles>0:
		_build_surround(p,along,width,depth,platform_tiles)
		return
	# Only the timber and its brass fittings belong to the destructible unit.
	# Set the leaves back just far enough to reveal the inside of the jamb.
	var inset := depth * 0.055
	panel = _surface(self,PackedVector2Array([p+inset,p+edge+inset,p+edge+down+inset,p+down+inset]),1,Color.WHITE)
	panel.z_index=roundi(p.y+edge.y*0.5+PASSAGE_HEIGHT-88.0)
	var door_material := ShaderMaterial.new()
	door_material.shader = preload("res://art/full/gate_wood.gdshader")
	panel.material = door_material
	var seam := Line2D.new()
	seam.points = PackedVector2Array([p+edge*0.5+inset,p+edge*0.5+down+inset])
	seam.width = 0.65
	seam.default_color = Color(0.10,0.025,0.08,0.9)
	seam.antialiased = true
	panel.add_child(seam)
	# A short cast shadow beneath the header, independent of the camera zoom.
	_shade(panel,p+inset,edge,Vector2(0,8),0.6,0.0)
	recess = Node2D.new()
	recess.z_as_relative=false
	recess.z_index=-8
	add_child(recess)
	_shade(recess,p+down,edge,-depth*0.13,0.24,0.0)
	update_open(false)

func _build_surround(p: Vector2, along: Vector2, width: float, depth: Vector2, platform_tiles: int) -> void:
	var edge := along*width
	var down := Vector2(0,PASSAGE_HEIGHT)
	var sill := p+down
	# The tunnel is behind the wall layer. Only the actual aperture cut in the
	# terrain reveals it. Its floor continues along the same two isometric axes.
	var floor_layer := Node2D.new()
	floor_layer.z_as_relative=false
	floor_layer.z_index=-101
	add_child(floor_layer)
	# Cover the last sliver of ground beyond the rear wall too. The existing
	# terrain masks everything outside the opening, including the side overrun.
	var paving_depth := depth * (PASSAGE_HEIGHT / WALL_DEPTH)
	_stone(floor_layer,sill,edge,paving_depth,2,Color(0.92,0.85,0.75),12.0)
	_shade(floor_layer,sill,edge,depth*0.55,0.06,0.46)
	_shade(floor_layer,sill+depth*0.55,edge,paving_depth-depth*0.55,0.46,0.05)
	# The low (near) gates expose the former four-cell platform in front of
	# the wall. Pave that footprint at native scale instead of enlarging the
	# mirrored edges of the surrounding ground. Far gates need only a sill.
	var apron := Node2D.new()
	apron.name = "GateApron"
	apron.z_as_relative=false
	apron.z_index=-9
	add_child(apron)
	var span := width + 2.0*PIER_WIDTH
	var lip := sill-along*PIER_WIDTH
	if foundation_drop<0:
		var normal_sign := signf(depth.x)
		var center := sill+edge*0.5
		# The baked approach is centred on the MED sprite (x=44), but the
		# opening is offset along the wall. Cover both shoulders equally.
		var half_span := 48.0 + absf(44.0 - center.x)
		var start := center-along*half_span + depth/WALL_DEPTH
		var across := along*(2.0*half_span)
		# The clipped 14-tile platform leaves an extra half-tile on the
		# approach side. Keep both layouts on the same 22 x 11 grid.
		var forward := Vector2(-normal_sign,0.5)*(70.0 if platform_tiles==14 else 48.0)
		_stone(apron,start,across,forward,2,Color(1.02,0.92,0.78),13.0)
		var border := along * PIER_WIDTH
		_shade(apron,start,border,forward,0.15,0.15)
		_shade(apron,start+across-border,border,forward,0.15,0.15)
		_stone(apron,start+forward,across,forward*0.08,0,Color(0.86,0.80,0.72),14.0)
		_shade(apron,start,across,forward*0.25,0.35,0.0)
		_shade(apron,start+forward*1.08,across,forward*0.08,0.32,0.0)
	_stone(apron,lip,along*span,-depth*0.10,0,Color(0.75,0.73,0.70),12.0)
	# The inner side walls sit behind units traversing the passage.
	var returns := Node2D.new()
	var front_z := roundi(sill.y+edge.y*0.5-88.0)
	returns.z_index=front_z-ceili(WALL_DEPTH)-1
	add_child(returns)
	for side:Vector2 in [p,p+edge]:
		_surface(returns,PackedVector2Array([side,side+depth,side+depth+down,side+down]),3,Color(0.74,0.74,0.76))
	var crown := p-Vector2(0,LINTEL)
	var outer_left := crown-along*PIER_WIDTH
	frame = Node2D.new()
	add_child(frame)
	frame.z_index=front_z+1
	# The jambs, header and neighbouring wall strips share the sill plane.
	for start:Vector2 in [outer_left,crown+edge]:
		var pier:=Node2D.new()
		add_child(pier)
		pier.z_index=front_z+1
		var course := along*PIER_WIDTH
		_stone(pier,start+Vector2(0,LINTEL),course,down,0,Color(0.96,0.96,0.98),14.0)
		_stone(pier,start+down,course,Vector2(0,LINTEL),2,Color(0.72,0.72,0.74),16.0)
		_shade(pier,start+Vector2(0,LINTEL),course,Vector2(0,6),0.50,0.0)
	# Header and coping are independent stone courses. Using a whole square
	# atlas quadrant for this shallow face squeezes all the rows into a line.
	var cap := outer_left-along
	var lintel := along*(span+2.0)
	_stone(frame,cap,lintel,Vector2(0,LINTEL),0,Color(0.90,0.90,0.92),13.0)
	_stone(frame,cap,lintel,depth*0.1,2,Color(1.10,1.10,1.12),15.0)

func _shade(parent: Node2D, p: Vector2, across: Vector2, down: Vector2, top: float, bottom: float) -> void:
	var face := Polygon2D.new()
	face.polygon=PackedVector2Array([p,p+across,p+across+down,p+down])
	var a := Color(0.05,0.04,0.06,top)
	var b := Color(0.05,0.04,0.06,bottom)
	face.vertex_colors=PackedColorArray([a,a,b,b])
	parent.add_child(face)

func _stone(parent: Node2D, p: Vector2, across: Vector2, down: Vector2, tile: int, tint: Color, density: float) -> void:
	# Tile a clipped portion of the supplied material at a fixed physical
	# texel density. Keep a gutter on every side to isolate the mip chain.
	var extent := material_texture.get_size()*0.5
	var origin_uv := Vector2(0,extent.y if tile==2 else 0)+Vector2(7,7)
	var length := Vector2(across.length(),down.length())*density
	var cols := maxi(1,ceili(length.x/(extent.x-14)))
	var rows := maxi(1,ceili(length.y/(extent.y-14)))
	var h := across/cols
	var v := down/rows
	var end_uv := origin_uv + length/Vector2(cols,rows)
	var uv := PackedVector2Array([origin_uv,Vector2(end_uv.x,origin_uv.y),end_uv,Vector2(origin_uv.x,end_uv.y)])
	for y in rows:
		for x in cols:
			var a := p+h*x+v*y
			var face := _surface(parent,PackedVector2Array([a,a+h,a+h+v,a+v]),tile,tint)
			face.uv=uv

func _surface(parent: Node, points: PackedVector2Array, tile: int, color: Color) -> Polygon2D:
	var face := Polygon2D.new()
	face.polygon = points
	face.texture = material_texture
	face.color = color
	var half := material_texture.get_size()*0.5
	var start := Vector2(tile%2,floori(tile/2.0))*half+Vector2(3,3)
	var end := start+half-Vector2(6,6)
	face.uv = PackedVector2Array([start,Vector2(end.x,start.y),end,Vector2(start.x,end.y)])
	if tile == 3:
		var clipped := Geometry2D.intersect_polygons(points,aperture)
		face.visible = not clipped.is_empty()
		if not clipped.is_empty():
			face.polygon = clipped[0]
			var mapped := PackedVector2Array()
			var across := points[1]-points[0]
			var down := points[3]-points[0]
			var basis := Transform2D(across,down,points[0]).affine_inverse()
			for point in face.polygon:
				var f: Vector2 = basis*point
				mapped.append(start+f*(end-start))
			face.uv = mapped
	parent.add_child(face)
	return face

func update_open(opened: bool) -> void:
	panel.visible = not opened
	recess.visible = opened
