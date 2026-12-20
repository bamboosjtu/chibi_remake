extends RefCounted
## CB.EXE 0x422354..422799 writes a level on the researching building as
## well as the faction. 0x46C710 rescans that family for the human player.
## Research access and the combat bonus bytes have separate lifetimes.
const Rules = preload("res://simulation/definitions/technology_rules.gd")
const Tech = preload("res://simulation/technology/technology_state.gd")
const FAMILIES := {
	0:["level"], 1:["level"], 2:["weapon","armor"], 3:["weapon","armor"],
	4:["bow"], 5:["bow"], 8:["catapult"], 9:["catapult"],
	20:["ship_atk","ship_war","ship_def"]
}
var _by_building := {}
var _retained := {}
var hq_completions := 0

func finish(uid: int, index: int) -> void:
	var completion: Dictionary=Rules.table()[index].completion
	if completion.is_empty():return
	var key: String=completion.keys()[0]
	if not _by_building.has(uid):_by_building[uid]={}
	_by_building[uid][key]=int(completion[key])
	_retained.erase(key)
	if key=="level":hq_completions+=1

func effects(progress: Dictionary) -> Dictionary:
	return progress if _retained.is_empty() else progress.merged(_retained,true)

## Single-line buildings use the first nonzero entry. The armory and dock
## loops stop on the first secondary entry, before the dock's third read.
static func scan(family: Array, entries: Array) -> Dictionary:
	var result:={}
	for key in family:result[key]=0
	for row in entries:
		var value:=int(row.get(family[0],0))
		result[family[0]]=maxi(result[family[0]],value)
		if family.size()==1:
			if value>0:break
			continue
		var second:=int(row.get(family[1],0))
		if second>0:
			result[family[1]]=second
			break
		if family.size()==3:result[family[2]]=maxi(result[family[2]],int(row.get(family[2],0)))
	return result

func lost(building: Dictionary, units: Array, player: int, progress: Dictionary) -> void:
	var kind:=int(building.unit)
	if int(building.owner)!=player or not FAMILIES.has(kind):return
	var family: Array=FAMILIES[kind]
	var removed:=_by_building.erase(int(building.uid))
	var entries:=[]
	for unit in units:
		var uid:=int(unit.uid)
		if not _by_building.has(uid) or int(unit.owner)!=player:continue
		if not unit.alive or unit.die_t>=0 or unit.get("site",false):continue
		if FAMILIES.get(int(unit.unit),[])==family:entries.append(_by_building[uid])
	# A legacy or externally seeded technology level has no recorded site.
	if not removed and entries.is_empty():return
	var surviving:=scan(family,entries)
	for key in family:
		var previous:=int(progress.get(key,0))
		var value:=int(surviving[key])
		if previous==value:continue
		var bonus:=int(_retained.get(key,previous))
		if bonus==value:_retained.erase(key)
		else:_retained[key]=bonus
		progress[key]=value

func snapshot() -> Dictionary:
	if _by_building.is_empty() and _retained.is_empty() and hq_completions==0:return {}
	var rows:={}
	for uid in _by_building:rows[str(uid)]=_by_building[uid].duplicate()
	return {"buildings":rows,"retained":_retained.duplicate(),"hqCompletions":hq_completions}

func restore(record: Dictionary) -> void:
	_by_building.clear()
	var rows: Dictionary=record.get("buildings",{})
	for key in rows:_by_building[int(key)]=rows[key].duplicate()
	_retained=record.get("retained",{}).duplicate()
	hq_completions=int(record.get("hqCompletions",0))

static func valid(value: Variant, ids: Dictionary, player: int, tick: Variant) -> bool:
	if not value is Dictionary:return false
	if value.is_empty():return true
	if value.size()!=3 or not value.get("buildings") is Dictionary:return false
	if not Tech.valid(value.get("retained")):return false
	var count=value.get("hqCompletions")
	if not (count is int or count is float) or not is_finite(count) or count<0 or count>2147483647 or count!=floorf(count):return false
	if not (tick is int or tick is float) or not is_finite(tick):return false
	# A fourth health award is possible only after losing a headquarters
	# and paying for another upgrade. Keep the original three-award ceiling
	# unless actual elapsed research time also permits the additional grant.
	if count>maxf(float(Rules.limits().level),floorf(tick/Rules.ticks())):return false
	for uid in value.buildings:
		if not uid is String or not uid.is_valid_int() or str(int(uid))!=uid or not ids.has(int(uid)):return false
		var building: Dictionary=ids[int(uid)]
		var family: Array=FAMILIES.get(int(building.unit),[])
		if family.is_empty() or building.owner!=player or not building.alive or building.dieT>=0:return false
		var status=building.get("simulation",{})
		if not status is Dictionary or status.get("site",false):return false
		var levels=value.buildings[uid]
		if not Tech.valid(levels) or levels.is_empty():return false
		for key in levels:
			if not family.has(key) or levels[key]<1 or levels[key]>Rules.limits()[key]:return false
			if key=="level" and levels[key]>count:return false
	return true
