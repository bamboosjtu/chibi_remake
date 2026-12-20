extends SceneTree
## The compact table fixtures are captured from the CD update at 0x46C710.
## The C13 portion exercises queued purchases and actual world replacement.
const Sites=preload("res://simulation/technology/research_sites.gd")
const Technology=preload("res://simulation/definitions/technology_rules.gd")
var b: Node2D
var game: Node
var finished:=false

func _initialize() -> void:
	create_timer(60).timeout.connect(func():
		if not finished:quit(1))
	run.call_deferred()

func owned(kind: int) -> Dictionary:
	for u in b.units:
		if u.owner==b.player_owner and u.unit==kind and u.alive and u.die_t<0:return u
	return {}

func spawn(kind: int,offset: int) -> Dictionary:
	for i in range(16):
		if b.world.entity_factory._spawn_unit(kind,b.player_owner,800+offset+440*(i%5),420+352*(i/5),true):
			return b.units.back()
	assert(false,"failed to place test fixture")
	return {}

func complete(building: Dictionary,index: int) -> void:
	var tech=b.world.technology
	b.selected=[building]
	assert(tech._start_tech(index),str(index)+" "+tech.tech_block_reason(index))
	for tick in Technology.ticks():
		b.sim_tick+=1
		tech._process_tech(b.SIM_DT)
	assert(tech.tech_is_completed(index))
	b.selected=[]

func snapshot() -> Dictionary:
	var data: Dictionary=game.snapshot(b.units,b.world.economy.player_resources(),b.scene_controller._save_extra())
	assert(not data.is_empty() and game.is_valid_save(data))
	return data

func run() -> void:
	var data=JSON.parse_string(FileAccess.get_file_as_string(get_script().resource_path.get_base_dir().path_join("../inputs/research-site-cases.json")))
	assert(data.cases.size()==17 and data.opponentIgnored)
	var ledger:=Sites.new()
	var grades: Dictionary=data.initial.duplicate()
	ledger.finish(1,0)
	ledger.lost({"unit":0,"uid":1,"owner":3},[],2,grades)
	assert(grades==data.initial and ledger.snapshot().buildings.has("1"))
	for entry in data.cases:
		var rows:=[]
		var family: Array=Sites.FAMILIES.get(int(entry.lost),[])
		if not family.is_empty():
			for slot in entry.survivors:
				if slot.size()>2 and int(slot[2]) in [18,19]:continue
				var row:={}
				for n in family.size():row[family[n]]=int(slot[1][n])
				rows.append(row)
			var observed:=Sites.scan(family,rows)
			for key in family:assert(observed[key]==entry.observed[key],str(entry["case"]))
	print("DISC COMPARISON PASS ",data.cases.size())
	game=root.get_node("Game")
	game.current_map="chibic13"
	b=load("res://main.tscn").instantiate()
	root.add_child(b)
	b.set_process(false)
	b.cli_mode=true
	b.ai=null
	b.gold=200000
	b.wood=200000
	b.stone=200000
	b.food=10000
	var hq:=owned(1)
	var armory:=owned(3)
	var other:=spawn(3,55)
	var reserve:=spawn(1,575)
	var infantry:=spawn(32,838)
	var uid:=int(infantry.uid)
	var extra:=int(other.uid)
	var other_hq:=int(reserve.uid)
	var initial_hq:=int(hq.uid)
	var primary:=int(armory.uid)
	var team:=int(b.player_owner)
	complete(hq,0)
	complete(hq,1)
	complete(owned(5),3)
	complete(armory,6)
	complete(owned(5),4)
	complete(other,7)
	complete(armory,9)
	complete(owned(20),22)
	complete(owned(5),5)
	complete(other,8)
	complete(hq,2)
	complete(owned(20),21)
	complete(owned(20),20)
	var bonus: float=infantry.attack_bonus
	var held: float=reserve.hp
	var state:=snapshot()
	assert(state.simulation.researchSites.buildings[str(extra)].weapon==3)
	assert(state.simulation.researchSites.buildings[str(primary)].weapon==1)
	assert(b.saver.apply_snapshot(state))
	b.world.combat._kill(b.world.spatial_index.unit_by_uid(extra))
	assert(b.player_tech.weapon==1 and b.player_tech.armor==1)
	assert(b.world.technology.tech_is_next(7))
	assert(b.world.spatial_index.unit_by_uid(uid).attack_bonus==bonus)
	b.world.combat._kill(b.world.spatial_index.unit_by_uid(initial_hq))
	assert(b.world.technology.production_level(team)==0 and b.player_tech.level==0)
	assert(b.world.technology.tech_is_next(0))
	assert(b.saver.apply_snapshot(snapshot()))
	assert(b.world.spatial_index.unit_by_uid(uid).attack_bonus==bonus)
	assert(b.world.spatial_index.unit_by_uid(other_hq).hp==held)
	complete(b.world.spatial_index.unit_by_uid(other_hq),0)
	assert(b.player_tech.level==1)
	assert(b.world.spatial_index.unit_by_uid(other_hq).hp==held+400)
	assert(b.saver.apply_snapshot(snapshot()))
	var remaining=b.world.spatial_index.unit_by_uid(primary)
	complete(remaining,7)
	assert(b.world.spatial_index.unit_by_uid(uid).attack_bonus<bonus)
	b.world.combat._kill(owned(20))
	assert(not b.world.technology.tech_is_completed(20))
	assert(not b.world.technology.tech_is_completed(21))
	assert(not b.world.technology.tech_is_completed(22))
	var before:=snapshot()
	var live=b.world
	var identity=game.save_checksum(b.saver.continuation_snapshot(game))
	for bad in ["soldier","wrong family","level","count","effects","missing site"]:
		var changed: Dictionary=before.duplicate(true)
		var record: Dictionary=changed.simulation.researchSites
		match bad:
			"soldier":record.buildings[str(uid)]={"weapon":2}
			"wrong family":record.buildings[str(primary)]={"level":1}
			"level":record.buildings[str(primary)]={"weapon":4}
			"count":record.hqCompletions=999999
			"effects":record.retained={"weapon":-1}
			"missing site":record.buildings["9999999"]={"weapon":1}
		changed.erase("checksum")
		changed.checksum=game.save_checksum(changed)
		assert(game.is_valid_save(changed))
		assert(not b.saver.apply_snapshot(changed),bad)
		assert(is_same(live,b.world))
	assert(identity==game.save_checksum(b.saver.continuation_snapshot(game)))
	assert(b.saver.apply_snapshot(before))
	assert(not b.world.technology.tech_is_completed(21))
	print("RESEARCH SITES PASS completion / rescan / retained combat bonuses / repeated headquarters / isolation / save-load")
	b.free()
	finished=true
	quit()
