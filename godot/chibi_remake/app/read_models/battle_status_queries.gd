extends RefCounted
const ContextProjection = preload("res://app/read_models/context_projection.gd")
const Frozen = preload("res://simulation/definitions/frozen_data.gd")
var _read_live: Callable
var _context_projection: ContextProjection

func _init(read_live: Callable, context_projection: ContextProjection) -> void:
	_read_live = read_live
	_context_projection = context_projection


func world_identity() -> int:
	var data: Object = _read_live.call()
	return data.world.get_instance_id() if data != null else -1

func clock_view() -> Dictionary:
	var data: Object = _read_live.call()
	return _context_projection.clock(data) if data != null else {}

func effect_views() -> Dictionary:
	var data: Object = _read_live.call()
	return _context_projection.effects(data) if data != null else {}

func event_count() -> int:
	var data: Object = _read_live.call()
	return data.task_events.size() if data != null else 0

func scripted_victory() -> bool:
	var data: Object = _read_live.call()
	return data != null and data.game_end == 1 and data.objective_done

func campaign_officers(retry := false) -> Dictionary:
	var data: Object = _read_live.call()
	if data == null: return {}
	var pool: Object = data.world.officer_pool
	var result: Dictionary = pool.retry_officers() if retry else pool._officer_pool_state()
	Frozen.freeze(result)
	return result

func task_event_id(index: int) -> int:
	var data: Object = _read_live.call()
	if data == null: return -1
	return int(data.task_events[index].id) if index>=0 and index<data.task_events.size() else -1

func ai_level(owner: int) -> int:
	var data: Object = _read_live.call()
	if data == null: return 0
	var tech: Dictionary = data.player_tech if owner == data.player_owner else data.army_tech.get(owner, {})
	return int(tech.get("level", 0))

## Only completion, start or cancellation changes the appearance. Leave the
## per-tick progress counter out of the scene's visual invalidation key.
func headquarters_state() -> Dictionary:
	var data: Object = _read_live.call()
	if data == null: return {}
	var levels := {}
	var upgrades := {}
	for owner in data.army_tech:
		levels[int(owner)] = int(data.army_tech[owner].get("level",0))
	levels[int(data.player_owner)] = int(data.player_tech.get("level",0))
	for job in data.research_jobs:
		var tech := int(job.tech)
		if tech >= 0 and tech <= 2: upgrades[int(job.buildingUid)] = tech + 1
	levels.make_read_only()
	upgrades.make_read_only()
	var state := {"levels":levels, "upgrades":upgrades}
	state.make_read_only()
	return state

func tech_research_name() -> String:
	var data: Object = _read_live.call()
	return data.world.technology.tech_research_name() if data != null else ""

func tech_research_remaining() -> int:
	var data: Object = _read_live.call()
	return data.world.technology.tech_research_remaining() if data != null else 0
