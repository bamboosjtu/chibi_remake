extends SceneTree
## Exercise MED terrain, restoration, occupied neighbours and sparse fire slots.
const Grid = preload("res://simulation/navigation/range_grid.gd")
var battle: Node2D
var game: Node
var burned := []
var damage := {}

func _initialize() -> void:
	create_timer(120).timeout.connect(func():quit(1))
	run.call_deferred()

func point(c: Vector2i) -> Vector2:
	return battle.nav.anchor_of(c.x,c.y)

func fuel(c: Vector2i) -> Dictionary:
	return battle.decor_cells["%d_%d" % [c.x,c.y]]

func save() -> Dictionary:
	return game.snapshot(battle.units,battle.world.economy.player_resources(),battle.saver.save_extra())

func run() -> void:
	game = root.get_node("Game")
	game.current_map = "chibil3"
	battle = load("res://main.tscn").instantiate()
	root.add_child(battle)
	battle.set_process(false)
	battle.cli_mode = true
	var fire: RefCounted = battle.fire_fields
	# Identical land/water flags and decoration types cannot identify the
	# second terrain nibble. These pairs come from two distinct MED groups.
	for test in [[0,77,4],[0,73,3],[0,105,4],[55,220,3],[54,269,3]]:
		assert(fire.ignite(point(Vector2i(test[0],test[1]))))
		assert(fire.active.back().depth == test[2])
	fire.restore([])
	var trees := Vector2i(74,77)
	var crops := Vector2i(66,75)
	assert(fuel(trees).unit == 100 and fuel(crops).unit == 102)
	var patches := []
	for origin in [trees,crops]:
		var index = battle.world.harvest_orders.resource_index
		patches.append(index.patch(battle.state,battle.nav,fuel(origin)).cells)
	check_crown(fire)
	for origin in [trees,crops]:
		assert(fire.ignite(point(origin)))
		assert(not fire.ignite(point(origin)))
		assert(battle.nav.is_solid(origin))
	for tick in 49: fire.step()
	assert(fire.active.size() == 2)
	var prior := save()
	fire.step()
	var half: Array = fire.snapshot()
	assert(half.size() > 3 and half.size() <= 12)
	var locations := {}
	for f in half:
		var pos := Vector2i(f.a,f.b)
		assert(not locations.has(pos))
		locations[pos] = true
		if f.slot < 2: continue
		assert(f.age == 1 and f.life >= 100 and f.life <= 228 and f.depth == 4)
		assert(Grid.distance(pos,trees)==1 or Grid.distance(pos,crops)==1)
	var rng := str(battle.simulation_rng.state)
	assert(battle.saver.apply_snapshot(prior))
	fire = battle.fire_fields
	fire.step()
	assert(fire.snapshot() == half and str(battle.simulation_rng.state) == rng)
	fire.consumed.connect(func(c,k):burned.append([c,k]))
	for tick in 49: fire.step()
	assert(burned.is_empty() and fuel(crops).alive and fuel(trees).alive)
	fire.step()
	assert(burned == [[trees,100],[crops,102]])
	var next: Array = fire.snapshot()
	var after := save()
	assert(battle.saver.apply_snapshot(after))
	fire = battle.fire_fields
	assert(fire.snapshot()==next)
	for origin in [trees,crops]:
		assert(not fuel(origin).alive and fuel(origin).stock == 0 and fuel(origin).phase in [1,3])
		assert(not battle.nav.is_solid(origin))
	assert(fire.ignite(point(trees)) and fire.active[0].slot==0)
	for key in ["age","depth","life","slot"]:
		for bad in [-1,0.5,65536]:
			var malformed: Array = fire.snapshot()
			malformed[0][key] = bad
			assert(not fire.valid_snapshot(malformed))
	assert(not fire.valid_snapshot([half[0],half[0]]))
	check_patch(after,patches)
	check_neighbours()
	check_all_occupants()
	battle.scene.ready_to_save=false
	battle.free()
	print("FIRE SPREAD PASS 34-map terrain table / half-life / fire slots / tree and grain depletion / building and unit damage / save and RNG")
	quit()

