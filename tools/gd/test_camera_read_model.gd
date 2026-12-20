extends SceneTree
class Data extends RefCounted:
	var map_id := "fixture"
	var map_data := {"terrainW":320,"terrainH":240}
	var player_owner := 3
	var tile_w := 44.0
	var tile_hw := 22.0
	var tile_hh := 11.0
	var units := [
		{"owner":3,"is_building":false,"alive":true,"ax":10.0,"ay":20.0},
		{"owner":3,"is_building":false,"alive":true,"ax":14.0,"ay":16.0},
		{"owner":2,"is_building":false,"alive":true,"ax":100.0,"ay":100.0},
		{"owner":3,"is_building":true,"alive":true,"ax":200.0,"ay":200.0},
	]

func _initialize() -> void:
	var data := Data.new()
	var reader = load("res://app/read_models/battle_queries.gd").new(data)
	var bounds: Vector2 = reader.map.camera_bounds()
	var center: Vector2 = reader.map.opening_camera_position()
	var tiles: Vector3 = reader.map.camera_tile_geometry()
	assert(bounds==Vector2(320,240) and center==Vector2(12,18) and tiles==Vector3(44,22,11))
	assert(reader.map.camera_scroll_bounds() == bounds, "Missing grid must use the whole canvas")
	bounds.x=-1; center.x=-1; tiles.x=-1
	assert(data.map_data.terrainW==320 and data.units[0].ax==10 and data.tile_w==44)
	data.map_data.terrainW=640; data.units[0].ax=20
	assert(reader.map.camera_bounds()==Vector2(640,240) and reader.map.opening_camera_position()==Vector2(17,18))
	data.units.clear()
	assert(reader.map.opening_camera_position()==Vector2(320,120))
	# MED camera cells are independent of a moving army and of HQ ownership.
	assert(preload("res://app/read_models/map_queries.gd").OPENING_CELLS.size() == 34)
	data.map_data = {"rows":90, "cols":270, "terrainW":4048, "terrainH":3130}
	assert(reader.map.camera_bounds() == Vector2(4048, 3130))
	assert(reader.map.camera_scroll_bounds() == Vector2(3982, 2986.5), "Ignore unpainted packing margins")
	data.map_data.terrainW = 3930
	assert(reader.map.camera_scroll_bounds() == Vector2(3930, 2986.5), "Never exceed the image")
	data.map_id = "chibic1"
	assert(reader.map.opening_camera_position() == Vector2(792,751))
	data.map_id = "chibil1"
	assert(reader.map.opening_camera_position() == Vector2(836,2027))
	data.map_data = {"rows":105, "cols":305}
	data.map_id = "chibic3"
	assert(reader.map.opening_camera_position() == Vector2(528,245), "Native top edge clamp")
	data.map_data = {"rows":120, "cols":360}
	data.map_id = "chibil7a"
	assert(reader.map.opening_camera_position() == Vector2(2552,1840))
	data.map_id = "chibil10"
	assert(reader.map.opening_camera_position() == Vector2(4268,2522))
	print("CAMERA READ MODEL PASS detached values / current world data / opening filter / empty army fallback / scroll limits")
	quit()
