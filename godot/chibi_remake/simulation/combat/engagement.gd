extends RefCounted
const UnitMotion = preload("res://simulation/movement/unit_motion.gd")
const UnitPath = preload("res://simulation/movement/unit_path.gd")
const Combat = preload("res://simulation/definitions/combat_rules.gd")
const Roles = preload("res://simulation/definitions/unit_roles.gd")
## CB.EXE 4522B5..452306: all candidates share DAT_00484BB0.
## The threshold is sampled per call, and the comparison precedes increment.
const MIN_DELAY := 10
const MAX_DELAY := 15
var counter := 0

func step(host: RefCounted, u: Dictionary, nearest_enemy: Callable) -> void:
	if u.state!="idle" or u.get("hold",false) or u.is_building or u.get("attached",false): return
	if int(u.get("site_inside_uid",-1))>=0 or float(u.get("carry",0))>0: return
	if Roles.is_transport(int(u.unit)) or preload("res://simulation/combat/stratagem_rules.gd").active(u): return
	if counter < MIN_DELAY + host.simulation_rng.randi() % (MAX_DELAY-MIN_DELAY+1):
		counter+=1
		return
	counter=0
	# 452160 separates combat classes 3/7/9/13 from workers, civilians and
	# worker commanders. A local scan produces at most one actor's order.
	if Roles.can_harvest(int(u.unit)) or u.get("team_kind","")=="worker" or not Combat.can_attack(u): return
	var sight := 10.0 if float(u.get("farsight_t",0))>0 else float(u.get("vision",0))
	var enemy: Dictionary=nearest_enemy.call(u,sight*float(host.tile_w))
	if not enemy.is_empty(): engage(u,enemy)

static func engage(u: Dictionary, enemy: Dictionary) -> void:
	u.target = enemy
	u.state = "attack"
	UnitPath.set_points(u, [])
	UnitPath.reset_cursor(u)
	UnitMotion.set_repath(u, 0.0)
