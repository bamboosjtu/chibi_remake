extends SceneTree
## Exercise the rendered mask after transactional load, including paused loading.
var battle: Node2D
var output := ""
var actors: Array = []

func _initialize() -> void:
	run.call_deferred()

func hidden_land(avoid: Array) -> Vector2:
	for x in range(8,int(battle.map_data.rows)-8,7):
		for y in range(8,int(battle.map_data.cols)-8,7):
			var cell:=Vector2i(x,y)
			if battle.nav.is_solid(cell): continue
			var point: Vector2=battle.nav.anchor_of(x,y)
			if battle.visibility.is_visible(point): continue
			if avoid.any(func(p):return point.distance_to(p)<650): continue
			return point
	assert(false,"fixture needs an unexplored land cell")
	return Vector2.ZERO

func mask_alpha(point: Vector2) -> float:
	var image: Image=battle.view.fog_sprite.texture.get_image()
	var sample_point:=Vector2i((point/battle.view.fog_sprite.scale).floor())
	return image.get_pixelv(sample_point).a

func check_projection() -> void:
	var sprite: Sprite2D=battle.view.fog_sprite
	var mask: Image=sprite.texture.get_image()
	var fog=battle.visibility
	assert(Vector2(mask.get_size())*sprite.scale==battle.view.host.queries.map.visibility_geometry())
	for y in mask.get_height():
		for x in mask.get_width():
			var point:=Vector2(x+0.5,y+0.5)*sprite.scale
			var alpha:=0 if fog.is_visible(point) else (165 if fog.is_explored(point) else 255)
			assert(roundi(255*mask.get_pixel(x,y).a)==alpha,"Mask differs at "+str(point))
	print("FOG PROJECTION PASS ",mask.get_size()," / all texel centres, both row parities and padded borders")

## The backing texture can be correct while the final compositing pass still
## darkens the outer clear cells. Measure the real shader against a white field.
func battlefield_diamonds() -> void:
	if DisplayServer.get_name()=="headless": return
	var stage:=SubViewport.new()
	stage.world_2d=World2D.new()
	stage.size=Vector2i(512,272)
	stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	var white:=ColorRect.new()
	white.size=Vector2(stage.size)
	stage.add_child(white)
	var queries=battle.view.host.queries.map
	var layer:=preload("res://presentation/battle/world/battle_fog.gd").new(queries.visibility_view,queries.visibility_planes)
	stage.add_child(layer)
	var fog=battle.visibility
	var previous:String=fog.snapshot()
	for row in [44,45]:
		var origin:Vector2=battle.nav.anchor_of(45,row)
		fog.setup(fog.world_size,Vector2i(fog.width,fog.height))
		fog.update([{"uid":1,"owner":battle.player_owner,"alive":true,"ax":origin.x,"ay":origin.y,"vision":5}],battle.player_owner)
		layer.position=Vector2(stage.size)*0.5-origin
		layer._process(0)
		await process_frame
		await RenderingServer.frame_post_draw
		var mask:=stage.get_texture().get_image()
		var shaded:=0
		var light:=0
		for y in mask.get_height():
			for x in mask.get_width():
				var offset:=Vector2(x+0.5,y+0.5)-Vector2(stage.size)*0.5
				var span:=absf(offset.x)+2.0*absf(offset.y)
				var value:=mask.get_pixel(x,y).r
				if span<198.0: assert(value>0.99,"clear footprint was eroded")
				elif span>242.0: assert(value<0.01,"unexplored terrain leaked")
				else:
					shaded+=1
					if value>0.99: light+=1
		assert(shaded>0 and light*2==shaded,"the explored ring must transmit half the light")
	fog.restore(previous,battle.units,battle.player_owner)
	stage.free()
	print("FOG DIAMONDS PASS clear 396x198 / explored 484x242 / 50% terrain / even and odd")

func capture(name: String) -> void:
	if output=="": return
	await process_frame
	await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png(output.path_join(name+".png"))==OK)

