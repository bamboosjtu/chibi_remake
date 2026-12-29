extends RefCounted
## 442CA0 and 45BD18 emit order 1A only when a friendly step meets the gate.
## 45F7F0 retries closure every 100 updates while the opening is occupied.
const UnitFootprint = preload("res://simulation/navigation/unit_footprint.gd")
const OPEN_TICKS := 100

func update(nav, units: Array, advance_order := true) -> void:
	if nav.gates.is_empty(): return
	var occupied := {}
	var waiting := {}
	var cells: Dictionary = nav.gate_cells
	var cols := int(nav.state.map_data.cols)
	if advance_order:
		for u: Dictionary in units:
			if u.is_building or not u.alive or float(u.get("die_t",-1)) >= 0 or u.get("attached",false) or int(u.get("site_inside_uid",-1)) >= 0: continue
			var pos := Vector2(u.ax,u.ay)
			var anchor: Vector2i = nav.cell_of_px(pos.x,pos.y)
			var cls := UnitFootprint.class_of(int(u.unit))
			_check_cells(cells,cols,anchor,cls,int(u.owner),occupied,waiting,true)
			var path: Array = u.get("path",[])
			var index := int(u.get("pi",0))
			if index < 0 or index >= path.size(): continue
			# Paths may have long straight segments. Look ahead by at most one
			# grid step and account for a horse's leading cells as well.
			var target: Vector2 = path[index]
			if index+1 < path.size() and pos.distance_squared_to(target) < 64: target = path[index+1]
			var dv := target - pos
			var steps: float = (absf(dv.x)/nav.tile_hw + absf(dv.y)/nav.tile_hh)*0.5
			if steps > 1.0: target = pos + dv/steps
			var next: Vector2i = nav.cell_of_px(target.x,target.y)
			if next != anchor: _check_cells(cells,cols,next,cls,int(u.owner),occupied,waiting,false)
	for gate: Dictionary in nav.gates.duplicate():
		if not gate.alive or float(gate.get("die_t",-1)) >= 0:
			nav.remove_gate(gate)
			continue
		var duration := int(gate.get("gate_ticks",0))
		if gate.get("site",false):
			duration = 0
		elif advance_order:
			var held := duration > 0
			if held: duration -= 1
			if duration == 0 and (waiting.has(gate.uid) or (held and occupied.has(gate.uid))):
				duration = OPEN_TICKS
		if duration > 0: gate.gate_ticks = duration
		else: gate.erase("gate_ticks")
		nav.set_gate_open(gate,duration > 0)

func _check_cells(cells: Dictionary, cols: int, anchor: Vector2i, cls: int, owner: int, occupied: Dictionary, waiting: Dictionary, inside: bool) -> void:
	for offset: Vector2i in UnitFootprint.offsets(cls,anchor.y):
		var point := anchor + offset
		var gates = cells.get(point.x*cols+point.y)
		if gates == null: continue
		for gate: Dictionary in gates:
			if inside: occupied[gate.uid] = true
			if int(gate.owner) == owner: waiting[gate.uid] = true
