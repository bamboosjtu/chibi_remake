extends SceneTree
## Four reported regressions: restored gate registration, visible unit stature,
## neutral house interaction, and researched building/production behavior.
var battle: Node2D
var done := false

func _initialize() -> void:
	create_timer(90).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()

func gates() -> void:
	var count := 0
	for gate in battle.units:
		if int(gate.unit) not in [16,17]: continue
		var expected := 25.0 if int(gate.B)<200 else -19.0
		assert(is_equal_approx(battle.view.unit_nodes(gate).gate_module.foundation_drop,expected),"restored gate must use its actual map cell before attaching its skin")
		assert(Vector2i(gate.A,gate.B)==battle.nav.cell_of_px(gate.ax,gate.ay))
		count+=1
	assert(count==4)

func check_apron(portal: Node2D) -> void:
	# Project the actual paving vertices onto the gate's along-wall axis.
	# Screen X alone mixes the wall axis with the direction of travel.
	var corners: PackedVector2Array = portal.aperture
	var centre := (corners[2]+corners[3])*0.5
	var edge := corners[2]-corners[3]
	var slope := edge.y/edge.x
	var lo := INF
	var hi := -INF
	for face in portal.get_node("GateApron").get_children():
		for vertex: Vector2 in face.polygon:
			var local := vertex-centre
			var along := (local.x+local.y/slope)*0.5
			lo=minf(lo,along)
			hi=maxf(hi,along)
	assert(absf(lo+hi)<0.001,"Pavement must have equal shoulders on both sides of the door")
	assert(hi>=edge.x*0.5)
	if portal.foundation_drop<0:
		assert(hi>=48.0+absf(44.0-centre.x)-0.001,"Keep the original platform covered")

func gate_surrounds(terrain: Node2D) -> void:
	var portals := {}
	for node in terrain.get_children():
		if not node.has_meta("gate_footing"): continue
		var cell: Vector2i = node.get_meta("gate_footing")
		assert(not portals.has(cell))
		assert(node.panel==null and node.frame!=null, "the terrain owns the stone surround only")
		check_apron(node)
		for face in node.frame.get_children():
			# A shallow lintel must sample a shallow strip of the source atlas.
			var across: float = face.polygon[1].distance_to(face.polygon[0])
			var depth: float = face.polygon[3].distance_to(face.polygon[0])
			var dx: float = face.uv[1].distance_to(face.uv[0])/across
			var dy: float = face.uv[3].distance_to(face.uv[0])/depth
			assert(is_equal_approx(dx,dy) and dx>0.0)
		portals[cell]=node
	assert(portals.size()==4 and int(terrain.gate_material.get_shader_parameter("gate_count"))==4)
	for gate in battle.units:
		if int(gate.unit) not in [16,17]: continue
		var portal: Node2D = portals[Vector2i(gate.A,gate.B)]
		var leaves: Node2D = battle.view.unit_nodes(gate).gate_module
		assert(leaves.panel!=null and leaves.frame==null)
		for i in 4:
			assert(portal.to_global(portal.aperture[i]).is_equal_approx(leaves.to_global(leaves.aperture[i])))

	assert(terrain.gate_planes.size()==4)
	for plane in terrain.gate_planes:
		var along := Vector2(1.0,plane.incline)
		var rear := Vector2(signf(plane.incline),-0.5)
		# A 38 sheet contains two soldiers. The rear feet can cross the
		# side wall while the centre of the leading soldier is still inside.
		for sign_lane in [-1,1]:
			for n in [0.5,11.0,22.0,43.0]:
				var input: Vector2=plane.sill+along*sign_lane*(plane.half_width+3.5)+rear*n+Vector2(0,battle.nav.tile_hh)
				var offset: Vector2=plane.floor_anchor(input,battle.nav.tile_hh,38)-plane.sill-Vector2(0,battle.nav.tile_hh)
				var along_floor: float=offset.x*plane.incline+offset.y
				assert(along_floor-23.0>=-plane.half_width-0.001 and along_floor+10.0<=plane.half_width+0.001)
				assert(absf(offset.x*plane.incline-offset.y-n)<0.001,"A lane correction must preserve crossing depth")
		for lane in [-1,0,1]:
			var edge: Vector2 = plane.sill+along*lane*(plane.half_width-battle.nav.tile_hh)
			var face_z: int = plane.wall_depth(edge.x,edge.y)
			assert(face_z==roundi(plane.sill.y),"All jambs and the header must share one depth plane")
			var foot := edge+Vector2(0,battle.nav.tile_hh)
			for amount in [-3.0,1.0,5.0]:
				var key: Vector2i = plane.mobile_depth(foot+rear*amount,battle.nav.tile_hh)
				assert((key.x>face_z+1) if amount<0.0 else (key.x<face_z))
				assert(key.y<0,"Selection on the floor must not overpaint a pillar")

