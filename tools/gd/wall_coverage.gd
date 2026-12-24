extends RefCounted
## Bake only geometry. A column may cross two sides of a city with open ground
## between them. Derive the depth for each connected span before splitting it
## between the streamed texture (-1), corner paint (0+) and gate renderer (-2).
var _tiles := {}
var _columns := {}
var _surfaces := {}

func reset() -> void:
	_columns.clear()
	_surfaces.clear()

func add_surface(mask: Image,origin: Vector2i,owner: int) -> void:
	for x in range(mask.get_width()/4):
		var key := x+origin.x
		if not _surfaces.has(key):_surfaces[key]=[]
		_surfaces[key].append([mask,origin,owner])

func add_tile(value: int,tile: Image,origin: Vector2i) -> void:
	# The HD bake expands each source mask pixel into exactly four texels.
	if not _tiles.has(value):
		var spans := []
		for x in range(tile.get_width()/4):
			var first := spans.size()
			var start := -1
			for y in range(tile.get_height()/4+1):
				var solid := y*4<tile.get_height() and tile.get_pixel(x*4+2,y*4+2).a>=0.5
				if solid and start<0:start=y
				if not solid and start>=0:
					spans.append(Vector4i(x,start,y,y))
					start=-1
			# The separated rails of a palisade share the foot of the post
			# below. Preserve the cutouts so units show through its gaps.
			if ((value>>8)&15)==12 and first<spans.size():
				for i in range(first,spans.size()-1):
					spans[i].w=spans.back().z
		_tiles[value]=spans
	for span: Vector4i in _tiles[value]:
		var key: int=origin.x+span.x
		if not _columns.has(key):_columns[key]=[]
		_columns[key].append(Vector3i(origin.y+span.y,origin.y+span.z,origin.y+span.w))

func _owner(x: int,y: int) -> int:
	for surface in _surfaces[x]:
		var local := Vector2i(x,y)-Vector2i(surface[1])
		var mask: Image=surface[0]
		if local.y<0 or local.y*4>=mask.get_height():continue
		if mask.get_pixel(local.x*4+2,local.y*4+2).a>=0.5:return surface[2]
	return -1

func _emit(rows: Array,x: int,top: int,bottom: int,depth: int) -> void:
	if not _surfaces.has(x):
		rows.append([x,top,bottom,depth,-1])
		return
	var owner := _owner(x,top)
	for y in range(top+1,bottom+1):
		var next := -3 if y==bottom else _owner(x,y)
		if owner==next:continue
		if owner!=-2:rows.append([x,top,y,depth,owner])
		top=y
		owner=next

func write(path: String) -> void:
	var keys := _columns.keys()
	keys.sort()
	var rows := []
	for x in keys:
		var column: Array=_columns[x]
		column.sort()
		var merged: Vector3i=column[0]
		for span: Vector3i in column:
			if span.x>merged.y:
				_emit(rows,x,merged.x,merged.y,merged.z)
				merged=span
			else:
				merged.y=maxi(merged.y,span.y)
				merged.z=maxi(merged.z,span.z)
		_emit(rows,x,merged.x,merged.y,merged.z)
	assert(not rows.is_empty(),path)
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(rows)+"\n")
	file.close()
