extends RefCounted
## Only the surface stain bypasses the team's palette. Reuse the last fallen
## pose for the body while it fades into the stain. Frame, crop and lifetime
## come entirely from the current pose, including after a save is restored.
const SOURCE := "res://art/full/blood_pools.json"
var _units: Dictionary
var _textures := {}

func _texture(id: int, frame: int, row: Dictionary, mask: String) -> Texture2D:
	var key := Vector2i(id,frame)
	if not _textures.has(key):
		var size := Vector2i(int(row.width),int(row.height))
		var bytes := Marshalls.base64_to_raw(mask).decompress(size.x * size.y * 2, FileAccess.COMPRESSION_DEFLATE)
		var image := Image.create_from_data(size.x,size.y,false,Image.FORMAT_LA8,bytes)
		_textures[key] = ImageTexture.create_from_image(image)
	return _textures[key]

func apply(skin: Sprite2D, id: int, frame: int) -> int:
	if _units.is_empty():
		_units = JSON.parse_string(FileAccess.get_file_as_string(SOURCE))
	var row: Dictionary = _units[str(id)]
	var pose: Dictionary = row.frames.get(str(frame),{})
	var pool: Sprite2D = skin.get_meta("blood_pool") if skin.has_meta("blood_pool") else null
	if pose.is_empty():
		if pool != null:
			pool.hide()
			skin.self_modulate = Color.WHITE
		return frame
	if pool == null:
		pool = Sprite2D.new()
		pool.name = "BloodPool"
		pool.centered = false
		pool.show_behind_parent = true
		pool.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		pool.self_modulate = Color.RED
		pool.scale = skin.get_meta("parent_scale")
		skin.get_parent().add_child(pool)
		skin.set_meta("blood_pool",pool)
	pool.texture = _texture(id,frame,row,pose.mask)
	pool.show()
	skin.self_modulate = Color(1,1,1,float(pose.opacity))
	return int(pose.body)
