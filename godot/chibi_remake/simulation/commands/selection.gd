extends Object
const VisibilityRuntime = preload("res://simulation/visibility/battle_visibility.gd")
var _visibility: VisibilityRuntime
const EffectsRuntime = preload("res://simulation/ports/battle_events.gd")
var _effects: EffectsRuntime
## selection: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
var battle: State
var _dep_harvest_orders: Object
var gate_hit_priority := Callable()

func _init(data: State) -> void:
	battle = data

func _neutral_object_at(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var bd := INF
	for o in battle.units:
		if not bool(o.get("alive", false)) or float(o.get("die_t", -1)) >= 0.0 or int(o.get("owner", -1)) != 0:
			continue
		if not bool(o.get("is_building", false)) and _dep_harvest_orders._yield_of(int(o.get("unit", -1))) == "": continue
		if float(o.get("hp", 0.0)) <= 0.0: continue
		if not _visibility.is_visible(Vector2(o.ax, o.ay)): continue
		var c := Vector2(float(o.ax), float(o.ay) - float(o.h) * 0.5)
		if absf(pos.x - c.x) > float(o.w) * 0.5 + 8.0 or absf(pos.y - c.y) > float(o.h) * 0.5 + 8.0: continue
		var d := pos.distance_to(c)
		if d < bd: bd = d; best = o
	return best

func _own_object_at(pos: Vector2) -> Dictionary:
	var u := _player_at(pos)
	if not u.is_empty():
		return u
	for o in battle.units:
		if not _on_field(o) or not bool(o.is_building) or int(o.get("owner", -1)) != battle.player_owner:
			continue
		var cx := float(o.ax)
		var cy := float(o.ay) - float(o.h) * 0.5
		if absf(pos.x - cx) <= float(o.w) * 0.5 + 6.0 and absf(pos.y - cy) <= float(o.h) * 0.5 + 6.0:
			return o
	return {}

func _building_hit(u: Dictionary, pos: Vector2) -> bool:
	return Rect2(Vector2(float(u.ax)-float(u.w)*0.5, float(u.ay)-float(u.h)), Vector2(float(u.w),float(u.h))).grow(4).has_point(pos)

func _attack_target_at(pos: Vector2) -> Dictionary:
	var enemy := _enemy_at(pos)
	if not enemy.is_empty(): return enemy
	# 民房仍可搬运金币；显式攻击允许摧毁它，不把它伪装为敌军。
	return _neutral_object_at(pos)

func _enemy_at(pos: Vector2) -> Dictionary:
	return _pick_at(pos,44.0,-1)

func _on_field(u: Dictionary) -> bool:
	return u.alive and u.die_t < 0 and not u.get("attached", false) and int(u.get("site_inside_uid", -1)) < 0

func _player_at(pos: Vector2) -> Dictionary:
	return _pick_at(pos,40.0,1)

## A gate may cover a closer soldier in a roster scan. Resolve the visible
## surface only after normal field, ownership and fog checks have passed.
func _pick_at(pos: Vector2, radius: float, side: int) -> Dictionary:
	var best: Dictionary = {}
	var best_priority := 0
	var bd := radius
	for u in battle.units:
		var own: bool = u.owner == battle.player_owner
		if side==1 and not own or side==-1 and (own or u.owner==0): continue
		if not _on_field(u) or not own and not _visibility.is_visible(Vector2(u.ax,u.ay)): continue
		var d := pos.distance_to(Vector2(u.ax, u.ay - u.h * 0.5))
		var gate: bool = u.is_building and int(u.unit) in [16,17]
		# Only broaden the coarse rejection. The regular click radius is
		# unchanged, but both ranks of an offset sprite can reach the picker.
		if not u.is_building and d>=maxf(bd,radius+40.0): continue
		var priority := 0
		if gate_hit_priority.is_valid() and ((gate and d<110.0) or not u.is_building):
			priority = gate_hit_priority.call(int(u.uid),pos,gate)
		if priority<best_priority: continue
		if priority>best_priority or (u.is_building and _building_hit(u,pos)) or (not u.is_building and d<bd):
			bd=d
			best_priority=priority
			best=u
	return best

func _select_click(pos: Vector2, add: bool) -> void:
	var u := _player_at(pos)
	if u.is_empty():
		u = _neutral_object_at(pos)
		if u.is_empty(): u = _enemy_at(pos)
		# 敌军只接受攻击目标判定；建筑允许查看生命/存量。
		if not u.is_empty() and not bool(u.get("is_building",false)): u = {}
	if not u.is_empty() and int(u.owner) != battle.player_owner:
		battle.selected.clear()
	elif add:
		battle.selected = battle.selected.filter(func(item): return int(item.owner)==battle.player_owner)
	if not add:
		battle.selected.clear()
	if not u.is_empty() and not (u in battle.selected):
		battle.selected.append(u)
		# CB 427BD3..427C27 selects the officer before their deployed members.
		var officer := int(u.get("officer",{}).get("index",-1))
		if not add and officer >= 0 and int(u.owner) == battle.player_owner:
			for member in battle.units:
				if int(member.owner) != battle.player_owner or int(member.get("group_officer",-1)) != officer: continue
				if _on_field(member) and not member.is_building and not is_same(member,u):
					battle.selected.append(member)
	if _effects != null:
		if not u.is_empty(): _effects.sound("play_select", [[u]])
		elif not battle.selected.is_empty(): _effects.sound("play_select", [battle.selected])

func _select_box(rect: Rect2, add: bool) -> void:
	if not add:
		battle.selected.clear()
	for u in battle.units:
		if u.owner != battle.player_owner or u.is_building or not _on_field(u): continue
		if rect.has_point(Vector2(u.ax, u.ay - 8)):
			if not (u in battle.selected):
				battle.selected.append(u)
	if not battle.selected.is_empty() and _effects != null:
		_effects.sound("play_select", [battle.selected])

func _hover_unit(pos: Vector2) -> Dictionary:
	return _pick_at(pos,36.0,0)

func bind_dependencies(world: Object) -> void:
	_dep_harvest_orders = world.harvest_orders
	_effects = world.effects
	_visibility = world.visibility
