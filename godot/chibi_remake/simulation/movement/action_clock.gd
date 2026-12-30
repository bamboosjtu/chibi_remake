extends RefCounted
## 攻击/修理共用整数节拍。动作相位只在等待结束后逐tick推进。
const Kernel=preload("res://simulation/native/math_kernel.gd")
const Schema = preload("res://simulation/units/unit_schema.gd")
static var FIELDS: Array = Schema.fields("action")

static func reset(unit: Dictionary) -> void:
	for key in FIELDS: unit[key] = Schema.default_value(key)

static func period(unit: Dictionary) -> int:
	var rate := maxi(1,int(unit.get("rate",100)))
	if int(unit.get("haste_t",0)) > 0: rate *= 2
	elif int(unit.get("slow_t",0)) > 0: rate = maxi(1,rate/2)
	return maxi(1,1000/rate)

static func clip_name(_unit: Dictionary) -> String:
	# 规格中的通用动作行是clips.walk；副动作不是默认攻击行。
	return preload("res://simulation/definitions/timing/action_visual.gd").clip_name(_unit)

static func frames(unit: Dictionary) -> Array:
	var clips=unit.get("clips")
	if clips==null:return []
	var rows=clips.get(preload("res://simulation/definitions/timing/action_visual.gd").CLIP_NAME)
	if rows==null or rows.is_empty(): return []
	return rows[(int(unit.get("dir",0)) & 7) % rows.size()]

static func step(unit: Dictionary, kind: String, target_uid: int, building := false) -> bool:
	var kernel:=Kernel.get_kernel()
	if kernel!=null:return kernel.step_clock(unit,kind,target_uid,building)
	return step_script(unit,kind,target_uid,building)

static func step_script(unit: Dictionary, kind: String, target_uid: int, building := false) -> bool:
	var previous := str(unit.get("action_kind",""))
	if (previous != kind and not (kind == "attack" and previous == "attack_lost")) or int(unit.get("action_target_uid",-1)) != target_uid:
		reset(unit); unit.action_kind = kind; unit.action_target_uid = target_uid
	elif previous == "attack_lost":
		unit.action_kind = kind
	if not bool(unit.get("action_started",false)):
		unit.action_started = true; unit.action_wait = 1
		return false # 命令首tick仅初始化，不推进动作相位。
	var wait := period(unit)
	var before := int(unit.action_wait)
	unit.action_wait = mini(wait,before+1)
	# 45D583 compares before incrementing. Repair has its own cadence.
	if (before if kind=="attack" else int(unit.action_wait)) < wait: return false
	if not building:
		var length := frames(unit).size()
		if length == 0: return false
		unit.action_phase = (int(unit.action_phase)+1) % length
		if int(unit.action_phase) != 2: return false
	unit.action_wait = 0
	return true # 相位保留到下一轮；N<3始终不会返回true。

static func valid_snapshot(state: Dictionary) -> bool:
	return Schema.valid_group(state, "action")

static func restore(state: Dictionary, unit: Dictionary) -> void:
	reset(unit)
	for key in FIELDS:
		if state.has(key): unit[key] = Schema.decode(key, state[key])

static func prepare_attack(unit: Dictionary,target: Dictionary,attack_range: float,width: float,tower: bool) -> int:
	var kernel:=Kernel.get_kernel()
	if kernel!=null:return int(kernel.prepare_attack(unit,target,attack_range,width,tower))
	return prepare_attack_script(unit,target,attack_range,width,tower)

## Clock and facing are shared. Actual battle reach needs the map and both
## footprints; the standalone math probe below has no navigation context.
static func step_facing_attack(unit: Dictionary, target: Dictionary, tower: bool) -> bool:
	var offset:=Vector2(target.ax-unit.ax,target.ay-unit.ay)
	unit.dir=int(round(offset.angle()/(PI/4.0)))&7
	return step_script(unit,"attack",int(target.uid),tower)

static func attack_phase(unit: Dictionary, target: Dictionary, tower: bool, in_reach: bool) -> bool:
	if in_reach: return step_facing_attack(unit,target,tower)
	if unit.get("action_kind","") not in ["attack","attack_lost"]: return false
	# Only a swing that has already begun against this target may continue.
	# Do not turn or draw a swing at empty ground. A miss releases the clock.
	if not unit.get("action_started",false) or int(unit.action_target_uid)!=int(target.uid) or step_script(unit,"attack",int(target.uid),tower):
		reset(unit)
	else:
		unit.action_kind="attack_lost"
	return false

static func prepare_attack_script(unit: Dictionary,target: Dictionary,attack_range: float,width: float,tower: bool) -> int:
	const Grid = preload("res://simulation/navigation/range_grid.gd")
	var distance := Grid.distance(Grid.cell(Vector2(unit.ax,unit.ay),width),Grid.cell(Vector2(target.ax,target.ay),width))
	var in_reach := distance > 0 and distance <= attack_range
	var strike := attack_phase(unit,target,tower,in_reach)
	return (1 if strike else 0)|(2 if in_reach else 0)
