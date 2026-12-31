extends Node2D
const Textures = preload("res://presentation/battle/resources/runtime_textures.gd")
var host: Node2D
var chunks: Array = []
var active := {}
var loaded_bytes := 0
var budget := 402653184
var loading_error := ""
const RESIDENT_FRACTION := 0.94 # Leave space for transient uploads and cache turnover.
const PREFETCH_MARGIN := 256.0

func resident_limit() -> int:
	return int(budget * RESIDENT_FRACTION)

var last_rect := Rect2()
var event_patch: Sprite2D
var patch := {}
var gate_material: ShaderMaterial
var cliff_cover: ShaderMaterial
const GateOcclusion = preload("res://presentation/battle/world/gate_occlusion.gd")
var gate_planes: Array[GateOcclusion] = []
var gate_patches: Array[Sprite2D] = []
var _walls := preload("res://presentation/battle/world/wall_occlusion.gd").new()
var _wanted := {}
var _queued: Array = []
var _pending := {}
var _used := {}

## The worker owns only CPU image data; scene nodes and GPU uploads stay on main.
class DecodeJob extends RefCounted:
	var path: String
	var decoded: Image
	var error := OK
	func _init(source: String) -> void:path=source
	func decode() -> void:
		decoded=Image.new()
		var bytes:=FileAccess.get_file_as_bytes(path)
		if bytes.is_empty():error=ERR_FILE_CANT_READ;return
		error=decoded.load_jpg_from_buffer(bytes) if path.ends_with(".bin") or path.ends_with(".jpg") else decoded.load_png_from_buffer(bytes)
func _init(h: Node2D, map_id: String, manifest: Dictionary = {}) -> void:
	host = h
	var patches := FileAccess.open("res://art/full/terrain_events/manifest.json", FileAccess.READ)
	if patches != null:
		patch = JSON.parse_string(patches.get_as_text()).get(map_id, {})
	z_index = -100
	gate_material = ShaderMaterial.new()
	gate_material.shader = preload("res://art/full/gate_apertures.gdshader")
	cliff_cover = load_cliff_cover(map_id)
	_add_gate_patches(map_id)
	_setup_gate_apertures.call_deferred(map_id)
	var data := manifest if not manifest.is_empty() else read_manifest(map_id)
	if not data.is_empty():
		chunks = data.chunks
		budget = int(data.budgetBytes)

## Terrain LODs contain cliffs but never harvestable sprites. Share one cutout
## between the resource and ground-fire layers of the committed world.
static func load_cliff_cover(map_id: String) -> ShaderMaterial:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://art/full/resource_cliffs.json"))
	var entry: Dictionary = data.maps.get(map_id, {})
	if entry.is_empty(): return null
	var size := Vector2i(int(entry.columns), int(entry.rows))
	var bytes := Marshalls.base64_to_raw(entry.mask).decompress(size.x * size.y, FileAccess.COMPRESSION_DEFLATE)
	var image := Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, bytes)
	var cover := ShaderMaterial.new()
	cover.shader = preload("res://art/full/resource_cliffs.gdshader")
	cover.set_shader_parameter("cliff_bits", ImageTexture.create_from_image(image))
	return cover

static func read_manifest(map_id: String) -> Dictionary:
	var file := FileAccess.open("res://art/full/terrain_chunks/%s/manifest.json" % map_id, FileAccess.READ)
	if file == null: return {}
	var data = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not data.get("chunks") is Array or data.chunks.is_empty(): return {}
	if not data.get("budgetBytes") is float or data.budgetBytes <= 0: return {}
	for chunk in data.chunks:
		if not chunk is Dictionary or not chunk.get("rect") is Array or chunk.rect.size() != 4: return {}
		if not chunk.rect.all(func(value): return value is float) or not chunk.get("lods") is Dictionary: return {}
		for lod in ["1", "2", "4"]:
			var tile = chunk.lods.get(lod)
			if not tile is Dictionary or not tile.get("bytes") is float or tile.bytes <= 0: return {}
			if not tile.get("texture") is String or tile.texture.is_empty(): return {}
	return data

func load_opening_view(camera: Camera2D = null) -> bool:
	if camera == null: camera = host.cam
	if camera == null: return false
	last_rect = _visible_rect(camera)
	update_visible(last_rect)
	return loading_error.is_empty() and not active.is_empty()

func _visible_rect(camera: Camera2D = null) -> Rect2:
	if camera == null: camera = host.cam
	var size: Vector2 = get_viewport_rect().size / camera.zoom
	return Rect2(camera.position - size * 0.5, size).grow(PREFETCH_MARGIN)

