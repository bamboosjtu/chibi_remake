extends RefCounted
## CB.EXE 453A80, 453060 type 7, 453D10 and 453EF0. Fire occupies ground
## cells, independent of the legacy per-unit burn timer and of camera visibility.
signal damaged(uid: int, owner: int, loss: float, cell: Vector2i)
signal consumed(cell: Vector2i, kind: int)

const LIMIT := 100
const Grid = preload("res://simulation/navigation/range_grid.gd")
const Catalog = preload("res://simulation/definitions/rule_catalog.gd")
var _state: RefCounted
var _dep_combat: Object
var _dep_interaction_paths: Object
var _dep_movement: Object
var _resource_at: Callable
var _remove_fuel: Callable
var _terrain_id := ""
var _terrain := PackedByteArray()
var active: Array = []
var burning := {}

func _init(battle: Object, remove_fuel: Callable, resource_at: Callable) -> void:
	_state = battle.state
	_dep_combat = battle.combat
	_dep_interaction_paths = battle.interaction_paths
	_dep_movement = battle.movement
	_resource_at = resource_at
	_remove_fuel = remove_fuel

func _loss(cell: Vector2i) -> int:
	if _terrain_id != _state.map_id:
		_terrain_id = _state.map_id
		var row: Dictionary = Catalog.get_catalog("fire_terrain.json").maps.get(_terrain_id,{})
		_terrain = PackedByteArray()
		if row.get("rows") == _state.map_data.rows and row.get("cols") == _state.map_data.cols:
			_terrain = Marshalls.base64_to_raw(row.cells)
	if _terrain.is_empty(): return 0 # Synthetic maps have no MED terrain.
	var index := cell.x * int(_state.map_data.cols) + cell.y
	return (_terrain[index >> 2] >> ((index & 3) * 2)) & 3

func _fuel(cell: Vector2i) -> Dictionary:
	var resource: Dictionary = _state.decor_cells.get("%d_%d" % [cell.x,cell.y],{})
	if resource.get("alive",false) and int(resource.phase) in [0,2,4]: return resource
	return {}

func _vegetation(cell: Vector2i) -> bool:
	return int(_fuel(cell).get("phase",-1)) in [0,2]

func exposed(unit: Dictionary) -> bool:
	if burning.is_empty(): return false
	for cell in _dep_interaction_paths._footprint_cells(unit):
		if burning.has(cell): return true
	return false

## A click can land in the crown several half-rows above the trunk.
## Keep explicit ground cells, especially occupied ones, authoritative.
func cast_point(point: Vector2) -> Vector2:
	var cell: Vector2i = _dep_movement._cell_of_px(point.x,point.y)
	if _vegetation(cell) or not _occupants({cell:true}).is_empty(): return point
	var resource: Dictionary = _resource_at.call(point)
	if resource.get("phase",-1) in [0,2]: return Vector2(resource.ax,resource.ay)
	return point

