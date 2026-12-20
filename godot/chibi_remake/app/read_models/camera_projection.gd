extends RefCounted
## Camera geometry uses one live data snapshot per query. Never retain the world.

# MED, immediately after the three tile planes, has five (A, B) pairs.
# CB.EXE 0042D5DE picks the player's pair, including the Wu chapters L10–13.
const OPENING_CELLS := {
	"chibil1": Vector2i(18, 186), "chibil2": Vector2i(9, 235), "chibil3": Vector2i(23, 261), "chibil4": Vector2i(39, 171),
	"chibil5": Vector2i(93, 274), "chibil6": Vector2i(10, 34), "chibil7a": Vector2i(57, 169), "chibil7b": Vector2i(70, 168),
	"chibil8": Vector2i(91, 231), "chibil9": Vector2i(75, 106), "chibil10": Vector2i(96, 231), "chibil11": Vector2i(19, 227),
	"chibil12": Vector2i(45, 272), "chibil13": Vector2i(67, 239), "chibil14": Vector2i(97, 37), "chibil15": Vector2i(99, 302),
	"chibil16": Vector2i(80, 79),
	"chibic1": Vector2i(17, 70), "chibic2": Vector2i(8, 37), "chibic3": Vector2i(11, 21), "chibic4": Vector2i(10, 43),
	"chibic5": Vector2i(9, 41), "chibic6": Vector2i(30, 29), "chibic7": Vector2i(9, 40), "chibic8": Vector2i(87, 59),
	"chibic9": Vector2i(36, 30), "chibic10": Vector2i(49, 76), "chibic11": Vector2i(71, 53), "chibic12": Vector2i(31, 83),
	"chibic13": Vector2i(50, 108), "chibic14": Vector2i(76, 278), "chibic15": Vector2i(30, 194), "chibic16": Vector2i(28, 153),
	"chibic17": Vector2i(29, 171),
}

static func camera_bounds(data: Object) -> Vector2:
	return Vector2(float(data.map_data.get("terrainW",0)), float(data.map_data.get("terrainH",0))) if data != null else Vector2.ZERO

## The baked canvas also contains packing space on its right and bottom.
## Retain a half tile for the staggered rows and the final foot anchor.
static func camera_scroll_bounds(data: Object) -> Vector2:
	var canvas := camera_bounds(data)
	if data == null: return canvas
	var rows := int(data.map_data.get("rows", 0))
	var cols := int(data.map_data.get("cols", 0))
	if rows <= 0 or cols <= 0 or data.tile_w <= 0 or data.tile_hh <= 0: return canvas
	var edge := Vector2(rows * data.tile_w + data.tile_hw, (cols + 1.5) * data.tile_hh)
	return canvas.min(edge)

static func opening_camera_position(data: Object) -> Vector2:
	if data == null: return Vector2.ZERO
	if OPENING_CELLS.has(data.map_id):
		# 0041D590 clamps the original 14 × 51 tile window before projection.
		# The two recorded 640 × 480 openings place its field center at (+352,+245).
		var cell: Vector2i = OPENING_CELLS[data.map_id]
		var left := clampi(cell.x - 7, 0, int(data.map_data.rows) - 15)
		var top := clampi(cell.y - 24, 0, int(data.map_data.cols) - 42)
		return Vector2(left * 44 + 352, top * 11 + 245)
	var x := 0.0
	var y := 0.0
	var count := 0
	for unit in data.units:
		if int(unit.owner) == int(data.player_owner) and not bool(unit.is_building) and bool(unit.alive):
			x += float(unit.ax); y += float(unit.ay); count += 1
	return Vector2(x/count,y/count) if count > 0 else camera_bounds(data) * 0.5

static func camera_tile_geometry(data: Object) -> Vector3:
	return Vector3(float(data.tile_w),float(data.tile_hw),float(data.tile_hh)) if data != null else Vector3.ZERO
