extends SceneTree
const Grid = preload("res://simulation/navigation/range_grid.gd")
const Visibility = preload("res://simulation/visibility/battle_visibility.gd")
const Timers = preload("res://simulation/movement/tick_timers.gd")
var done := false

func _initialize() -> void:
	create_timer(60).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()

func source(uid: int, vision := 4) -> Dictionary:
	return {"uid":uid,"alive":true,"die_t":-1,"owner":1,"unit":30,"is_building":false,"attached":false,"ax":1000.0,"ay":600.0,"vision":vision,"farsight_t":0}

func run() -> void:
	equivalence()
	disc_masks()
	site_sight()
	var fog := Visibility.new()
	fog.setup(Vector2(2200,1200))
	var first := source(1)
	var second := source(2)
	fog.update([first,second],1)
	var cell := Grid.cell(Vector2(first.ax,first.ay))
	var center := cell.y * fog.width + cell.x
	assert(fog.current[center] == 1 and fog.reveals[center] == 2)
	var revision: int = fog.revision
	fog.update([first,second],1)
	assert(fog.revision == revision and fog.reveals[center] == 2)
	first.alive = false; fog.update([first,second],1)
	assert(fog.current[center] == 1 and fog.reveals[center] == 1)
	for update in [fog.update, fog.update_script]:
		second.site_inside_uid = 12
		update.call([first,second],1)
		assert(fog.current[center] == 0 and fog.reveals[center] == 0 and fog.explored[center] == 1)
		second.site_inside_uid = -1
		update.call([first,second],1)
		assert(fog.current[center] == 1 and fog.reveals[center] == 1)
	second.attached = true; fog.update([first,second],1)
	assert(fog.current[center] == 0 and fog.reveals[center] == 0 and fog.explored[center] == 1)
	for step in range(30):
		second.attached = false; second.ax += 11
		fog.update([second],1)
		second.attached = true; fog.update([second],1)
	assert(fog.reveals.count(0) == fog.reveals.size(), "moving/removing reveal sources must not leak counts")
	print("VISIBILITY OVERLAP PASS overlapping sources / remove one / no passenger reveal / incremental movement")
	first = source(1)
	var far_point := Vector2(first.ax + 8 * 44, first.ay)
	fog.setup(Vector2(2200,1200)); fog.update([first],1)
	assert(not fog.is_visible(far_point))
	first.farsight_t = 1; fog.update([first],1)
	assert(not fog.is_visible(far_point) and not fog.is_explored(far_point), "Standing cast cannot discover new terrain")
	first.ax+=44; fog.update([first],1)
	assert(fog.is_visible(far_point))
	first.farsight_t = 0; fog.update([first],1)
	assert(not fog.is_visible(far_point))
	var encoded: String = fog.snapshot()
	var restored := Visibility.new(); restored.setup(Vector2(2200,1200))
	assert(restored.valid_snapshot(encoded))
	restored.restore(encoded,[first],1)
	assert(restored.explored == fog.explored and restored.current == fog.current and restored.reveals == fog.reveals)
	first.vision = 14; first.ax-=44; fog.update([first],1)
	var outer := Vector2(first.ax + 12 * 44, first.ay)
	assert(fog.is_visible(outer))
	first.farsight_t = 800; fog.update([first],1)
	assert(Visibility.effective_vision(first) == 10 and not fog.is_visible(outer), "far sight replaces radius with ten")
	print("VISIBILITY FARSIGHT PASS fixed10 / expiry memory / snapshot cache rebuilt / larger base radius replaced")
	root.get_node("Game").current_map = "chibil1"
	var b: Node2D = load("res://main.tscn").instantiate(); root.add_child(b)
	b.set_process(false); b.cli_mode = true; b.ai = null
	var orders = b.world.harvest_orders
	var building: Dictionary = b.units.filter(func(u): return u.unit == 24 and u.stock > 0)[0]
	var empty_house: Dictionary = b.units.filter(func(u): return u.unit == 24 and u.stock == 0)[0]
	var click := Vector2(building.ax, building.ay - building.h * 0.5)
	assert(is_same(orders._resource_at(click), building))
	var sight = b.world.visibility
	assert(sight.width==int(b.map_data.rows) and sight.height==int(b.map_data.cols))
	mobile_sight(b)
	invalid_saves(b)
	sight.setup(Vector2(b.map_data.terrainW,b.map_data.terrainH),Vector2i(b.map_data.rows,b.map_data.cols))
	assert(orders.player_resource_at(click).is_empty())
	var scout := source(9000)
	scout.ax = building.ax; scout.ay = building.ay
	sight.update([scout],1)
	assert(is_same(orders.player_resource_at(click),building))
	sight.update([],1)
	assert(is_same(orders.player_resource_at(click),building))
	building.owner = 3
	assert(orders.player_resource_at(click).is_empty())
	building.owner = 0
	var empty_point := Vector2(empty_house.ax, empty_house.ay - empty_house.h * 0.5)
	scout.ax = empty_house.ax
	scout.ay = empty_house.ay
	sight.update([scout],1)
	assert(sight.is_visible(Vector2(empty_house.ax, empty_house.ay)))
	assert(orders.player_resource_at(empty_point).is_empty(), "Empty MED houses cannot be harvested even in sight")
	sight.update(b.units, b.player_owner)
	var hero: Dictionary = b.units.filter(func(u):return u.owner == b.player_owner and b.world.command_groups._is_hero_unit(u))[0]
	var enemy: Dictionary = b.units.filter(func(u):return u.owner != 0 and u.owner != b.player_owner and not u.is_building)[0]
	for unit in b.units: b.world.command_groups._cancel_unit_command(unit)
	for key in Timers.STATUS_KEYS: hero[key] = 1
	hero.attached = true; hero.state = "move"; hero.path = [Vector2(hero.ax+44,hero.ay)]
	var before := Vector2(hero.ax,hero.ay)
	b.world.unit_actions._step_unit(hero,b.SIM_DT)
	assert(Timers.STATUS_KEYS.all(func(key):return hero[key] == 0))
	assert(hero.state == "move" and hero.path.size() == 1 and Vector2(hero.ax,hero.ay) == before)
	hero.attached = false; b.world.command_groups._cancel_unit_command(hero); hero.hold=true; enemy.hold=true
	enemy.ax = hero.ax + 44; enemy.ay = hero.ay
	var hp: float = hero.hp; var enemy_hp: float = enemy.hp
	for step in range(120):
		b.world.unit_actions._step_unit(hero,b.SIM_DT); b.world.unit_actions._step_unit(enemy,b.SIM_DT)
	assert(hero.state == "idle" and enemy.state == "idle" and hero.hp == hp and enemy.hp == enemy_hp)
	hero.state = "attack"; hero.target = enemy; hero.cool = 0
	for step in range(300):
		b.world.unit_actions._step_unit(hero,b.SIM_DT)
		if enemy.hp < enemy_hp: break
	assert(enemy.hp < enemy_hp and enemy.state == "idle", "explicit attack works without implicit retaliation")
	# 避免其他原有关卡单位影响最近目标，使用隔离世界验证双向箭楼与AI互不射击。
	b.units = [hero,enemy]
	assert(b.world.entity_factory._spawn_unit(18,b.player_owner,hero.ax,hero.ay,true))
	var tower: Dictionary = b.units.back()
	b.visibility.update(b.units,b.player_owner)
	b.world.unit_actions._step_unit(tower,b.SIM_DT)
	assert(tower.state == "attack" and is_same(tower.target,enemy))
	enemy.ax = tower.ax + float(tower.atk_range) * b.tile_w + 100
	b.world.battle_simulation._place_unit(enemy)
	var tower_pos := Vector2(tower.ax,tower.ay)
	b.world.unit_actions._step_unit(tower,b.SIM_DT)
	assert(tower.state=="attack" and tower.action_kind=="attack_lost")
	var pending: int = b.projectiles.active.size()
	for tick in range(100):
		if tower.state=="idle":break
		b.world.unit_actions._step_unit(tower,b.SIM_DT)
	assert(b.projectiles.active.size()==pending,"Tower cannot fire through a missed release")
	assert(tower.state == "idle" and Vector2(tower.ax,tower.ay) == tower_pos)
	tower.owner = enemy.owner; enemy.ax = tower.ax+44; enemy.owner = 4
	hero.attached = true
	for unit in [tower,enemy,hero]: b.world.battle_simulation._place_unit(unit)
	b.world.unit_actions._step_unit(tower,b.SIM_DT)
	assert(tower.state == "idle", "AI towers must not fire on other AI factions")
	hero.attached = false; hero.ax = tower.ax; hero.ay = tower.ay-22
	b.world.battle_simulation._place_unit(hero)
	b.world.unit_actions._step_unit(tower,b.SIM_DT)
	assert(tower.state == "attack" and is_same(tower.target,hero))
	print("VISIBILITY EXECUTION PASS passenger timers / hold preserves idle / explicit attack / towers both sides / no AI-versus-AI / stationary")
	done = true; b.queue_free(); await process_frame; quit(0)