func gate_point_selection(terrain: Node2D) -> void:
	var walker: Dictionary = battle.units.filter(func(u):return int(u.unit)==30 and u.owner==battle.player_owner)[0]
	var original := Vector2(walker.ax,walker.ay)
	var old_camera: Vector2 = battle.cam.position
	var old_selected: Array = battle.selected
	battle.selected=[walker]
	for plane in terrain.gate_planes:
		var matches := []
		for gate in battle.units:
			if gate.unit not in [16,17]: continue
			var door: Node2D = battle.view.unit_nodes(gate).gate_module
			var lip: Vector2 = door.to_global((door.aperture[2]+door.aperture[3])*0.5)
			if lip.is_equal_approx(plane.sill): matches.append(gate)
		assert(matches.size()==1)
		var gate: Dictionary = matches.front()
		var was_open: bool = gate.gate_open
		var rear := Vector2(signf(plane.incline),-0.5)
		var foot: Vector2 = plane.sill+rear*11.0
		battle.cam.position = foot
		walker.ax=foot.x;walker.ay=foot.y+battle.nav.tile_hh
		gate.gate_open=true
		battle.view.host.queries.unit.invalidate_unit_views()
		battle.view.queue_world_visuals();battle.view.flush_visuals()
		var visuals: Dictionary = battle.view.unit_nodes(walker)
		assert(visuals.diamond.position.is_equal_approx(foot))
		assert(visuals.diamond.z_index<0 and visuals.spr.z_index<roundi(plane.sill.y))
		var click := foot-Vector2(0,5)
		assert(is_same(battle.world.selection._player_at(click),walker))
		assert(is_same(battle.world.selection._hover_unit(click),walker))
		var side: Vector2 = Vector2(1.0,plane.incline)*(plane.half_width+3.0)
		assert(is_same(battle.world.selection._player_at(plane.sill+side-Vector2(0,16)),gate))
		gate.gate_open=false
		battle.view.host.queries.unit.invalidate_unit_views()
		battle.view.queue_world_visuals();battle.view.flush_visuals()
		assert(is_same(battle.world.selection._player_at(click),gate))
		gate.gate_open=was_open
	walker.ax=original.x;walker.ay=original.y
	battle.cam.position=old_camera
	battle.selected=old_selected
	battle.view.host.queries.unit.invalidate_unit_views()
	battle.view.queue_world_visuals();battle.view.flush_visuals()
	print("GATE PICK PASS four lanes / visible walker / jamb / closed shutter")

