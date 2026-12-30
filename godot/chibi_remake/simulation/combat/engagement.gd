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
	if u.get("hold",false) or u.is_building or u.get("attached",false): return
	if int(u.get("site_inside_uid",-1))>=0 or not u.get("alive",true) or float(u.get("die_t",-1))>=0: return
	if int(u.unit) in [50,51] or Roles.is_transport(int(u.unit)) or preload("res://simulation/combat/stratagem_rules.gd").active(u): return
	# Status 5 at rest enters 452CEC before 452E21. During actual movement
	# the subcell displacement bypasses that branch.
	if int(u.get("confused_t",0))>0 and not u.get("moved",false): return
	# 4528E0 admits movement (including pursuit), gathering and delivery.
	# In mode 1 only a land combat officer (category 9) consumes a sample.
	if u.state=="attack":
		if u.get("action_started",false) and (u.get("officer",{}).is_empty() or u.get("team_kind","")=="worker" or Roles.is_naval(int(u.unit))): return
	elif u.state not in ["idle","move","gather","deliver"] and not u.get("moved",false): return
	if counter < MIN_DELAY + host.simulation_rng.randi() % (MAX_DELAY-MIN_DELAY+1):
		counter+=1
		return
	counter=0
	# The shared sample precedes the order filter (4523B9). Busy units do
	# not discard a player order when they happen to consume its threshold.
	if u.state!="idle" or float(u.get("carry",0))>0: return
	# 452160 separates combat classes 3/7/9/13 from workers, civilians and
	# worker commanders. A local scan produces at most one actor's order.
	if Roles.can_harvest(int(u.unit)) or u.get("team_kind","")=="worker" or not Combat.can_attack(u): return
	var sight := preload("res://simulation/visibility/battle_visibility.gd").effective_vision(u)
	var enemy: Dictionary=nearest_enemy.call(u,int(sight))
	if not enemy.is_empty(): engage(u,enemy)

static func engage(u: Dictionary, enemy: Dictionary) -> void:
	u.target = enemy
	u.state = "attack"
	UnitPath.set_points(u, [])
	UnitPath.reset_cursor(u)
	UnitMotion.set_repath(u, 0.0)