func _add_gate_patches(map_id: String) -> void:
	var file := FileAccess.open("res://art/full/gate_terrain/manifest.json",FileAccess.READ)
	if file == null: return
	var data: Dictionary = JSON.parse_string(file.get_as_text())
	var corners: Array[Sprite2D] = []
	for entry in data.get("corners",{}).get(map_id,[]):
		corners.append(_wall_patch(entry))
	_walls.load_map(data.get("wallDepth",{}).get(map_id,""),corners)
	for entry in data.maps.get(map_id,[]):
		# Road stays in the ground plane below the original opaque terrain.
		# Only the actual gate aperture reveals it; there is no raised sill.
		var road := Sprite2D.new()
		road.texture = Textures.load_texture(entry.roadTexture,ResourceLoader.CACHE_MODE_REUSE,"formal")
		road.centered = false
		var pos: Array=entry.get("roadPosition",entry.position)
		road.position = Vector2(pos[0],pos[1])
		road.scale = Vector2.ONE/float(entry.scale)
		road.z_index = -1
		add_child(road)
		var sprite := _wall_patch(entry)
		sprite.material = gate_material
		sprite.set_meta("wall_profile",entry.get("wallProfile",[]))
		sprite.set_meta("platform_tiles",int(entry.platformTiles))
		sprite.set_meta("cell",Vector2i(int(entry.cell[0]),int(entry.cell[1])))
		gate_patches.append(sprite)

func _wall_patch(entry: Dictionary) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = Textures.load_texture(entry.texture,ResourceLoader.CACHE_MODE_REUSE,"formal")
	sprite.centered = false
	sprite.position = Vector2(entry.position[0],entry.position[1])
	sprite.scale = Vector2.ONE/float(entry.scale)
	sprite.z_index = 1
	add_child(sprite)
	return sprite

func _setup_gate_apertures(map_id: String) -> void:
	# A queued setup may run after a campaign switch removed this scene.
	if not is_inside_tree() or not is_instance_valid(host) or not host.is_inside_tree(): return
	var field: Vector2 = host.queries.map.camera_scroll_bounds()
	var tile: Vector3 = host.queries.map.camera_tile_geometry()
	if field.x > tile.x and field.y > tile.x:
		gate_material.set_shader_parameter("painted_bounds", Vector4(tile.y, tile.z, field.x - tile.y, field.y - 1.5 * tile.z))
	var apertures := PackedVector4Array()
	var slopes := PackedFloat32Array()
	for u in host.queries.map.gate_footings():
		var id := int(u.unit)
		var module = preload("res://presentation/battle/world/gate_module.gd")
		var cell: Vector2i = u.cell
		var offset: Vector2 = host.remaster_art.gate_wall_offset(map_id, cell)
		var foundation: float = host.remaster_art.gate_foundation_drop(map_id, cell)
		var width: float = host.queries.map.gate_passage_width(cell, module.WIDTH)
		var base: Vector2 = u.origin + offset
		var floor_center: Vector2 = host.queries.map.gate_floor(cell)-base
		var p: Vector2 = base + module.origin(id,foundation,width,floor_center)
		var plane := GateOcclusion.new(p,module.slope(id),module.PASSAGE_HEIGHT,width)
		gate_planes.append(plane)
		apertures.append(Vector4(p.x,p.y,width,module.passage_height(foundation)))
		slopes.append(module.slope(id))
		var platform_tiles := 16
		for patch_sprite in gate_patches:
			if patch_sprite.get_meta("cell")==cell:
				platform_tiles = int(patch_sprite.get_meta("platform_tiles"))
				plane.install(self,patch_sprite,p,module.slope(id),module.PASSAGE_HEIGHT,module.PASSAGE_HEIGHT-module.WALL_PROFILE_HEIGHT,gate_material)
		var surround: Node2D = module.new(id,foundation,width,platform_tiles,floor_center)
		surround.position = base
		surround.z_as_relative = false
		surround.z_index = int(base.y) + 88
		surround.set_meta("gate_footing",cell)
		add_child(surround)

	gate_material.set_shader_parameter("gate_count",mini(apertures.size(),32))
	apertures.resize(32); slopes.resize(32)
	gate_material.set_shader_parameter("gates",apertures)
	gate_material.set_shader_parameter("slopes",slopes)

func _process(_delta: float) -> void:
	_finish_requests(false)
	if event_patch != null and not host.queries.map.terrain_has_changes(patch.get("keys",[])):
		event_patch.free(); event_patch=null
	if event_patch == null and not patch.is_empty():
		var changed: bool = host.queries.map.terrain_has_changes(patch["keys"])
		if changed:
			event_patch = Sprite2D.new()
			event_patch.texture = Textures.load_texture(patch.texture)
			event_patch.centered = false
			event_patch.position = Vector2(patch.position[0], patch.position[1])
			event_patch.scale = Vector2.ONE / float(patch.scale)
			event_patch.z_index = 1
			add_child(event_patch)
	update_camera(host.cam)
	_start_requests()

func update_camera(camera: Camera2D) -> void:
	if camera == null or not is_inside_tree(): return
	var request := _visible_rect(camera)
	if request != last_rect:
		last_rect = request
		# A group recall or minimap jump can skip the entire prefetch ring.
		# Fill any holes in the new viewport before presenting the next frame.
		update_visible(request, false, request.grow(-PREFETCH_MARGIN))

