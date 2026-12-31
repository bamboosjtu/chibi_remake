extends Node2D
## 世界空间矢量箭杆、箭头和投石；随镜头缩放保持清晰，不影响模型结算。
const Textures = preload("res://presentation/battle/resources/runtime_textures.gd")
const FIRE_ATLAS := "res://art/full/ui/fire-painted-v1.png"
const FIRE_GRID := 4
var host: Node2D
var impacts: Array=[]
var _fire_sheet: Texture2D
var fire_layer := Node2D.new()

func _init(battle: Node2D) -> void:
	host=battle;z_index=4095
	add_child(fire_layer)
	fire_layer.draw.connect(_draw_fires)
	_fire_sheet=Textures.load_texture(FIRE_ATLAS, ResourceLoader.CACHE_MODE_REUSE, "formal")

## Match the life of the actual field, including pause and reload. Fractional
## cell widths are intentional. The painted 1254-pixel sheet has four columns.
func _draw_fires() -> void:
	for fire in host.queries.status.effect_views().fires:
		if fire.visible:
			_draw_fire(fire.point, int(fire.age), int(fire.life))

func _draw_fire(point: Vector2, age: int, life: int) -> void:
	if _fire_sheet == null: return
	var phase := posmod(age / 2, FIRE_GRID * FIRE_GRID)
	var cell := _fire_sheet.get_size() / float(FIRE_GRID)
	var offset := Vector2(phase % FIRE_GRID, phase / FIRE_GRID) * cell
	var source := Rect2((offset + Vector2(11, 8)).round(), (cell - Vector2(22, 32)).floor())
	var alpha := clampf(float(life - age) / 12.0, 0.0, 1.0)
	fire_layer.draw_texture_rect_region(_fire_sheet, Rect2(point - Vector2(22, 40), Vector2(44, 43)),
		source, Color(1, 1, 1, alpha))

func impact(point: Vector2) -> void:
	impacts.append({"point":point,"life":0.0})

func _process(delta: float) -> void:
	for effect in impacts: effect.life+=delta
	impacts=impacts.filter(func(effect):return effect.life<0.22)
	queue_redraw()
	fire_layer.queue_redraw()

func _draw() -> void:
	var values: Dictionary=host.queries.status.effect_views()
	for effect in values.projectiles:
		var point: Vector2=effect.point
		if not effect.visible: continue
		var direction: Vector2=effect.direction
		if direction==Vector2.ZERO:direction=Vector2.RIGHT
		if effect.kind in ["arrow","ambush"]:
			point-=Vector2(0,12)
			var tail:=point-direction*15
			var side:=direction.orthogonal()
			draw_line(tail+Vector2(0,1),point+Vector2(0,1),Color(0.08,0.05,0.02,0.7),3,true)
			draw_line(tail,point-direction*3,Color(0.72,0.48,0.22),1.4,true)
			draw_colored_polygon(PackedVector2Array([point+direction*3,point-direction*3+side*2,point-direction*3-side*2]),Color(0.84,0.82,0.66))
			draw_line(tail,tail+direction*4+side*2,Color(0.68,0.24,0.17),1.2,true)
			draw_line(tail,tail+direction*4-side*2,Color(0.68,0.24,0.17),1.2,true)
		else:
			var ratio: float=float(effect.ratio)
			draw_circle(point,4,Color(0.04,0.03,0.02,0.35),true,-1,true)
			point.y-=10+sin(ratio*PI)*28
			draw_colored_polygon(PackedVector2Array([point+Vector2(-4,-2),point+Vector2(-1,-5),point+Vector2(4,-3),point+Vector2(5,2),point+Vector2(0,5),point+Vector2(-5,2)]),Color(0.29,0.27,0.23))
			draw_colored_polygon(PackedVector2Array([point+Vector2(-4,-2),point+Vector2(-1,-5),point+Vector2(4,-3),point+Vector2(0,0)]),Color(0.65,0.61,0.51))
	for effect in impacts:
		var point: Vector2=effect.point
		if not host.queries.map.point_visible(point):continue
		var progress: float=effect.life/0.22
		draw_arc(point,3+progress*13,0,TAU,16,Color(0.83,0.65,0.36,1-progress),1.5,true)
