extends "test_contact_and_occupancy.gd"
## The expected masks below use the disc's doubled coordinates, independently
## of the projection and ring generator used by the simulation.

func run() -> void:
	root.get_node("Game").current_map = "chibic3"
	var scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	scene.set_process(false)
	template = scene.units.filter(func(u):return int(u.unit)==38)[0].duplicate(true)
	metadata = scene.map_data.units.duplicate(true)
	scene.scene.ready_to_save = false
	scene.free()
	for center in [Vector2i(20,20),Vector2i(20,21),Vector2i(1,4),Vector2i(38,36)]:
		check_mask(center)
	check_order()
	check_full_ring()
	check_footprints()
	check_filters()
	sim.free()
	done = true
	print("LOCAL TARGET SCAN PASS 120 slots / odd-even / edges / ordering / occupancy / fog / far sight")
	quit()

func place(unit: Dictionary, cell: Vector2i) -> void:
	var point: Vector2 = sim.nav.anchor_of(cell.x,cell.y)
	unit.ax = point.x; unit.ay = point.y; unit.A = cell.x; unit.B = cell.y
	sim.world.battle_simulation._place_unit(unit)

func acquire(actor: Dictionary):
	actor.state = "idle"; actor.target = null
	var scan = sim.world.unit_actions.engagement
	scan.counter = scan.MAX_DELAY
	scan.step(sim.state,actor,sim.world.combat._nearest_enemy)
	return actor.target

func check_mask(center: Vector2i) -> void:
	blank()
	var actor := make(1,3,38,center)
	actor.vision = 5
	var target := make(2,2,38,center)
	install([actor,target])
	sim.visibility.set_full_reveal(false)
	sim.visibility.setup(Vector2(1848,500),Vector2i(40,40))
	assert(sim.visibility.explored.count(1)==0 and sim.visibility.current.count(1)==0)
	var hits := 0
	var tried := 0
	for a in range(maxi(0,center.x-7),mini(40,center.x+8)):
		for row in range(maxi(0,center.y-14),mini(40,center.y+15)):
			var u := 2*(a-center.x)+(row&1)-(center.y&1)
			var d := (absi(u)+absi(row-center.y)) >> 1
			if d > 7: continue
			place(target,Vector2i(a,row))
			assert(not sim.visibility.is_visible(Vector2(target.ax,target.ay)))
			var expected := d>0 and d<=5 and a>1 and a<39 and row>3 and row<37
			var found := is_same(acquire(actor),target)
			assert(found==expected,"center=%s cell=(%d,%d) ring=%d found=%s" % [center,a,row,d,found])
			if found: hits += 1
			tried += 1
	if center.x == 20: assert(tried==225 and hits==120)
	else: assert(hits==(25 if center.x==1 else 40))

func check_order() -> void:
	blank()
	var a := make(1,3,38,Vector2i(20,20))
	a.vision=5
	var north := make(40,2,38,Vector2i(20,14))
	var east := make(22,2,38,Vector2i(23,20))
	var south := make(2,2,38,Vector2i(20,26))
	install([a,south,east,north])
	assert(is_same(acquire(a),north))
	place(north,Vector2i(20,12))
	assert(is_same(acquire(a),east),"earlier ring wins even when a later ring is closer in pixels")
	place(south,Vector2i(20,22))
	assert(is_same(acquire(a),south),"movement must update occupancy before the next query")
	sim.world.combat._kill(south)
	assert(is_same(acquire(a),east),"a dying unit must release its place immediately")
	place(east,Vector2i(26,20))
	place(north,Vector2i(20,0))
	assert(acquire(a)==null)
	a.farsight_t=200
	assert(is_same(acquire(a),east))
	place(east,Vector2i(31,20))
	assert(acquire(a)==null,"a clipped outer ring must not wrap to the map edge")
	place(east,Vector2i(30,20))
	assert(is_same(acquire(a),east))

func check_full_ring() -> void:
	# More occupied cells than the native 16-entry buffer. Scan all four
	# edges in order, deliberately registering units in the reverse order.
	blank()
	var a := make(1,3,38,Vector2i(20,21))
	a.vision=5
	var targets := []
	var u := 0
	var v := -10
	for step in [Vector2i(1,1),Vector2i(-1,1),Vector2i(-1,-1),Vector2i(1,-1)]:
		for i in 10:
			var cell := Vector2i(20+((u+1-((21+v)&1))>>1),21+v)
			targets.append(make(100-targets.size(),2,38,cell))
			u+=step.x; v+=step.y
	targets.reverse()
	install([a]+targets)
	while not targets.is_empty():
		var expected: Dictionary = targets.pop_back()
		assert(is_same(acquire(a),expected))
		sim.world.combat._kill(expected)
	assert(acquire(a)==null)

func check_footprints() -> void:
	blank()
	var a := make(1,3,38,Vector2i(20,20))
	a.vision=5
	var large := make(8,2,37,Vector2i(20,32))
	var building := make(9,2,0,Vector2i(20,34))
	building.is_building=true
	install([a,large])
	assert(is_same(acquire(a),large),"the four-cell body overlaps the last ring")
	install([a,building])
	assert(is_same(acquire(a),building),"the HQ footprint reaches into the scan")
	sim.world.combat._kill(building)
	assert(acquire(a)==null)
	install([a])
	assert(acquire(a)==null,"rebuild cannot retain old structures")
	var water:=[]; water.resize(1600); water.fill(1)
	sim.map_data.waterWalkable=water
	sim.nav.setup(sim.map_data)
	var ship := make(10,2,46,Vector2i(18,20))
	install([a,ship])
	assert(sim.world.command_groups._nav_layer(ship)==1)
	assert(is_same(acquire(a),ship) and is_same(acquire(ship),a))

func check_filters() -> void:
	blank()
	var a := make(1,3,38,Vector2i(20,20))
	var other := make(3,2,38,Vector2i(20,16))
	var first := make(2,2,38,Vector2i(20,18))
	for flag in ["attached","site_inside_uid","alive","die_t","owner"]:
		var old = first[flag]
		first[flag]={"attached":true,"site_inside_uid":33,"alive":false,"die_t":0.0,"owner":0}[flag]
		install([a,first,other])
		assert(is_same(acquire(a),other),"must skip "+flag)
		first[flag]=old
	first.unit=27
	install([a,first,other])
	assert(acquire(a)==null,"a civilian in the first slot suppresses this scan")
	first.unit=30
	install([a,first,other])
	assert(is_same(acquire(a),first),"workers can be targets")
	a.owner=1;other.owner=3
	install([a,first,other])
	assert(acquire(a)==null,"two AI factions do not fight")
	first.owner=1
	assert(is_same(acquire(a),other))