func wall_depth(terrain: Node2D) -> void:
	var row: Array=[]
	for spans in terrain._walls._columns.values():
		if spans.size()==1 and spans[0][2]-spans[0][1]>24:
			row=spans[0];break
	assert(not row.is_empty())
	# Headless runs skip the opening camera prefetch. Load just this section.
	terrain.update_visible(Rect2(row[0],row[1],1,row[2]-row[1]),true)
	var visible := 0
	for tile in terrain.active.values():
		if not tile.visible:continue
		for wall in tile.get_children():
			if not wall.has_meta("wall_occluder"):continue
			assert(wall.texture==tile.texture and wall.material==tile.material)
			assert(not wall.z_as_relative and wall.polygon==wall.uv)
			visible+=1
	assert(visible>0,"curtain walls must use the active terrain textures")
	# Cut a real column in half. Both chunks must sort at the foot of the
	# entire wall, with UVs confined to their own tile at every resident LOD.
	for lod in [1,2,4]:
		for offset in [-16,-8]:
			var sample:=Sprite2D.new()
			sample.position=Vector2(row[0],row[2]+offset)
			sample.scale=Vector2.ONE/float(lod)
			sample.texture=ImageTexture.create_from_image(Image.create(lod,8*lod,false,Image.FORMAT_RGBA8))
			terrain._walls.add_chunk(sample)
			assert(sample.get_child_count()==1)
			var sheet: Polygon2D=sample.get_child(0)
			assert(sheet.z_index==int(row[2]) and not sheet.z_as_relative)
			assert(sheet.uv[0]==Vector2.ZERO and sheet.uv[2]==Vector2(lod,8*lod))
			sample.free()
	print("WALL DEPTH PASS shared terrain / cross-chunk sorting / 1x 2x 4x")

func palisade_depth() -> void:
	# C11 has no gate sprite. Its timber rails still belong in front of
	# the carts behind them, while the space between the rails stays clear.
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://art/full/gate_terrain/manifest.json"))
	var walls := preload("res://presentation/battle/world/wall_occlusion.gd").new()
	walls.load_map(catalog.wallDepth.get("chibic11", ""), [])
	var pair: Array = []
	for spans in walls._columns.values():
		if spans.size() == 2 and spans[0][2] < spans[1][1] and spans[0][3] == spans[1][3]:
			pair = spans
			break
	assert(not pair.is_empty(), "C11 must retain separated rails at a shared foot depth")
	var y := int(pair[0][1])
	var foot := int(pair[1][2])
	for lod in [1, 2, 4]:
		var part := Sprite2D.new()
		part.position = Vector2(pair[0][0], y)
		part.scale = Vector2.ONE / float(lod)
		part.texture = ImageTexture.create_from_image(Image.create(lod, (foot - y) * lod, false, Image.FORMAT_RGBA8))
		walls.add_chunk(part)
		assert(part.get_child_count() == 1)
		var face: Polygon2D = part.get_child(0)
		assert(face.texture == part.texture and not face.z_as_relative and face.z_index == foot)
		assert(face.polygons.size() == 2 and face.uv == face.polygon)
		assert(face.uv[2].y == (int(pair[0][2]) - y) * lod)
		assert(face.uv[4].y == (int(pair[1][1]) - y) * lod)
		part.free()
	print("PALISADE DEPTH PASS C11 / shared support / transparent gaps / 1x 2x 4x")

func check_ruins() -> void:
	var center: Vector2 = battle.cam.position
	assert(battle.world.entity_factory._spawn_unit(1,3,center.x,center.y,true))
	var hq: Dictionary = battle.units.back()
	battle.army_tech[3] = {"level":1}
	battle.visibility.set_full_reveal(true)
	battle.view.update_visual(hq)
	var nodes: Dictionary = battle.view.unit_nodes(hq)
	assert(nodes.frame == 2 and not nodes.rubble)
	var intact: Texture2D = nodes.skin.texture
	battle.world.combat._kill(hq,{})
	for i in 19:
		battle.view.update_visual(hq)
		assert(nodes.rubble and nodes.skin.visible and nodes.skin.texture != intact)
		assert(nodes.skin.texture is AtlasTexture and nodes.skin.material == null)
		assert(nodes.frame == (1 if hq.die_t < 0.36 else 2))
		assert(not nodes.diamond.visible and not nodes.hbar.visible)
		battle.world.combat._die_step(hq,battle.SIM_DT)
	battle.world.combat._die_step(hq,battle.SIM_DT)
	assert(not hq.alive)
	battle.world.battle_simulation._prune_dead()
	print("HQ RUINS PASS enemy tier 2 / both debris stages / no construction frames")

