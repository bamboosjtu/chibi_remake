extends Object
const UnitMotion = preload("res://simulation/movement/unit_motion.gd")
const ManifestState = preload("res://simulation/transport/manifest_state.gd")
const UnitLifecycle = preload("res://simulation/units/unit_lifecycle.gd")
const CommandState = preload("res://simulation/commands/command_state.gd")
const UnitPosition = preload("res://simulation/navigation/unit_position.gd")
const UnitPath = preload("res://simulation/movement/unit_path.gd")
const VisibilityRuntime = preload("res://simulation/visibility/battle_visibility.gd")
const RangeGrid = preload("res://simulation/navigation/range_grid.gd")
var _visibility: VisibilityRuntime
var _transports: RefCounted
var _projectiles: RefCounted
const NavRuntime = preload("res://simulation/navigation/nav.gd")
var _nav: NavRuntime
const EffectsRuntime = preload("res://simulation/ports/battle_events.gd")
var _effects: EffectsRuntime
var _construction: RefCounted
const Roles = preload("res://simulation/definitions/unit_roles.gd")
const ProfileClock = preload("res://simulation/core/profile_clock.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
## combat: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
var battle: State
var profile_enabled := false
var profile: Dictionary={}
var _dep_abilities: Object
var _dep_battle_simulation: Object
var _dep_command_groups: Object
var _dep_interaction_paths: Object
var _dep_movement: Object
var _dep_officer_teams: Object
var _dep_production: Object
var _dep_spatial_index: Object
var _dep_technology: Object
var _contact_cache: Dictionary={}

func _init(data: State) -> void:
	battle = data

func _damage(a: Dictionary, d: Dictionary) -> float:
	return preload("res://simulation/definitions/combat_rules.gd").damage(a, d, Roles.uses_channel_b(int(a.get("unit", -1))))

func _fire_attack(attacker: Dictionary, target: Dictionary) -> void:
	if _effects != null and (int(attacker.get("owner", -1)) == battle.player_owner or _visibility.is_visible(Vector2(float(attacker.ax), float(attacker.ay)))):
		_effects.sound("play_attack", [attacker])
	var kind := int(attacker.unit)
	if preload("res://simulation/definitions/combat_rules.gd").ambush(attacker):_projectiles.launch(attacker,target,"ambush")
	elif kind == 34: _projectiles.launch(attacker,target,"stone")
	elif Roles.uses_channel_b(kind): _projectiles.launch(attacker,target,"arrow")
	else: _apply_hit(target,_damage(attacker,target),int(attacker.uid))

func _apply_hit(target: Dictionary, damage: float, source_uid: int) -> void:
	if int(target.get("site_inside_uid", -1)) >= 0: return
	if not target.get("alive",false) or float(target.get("die_t",-1)) >= 0 or target.get("attached",false): return
	if battle.cheat_invulnerable and int(target.owner) == battle.player_owner: return
	UnitLifecycle.subtract_from_hp(target, damage); target["last_attacker_uid"] = source_uid
	if target.hp < 1:
		_kill(target,_dep_spatial_index.unit_by_uid(source_uid))

func _projectile_arrived(effect: Dictionary) -> void:
	if effect.kind in ["arrow","ambush"]:
		var target: Dictionary = _dep_spatial_index.unit_by_uid(int(effect.targetUid))
		if not target.is_empty(): _apply_hit(target,float(effect.damage),int(effect.sourceUid))
	else:
		var cell := Vector2i(int(effect.a),int(effect.b))
		for target in battle.units:
			if not target.alive or target.die_t >= 0 or target.get("attached",false): continue
			if int(target.get("site_inside_uid", -1)) >= 0: continue
			if cell not in _dep_interaction_paths._footprint_cells(target): continue
			var defence := roundi(preload("res://simulation/definitions/combat_rules.gd").defence(target,true)*100.0)
			var damage := float(maxi(1,int(float(int(effect.attackCents)-defence)/100.0)))
			_apply_hit(target,damage,int(effect.sourceUid)); break
		_effects.visual("impact", [Vector2(effect.tx,effect.ty)])

func _hostile_owners(a: int, b: int) -> bool:
	if a <= 0 or b <= 0 or a == b: return false
	return a == battle.player_owner or b == battle.player_owner

func nearest_mobile_contact(u: Dictionary) -> Dictionary:
	const Rules = preload("res://simulation/definitions/combat_rules.gd")
	if not Rules.can_attack(u) or preload("res://simulation/combat/stratagem_rules.gd").active(u): return {}
	if u.state == "attack" and u.target is Dictionary and _attack_in_reach(u,u.target,Rules.effective_range(u)): return {}
	return _nearest_enemy(u,int(VisibilityRuntime.effective_vision(u)),true)

## 4247A0 scans occupied cells, excluding the center. 451C90 consumes only
## the first slot of its 16-entry buffer; 46B1C9 also takes the first for a tower.
func _nearest_enemy(u: Dictionary, radius: int, mobile_contact := false) -> Dictionary:
	const Grid = preload("res://simulation/navigation/range_grid.gd")
	var owner := int(u.owner)
	if owner <= 0 or radius < 1: return {}
	var center := Grid.cell(Vector2(u.ax,u.ay))
	var rows := int(battle.map_data.rows)
	var cols := int(battle.map_data.cols)
	var layers: Array = _dep_spatial_index.target_layers()
	var extent := Vector2i(radius, radius * 2)
	var inside := Grid.in_bounds(center - extent,rows,cols) and Grid.in_bounds(center + extent,rows,cols)
	for r in range(1,radius+1):
		for offset: Vector2i in Grid.offsets(center.y,r):
			var cell := center + offset
			if not inside and not Grid.in_bounds(cell,rows,cols): continue
			var first = null
			for layer: Dictionary in layers:
				var bucket = layer.get(cell)
				if bucket == null: continue
				for uid in bucket:
					var unit: Dictionary = bucket[uid]
					if int(unit.owner) <= 0 or int(unit.owner) == owner: continue
					if mobile_contact and (unit.is_building or not _hostile_owners(owner,int(unit.owner)) or Roles.is_civilian(int(unit.unit)) or int(unit.unit) in [50,51]): continue
					if not unit.alive or unit.die_t >= 0 or unit.get("attached",false) or int(unit.get("site_inside_uid",-1)) >= 0: continue
					# Temporary overlaps in the remake have no single native cell
					# handle. Resolve them by stable UID, independent of insertion.
					if first == null or int(uid) < int(first.uid): first = unit
			if first == null: continue
			if not _hostile_owners(owner,int(first.owner)): return {}
			if u.is_building: return first
			# Classes 2/4/8/11 in the first slot suppress this scan. The
			# original does not try the next candidate after this check.
			if int(first.unit) in [21,22,24,25,50,51] or Roles.is_civilian(int(first.unit)): return {}
			return first
	return {}

## F2, debug and benchmark orders use a separate, map-wide pixel query.
func _nearest_visible_enemy(u: Dictionary, max_d: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := max_d * max_d
	var ux: float = u.ax
	var uy: float = u.ay
	var my_owner := int(u.owner)
	var player_side := my_owner == battle.player_owner
	_dep_spatial_index._index_ensure_current()
	for owner_key in battle._targets:
		var owner := int(owner_key)
		if owner == my_owner or owner == 0:
			continue
		if not _hostile_owners(my_owner, owner):
			continue                    # AI 只与玩家为敌（R09）
		var bucket: Dictionary = battle._targets[owner_key]
		for e in bucket.values():
			var dx: float = e.ax - ux
			var dy: float = e.ay - uy
			var d2: float = dx * dx + dy * dy
			if d2 >= bd: continue
			if not e.alive or e.die_t >= 0.0 or bool(e.get("attached", false)): continue
			# Direct fixture/event edits may leave ownership out of sync with its bucket.
			if int(e.owner) != owner and not _hostile_owners(my_owner, int(e.owner)): continue
			if player_side and not _visibility.is_visible(Vector2(e.ax, e.ay)): continue
			if d2 < bd:
				bd = d2
				best = e
	return best

func _attack_in_reach(a: Dictionary, b: Dictionary, attack_range: float) -> bool:
	if attack_range <= 1: return _melee_line_clear(a,b)
	const Grid = preload("res://simulation/navigation/range_grid.gd")
	# CB 424D48: a ranged unit fires from its anchor, including a large
	# catapult. The target is found by its handle on any occupied cell.
	var source: Vector2i = _dep_spatial_index._unit_cell(a)
	for target: Vector2i in _dep_interaction_paths._footprint_cells(b):
		if not Grid.in_bounds(target, battle.map_data.rows, battle.map_data.cols): continue
		var distance := Grid.distance(source,target)
		if distance > 0 and distance <= attack_range: return true
	return false

func _melee_line_clear(a: Dictionary, b: Dictionary) -> bool:
	var positions:=PackedFloat64Array([float(a.ax),float(a.ay),float(b.ax),float(b.ay)])
	var identity:=Vector3i(int(b.uid),int(a.unit),int(b.unit))
	var version: int=_nav.version;var uid:=int(a.uid)
	var previous=_contact_cache.get(uid)
	# Layer is a function of type and this navigation revision. Resolve the
	# port and endpoint footprints only on a cache miss, never on a stable hit.
	if previous!=null and previous.version==version and previous.identity==identity and previous.positions==positions:return bool(previous.clear)
	var clear: bool = _dep_interaction_paths._melee_contact(
		_dep_interaction_paths._footprint_cells(a), _dep_interaction_paths._footprint_cells(b),
		_dep_command_groups._nav_layer(a))
	_contact_cache[uid]={"positions":positions,"identity":identity,"version":version,"clear":clear}
	return clear

func officer_rank_name(off: Dictionary) -> String:
	return str(preload("res://simulation/officers/officer_progression.gd").cell(off).rank)

func _kill(u: Dictionary, by: Dictionary = {}) -> void:
	if u.die_t >= 0 or not u.alive: return
	_contact_cache.erase(int(u.uid))
	if by.is_empty():
		for attacker in battle.units:
			if int(attacker.uid)==int(u.get("last_attacker_uid",-1)):by=attacker;break
	# R07：待确认的施法不能留给尸体；死亡动画期间 alive 仍为 true。
	if is_same(battle.jimou_caster, u):
		_dep_abilities._reset_jimou()
	# 同步移除失效引用，避免暂停在死亡当tick后保存出悬空研究订单。
	if u.is_building:
		_dep_technology.cancel_destroyed_building(int(u.uid))
		_dep_production.cancel_destroyed_building(u)
	if int(u.unit) in Config.GATE_TYPES: _nav.remove_gate(u)
	# 运输船被击沉：船上的被载单位一并死亡/移除（原版：船失效 → 被载单位收模式 0x12）。
	if int(u.get("unit", -1)) == Roles.transport_id():
		for p in _transports.passengers(u): _kill(p, by)
		ManifestState.set_carry_n(u, 0)
		ManifestState.set_carry_hp(u, 0.0)
		ManifestState.set_loaded(u, false)
		ManifestState.set_unload_active(u, false)
		ManifestState.set_unload_t(u, 0)
	if bool(u.get("attached",false)):
		var carrier: Dictionary=_transports.ship_for(u)
		if not carrier.is_empty():
			UnitPosition.place_pixels(u, float(carrier.ax), float(carrier.ay));UnitPosition.place_cell(u, int(carrier.A), int(carrier.B))
			ManifestState.set_carry_n(carrier, maxi(0,int(carrier.carry_n)-1))
			ManifestState.set_carry_hp(carrier, maxf(0,float(carrier.carry_hp)-float(u.hp)));ManifestState.set_loaded(carrier, int(carrier.carry_n)>0)
		ManifestState.set_aboard_uid(u, -1) # 仍隐藏至死亡清理；不留指向已移除船的悬空引用。
	# 原版 FUN_00422a20 击杀结算（2026-10-16 REA）：
	#   击杀方士气 += 兵种[+0x35]、经验 += 兵种[+0x34]（计入所辖将），被杀方 -士气；
	#   大旗（26）被毁 → 该方全体士气 -50。
	var victim_commander: Dictionary = _dep_command_groups._commander_for(u)
	if not by.is_empty() and bool(by.get("alive", false)):
		var commander: Dictionary = _dep_command_groups._commander_for(by)
		var reward: Dictionary=preload("res://simulation/officers/officer_progression.gd").reward(int(u.unit))
		_dep_officer_teams._grant_officer_exp(by,float(reward.killXp))
		if not commander.is_empty(): commander.status_173 = (int(commander.status_173) + int(reward.morale)) & 255
		if not victim_commander.is_empty(): victim_commander.status_173 = (int(victim_commander.status_173) - int(reward.morale)) & 255
	if int(u.unit) == Config.FLAG_TYPE:
		for other in battle.units:
			if int(other.owner) == int(u.owner) and not other.get("officer", {}).is_empty(): other.status_173 = (int(other.status_173) - 50) & 255
	# 00443041 clears the officer's roster ID. The slot is free but the
	# defeated officer cannot return during this battle, including on sinking.
	if not (u.get("officer", {}) as Dictionary).is_empty():
		_dep_officer_teams._unassign_officer(u, true)
	UnitLifecycle.set_die_t(u, 0.0)
	if u.is_building:
		UnitLifecycle.release_footprint(u, _nav)
		_construction.release_site(u)
	u.state = "dead"
	u.erase("attack_gate_uid")
	u.target = null
	_dep_spatial_index._index_forget(u)               # R13：尸体不再阻挡落点/不再被索敌
	_dep_spatial_index._target_forget(u)
	CommandState.forget_selection(battle, u)

func _die_step(u: Dictionary, delta: float) -> void:
	UnitLifecycle.add_to_die_t(u, delta)
	var rule = preload("res://simulation/definitions/timing/death_visual.gd")
	var frame: int = rule.frame(u,float(u.die_t))
	if frame < 0:
		_dep_battle_simulation._finish_death(u); return
	_dep_battle_simulation._set_frame(u,frame)
	_dep_battle_simulation._fade_unit(u,rule.alpha(u,float(u.die_t)))

func _clip_frame(u: Dictionary, clip: String, dir: int, step: int) -> int:
	return preload("res://simulation/combat/animation_rules.gd").clip_frame(u, clip, dir, step)

func bind_dependencies(world: Object) -> void:
	_dep_abilities = world.abilities
	_dep_battle_simulation = world.battle_simulation
	_dep_command_groups = world.command_groups
	_dep_interaction_paths = world.interaction_paths
	_dep_movement = world.movement
	_dep_officer_teams = world.officer_teams
	_dep_production = world.production
	_dep_spatial_index = world.spatial_index
	_dep_technology = world.technology
	_construction = world.construction
	_effects = world.effects
	_nav = world.nav
	_projectiles = world.projectiles
	_transports = world.transports
	_visibility = world.visibility


func _profile_time(key: String, at: int) -> int:
	var now:=ProfileClock.now(profile_enabled);profile[key]=int(profile.get(key,0))+now-at;return now

## Only a closed gate between the unit and its local hostile target can
## interrupt pursuit. The original target is retained across the detour.
func _blocks_pursuit(u: Dictionary, target: Dictionary, gate: Dictionary) -> bool:
	if gate.is_empty() or int(gate.unit) not in Config.GATE_TYPES or not gate.alive or gate.die_t>=0: return false
	if gate.get("gate_open",false) or gate.get("site",false) or gate.owner!=target.owner or not _hostile_owners(u.owner,gate.owner): return false
	var center := RangeGrid.cell(Vector2(gate.ax,gate.ay))
	var victim := RangeGrid.cell(Vector2(target.ax,target.ay))
	if RangeGrid.distance(center,victim)>5: return false
	var origin := RangeGrid.cell(Vector2(u.ax,u.ay))
	# MED gates 16 and 17 have opposite slopes. The anchor sits on the
	# bottom lip, two half-rows below the centre of a map passage.
	var slope := -1 if int(gate.unit)==16 else 1
	var plane := center.x*2 + (center.y&1) + slope*(center.y-2)
	var first := origin.x*2 + (origin.y&1) + slope*origin.y - plane
	var last := victim.x*2 + (victim.y&1) + slope*victim.y - plane
	return first*last<0

func _pursuit_gate(u: Dictionary, target: Dictionary) -> Dictionary:
	if _nav.gates.is_empty() or target.is_building or _dep_command_groups._nav_layer(u)!=0 or _dep_command_groups._nav_layer(target)!=0: return {}
	var origin := Vector2(u.ax,u.ay)
	var destination := Vector2(target.ax,target.ay)
	for gate: Dictionary in _nav.gates:
		if not _blocks_pursuit(u,target,gate): continue
		var gate_pos := Vector2(gate.ax,gate.ay)
		var sight := int(VisibilityRuntime.effective_vision(u))
		var away := RangeGrid.distance(RangeGrid.cell(origin),RangeGrid.cell(gate_pos))
		# A squad can approach the same breach from beyond the guard's own
		# sight. Do not select remote fortifications on a map-wide order.
		if away > 2*sight+3: continue
		# Ignore temporary crowding. A reachable target on the ordinary graph
		# never authorizes a detour. Use the defender's planning graph only
		# to verify this gate is on the route, without opening the live door.
		if not _nav.find_path(origin,destination,true,0,u.owner,u.unit).is_empty(): return {}
		for point: Vector2 in _nav.find_path(origin,destination,true,0,gate.owner,u.unit):
			var cell := _nav.cell_of_px(point.x,point.y)
			for door: Dictionary in _nav.gate_cells.get(_nav._id(cell),[]):
				if is_same(door,gate):return gate
	return {}

func step_attack(u: Dictionary,delta: float,tower: bool) -> void:
	var phase:=ProfileClock.now(profile_enabled)
	var raw_target = u.target
	if not (raw_target is Dictionary) or not raw_target.alive or raw_target.die_t >= 0 or raw_target.get("attached",false) or int(raw_target.get("site_inside_uid",-1)) >= 0 or not _dep_spatial_index._contains_unit(raw_target):
		_dep_command_groups._cancel_unit_command(u)
	else:
		if profile_enabled:phase=_profile_time("validTarget",phase)
		var t: Dictionary=raw_target
		var attack_range: float=preload("res://simulation/definitions/combat_rules.gd").effective_range(u)
		if u.has("attack_gate_uid"):
			var gate: Dictionary=_dep_spatial_index.unit_by_uid(int(u.attack_gate_uid))
			if attack_range<=1 and _blocks_pursuit(u,t,gate) and not _attack_in_reach(u,t,attack_range):
				t=gate
			else:
				u.erase("attack_gate_uid")
				UnitPath.set_points(u,[]);UnitPath.reset_cursor(u)
				UnitMotion.set_repath(u,0.0)
		var kernel:=preload("res://simulation/native/math_kernel.gd").get_kernel()
		var strike: bool
		var in_reach: bool
		var winding := bool(u.get("action_started",false))
		if kernel!=null:
			var prepared: int = kernel.prepare_combat(u,t,attack_range,battle.tile_w,tower,_nav.native_query_context())
			strike = (prepared & 1) != 0
			in_reach = (prepared & 2) != 0
		else:
			in_reach = _attack_in_reach(u,t,attack_range)
			strike = preload("res://simulation/movement/action_clock.gd").attack_phase(u,t,tower,in_reach)
		if profile_enabled:phase=_profile_time("clock",phase)
		if profile_enabled:phase=_profile_time("contact",phase)
		if in_reach and not tower and not u.path.is_empty():
			_finish_attack_step(u,delta)
		elif in_reach:
			UnitMotion.set_route_failures(u, 0)
			UnitPath.set_points(u, []); UnitPath.reset_cursor(u)
			if strike:
				_fire_attack(u,t)
		elif winding and u.action_started:
			# Out of contact, but the release tick has not yet arrived.
			pass
		elif tower:
			_dep_command_groups._cancel_unit_command(u)
		else:
			if winding: UnitMotion.set_repath(u,0.0)
			else: UnitMotion.subtract_from_repath(u, delta)
			if u.repath <= 0:
				repath_attack(u,t,attack_range)
			_dep_movement._follow(u,delta)

	if profile_enabled:phase=_profile_time("hitOrFollow",phase)

## 45BA0D waits for a whole step before ending pursuit. A rounded cell can
## already be in range while the actor is still travelling through it.
func _finish_attack_step(u: Dictionary, delta: float) -> void:
	preload("res://simulation/movement/action_clock.gd").reset(u)
	var cell: Vector2i = _dep_spatial_index._unit_cell(u)
	var layer: int = _dep_command_groups._nav_layer(u)
	# If another body blocks this cell, continue toward the existing waypoint.
	# _follow validates every remaining segment and spends only this tick's travel.
	if _dep_spatial_index._unit_placement_free(cell,int(u.unit),layer,int(u.uid)):
		var point := _nav.anchor_of(cell.x,cell.y)
		if u.path.size()!=1 or u.path[0]!=point:
			UnitPath.set_points(u,[point])
			UnitPath.reset_cursor(u)
	_dep_movement._follow(u,delta)

func repath_attack(u: Dictionary,t: Dictionary,attack_range: float) -> void:
	if attack_range <= 1:
		var route: Array = _dep_interaction_paths._melee_attack_path(u,t)
		if route.is_empty() and not t.is_building:
			var gate := _pursuit_gate(u,t)
			if not gate.is_empty():
				# A rear unit may join the approach, but only attack once it
				# sees the gate (or a player ally already provides vision).
				var cell := RangeGrid.cell(Vector2(u.ax,u.ay))
				var door := RangeGrid.cell(Vector2(gate.ax,gate.ay))
				var sight := int(VisibilityRuntime.effective_vision(u))
				if RangeGrid.distance(cell,door)<=sight or (u.owner==battle.player_owner and _visibility.is_visible(Vector2(gate.ax,gate.ay))):
					u.attack_gate_uid=int(gate.uid)
				t=gate
				if not _attack_in_reach(u,gate,1):route=_dep_interaction_paths._melee_attack_path(u,gate)
		UnitPath.set_points(u,route)
	else:
		UnitPath.set_points(u, _dep_movement._path_to(u,Vector2(t.ax,t.ay),false))
	UnitPath.reset_cursor(u)
	var failures := mini(3, int(u.get("route_failures", 0)) + 1) if u.path.is_empty() else 0
	UnitMotion.set_route_failures(u, failures)
	if attack_range<=1 and int(t.unit) in Config.GATE_TYPES:
		# Renew occupied-front and invalidated-route requests at staggered
		# intervals instead of exponential backoff for the whole line.
		UnitMotion.set_repath(u,(0.45 if u.path.is_empty() else 0.8)+(int(u.uid)%11)*Config.SIM_DT)
		return
	# Stable UID phases spread synchronized retry bursts without using
	# wall time or RNG; the remaining delay is saved with the order.
	UnitMotion.set_repath(u, 0.8*pow(2.0,maxi(0,int(u.route_failures)-1))+(int(u.uid)%11)*Config.SIM_DT)

func try_native_attack(u: Dictionary,delta: float,kernel: Object) -> bool:
	var at:=ProfileClock.now(profile_enabled)
	var result: int=kernel.attack_fast(u,delta,_nav.native_query_context(),battle._target_owner,battle._targets,battle.units,battle._index_units_ref,battle._index_units_size)
	if profile_enabled:at=_profile_time("nativePrepare",at)
	if result<0:return false
	if result&1:_fire_attack(u,u.target)
	# Same range source as the script path (ambush units use their vision radius).
	if result&2:repath_attack(u,u.target,preload("res://simulation/definitions/combat_rules.gd").effective_range(u))
	if result&4:_dep_movement._follow(u,delta)
	UnitMotion.add_to_anim(u, delta)
	if profile_enabled:at=_profile_time("nativeApply",at)
	if kernel.finish_or_separate(u,battle._cell_index,_nav.native_query_context()):
		_dep_spatial_index._separate_unit(u)
		kernel.finish_plain_attack(u)
	if profile_enabled:_profile_time("nativeFinalize",at)
	return true
