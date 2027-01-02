extends Node2D
## Preview is a view of the exact placement query; it never creates a simulation unit.
var host: Node2D
var placement: Dictionary = {}
var signature: Array = []
var projection_builds := 0
var _outline := PackedVector2Array()
var _border := PackedVector2Array()

func _init(battle: Node2D) -> void:
	host = battle; z_index = 4001; visible = false

func _process(_delta: float) -> void:
	update_at(get_global_mouse_position(), host.view.hud_metrics.battle_rect.has_point(get_viewport().get_mouse_position()))

func update_at(world: Vector2, on_battle := true) -> void:
	var key: Array = host.queries.map.construction_preview_key(world) if on_battle else []
	if key.is_empty():
		visible = false; signature = []; placement = {}; return
	if key == signature: return
	signature = key
	placement = host.queries.map.construction_preview_at(world)
	projection_builds += 1
	if placement.is_empty(): visible = false; return
	_outline = PackedVector2Array(placement.outline)
	visible = _outline.size() >= 3
	_border = _outline.duplicate()
	if not _border.is_empty(): _border.append(_border[0])
	queue_redraw()

func _draw() -> void:
	if placement.is_empty(): return
	var color := Color(0.2, 1.0, 0.3) if placement.valid else Color(1.0, 0.2, 0.15)
	if _outline.size() < 3: return
	draw_colored_polygon(_outline, color.darkened(0.25))
	draw_polyline(_border, color, 1.6)