func anchor(c: Vector2i) -> Vector2:
	return Vector2(44*c.x + 22*(c.y&1) + 22,11*c.y + 22)

func invalid_saves(b: Node2D) -> void:
	var game: Node=root.get_node("Game")
	var good: Dictionary=game.snapshot(b.units,b.world.economy.player_resources(),b.saver.save_extra())
	var token: int=b.world.get_instance_id()
	var state: String=game.save_checksum(b.saver.continuation_snapshot(game))
	var other:=PackedByteArray()
	other.resize(120*360)
	var corrupt: PackedByteArray=b.visibility.explored.duplicate()
	corrupt[0]=2
	for encoded in ["",Marshalls.raw_to_base64(other),Marshalls.raw_to_base64(corrupt)]:
		var edited:=good.duplicate(true)
		edited.simulation.explored=encoded
		edited.erase("checksum");edited.checksum=game.save_checksum(edited)
		assert(game.verify_save_checksum(edited))
		if encoded != Marshalls.raw_to_base64(other):
			assert(not game.is_valid_save(edited) and not game.can_rotate_save(edited))
		assert(not b.saver.apply_snapshot(edited),"Malformed exploration must be rejected")
		assert(b.world.get_instance_id()==token and game.save_checksum(b.saver.continuation_snapshot(game))==state)