func check_crown(fire: RefCounted) -> void:
	battle.visibility.set_full_reveal(true)
	for resource in battle.decor_targets:
		if resource.phase != 0: continue
		var base := Vector2(resource.ax,resource.ay)
		var crown := base - Vector2(0,30)
		if battle.decor_cells.has("%d_%d" % [Grid.cell(crown).x,Grid.cell(crown).y]): continue
		if not is_same(battle.world.harvest_orders.player_resource_at(crown),resource): continue
		assert(fire.cast_point(crown) == base)
		battle.visibility.set_full_reveal(false)
		return
	assert(false,"Fixture needs an exposed treetop")

func check_patch(after: Dictionary, patches: Array) -> void:
	assert(battle.saver.apply_snapshot(after))
	var fire: RefCounted = battle.fire_fields
	for tick in 12000:
		fire.step()
		assert(fire.active.size() <= 100 and fire.active.size() == fire.burning.size())
		if fire.active.is_empty(): break
		if tick % 100 == 0 and patches.all(func(cells): return cells.all(func(c):return not fuel(c).alive)): break
	for cells: Array in patches:
		var lost := 0
		for cell: Vector2i in cells:
			if not fuel(cell).alive:
				assert(fuel(cell).stock == 0 and not battle.nav.is_solid(cell))
				lost += 1
		print("FIRE PATCH ",lost,"/",cells.size())
		assert(cells.size() >= 50 and lost >= cells.size()*0.9)

func check_neighbours() -> void:
	var fire: RefCounted = battle.fire_fields
	fire.restore([])
	var origins := [Vector2i(30,170),Vector2i(29,170)]
	for origin in origins: assert(fire.ignite(point(origin)))
	for tick in 50: fire.step()
	assert(fire.active.size() >= 4)
	var limit: int = fire.active.size()
	fire.damaged.connect(func(uid,_owner,loss,_cell):damage[uid]=damage.get(uid,0)+loss)
	var ids := []
	for j in 2:
		var f: Dictionary=fire.active[limit-1-j]
		var anchor := point(Vector2i(f.a,f.b))
		assert(battle.world.entity_factory._spawn_unit(32 if j==0 else 11,2+j,anchor.x,anchor.y,true))
		ids.append(battle.units.back().uid)
	for tick in 4:fire.step()
	assert(damage.get(ids[0],0)==10 and damage.get(ids[1],0)>=10,str(damage))

func check_all_occupants() -> void:
	var fire: RefCounted = battle.fire_fields
	fire.restore([])
	damage.clear()
	var caster: Dictionary = battle.world.command_groups.control_group_leader(1)
	caster.officer.level = 2
	caster.mou = 100
	var cell: Vector2i = battle.nav.cell_of_px(caster.ax,caster.ay)
	var center := point(cell)
	var targets := [caster]
	# Intermediate movement cells may be shared. The first casualty must
	# neither shield the next target nor take another hit while fading.
	for owner in [3,2,3,0,2,3]:
		assert(battle.world.entity_factory._spawn_unit(32,owner,center.x,center.y,true))
		targets.append(battle.units.back())
	targets[1].hp = 10
	targets[2].state = "move"
	targets[5].attached = true
	targets[6].site_inside_uid = 123
	assert(battle.player_commands.submit("jimou",[caster],center,-1,8)==1)
	assert(battle.player_commands.apply_tick(battle.sim_tick+1)==1)
	assert(caster.mou==0 and fire.active.size()==1)
	for tick in 4: fire.step()
	assert(damage.is_empty())
	fire.step()
	for i in 5: assert(damage.get(targets[i].uid,0)==10,str([i,damage]))
	assert(targets[1].die_t>=0)
	var mover: Dictionary = targets[2]
	mover.ax += 132
	for tick in 4: fire.step()
	assert(damage[mover.uid]==10 and damage[targets[3].uid]==20)
	assert(fire.active.size()==1 and Vector2i(fire.active[0].a,fire.active[0].b)==cell)
	mover.ax = center.x
	for tick in 4: fire.step()
	var expected := [30,10,20,30,30,0,0]
	for i in targets.size(): assert(damage.get(targets[i].uid,0)==expected[i],str([i,damage]))
	print("FIRE CONTACT PASS caster / shared crossing / enemy / neutral / casualty / passengers and indoor units excluded")