func run() -> void:
	palisade_depth()
	root.get_node("Game").current_map="chibil1"
	battle=load("res://main.tscn").instantiate();root.add_child(battle)
	battle.set_process(false);battle.cli_mode=true;battle.ai=null
	var game:=root.get_node("Game")
	gates()
	assert(game.save_game(battle.units,battle.world.economy.player_resources(),battle.scene_controller._save_extra()))
	var snapshot: Dictionary=game.load_save()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--save-file="):
			var file:=FileAccess.open(arg.substr(12),FileAccess.READ)
			assert(file!=null);snapshot=JSON.parse_string(file.get_as_text())
	assert(battle.saver.apply_snapshot(snapshot),"existing save must load with the building registry overlay")
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
	for size in [Vector2i(640,480),Vector2i(1280,720),Vector2i(1920,1080)]:
		root.size=size;await process_frame
		gates()
	var occluders:int=0
	for terrain in battle.view.get_children():
		if terrain.has_method("_setup_gate_apertures"):
			wall_depth(terrain)
			gate_surrounds(terrain)
			gate_point_selection(terrain)
			for face in terrain.get_children():
				if face.has_meta("gate_occluder"):
					assert(not face.z_as_relative and face.texture!=null and face.material==terrain.gate_material)
					occluders+=1
	assert(occluders>100,"gate wall must cover units behind the wall without replacing wall art")
	print("GATE OCCLUSION PASS shared baked pixels / absolute depth / aperture preserved / save-load and window resize")
	print("RESTORED GATE PASS four directions / actual save / 640-1280-1920")
	# The same cavalry facing used to display 39px, then 17px and 14px.
	# Measure actual rendered Sprite2D transforms across turn AND walk clips.
	for uid in [30,32,34,36,45,48]:
		var parent:=Sprite2D.new();battle.add_child(parent)
		var meta: Dictionary=battle.map_data.units[str(uid)]
		var skin: Sprite2D=battle.remaster_art.create_unit_skin(parent,uid,battle.player_owner,Vector2i(meta.w,meta.h))
		var lo:=INF;var hi:=0.0;var foot_lo:=INF;var foot_hi:=-INF
		for clip in ["turn","walk"]:
			for direction in meta.clips[clip]:
				for frame in direction:
					battle.remaster_art.update_skin(skin,int(frame),false,-1)
					assert(skin.visible,"living clip references must never blink to a transparent label cell")
					var height:=skin.region_rect.size.y*skin.scale.y
					lo=minf(lo,height);hi=maxf(hi,height)
					foot_lo=minf(foot_lo,skin.position.y+height);foot_hi=maxf(foot_hi,skin.position.y+height)
		assert(hi/lo<1.4,"same unit cannot shrink on turn/walk, type=%d range=%f..%f"%[uid,lo,hi])
		assert(foot_hi-foot_lo<=6.0,"feet remain at the source ground anchor")
		if uid==36:
			battle.remaster_art.update_skin(skin,1,false,-1)
			assert(skin.region_rect.size.x<180,"adjacent HD pose must not be included in the sample")
			battle.remaster_art.update_skin(skin,20,false,-1)
			assert(skin.region_rect.position.x<=663,"keep the rear of the horse")
		if uid==34:
			for frame in range(20,24):
				battle.remaster_art.update_skin(skin,frame,false,-1)
				assert(skin.region_rect.end.y>=573 and skin.region_rect.end.y<598,"include the wheel without sampling the next row")
		if uid==48:
			battle.remaster_art.update_skin(skin,28,false,-1)
			assert(skin.region_rect.position.y<=856,"retain the top of the sail")
		assert(skin.region_filter_clip_enabled,"filtering must stay inside this pose")
		parent.free()
	print("UNIT STATURE PASS worker / infantry / siege cart / cavalry / archer / ship across living facings and walk")
	# Visible neutral house: left inspection, explicit attack target, real damage.
	battle.visibility.current.fill(1);battle.visibility.explored.fill(1)
	var house: Dictionary=battle.units.filter(func(u):return int(u.unit) in [24,25] and u.alive and u.die_t<0)[0]
	var point:=Vector2(house.ax,house.ay-house.h*0.5)
	battle.world.selection._select_click(point,false)
	assert(battle.selected.size()==1 and battle.selected[0]==house)
	battle.view.update_panel()
	assert(battle.view.cmd_capsules.is_empty(),"neutral house inspection never exposes player production commands")
	assert(battle.world.selection._attack_target_at(point)==house)
	var edge: Vector2=battle.world.interaction_paths._edge_point(house,Vector2(house.ax-150,house.ay+30),battle.DEPOSIT_EDGE_PX)
	assert(battle.world.entity_factory._spawn_unit(36,battle.player_owner,edge.x,edge.y,true))
	var fighter: Dictionary=battle.units.back()
	battle.selected=[fighter];battle.world.command_groups._cmd_begin("attack");battle.world.world_orders._resolve_pending(point)
	assert(fighter.target==house and fighter.state=="attack")
	var hp: float=house.hp
	for tick in range(900):
		battle.world.unit_actions._step_unit(fighter,battle.SIM_DT)
		if house.hp<hp:break
	assert(house.hp<hp,"issuing the attack must actually damage the house")
	print("HOUSE INTERACTION PASS neutral selection / read-only HUD / explicit attack / damage")
	# Building fees and source-confirmed menu dependencies, independent of HQ.
	assert(battle.world.ai_economy.ai_unit_cost(0)=={"gold":1000.0,"wood":500.0,"food":0.0,"stone":500.0})
	assert(battle.world.ai_economy.ai_unit_cost(30)=={"gold":400.0,"wood":50.0,"food":50.0,"stone":0.0})
	assert(battle.world.technology.tech_rows_for_building(4).is_empty() and battle.world.technology.tech_rows_for_building(14).is_empty())
	for row in [13,16]:assert(battle.world.technology.tech_cost(row).food in [1000.0,5000.0] and battle.world.technology.tech_cost(row).stone==0)
	for row in [14,17]:assert(battle.world.technology.tech_cost(row).stone in [1000.0,5000.0] and battle.world.technology.tech_cost(row).food==0)
	var rules=load("res://simulation/definitions/building_rules.gd")
	var frames:=[]
	for hp_fraction in [0.0,0.34,0.67,1.0]:frames.append(rules.construction_frame(hp_fraction*2400,2400,battle.map_data.units["0"],10))
	assert(frames==[9,8,1,0],"HQ uses construction stages, not a linear damage-frame sweep")
	for tier in [0,1,2,3]:
		battle.player_tech.level=tier
		var infantry: Array=battle.world.production.train_types_for(12)
		assert(infantry.size()==tier+1 and infantry.back().unit==[32,38,41,43][tier])
		var ships: Array=battle.world.production.train_types_for(20).map(func(entry):return entry.unit)
		assert(ships==[[46],[46,48],[46,48,47],[46,48,47]][tier])
		battle.scenario_sides[0].init[0]=(tier+1)%3
		assert(battle.world.production.train_types_for(12)==infantry,"scenario init[0] must not override the building's production tier")
	assert(battle.world.production.train_types_for(8)[0].unit==34)
	battle.player_tech.bow=3;battle.player_tech.weapon=3
	assert(battle.world.production.train_types_for(20).map(func(entry):return entry.unit)==[46,48,47],"Liu missions do not expose linked ships")
	assert(not battle.world.ai_economy._dock_can_launch(Vector2(400,2200)),"inland waterless ground is not a dock site")
	print("BUILDING RESEARCH PASS costs / bow / sales / construction stages / HQ tiers / catapult / four ships / shoreline")
	# A destroyed gate leaves a permanent opening even when the live roster
	# no longer contains a record for its door.
	var destroyed: Dictionary = battle.units.filter(func(u):return int(u.unit)==16)[0]
	var destroyed_uid: int = destroyed.uid
	battle.world.combat._kill(destroyed,{})
	battle.world.combat._die_step(destroyed,10.0)
	battle.world.battle_simulation._prune_dead()
	assert(not battle.units.any(func(u):return u.uid==destroyed_uid))
	assert(battle.view.host.queries.map.gate_footings().size()==4)
	for terrain in battle.view.get_children():
		if terrain.has_method("_setup_gate_apertures"): gate_surrounds(terrain)
	print("GATE SURROUND PASS wall and leaf alignment / undistorted stone / persistent opening")
	check_ruins()
	battle.free()
	# A real coastal map already has all production buildings, including a dock.
	# Complete the newly exposed orders, rather than only checking menu labels.
	game.current_map="chibic13"
	battle=load("res://main.tscn").instantiate();root.add_child(battle)
	battle.set_process(false);battle.cli_mode=true;battle.ai=null
	battle.player_tech.level=3
	battle.gold=500000;battle.wood=500000;battle.food=500000;battle.stone=500000
	var dock: Dictionary=battle.units.filter(func(u):return int(u.unit)==20 and int(u.owner)==battle.player_owner)[0]
	var balance: Dictionary=battle.world.economy.player_resources()
	assert(battle.world.technology.tech_rows_for_building(20).is_empty())
	assert(not battle.world.production._queue_train(battle.player_owner,dock,49))
	assert(battle.world.production.find_training_building(battle.player_owner,49).is_empty())
	assert(not battle.world.technology._queue_research(battle.player_owner,dock,21))
	assert(battle.world.economy.player_resources()==balance)
	battle.player_tech.bow=2;battle.player_tech.weapon=2
	assert(battle.world.technology.tech_rows_for_building(20)==[20,22])
	assert(battle.world.production.train_types_for(20).map(func(entry):return entry.unit)==[46,48,47,49])
	battle.player_tech.bow=3
	assert(battle.world.technology.tech_rows_for_building(20)==[20] and battle.world.production.train_types_for(20).size()==3)
	battle.player_tech.weapon=3
	assert(battle.world.technology.tech_rows_for_building(20)==[20,21,22])
	battle.selected=[dock]
	assert(battle.world.technology._start_tech(21),"warship upgrade is independent of fast ships")
	for tick in range(200): battle.world.technology._process_tech(battle.SIM_DT)
	assert(battle.world.technology.tech_rows_for_building(20)==[20,22] and not battle.world.technology._start_tech(21))
	assert(not battle.world.production.find_training_building(battle.player_owner,49).is_empty())
	for pair in [[9,34],[7,40],[13,41],[13,43],[15,42],[15,44],[20,46],[20,47],[20,48],[20,49]]:
		var building: Dictionary=battle.units.filter(func(u):return int(u.unit)==int(pair[0]) and int(u.owner)==battle.player_owner)[0]
		var before:int=battle.units.size()
		assert(battle.world.production._queue_train(battle.player_owner,building,int(pair[1])))
		var ticks:=int(battle.map_data.units[str(pair[1])].hp)
		for tick in range(ticks):battle.world.production._process_trainings(battle.SIM_DT)
		assert(battle.trainings.is_empty() and battle.units.size()==before+1,"newly admitted unit must finish and leave its building: %d"%int(pair[1]))
		var unit: Dictionary=battle.units.back()
		assert(int(unit.unit)==int(pair[1]) and unit.officer.is_empty())
		if int(pair[0])==20:
			assert(battle.world.command_groups._nav_layer(unit)==1 and battle.nav.is_water(Vector2i(unit.A,unit.B)),"ships must actually launch on navigable water")
			if int(pair[1])==46: assert(unit.attack_b_bonus==0)
			if int(pair[1])==48: assert(unit.attack_b_bonus==15)
	assert(battle.world.technology._start_tech(22))
	for tick in range(200): battle.world.technology._process_tech(battle.SIM_DT)
	assert(battle.world.technology.tech_rows_for_building(20)==[20])
	assert(not battle.world.production._queue_train(battle.player_owner,dock,49),"double grade three with armor returns before bit 6")
	battle.player_tech.bow=2;battle.player_tech.weapon=2
	assert(battle.world.production.train_types_for(20).size()==4,"double grade two retains linked ships after armor")
	print("RESEARCHED PRODUCTION PASS catapult / 500 cavalry / 500-1000 infantry+archer / four ship types launch on water")
	battle.free()
	await ground_clearance()
	done=true;quit()