func disc_masks() -> void:
	for sample in [[30,110,81,121],[30,111,81,121],[1,4,51,68],[88,246,52,69]]:
		var fog:=Visibility.new()
		fog.setup(Vector2(4048,2910),Vector2i(90,250))
		var center:=Vector2i(sample[0],sample[1])
		var point:=anchor(center)
		var soldier:=source(32,5)
		soldier.unit=32; soldier.ax=point.x; soldier.ay=point.y
		fog.update([soldier],1)
		assert(fog.current.count(1)==sample[2] and fog.explored.count(1)==sample[3])
		assert(fog.current.size()==22500 and fog.is_visible(point))
		assert(not fog.is_visible(anchor(Vector2i(-1,center.y))) and not fog.is_explored(anchor(Vector2i(90,center.y))))
		if center.x!=30: continue
		for delta in [Vector2(176,0),Vector2(0,-88),Vector2(88,44)]:
			assert(fog.is_visible(point+delta) and fog.is_visible(point-delta))
		for delta in [Vector2(220,0),Vector2(0,110),Vector2(110,55)]:
			assert(not fog.is_visible(point+delta) and fog.is_explored(point+delta))
			assert(not fog.is_visible(point-delta) and fog.is_explored(point-delta))
		assert(not fog.is_explored(point+Vector2(264,0)))
		var prior:=fog.snapshot()
		soldier.ax+=11.0; soldier.ay+=4.0; fog.update([soldier],1)
		assert(fog.snapshot()==prior,"Subcell sprite offsets must not move vision")
		soldier.farsight_t=800; fog.update([soldier],1)
		assert(fog.snapshot()==prior and fog.reveals.count(1)==361 and fog.current.count(1)==121)
		var restored:=Visibility.new()
		restored.setup(Vector2(4048,2910),Vector2i(90,250))
		restored.restore(prior,[soldier],1)
		assert(restored.current==fog.current and restored.explored==fog.explored and restored.reveals==fog.reveals)
		soldier.ax=point.x+44.0; soldier.ay=point.y
		for view in [fog,restored]:
			view.update([soldier],1)
			assert(view.current.count(1)==361 and view.explored.count(1)==441)
			view.set_full_reveal(true); view.set_full_reveal(false)
			assert(view.current.count(1)==361 and view.explored.count(1)==441)
		soldier.farsight_t=0; fog.update([soldier],1)
		assert(fog.current.count(1)==81 and fog.explored.count(1)==441)
	print("DISC FOG PASS staggered rows / clipped edges / 81-121 / 361-441 / no discovery on restore")

func site_sight() -> void:
	for row in [100,101]:
		for spec in [[11,8,225,289],[23,8,225,289]]:
			var point := anchor(Vector2i(30,row))
			var site := source(15,spec[1])
			site.merge({"unit":spec[0],"is_building":true,"site":true,"hp":0,"ax":point.x,"ay":point.y},true)
			var builder := source(9,8)
			builder.site_inside_uid = 15
			for scripted in [true,false]:
				var fog := Visibility.new()
				fog.setup(Vector2(4048,2910),Vector2i(90,250))
				var update: Callable = fog.update_script if scripted else fog.update
				site.site = true
				site.alive = true
				site.owner = 2
				update.call([site,builder],1)
				assert(fog.explored.count(1)==0)
				site.owner = 1
				update.call([site,builder],1)
				assert(fog.current.count(1)==spec[2] and fog.explored.count(1)==spec[3])
				var saved := fog.snapshot()
				fog.restore(saved,[site,builder],1)
				assert(fog.is_visible(point) and fog.current.count(1)==spec[2])
				site.site = false
				update.call([site],1)
				assert(fog.current.count(1)==spec[2] and fog.reveals.count(1)==spec[2])
				site.alive = false
				update.call([site],1)
				assert(fog.current.count(1)==0 and fog.snapshot()==saved)
	print("SITE SIGHT PASS foundation / hidden workers / load / completion / removal")

