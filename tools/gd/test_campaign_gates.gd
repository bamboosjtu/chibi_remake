extends SceneTree
## Exercise both directions through real campaign wall cells, isolated from
## unrelated units and workshops. Keep the MED half-row parity in each crop.
const Nav = preload("res://simulation/navigation/nav.gd")
const Doors = preload("res://simulation/navigation/automatic_gates.gd")
var count := 0
var mounted := 0

func _initialize() -> void: run.call_deferred()

func run() -> void:
	var maps: Array = root.get_node("Game").list_levels()
	var covered := 0
	for row in maps:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % row.id))
		var gates: Array = data.objects.filter(func(o):return int(o.unit) in [16,17])
		if gates.is_empty(): continue
		covered += 1
		assert(data.navigation.gatePassages.size() == gates.size())
		for gate in gates:
			var key := "%d/%d" % [gate.A,gate.B]
			verify(data,gate,data.navigation.gatePassages[key],row.id+" "+key)
	assert(count == 67 and mounted == 64 and covered == 18)
	print("CAMPAIGN GATES PASS 67 gates / 18 maps / 64 mounted and 3 narrow passages / friendly and enemy / both directions")
	quit()

func verify(data: Dictionary, gate: Dictionary, passage: Dictionary, label: String) -> void:
	var offset := Vector2i(int(gate.A)-7,(int(gate.B)&~1)-14)
	var flags := []
	for x in 15:
		for y in 29:
			var p := Vector2i(x,y)+offset
			flags.append(data.terrainWalkable[p.x*int(data.cols)+p.y] if p.x>=0 and p.x<data.rows and p.y>=0 and p.y<data.cols else 0)
	var foot := Vector2i(int(gate.A),int(gate.B))-offset
	var door_key := "%d/%d" % [foot.x,foot.y]
	var cells := []
	var sum := Vector2i.ZERO
	for xy in passage.cells:
		var p := Vector2i(int(xy[0]),int(xy[1]))-offset
		cells.append([p.x,p.y])
		sum += Vector2i(2*p.x + (p.y&1),p.y)
	var middle := sum / cells.size()
	var center := Vector2i(middle.x/2, middle.y)
	var nav := Nav.new()
	nav.setup({"rows":15,"cols":29,"terrainW":704,"terrainH":352,"walkable":flags,"terrainWalkable":flags,
		"navigation":{"gatePassages":{door_key:{"cells":cells,"width":passage.width}}}})
	var pos := nav.anchor_of(foot.x,foot.y)
	var door := {"uid":1,"unit":gate.unit,"owner":2,"alive":true,"die_t":-1,"ax":pos.x,"ay":pos.y,"is_building":true}
	nav.register_gate(door)
	assert(nav.is_solid(center) and nav.is_solid_for_order(center,3) and not nav.is_solid_for_order(center,2), label)
	var cavalry: bool = float(passage.width) >= 60.0
	var kind := 37 if cavalry else 32
	var axis := Vector2i(1,-1) if int(gate.unit) == 16 else Vector2i(1,1)
	var p1 := middle - axis*2
	var p2 := middle + axis*2
	var entry := nav.anchor_of(p1.x/2,p1.y)
	var exit := nav.anchor_of(p2.x/2,p2.y)
	var doors := Doors.new()
	# A point four diagonal steps before the axis is inside the former
	# proximity ellipse. A later gate waypoint must not open it yet.
	var approach := middle - axis*4
	var before := nav.anchor_of(approach.x/2,approach.y)
	var guard := {"unit":32,"owner":2,"is_building":false,"alive":true,"ax":before.x,"ay":before.y,
		"path":[entry,nav.anchor_of(center.x,center.y),exit]}
	doors.update(nav,[door,guard])
	assert(not door.gate_open and nav.is_solid(center),label+" distant waypoint")
	for endpoints in [[entry,exit],[exit,entry]]:
		var point: Vector2 = endpoints[0]
		var route := nav.find_path(point,endpoints[1],true,0,2,kind)
		assert(not route.is_empty() and route.back().is_equal_approx(endpoints[1]),label+" friendly path "+str(route))
		assert(nav.is_solid(center),label+" planning must not open a gate")
		var soldier := {"unit":kind,"owner":3,"is_building":false,"alive":true,"die_t":-1,"ax":point.x,"ay":point.y,"path":route}
		doors.update(nav,[door,soldier])
		assert(not door.gate_open and nav.is_solid(center),label+" hostile")
		soldier.owner=2
		doors.update(nav,[door,soldier])
		assert(door.gate_open and not nav.is_solid(center),label+" approach")
		assert(nav.body_segment_clear_from(point,endpoints[1],0,1 if cavalry else 0),label+" occupied footprint")
		for tick in Doors.OPEN_TICKS-1: doors.update(nav,[door])
		assert(door.gate_open and door.gate_ticks == 1,label+" open interval")
		doors.update(nav,[door])
		assert(not door.gate_open and nav.is_solid(center),label+" close")
	count += 1
	if cavalry: mounted += 1
