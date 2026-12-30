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
	check_neighbours()
	battle.scene.ready_to_save=false
	battle.free()
	print("FIRE SPREAD PASS 34-map terrain table / half-life / fire slots / tree and grain depletion / building and unit damage / save and RNG")
	quit()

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