func equivalence() -> void:
	var fog:=Visibility.new()
	fog.setup(Vector2(660,440),Vector2i(15,40))
	var rng:=RandomNumberGenerator.new();rng.seed=55891;var units: Array=[]
	var previous: Dictionary={}
	var explored:=PackedByteArray();explored.resize(fog.width*fog.height)
	for uid in range(8):units.append(source(uid,2+uid%3))
	for tick in range(40):
		var counts:=PackedInt32Array();counts.resize(explored.size())
		for unit in units:
			unit.ax=rng.randf_range(0,659);unit.ay=rng.randf_range(0,439);unit.attached=rng.randi_range(0,5)==0
			unit.farsight_t=1 if rng.randi_range(0,7)==0 else 0
			if unit.attached:
				previous.erase(unit.uid)
				continue
			var center:=Grid.cell(Vector2(unit.ax,unit.ay))
			var moved: bool=previous.get(unit.uid)!=center
			previous[unit.uid]=center
			var radius:=int(Visibility.effective_vision(unit))
			for y in fog.height:
				for x in fog.width:
					var d:=Grid.distance(center,Vector2i(x,y))
					if d<=radius and moved: explored[y*fog.width+x]=1
					if d<radius: counts[y*fog.width+x]+=1
		fog.update(units,1)
		assert(fog.explored==explored and fog.reveals==counts,"Incremental coverage differs from independent full-grid distances")
		for i in counts.size(): assert(fog.current[i]==int(counts[i]>0 and explored[i]!=0))
	print("VISIBILITY DIFFERENCE PASS 40 randomized full-rebuild comparisons / overlaps / movement / passengers / radius changes")

func mobile_sight(b: Node2D) -> void:
	var factory = b.world.entity_factory
	for kind in [0,1,10,12,14,18,22,24]:
		var template: Dictionary = factory._unit_template({"unit":kind,"w":88,"h":88,"px":0,"py":0,"tail":[]})
		assert(template.vision == (0 if kind in [22,24] else 8))
		assert(template.atk_range == float(template.meta.get("range",1)))
	var scout: Dictionary = factory._unit_template({"unit":32,"w":44,"h":22,"px":0,"py":0,"tail":[]})
	assert(scout.vision == 6 and scout.atk_range == 1)
	var soldier := source(32, int(scout.vision))
	soldier.unit = 32
	for row in [110,111]:
		var point := anchor(Vector2i(30,row))
		soldier.ax = point.x
		soldier.ay = point.y
		var fog := Visibility.new()
		var script := Visibility.new()
		for view in [fog,script]: view.setup(Vector2(4048,2910),Vector2i(90,250))
		fog.update([soldier],1)
		script.update_script([soldier],1)
		assert(fog.current == script.current and fog.explored == script.explored)
		assert(fog.current.count(1) == 121 and fog.explored.count(1) == 169)
		var contact := point+Vector2(220,0)
		assert(fog.is_visible(contact) and fog.is_visible(point+Vector2(0,110)))
		assert(not fog.is_visible(point+Vector2(264,0)) and fog.is_explored(point+Vector2(264,0)))
		script.restore(fog.snapshot(),[soldier],1)
		assert(script.current == fog.current and script.reveals == fog.reveals)
		fog.update([],1)
		assert(not fog.is_visible(contact) and fog.is_explored(contact))
	var enemy: Dictionary = b.units.filter(func(u):return u.owner!=0 and u.owner!=b.player_owner and not u.is_building)[0]
	var saved := b.visibility.snapshot() as String
	var origin := Vector2(enemy.ax, enemy.ay)
	var click := origin - Vector2(0,enemy.h*0.5)
	var direction := 1.0 if origin.x < b.map_data.terrainW*0.5 else -1.0
	soldier.owner = b.player_owner
	soldier.ay = origin.y
	soldier.ax = origin.x + direction * 220.0
	soldier.vision = 5
	b.visibility.update([soldier],b.player_owner)
	assert(not b.visibility.is_visible(origin) and not is_same(b.world.selection._enemy_at(click),enemy))
	soldier.vision = int(scout.vision)
	b.visibility.update([soldier],b.player_owner)
	assert(b.visibility.is_visible(origin) and is_same(b.world.selection._enemy_at(click),enemy))
	soldier.ax += direction * 44.0
	b.visibility.update([soldier],b.player_owner)
	assert(not b.visibility.is_visible(origin) and not is_same(b.world.selection._enemy_at(click),enemy))
	b.visibility.restore(saved,b.units,b.player_owner)
	print("MOBILE SIGHT PASS visibility 6 / 121 current / 169 explored / weapon range 1 / restore")
