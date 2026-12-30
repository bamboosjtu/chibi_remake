extends RefCounted
## File admission is independent of an installed map and any live world.
const Format = preload("res://app/saves/save_format.gd")
const Schema = preload("res://simulation/units/unit_schema.gd")
const Cost = preload("res://simulation/definitions/resource_cost.gd")
const Semantics = preload("res://app/saves/snapshot_semantics.gd")
const Relations = preload("res://app/saves/unit_relations.gd")
const OfficerRules = preload("res://simulation/definitions/officer_grades.gd")
const RESOURCE_KEYS = Cost.KEYS

static func integer(value, minimum := 0) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value)) and float(value)>=minimum and float(value)<=2147483647

static func number(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func supported_version(data: Dictionary) -> bool:
	return integer(data.get("v")) and int(data.v) == Format.VERSION

static func valid_header(data: Dictionary) -> bool:
	return supported_version(data) and integer(data.get("nextUid")) and integer(data.get("gameEnd")) and int(data.gameEnd)<=2

static func valid_collections(data: Dictionary) -> bool:
	if not data.get("resources") is Dictionary or not data.get("trainings") is Array: return false
	for key in RESOURCE_KEYS:
		if not number(data.resources.get(key)) or float(data.resources[key])<0: return false
	for key in data.resources:
		if key not in RESOURCE_KEYS: return false
	for order in data.trainings:
		if not order is Dictionary or not integer(order.get("buildingUid")) or not integer(order.get("unit")): return false
		if not integer(order.get("owner")) or not order.get("ticks") is bool or not order.ticks: return false
		if not integer(order.get("t")) or not Cost.valid(order.get("cost")): return false
	return true

static func valid(data: Dictionary) -> bool:
	if not valid_header(data) or data.get("kind")!="save": return false
	if not data.get("map") is String or data.map.is_empty() or not data.get("units") is Array: return false
	if not valid_collections(data) or not data.get("simulation") is Dictionary: return false
	if not preload("res://simulation/visibility/battle_visibility.gd").valid_encoding(data.simulation.get("explored")): return false
	# A pre-release save can have the same numeric version. Reject it before
	# the slot catalog or backup rotation treats it as a usable record.
	if data.simulation.get("rulesRevision") != preload("res://app/saves/rules_identity.gd").current(): return false
	if not known_world_fields(data.simulation) or not valid_officer_pool(data.simulation, data.units): return false
	if not Semantics.valid_tasks(data.simulation) or not Semantics.valid_control(data.simulation) or not Semantics.valid_timing(data.simulation): return false
	var seen := {}
	for record in data.units:
		if not record is Dictionary or not Schema.valid_record(record): return false
		if seen.has(int(record.uid)) or not record.get("simulation") is Dictionary: return false
		seen[int(record.uid)] = record
		if not Schema.valid_snapshot(record.simulation): return false
		if not preload("res://simulation/movement/tick_timers.gd").valid_snapshot(record.simulation): return false
	if not Semantics.valid_order_references(seen, int(data.nextUid)): return false
	return preload("res://simulation/transport/transports.gd").valid_records(seen)

## A reserve or casualty belongs only to this battle. Its active counterpart
## must not simultaneously carry a second set of HP and strategy points.
static func valid_officer_pool(simulation: Dictionary, units: Array) -> bool:
	var pool = simulation.get("officerPool", {})
	if not pool is Dictionary: return false
	var inactive := {}
	for key in pool:
		var row = pool[key]
		if not row is Dictionary: return false
		if not integer(row.get("exp", 0)) or not integer(row.get("level", 0)): return false
		if not row.get("hasExp", true) is bool or (not row.get("hasExp", true) and int(row.get("exp", 0)) != 0): return false
		if not row.has("reserve"): continue
		if not key is String or not key.is_valid_int() or str(int(key)) != key or int(key)<0 or int(key)>=117: return false
		var reserve = row.reserve
		if not reserve is Dictionary or reserve.size() != 2 or not number(reserve.get("hp")) or not number(reserve.get("mou")): return false
		if not OfficerRules.valid_reserve_hp(reserve.hp) or reserve.mou < 0 or reserve.mou > 2147483647: return false
		if reserve.hp == 0 and reserve.mou != 0: return false
		inactive[int(key)] = true
	if not inactive.is_empty():
		for unit in units:
			if not unit is Dictionary or not integer(unit.get("officerIndex"), -1) or inactive.has(int(unit.officerIndex)): return false
	return true

static func known_world_fields(simulation: Dictionary) -> bool:
	for key in simulation:
		if key not in Format.WORLD_FIELDS: return false
	if simulation.has("entryOfficers"):
		if not simulation.entryOfficers is Dictionary: return false
		for key in simulation.entryOfficers:
			if not key is String or not key.is_valid_int() or str(int(key)) != key or int(key) < 0 or int(key) >= 117: return false
			var row = simulation.entryOfficers[key]
			if not row is Dictionary or row.size() != 3 or not row.get("hasExp") is bool: return false
			for field in ["exp","level"]:
				var n = row.get(field)
				if not (n is int or n is float) or not is_finite(float(n)) or n < 0 or n > 2147483647 or n != floorf(n): return false
			if row.level > 9 or (not row.hasExp and row.exp != 0): return false
	for key in ["contentRevision","rulesRevision"]:
		if not simulation.get(key) is String or simulation[key].length()!=64: return false
	return true

static func valid_new(data: Dictionary) -> bool:
	if not valid(data): return false
	var world: Dictionary = data.simulation
	for field in Format.WORLD_FIELDS:
		if field not in Format.OPTIONAL_WORLD_FIELDS and not world.has(field): return false
	if not world.objectiveDone is bool or not world.explored is String: return false
	if not world.decorResources is Dictionary or not world.officerPool is Dictionary: return false
	for record in data.units:
		if not Relations.required_on_write(record.simulation): return false
	return true