func can_target(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < int(_state.map_data.rows) and cell.y < int(_state.map_data.cols)

func _field(cell: Vector2i, life: int, depth: int, slot: int) -> Dictionary:
	# CB checks the incoming budget before deducting terrain resistance.
	# Both saved fields are 16-bit words. Keep the original wrap on group 3/4.
	return {"a":cell.x, "b":cell.y, "age":0, "life":maxi(1,life & 0xffff),
		"depth":(depth - _loss(cell)) & 0xffff, "slot":slot}

func ignite(point: Vector2) -> bool:
	if active.size() >= LIMIT: return false
	var cell: Vector2i = _dep_movement._cell_of_px(point.x,point.y)
	if not can_target(cell): return false
	var slot := 0
	for fire in active:
		if cell.x == fire.a and cell.y == fire.b: return false
		if int(fire.slot) == slot: slot += 1
	active.insert(slot,_field(cell,100,4,slot))
	burning[cell] = true
	return true

## Reserve part of the half-life spread for contiguous timber and grain.
## Keep the inherited lifetime so the fire takes time to cross the patch.
func _spread_fuel(cell: Vector2i, slots: Array, lit: Dictionary, budget: int, life: int, depth: int) -> int:
	var count := 0
	for offset: Vector2i in Grid.offsets(cell.y,1):
		var to := cell + offset
		if lit.has(to) or not _vegetation(to): continue
		var next := slots.find(null)
		if next < 0: break
		slots[next] = _field(to,life + int(_state.simulation_rng.randi()) % 65,depth,next)
		lit[to] = true
		count += 1
		if count == budget: break
	return count

func _spread(fire: Dictionary, cell: Vector2i, hit: bool, slots: Array, lit: Dictionary) -> void:
	var life := int(fire.life) + int(_state.simulation_rng.randi()) % 65
	var fuel := not _fuel(cell).is_empty()
	var budget := 5 if fuel else 3
	var depth := int(fire.depth)
	if not fuel and not (hit and depth < 2): depth -= 1
	if depth <= 0: return
	budget -= _spread_fuel(cell,slots,lit,2 if fuel else 1,life,depth)
	var offsets := Grid.offsets(cell.y,1)
	for attempt in budget:
		var to: Vector2i = cell + offsets[_state.simulation_rng.randi() & 7]
		var duration := life + int(_state.simulation_rng.randi()) % 65
		if not can_target(to) or lit.has(to): continue
		var next := slots.find(null)
		if next == -1: continue
		slots[next] = _field(to,duration,depth,next)
		lit[to] = true

# Build an occupancy lookup once on a damage update. Preserve battle order
# when several bodies overlap a tile, including a multi-cell gate or building.
func _occupants(lit: Dictionary) -> Dictionary:
	var occupants := {}
	for target in _state.units:
		if not target.alive or float(target.die_t) >= 0 or target.get("attached",false) or int(target.get("site_inside_uid",-1)) >= 0: continue
		for cell: Vector2i in _dep_interaction_paths._footprint_cells(target):
			if not lit.has(cell): continue
			if not occupants.has(cell): occupants[cell] = []
			occupants[cell].append(target)
	return occupants

func _strike(cell: Vector2i, occupants: Dictionary) -> bool:
	# Moving units can share an intermediate cell. Resolve the entire bucket,
	# including friendlies, but pass only one contact flag to the spread step.
	var hit := false
	for target in occupants.get(cell,[]):
		if not target.alive or float(target.die_t) >= 0 or target.get("attached",false) or int(target.get("site_inside_uid",-1)) >= 0: continue
		hit = true
		var before := maxf(0.0,float(target.hp))
		_dep_combat._apply_hit(target,10.0,-1)
		var loss := before - maxf(0.0,float(target.hp))
		if loss > 0:
			damaged.emit(int(target.uid),int(target.owner),loss,cell)
			if not target.is_building and target.die_t < 0:
				_dep_movement.escape_fire(target)
	return hit

func step() -> void:
	if active.is_empty(): return
	# The disc walks a sparse slot array in increasing order. A child in a
	# later slot receives its first update now, an earlier one next tick.
	var slots: Array = []
	slots.resize(LIMIT)
	var lit := {}
	for fire in active:
		slots[int(fire.slot)] = fire
		lit[Vector2i(fire.a,fire.b)] = true
	var occupants: Variant = null
	for i in LIMIT:
		if slots[i] == null: continue
		var fire: Dictionary = slots[i]
		var cell := Vector2i(fire.a,fire.b)
		var age := int(fire.age) + 1
		fire.age = age
		var hit := false
		if age >= 5 and (age - 5) % 4 == 0:
			if occupants == null: occupants = _occupants(lit)
			hit = _strike(cell,occupants)
		if age == (int(fire.life) >> 1):
			_spread(fire,cell,hit,slots,lit)
		if age >= int(fire.life):
			var fuel := _fuel(cell)
			slots[i] = null
			lit.erase(cell)
			if not fuel.is_empty():
				# A saturated effect table may have blocked the whole frontier.
				# Hand the retiring slot to a live neighbour before clearing it.
				if int(fuel.phase) in [0,2] and int(fire.depth) > 0:
					_spread_fuel(cell,slots,lit,1,int(fire.life),int(fire.depth))
				_remove_fuel.call(fuel)
				consumed.emit(cell,int(fuel.unit))
	burning = lit
	active.clear()
	for fire in slots:
		if fire != null: active.append(fire)

func snapshot() -> Array:
	return active.duplicate(true)

func _valid_int(v: Variant, lo: int, hi: int) -> bool:
	return (v is int or v is float) and is_finite(float(v)) and float(v) == floorf(float(v)) and v >= lo and v <= hi

func valid_snapshot(value: Variant) -> bool:
	if not value is Array or value.size() > LIMIT: return false
	var cells := {}
	var previous := -1
	for fire in value:
		if not fire is Dictionary: return false
		if not _valid_int(fire.get("a"),0,int(_state.map_data.rows)-1) or not _valid_int(fire.get("b"),0,int(_state.map_data.cols)-1): return false
		var cell := Vector2i(fire.a,fire.b)
		if cells.has(cell): return false
		cells[cell] = true
		if not _valid_int(fire.get("life",100),1,65535) or not _valid_int(fire.get("age"),0,int(fire.get("life",100))-1): return false
		if not _valid_int(fire.get("depth",4),0,65535): return false
		if not _valid_int(fire.get("slot",previous+1),previous+1,LIMIT-1): return false
		previous = int(fire.get("slot",previous+1))
	return true

func restore(value: Array) -> void:
	active.clear()
	burning.clear()
	var slot := 0
	for fire in value:
		var cell := Vector2i(fire.a,fire.b)
		slot = int(fire.get("slot",slot))
		var row := _field(cell,int(fire.get("life",100)),4,slot)
		row.age = int(fire.age)
		row.depth = int(fire.get("depth",row.depth))
		active.append(row)
		burning[cell] = true
		slot += 1
