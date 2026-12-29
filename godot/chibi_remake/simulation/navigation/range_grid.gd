extends RefCounted
## CB.SET 44×22 is the world projection, independent of display resolution.
## SENSER.EXP stores one clockwise ring per distance and row parity.
const HALF_TILE := Vector2(22.0, 11.0)
const SIDES := [Vector2i(1,1), Vector2i(-1,1), Vector2i(-1,-1), Vector2i(1,-1)]
static var _rings := {}

static func cell(point: Vector2, width: float = 44.0) -> Vector2i:
	var row := roundi((point.y - width * 0.5) / (width * 0.25))
	return Vector2i(roundi((point.x - width * 0.5 * (1 + (row & 1))) / width), row)

static func distance(a: Vector2i, b: Vector2i) -> int:
	var dx := (b.x-a.x)*2 + (b.y&1) - (a.y&1)
	return (absi(dx) + absi(b.y-a.y)) >> 1

## Combat and acquisition have an interior guard. Exploration reaches map edges.
static func in_bounds(point: Vector2i, rows: int, cols: int) -> bool:
	return point.x > 1 and point.x < rows-1 and point.y > 3 and point.y < cols-3

static func offsets(row: int, radius: int) -> Array:
	if radius < 1: return []
	var parity := row & 1
	var key := Vector2i(parity, radius)
	if _rings.has(key): return _rings[key]
	var entries: Array[Vector2i] = []
	var p := Vector2i(0, -2 * radius)
	for step: Vector2i in SIDES:
		for i in 2 * radius:
			entries.append(Vector2i((p.x + parity - ((p.y + parity) & 1)) >> 1, p.y))
			p += step
	entries.make_read_only()
	_rings[key] = entries
	return entries

static func ring(center: Vector2i, radius: int) -> Array:
	var points: Array[Vector2i] = []
	for offset: Vector2i in offsets(center.y, radius):
		points.append(center + offset)
	return points
