extends RefCounted
## Only the masonry and wooden fence pixels participate in unit sorting.
## Share the resident HD texture and its lifetime, including LOD swaps.
var _columns := {}
var _fronts := {}

## The bottom of a strip is common to all its LODs. Include corner patches
## and split spans, but keep a straight wall behind a unit facing away from it.
func front_clearance(foot: Vector2, room: float) -> float:
	var lift := 0.0
	for depth: int in _fronts.get(roundi(foot.x), []):
		var distance := foot.y-depth
		if distance >= room or distance <= -11.0: continue
		lift=maxf(lift,(room-maxf(0.0,distance))*smoothstep(-11.0,0.0,distance))
	return lift

func load_map(path: String,corners: Array[Sprite2D]) -> void:
	if path.is_empty():return
	var rows: Array=JSON.parse_string(FileAccess.get_file_as_string(path))
	var turns := {}
	for row in rows:
		var column := int(row[0])
		if not _fronts.has(column): _fronts[column]=[]
		var depth := int(row[3])
		if depth not in _fronts[column]: _fronts[column].append(depth)
		var owner := int(row[4])
		if owner>=0:
			if not turns.has(owner):turns[owner]=[]
			turns[owner].append(row)
		else:
			var x := int(row[0])
			if not _columns.has(x):_columns[x]=[]
			_columns[x].append(row)
	for index in turns:_install(corners[index],turns[index])

func add_chunk(sprite: Sprite2D) -> void:
	if _columns.is_empty():return
	var rows := []
	var first := int(sprite.position.x)
	var last := first+roundi(sprite.texture.get_width()*sprite.scale.x)
	for x in range(first,last):
		if _columns.has(x):rows.append_array(_columns[x])
	if not rows.is_empty():_install(sprite,rows)

func _install(sprite: Sprite2D,rows: Array) -> void:
	var scale := roundi(1.0/sprite.scale.x)
	var heights := {}
	var y := int(sprite.position.y)
	var end := y+sprite.texture.get_height()/scale
	for row in rows:
		var a := maxi(y,int(row[1]))
		var b := mini(end,int(row[2]))
		if b<=a:continue
		# A straddling wall retains the same foot depth on both sides of a
		# chunk edge, even when the bottom of the wall is outside this sprite.
		var depth := clampi(int(row[3]),-4096,4094)
		if not heights.has(depth):heights[depth]=[]
		var x := (int(row[0])-int(sprite.position.x))*scale
		heights[depth].append(Vector3i(x,(a-y)*scale,(b-y)*scale))
	for depth in heights:
		var face := Polygon2D.new()
		var vertices := PackedVector2Array()
		var quads := []
		for strip: Vector3i in heights[depth]:
			var i := vertices.size()
			vertices.append(Vector2(strip.x,strip.y))
			vertices.append(Vector2(strip.x+scale,strip.y))
			vertices.append(Vector2(strip.x+scale,strip.z))
			vertices.append(Vector2(strip.x,strip.z))
			quads.append(PackedInt32Array([i,i+1,i+2,i+3]))
		face.polygon=vertices
		face.polygons=quads
		face.uv=vertices
		face.texture=sprite.texture
		face.material=sprite.material
		face.z_as_relative=false
		face.z_index=depth
		face.set_meta("wall_occluder",true)
		sprite.add_child(face)