## Only the camera footprint is urgent. Keep speculative neighbours on the
## two-worker queue, including while a distant view is being prepared.
func update_visible(rect: Rect2, blocking := true, viewport := Rect2()) -> void:
	var visible := []
	for i in range(chunks.size()):
		var r: Array = chunks[i].rect
		if rect.intersects(Rect2(r[0], r[1], r[2], r[3])):
			visible.append(i)
	var lod := 4
	while lod > 1 and estimate(visible, lod) > resident_limit():
		lod /= 2
	if estimate(visible,lod) > resident_limit():
		_stop_loading("Terrain minimum LOD exceeds resident budget"); return
	loading_error=""
	var wanted := {}
	for i in visible:
		wanted["%d/%d" % [i, lod]] = i
	_wanted=wanted
	_queued.clear()
	if blocking:
		_finish_requests(true)
		if not loading_error.is_empty(): return
	# Cache nearby offscreen chunks until their memory is needed again.
	for key in active:
		active[key].visible=wanted.has(key)
		if wanted.has(key):_used[key]=Engine.get_process_frames()
	for key in wanted:
		if active.has(key):
			continue
		var entry: Dictionary = chunks[wanted[key]]
		var r: Array = entry.rect
		if blocking or (viewport.has_area() and viewport.intersects(Rect2(r[0],r[1],r[2],r[3]))):
			if _pending.has(key):
				_complete_request(key)
			else:
				var job := DecodeJob.new(str(entry.lods[str(lod)].texture))
				job.decode()
				_install_chunk(key, job)
			if not loading_error.is_empty(): break
		elif not _pending.has(key):_queued.append(key)
	if not blocking:_start_requests()
	if loaded_bytes > budget: _stop_loading("Terrain resident accounting exceeds budget")

func _stop_loading(reason: String) -> void:
	if loading_error != reason: push_error(reason)
	loading_error=reason
	_wanted={}
	_queued.clear()

func _start_requests() -> void:
	while _pending.size()<2 and not _queued.is_empty():
		var key: String=_queued.pop_front()
		if active.has(key) or _pending.has(key) or not _wanted.has(key):continue
		var lod:=str(key).get_slice("/",1)
		var entry: Dictionary=chunks[_wanted[key]].lods[lod]
		var job:=DecodeJob.new(str(entry.texture))
		var task:=WorkerThreadPool.add_task(job.decode,false,"Terrain "+key)
		_pending[key]={"task":task,"job":job}

func _finish_requests(blocking: bool) -> void:
	for key in _pending.keys():
		if not blocking and not WorkerThreadPool.is_task_completed(int(_pending[key].task)):continue
		_complete_request(key)
		if not blocking:break

func _complete_request(key: String) -> void:
	var request: Dictionary = _pending[key]
	WorkerThreadPool.wait_for_task_completion(int(request.task))
	_pending.erase(key)
	if _wanted.has(key) and not active.has(key):
		_install_chunk(key, request.job)

func _install_chunk(key: String, job: DecodeJob) -> void:
	if job.error != OK or job.decoded == null:
		_stop_loading("Invalid terrain chunk: " + job.path)
		return
	var entry: Dictionary=chunks[_wanted[key]]
	var lod:=int(key.get_slice("/",1))
	var weight:=maxi(int(entry.lods[str(lod)].bytes),job.decoded.get_width()*job.decoded.get_height()*4)
	while loaded_bytes+weight>resident_limit():
		var candidates: Array=active.keys().filter(func(k):return not _wanted.has(k))
		if candidates.is_empty():_stop_loading("Terrain decoded chunk exceeds resident budget");return
		candidates.sort_custom(func(a,b):return int(_used.get(a,0))<int(_used.get(b,0)))
		_evict(str(candidates[0]))
	var sprite:=Sprite2D.new();sprite.material=gate_material
	sprite.texture=ImageTexture.create_from_image(job.decoded)
	sprite.centered=false;sprite.position=Vector2(entry.rect[0],entry.rect[1])
	sprite.scale=Vector2.ONE/float(lod);sprite.set_meta("bytes",weight)
	_walls.add_chunk(sprite)
	add_child(sprite);active[key]=sprite;_used[key]=Engine.get_process_frames()
	loaded_bytes+=weight

func _evict(key: String) -> void:
	var sprite: Sprite2D=active[key]
	loaded_bytes-=int(sprite.get_meta("bytes"));sprite.texture=null;sprite.free()
	active.erase(key);_used.erase(key)

func _exit_tree() -> void:
	# Join outstanding CPU jobs before freeing their owner on a map change.
	for request in _pending.values():WorkerThreadPool.wait_for_task_completion(int(request.task))
	_pending.clear()

func estimate(visible: Array, lod: int) -> int:
	var result := 0
	for i in visible:
		result += int(chunks[i].lods[str(lod)].bytes)
	return result