## L04's two-archer and two-spearman sheets have a second contact above
## the leading feet. The three positions below are from actual formation orders.
func ground_clearance() -> void:
	var game := root.get_node("Game")
	game.current_map="chibil4"
	battle=load("res://main.tscn").instantiate();root.add_child(battle)
	battle.set_process(false);battle.cli_mode=true;battle.ai=null
	await process_frame
	var saved: Dictionary = game.snapshot(battle.units,battle.world.economy.player_resources(),battle.saver.save_extra())
	assert(battle.saver.apply_snapshot(saved))
	await process_frame
	var archers: Dictionary = battle.world.spatial_index.unit_by_uid(38)
	var tower: Dictionary = battle.world.spatial_index.unit_by_uid(28)
	var infantry: Dictionary = battle.world.spatial_index.unit_by_uid(33)
	assert(archers.unit==39 and tower.unit==18 and infantry.unit==38)
	# L04 tick 12270. A legal stopping point in the adjacent cell leaves
	# only 5.5 px between the first rank and the front edge of the tower.
	archers.hp-=1
	var start := Vector2(2013,1947)
	assert(not battle.nav.is_solid(battle.nav.cell_of_px(start.x,start.y)))
	var foot := render_formation(archers,start)
	assert(foot.y >= tower.ay-absf(tower.ax-foot.x)*0.5+24.0)
	assert(is_same(battle.world.selection._player_at(foot),archers))
	assert(is_same(battle.world.selection._hover_unit(foot),archers))
	# Late appearance / disappearance cannot leave a static formation shifted.
	battle.show_buildings=false
	assert(render_formation(archers,start).is_equal_approx(start-Vector2(0,battle.nav.tile_hh)))
	battle.show_buildings=true
	assert(render_formation(archers,start).is_equal_approx(foot))
	# Movement interpolation must use the same projection as stationary units.
	battle.view.capture_motion()
	archers.ax+=6.0;archers.ay-=3.0;archers.moved=true
	battle.view.host.queries.unit.invalidate_unit_views()
	battle.view.queue_world_visuals();battle.view.flush_visuals(true)
	for step in [0.0,0.25,0.5,0.75,1.0]:
		battle.view.interpolate_motion(step)
		var actual := visual_foot(archers)
		assert(is_equal_approx(actual.x, start.x+step*6.0))
		assert(actual.y>=tower.ay-absf(actual.x-tower.ax)*0.5+24.0)
	# Tick 14991, two different formations on the same diagonal, and a
	# rear approach which belongs behind the wall and must not move.
	var a := render_formation(infantry,Vector2(2901.468,2080.266))
	var b := render_formation(archers,Vector2(3098.839,1990.199))
	assert(a.y>=2058+23 and b.y>=1959+24)
	var rear := Vector2(2901.468,2013)
	assert(render_formation(infantry,rear).is_equal_approx(rear-Vector2(0,battle.nav.tile_hh)))
	battle.scene.ready_to_save=false;battle.free()
	print("RANK GROUND PASS L04 tower / diagonal wall / formation feet / selection / interpolation / restored world")

func render_formation(unit: Dictionary, point: Vector2) -> Vector2:
	battle.cam.position=point
	battle.selected=[unit]
	unit.ax=point.x;unit.ay=point.y;unit.moved=false
	battle.view.host.queries.unit.invalidate_unit_views()
	battle.view.queue_world_visuals();battle.view.flush_visuals()
	assert(Vector2(unit.ax,unit.ay)==point)
	return visual_foot(unit)

func visual_foot(unit: Dictionary) -> Vector2:
	var nodes: Dictionary=battle.view.unit_nodes(unit)
	var foot: Vector2=nodes.spr.position+Vector2(unit.w*0.5,unit.h-battle.nav.tile_hh)
	assert(nodes.spr.visible and nodes.diamond.visible and nodes.diamond.position.is_equal_approx(foot))
	if unit.hp<unit.maxhp:
		assert(nodes.hbar.visible and nodes.hbar.position.is_equal_approx(nodes.spr.position+Vector2(unit.w*0.5-11,-9)))
	return foot
