extends RefCounted
## The save generation stays at v1. A different grid encoding changes the
## simulation fingerprint so old raster masks cannot become map cells.
const ABI := preload("res://app/saves/save_format.gd").RULES_ABI
const GRID_MODEL := "senser/occupied-neighbors/med-exploration"
## Code behavior changes require an ABI review; source/export integrity stays in rules_manifest.
const CATALOG_FIELDS := {
	"unit_definitions.json": ["units"],
	"production_units.json": ["units"],
	"buildings.json": ["units"],
	"unit_tuning.json": ["statusTicks", "hasteMoveMultiplier", "slowMoveMultiplier", "farsightCells"],
	"officers.json": ["blocks"],
	"officer_progression.json": ["thresholds", "levelCap", "gradeTable", "rewards"],
	"command_variants.json": ["three_layer_model"],
	"scenario_rules.json": ["missions", "campaignModes", "defaultDefeatMode"],
	"tech.json": ["rows", "lines", "buildingLines", "researchTicks", "limits"],
	"unit_roles.json": ["workers", "heroes", "naval", "transports", "officers", "meleeTechnology", "navalTechnology", "mobileHpTechnology", "technologyCategories", "channelBAttack"],
	"balance.json": ["armyCap", "commanderCap", "teamMaxMembers", "transportCapacity", "harvest", "work", "abilities"],
	"fire_terrain.json": ["maps"],
}
const METADATA := ["name", "heroTypeName", "description", "source", "sourceSha256", "provenance", "sheet", "sheetK", "spriteName", "rank", "message", "message_id", "sound_id"]
static var _current := ""
static func current() -> String:
	if not _current.is_empty(): return _current
	var records := {}
	for name in CATALOG_FIELDS:
		var document := preload("res://simulation/definitions/rule_catalog.gd").get_catalog(name)
		records[name] = catalog_hash(JSON.stringify(rule_projection(name, document)))
	_current = fingerprint(records)
	return _current

static func catalog_hash(text: String) -> String:
	return JSON.stringify(_canonical(JSON.parse_string(text.trim_prefix("\ufeff")))).sha256_text()

static func _canonical(value):
	if value is Dictionary:
		var result := {};var keys: Array=value.keys();keys.sort()
		for key in keys:result[key]=_canonical(value[key])
		return result
	if value is Array:
		var result: Array=[]
		for item in value:result.append(_canonical(item))
		return result
	return value

static func fingerprint(records: Dictionary) -> String:
	var keys := records.keys();keys.sort()
	var ordered := {}
	for key in keys:
		if CATALOG_FIELDS.has(key): ordered[str(key)] = records[key]
	return (ABI+GRID_MODEL+JSON.stringify(ordered)).sha256_text()

static func rule_projection(name: String, data: Dictionary) -> Dictionary:
	var result := {}
	for key in CATALOG_FIELDS.get(name, []): result[key] = _rule_value(data.get(key))
	if name == "unit_roles.json":
		for key in result:
			if key == "technologyCategories":
				for group in result[key]: group.sort()
			else: result[key].sort()
	return result

static func _rule_value(value):
	if value is Dictionary:
		var result := {}
		for key in value:
			if key in METADATA: continue
			if key == "frames": continue # Atlas layout is presentation-only.
			if key == "clips":
				var lengths := {}
				for clip in value.clips:
					lengths[clip] = value.clips[clip].map(func(row): return row.size())
				result.clips = lengths # Action and death cadence depend on length, not frame pixels.
			elif key == "constructionFrames": continue
			else: result[key] = _rule_value(value[key])
		return result
	if value is Array: return value.map(_rule_value)
	return value
