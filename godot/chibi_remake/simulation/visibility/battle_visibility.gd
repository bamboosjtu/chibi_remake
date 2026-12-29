extends RefCounted
## Logical planes use MED coordinates (A, B), independent of the terrain bitmap.
const Grid = preload("res://simulation/navigation/range_grid.gd")
const Catalog = preload("res://simulation/definitions/rule_catalog.gd")
var width := 0
var height := 0
var world_size := Vector2.ZERO
var explored := PackedByteArray()
var current := PackedByteArray()
var revision := 0
var reveals := PackedInt32Array()
var _sources := {}
var full_reveal := false

func set_full_reveal(enabled: bool) -> void:
	if full_reveal == enabled: return
	full_reveal = enabled
	for i in range(current.size()): _refresh(i)
	revision += 1

func setup(size: Vector2, dimensions := Vector2i.ZERO) -> void:
	world_size = size
	# Unpadded synthetic worlds may only supply their pixel extent.
	width = dimensions.x if dimensions.x > 0 else ceili(size.x / (2 * Grid.HALF_TILE.x))
	height = dimensions.y if dimensions.y > 0 else ceili(size.y / Grid.HALF_TILE.y)
	explored.resize(width * height); explored.fill(0)
	current.resize(width * height); current.fill(1 if full_reveal else 0)
	reveals.resize(width * height); reveals.fill(0)
	_sources.clear(); revision += 1

static func _farsight_cells() -> float:
	return float(Catalog.get_catalog("unit_tuning.json").farsightCells)

static func effective_vision(unit: Dictionary) -> float:
	return _farsight_cells() if int(unit.get("farsight_t", 0)) > 0 else maxf(0.0, float(unit.get("vision", 0)))

## 4591C0 explores the full diamond. 457E60 counts only its interior plus
## the origin. Clip after calculating the two edge cells of each scanline.
func _footprint(center: Vector2i, radius: int, discover: bool, cells: PackedInt32Array) -> bool:
	var changed := false
	var half_x := 2 * center.x + (center.y & 1)
	for y in range(maxi(0, center.y - 2 * radius), mini(height, center.y + 2 * radius + 1)):
		var span := 2 * radius - absi(y - center.y)
		var left := (half_x - (y & 1) - span) >> 1
		var right := left + span
		for x in range(maxi(0, left), mini(width, right + 1)):
			var index := y * width + x
			if discover and not explored[index]:
				explored[index] = 1
				_refresh(index)
				changed = true
			if radius == 0 or (x > left and x < right): cells.append(index)
	return changed

func _refresh(index: int) -> bool:
	var visible := int(full_reveal or (reveals[index] > 0 and explored[index] != 0))
	if current[index] == visible: return false
	current[index] = visible
	return true

## Both footprints are sorted by logical index. Keep shared cells unchanged.
func _replace(previous: PackedInt32Array, next: PackedInt32Array) -> bool:
	var changed := false
	var a := 0
	var b := 0
	while a < previous.size() or b < next.size():
		if b == next.size() or (a < previous.size() and previous[a] < next[b]):
			reveals[previous[a]] -= 1
			changed = _refresh(previous[a]) or changed
			a += 1
		elif a == previous.size() or previous[a] > next[b]:
			reveals[next[b]] += 1
			changed = _refresh(next[b]) or changed
			b += 1
		else:
			a += 1; b += 1
	return changed

func update(units: Array, player: int) -> void:
	var kernel:=preload("res://simulation/native/math_kernel.gd").get_kernel()
	if kernel==null:
		update_script(units,player);return
	var result: Array=kernel.update_visibility(units,player,width,height,Grid.HALF_TILE,current,explored,reveals,_sources,full_reveal,_farsight_cells())
	current=result[1];explored=result[2];reveals=result[3]
	if result[0]:revision+=1

func update_script(units: Array, player: int, restoring := false) -> void:
	var active := {}
	var changed := false
	for i in range(units.size()):
		var unit: Dictionary = units[i]
		if not unit.alive or float(unit.get("die_t", -1)) >= 0 or int(unit.owner) != player or unit.get("attached", false) or int(unit.get("site_inside_uid", -1)) >= 0: continue
		# 45C645 creates the site via 442970. It registers sight immediately,
		# even at zero HP. The workers inside contribute no additional coverage.
		var key := "u%d" % int(unit.uid) if unit.has("uid") else "i%d" % i
		active[key] = true
		var position := Grid.cell(Vector2(unit.ax, unit.ay))
		var vision := int(effective_vision(unit))
		var old: Dictionary = _sources.get(key, {})
		var moved: bool = old.is_empty() or old.position != position
		if not moved and old.vision == vision: continue
		var cells := PackedInt32Array()
		# Changing the sight flag in place does not explore new ground (45FC13).
		changed = _footprint(position, vision, moved and not restoring, cells) or changed
		changed = _replace(old.get("cells",PackedInt32Array()),cells) or changed
		_sources[key] = {"position":position,"vision":vision,"cells":cells}
	for key in _sources.keys():
		if active.has(key): continue
		changed = _replace(_sources[key].cells, PackedInt32Array()) or changed
		_sources.erase(key)
	if changed: revision += 1

func _index(point: Vector2) -> int:
	var c := Grid.cell(point)
	if c.x < 0 or c.y < 0 or c.x >= width or c.y >= height: return -1
	return c.y * width + c.x

func is_visible(pos: Vector2) -> bool:
	var index := _index(pos)
	return index >= 0 and current[index] != 0

func is_explored(pos: Vector2) -> bool:
	var index := _index(pos)
	return index >= 0 and explored[index] != 0

func snapshot() -> String:
	return Marshalls.raw_to_base64(explored)

func valid_snapshot(encoded: Variant) -> bool:
	return valid_encoding(encoded, width * height)

## The slot catalog can check the encoding without opening a map. A candidate
## world additionally checks the exact logical cell count before restore.
static func valid_encoding(encoded: Variant, count := -1) -> bool:
	if not encoded is String or encoded.is_empty(): return false
	if encoded.length() % 4 != 0: return false
	if count >= 0 and encoded.length() != 4 * ceili(float(count) / 3.0): return false
	var syntax := RegEx.new()
	syntax.compile("^[A-Za-z0-9+/]*={0,2}$")
	if syntax.search(encoded) == null: return false
	var bytes := Marshalls.base64_to_raw(encoded)
	if count >= 0 and bytes.size() != count: return false
	if Marshalls.raw_to_base64(bytes) != encoded: return false
	for b in bytes:
		if b > 1: return false
	return true

func restore(encoded: String, units: Array, player: int) -> void:
	explored = Marshalls.base64_to_raw(encoded)
	current.fill(1 if full_reveal else 0); reveals.fill(0); _sources.clear()
	# Rebuild overlap counters, including covered cells still hidden after
	# a stationary far-sight cast. Loading is not a new exploration event.
	revision += 1; update_script(units, player, true)