func restored_mask() -> void:
	var hero: Dictionary=battle.world.command_groups.control_group_leader(1)
	var home:=Vector2(hero.ax,hero.ay)
	var points: Array=battle.units.filter(func(u):return int(u.owner)==battle.player_owner and bool(u.alive)).map(func(u):return Vector2(u.ax,u.ay))
	var visible:=hidden_land(points)
	points.append(visible)
	var remembered:=hidden_land(points)
	points.append(remembered)
	var unknown:=hidden_land(points)
	var scout: Dictionary={"uid":999999,"alive":true,"die_t":-1,"owner":battle.player_owner,"is_building":false,"ax":remembered.x,"ay":remembered.y,"vision":1}
	battle.visibility.update(battle.units+[scout],battle.player_owner)
	hero.ax=visible.x;hero.ay=visible.y;battle.world.battle_simulation._place_unit(hero)
	battle.visibility.update(battle.units,battle.player_owner)
	assert(battle.session_actions.save_game())
	var saved: Dictionary=root.get_node("Game").load_save()
	# A fresh entry world has never seen the saved army's distant position.
	hero.ax=home.x;hero.ay=home.y;battle.world.battle_simulation._place_unit(hero)
	battle.visibility.setup(Vector2(battle.map_data.terrainW,battle.map_data.terrainH),Vector2i(battle.map_data.rows,battle.map_data.cols))
	battle.visibility.update(battle.units,battle.player_owner)
	battle.view.fog_sprite._process(0)
	if DisplayServer.get_name()!="headless":await RenderingServer.frame_post_draw
	assert(mask_alpha(visible)==1.0)
	battle.cam.position=visible;battle.view.clamp_camera()
	for child in battle.view.get_children():
		if child.get_script()!=null and child.get_script().resource_path.ends_with("terrain_stream.gd"):
			child.update_visible(Rect2(visible-Vector2(900,700),Vector2(1800,1400)))
			assert(child.loaded_bytes<=child.resident_limit())
	await capture("before-load")
	var previous: RefCounted=battle.visibility
	paused=true
	assert(battle.saver.apply_snapshot(saved))
	assert(not is_same(previous,battle.visibility) and battle.view.host.queries.map.visibility_view().key[1]==battle.visibility.get_instance_id())
	battle.view.fog_sprite._process(0)
	if DisplayServer.get_name()!="headless":await RenderingServer.frame_post_draw
	assert(is_zero_approx(mask_alpha(visible)),"loaded army must clear the real rendered mask")
	assert(is_equal_approx(mask_alpha(remembered),165.0/255.0),"explored fog must remain translucent")
	assert(mask_alpha(unknown)==1.0,"unexplored terrain must remain opaque")
	check_projection()
	await capture("after-load")
	paused=false
	print("RESTORED FOG PASS live model identity / paused load / visible-explored-unknown alpha / terrain headroom")

func label(stage: Node2D, text: String, point: Vector2) -> void:
	var node:=Label.new();node.text=text;node.position=point
	node.add_theme_font_size_override("font_size",18);stage.add_child(node)

func direction_poses() -> void:
	battle.cam.enabled=false;battle.cam=null;battle.view.cam=null
	var stage:=Node2D.new();root.add_child(stage)
	var names:= ["E","SE","S","SW","W","NW","N","NE"]
	for i in range(8):label(stage,names[i],Vector2(i*160+60,0))
	for row in range(6):
		var kind: int=[29,31,33,35,32,45][row]
		var regions: Dictionary={}
		for direction in range(8):
			assert(battle.world.entity_factory._spawn_unit(kind,battle.player_owner,800,2000,true))
			var unit: Dictionary=battle.units.back()
			unit.moved=true;unit.state="attack";unit.dir=direction;unit.move_facing=direction;unit.walk_tick=0
			var pose: Dictionary=battle.view.mobile_pose(unit)
			assert(pose.clip=="turn" and int(pose.direction)==(direction+2)%8)
			battle.view.update_visual(unit)
			assert(unit.clips.turn[(direction+2)%8].any(func(f):return int(f)==int(battle.view.unit_nodes(unit).frame)), "kind=%d screen=%d frame=%d pose=%s"%[kind,direction,int(battle.view.unit_nodes(unit).frame),str(pose)])
			assert(not unit.clips.walk[(direction+2)%8].any(func(f):return int(f)==int(battle.view.unit_nodes(unit).frame)),"marching generals must never use their attack row")
			var nodes: Dictionary=battle.view.unit_nodes(unit)
			# A mirrored diagonal is the same painted cell rendered facing west.
			# Check its absolute heading as well as uniqueness of the rendered pose.
			if kind == 32:
				assert(nodes.skin.flip_h == ((direction + 2) % 8 > 4), "infantry must face the movement heading")
			var key:=str(nodes.skin.texture.get_instance_id())+str(nodes.skin.region_rect)+str(nodes.skin.flip_h)
			regions[key]=true
			nodes.spr.reparent(stage)
			nodes.spr.scale*=2.5
			nodes.spr.position=Vector2(direction*160+80-float(unit.w)*1.25,row*170+160-float(unit.h)*2.5)
			actors.append(unit)
		assert(regions.size()==8,"each heading needs a distinct rendered pose for unit %d" % kind)
		label(stage,"Type %d - locomotion"%kind,Vector2(0,row*170+25))
	for child in battle.view.get_children():
		if child is CanvasLayer:child.hide()
	battle.view.hide()
	for phase in range(4):
		for unit in actors:
			unit.walk_tick=phase*2;battle.view.update_visual(unit)
		await capture("directions-%d"%phase)
	var unit: Dictionary=actors[8]
	unit.moved=false;unit.action_phase=2;unit.action_kind=""
	assert(battle.view.mobile_pose(unit).clip=="turn","waiting for a route must not swing across the wall")
	unit.action_kind="attack"
	assert(battle.view.mobile_pose(unit).clip=="walk","standing attacks retain the combat action row")
	print("SPRITE DIRECTION PASS six types x8 screen headings / distinct regions / gait only while moving / standing attack retained")

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--review-output="):output=arg.substr(16)
	if output!="":
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED;root.size=Vector2i(1280,1080)
	root.get_node("Game").current_map="chibil3"
	battle=load("res://main.tscn").instantiate();root.add_child(battle)
	battle.set_process(false);battle.cli_mode=true;battle.ai=null
	await process_frame;await process_frame
	battle.view.update_hud_text();battle.view.update_panel()
	await restored_mask()
	await battlefield_diamonds()
	await direction_poses()
	battle.free()
	quit()
