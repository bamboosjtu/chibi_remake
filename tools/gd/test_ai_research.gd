extends SceneTree
const AI = preload("res://simulation/ai/ai.gd")
const Targets = preload("res://simulation/ai/ai_targets.gd")
var done := false
var b
var infantry: Dictionary
var hq: Dictionary
func _initialize() -> void:
	create_timer(240).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()
func cancel() -> void:
	for unit in b.units:
		if int(unit.owner)==2: b.world.command_groups._cancel_unit_command(unit)
func run() -> void:
	root.size=Vector2i(1920,1080)
	root.get_node("Game").current_map="chibic1"
	b=load("res://main.tscn").instantiate();root.add_child(b);b.set_process(false);b.cli_mode=true
	infantry=b.units.filter(func(unit):return int(unit.owner)==2 and int(unit.unit)==32)[0].duplicate(true)
	hq=b.units.filter(func(unit):return int(unit.owner)==2 and int(unit.unit)==1)[0].duplicate(true)
	for tick in range(2910):
		b.world.battle_simulation._sim_step(b.SIM_DT)
		assert(b.units.all(func(unit):return int(unit.owner)!=2 or str(unit.state)!="attack"),"C1 must not send a cross-map interception before the first assault cycle")
		if tick%300==0: await process_frame
	assert(b.game_end==0 and b.sim_tick==2910)
	b.world.battle_simulation._sim_step(b.SIM_DT)
	# 首轮仍然等待：玩家金 3000 < 15000，电脑方等级 0 < init[1] 1。
	assert(b.units.all(func(unit):return int(unit.owner)!=2 or str(unit.state)!="attack"),"First cycle still waits for the 15000 gold gate")
	# The deployed field slot has a distinct gate and an independent timer.
	b.economy.write(3,{"gold":9999,"food":1000,"wood":1000,"stone":1000})
	for tick in range(41): b.world.battle_simulation._sim_step(b.SIM_DT)
	assert(b.units.all(func(unit):return int(unit.owner)!=2 or str(unit.state)!="attack"))
	b.economy.write(3,{"gold":10000,"food":1000,"wood":1000,"stone":1000})
	for tick in range(41): b.world.battle_simulation._sim_step(b.SIM_DT)
	var advance: Array = b.units.filter(func(u): return int(u.owner)==2 and u.state=="attack")
	assert(advance.size() == 11 and advance.all(func(u):return b.world.ai_economy.ai_group_of(u) == 37))
	assert(advance.all(func(u):return int(u.target.uid) == 31))
	# Isolate the general assault and check it still waits for 15000.
	cancel()
	b.ai._assault[2]=71;b.ai._assault_maybe(2)
	assert(b.units.all(func(u): return int(u.owner)!=2 or u.state!="attack"))
	b.economy.write(3,{"gold":15000,"food":1000,"wood":1000,"stone":1000})
	b.ai._assault[2]=71;b.ai._assault_maybe(2)
	var attacks: Array=b.units.filter(func(unit):return int(unit.owner)==2 and str(unit.state)=="attack")
	assert(attacks.size()==23 and attacks.filter(func(unit):return not unit.officer.is_empty()).size()==2)
	var first_player: Dictionary=b.units.filter(func(unit):return int(unit.owner)==3 and not unit.is_building)[0]
	for unit in attacks:
		assert(unit.target.uid==first_player.uid,"Soldiers and land commanders use the same slot-order target")
	print("AI RESEARCH C1 PASS 2911 cycle / 10000 field squad / 15000 general assault / slot-order targets")
	save_point_checks()
	gate_checks()
	intercept_checks()
	target_checks()
	assault_checks()
	field_slot_checks()
	await first_level_checks()
	b.scene.ready_to_save=false;b.free();done=true;print("AI RESEARCH PASS");quit()
func save_point_checks() -> void:
	var cell: Vector2i=b.world.spatial_index._free_unit_cell(Vector2i(60,100),0,-1,32)
	assert(cell.x>=0)
	assert(b.ai.set_retreat_point(2,b.nav.anchor_of(cell.x,cell.y)))
	b.ai._retreat_clock[2]=41;b.ai._think[2]=40
	var before: Dictionary=b.ai.snapshot()
	before.repairClock[2]=41
	b.ai.restore(before)
	var game: Node=root.get_node("Game")
	var saved: Dictionary=game.snapshot(b.units,b.world.economy.player_resources(),b.scene_controller._save_extra())
	var phase: Dictionary=b.ai.snapshot()
	b.world.battle_simulation._sim_step(b.SIM_DT)
	assert(b.ai.snapshot().repairClock[2]==1 and b.ai.snapshot().retreatClock[2]==0)
	var expected: String=game.save_checksum(b.saver.continuation_snapshot(game))
	assert(b.saver.apply_snapshot(saved),"Explicit retreat destination must pass complete world restore")
	assert(b.ai.snapshot().retreatPoints==phase.retreatPoints and b.ai.snapshot().retreatClock==phase.retreatClock)
	assert(b.ai.snapshot().repairClock==phase.repairClock)
	b.world.battle_simulation._sim_step(b.SIM_DT)
	assert(b.ai.snapshot().repairClock[2]==1)
	assert(game.save_checksum(b.saver.continuation_snapshot(game))==expected,"Restored retreat timing must resume identically")
	print("AI RESEARCH SAVE PASS full world / explicit retreat point /42-thought boundary / identical continuation")
func first_level_checks() -> void:
	# 二吕进犯（chibil1）：我方 owner 2、电脑 owner 3，电脑 init[1]=1 且没有帅帐，
	# 玩家金 2000 < 15000 → 首轮与后续轮次都停在等待分支，不会主动进攻。
	b.scene.ready_to_save=false;b.free()
	root.get_node("Game").current_map="chibil1"
	b=load("res://main.tscn").instantiate();root.add_child(b);b.set_process(false);b.cli_mode=true
	for tick in range(2911):
		b.world.battle_simulation._sim_step(b.SIM_DT)
		if tick%300==0: await process_frame
	assert(b.units.all(func(u):return int(u.owner)!=3 or str(u.state)!="attack"),"二吕进犯：玩家金未过 15000 时电脑方不得出击")
	b.economy.write(2,{"gold":20000.0,"food":1000.0,"wood":1000.0,"stone":1000.0})
	for tick in range(2911):
		b.world.battle_simulation._sim_step(b.SIM_DT)
		if tick%300==0: await process_frame
	assert(b.units.any(func(u):return int(u.owner)==3 and str(u.state)=="attack"),"玩家金达到 15000 后下一轮才进攻")
	print("AI RESEARCH LEVEL1 PASS 二吕进犯 waits for the 15000 gold gate, then attacks on the next cycle")

func gate_checks() -> void:
	cancel();b.ai=AI.new(b.world)
	# 原版等级字节 0 基：FUN_00422330 的三个升级 case 写 1/2/3，未升级 = 0。
	assert(b.ai.decisions._hq_level(2)==0,"HQ level must be the raw zero-based byte")
	b.scenario_sides[0].init=[0,1,1];b.scenario_sides[1].init=[0,4,1]
	b.economy.write(3,{"gold":15000,"food":1000,"wood":1000,"stone":1000})
	b.ai._assault[2]=71;b.ai._assault_maybe(2)
	assert(b.units.any(func(unit):return int(unit.owner)==2 and unit.state=="attack"),"Wait uses the player's own gate, not the AI's gate")
	cancel();b.scenario_sides[0].init=[0,4,1];b.scenario_sides[1].init=[0,2,1]
	b.ai._assault[2]=71;b.ai._assault_maybe(2)
	assert(b.units.all(func(unit):return int(unit.owner)!=2 or unit.state!="attack"))
	# Change both type and role: a worker team leader is class 12, not class 9.
	var hero: Dictionary = b.units.filter(func(unit): return int(unit.owner)==3 and not unit.officer.is_empty())[0]
	var previous: Array = [hero.unit,hero.officer,hero.team_kind]
	hero.unit = 35;hero.team_kind="combat"
	hero.officer = {"index":34}
	b.scenario_mission=14;b.ai._assault[2]=71;b.ai._assault_maybe(2)
	assert(b.units.any(func(unit):return int(unit.owner)==2 and unit.state=="attack" and is_same(unit.target,hero)),"Mission14 bypasses waiting and selects Zhang Fei")
	hero.unit=previous[0];hero.officer=previous[1];hero.team_kind=previous[2]
	cancel();b.scenario_mission=17
	for unit in b.units:
		if int(unit.owner)==3:unit.owner=0
	b.ai._assault[2]=40;b.ai._assault_maybe(2)
	assert(not b.ai._assault_period.has(2),"Low player count must not shorten a running cycle")
	b.ai._assault[2]=71;b.ai._assault_maybe(2)
	assert(b.ai._assault_period[2]==6 and b.ai._assault[2]==0)
	print("AI RESEARCH GATES PASS separate gates / mission14 bypass / next-cycle urgency")
func copy_unit(uid: int, owner: int, point: Vector2, kind: int = 32) -> Dictionary:
	var unit: Dictionary=infantry.duplicate(true)
	unit.uid=uid;unit.owner=owner;unit.unit=kind;unit.ax=point.x;unit.ay=point.y
	unit.officer={};unit.group_officer=-1;unit.state="idle";unit.target=null;unit.path=[];unit.pi=0
	return unit
func target_checks() -> void:
	var flag:=copy_unit(700,3,Vector2.ZERO,26)
	var special:=copy_unit(701,3,Vector2.ZERO,21)
	for kind in [21,22,24,25]:
		special.unit=kind
		assert(is_same(Targets.field_target([special,flag],3),flag))
	for kind in [0,12,16,18,20,23,30]:
		special.unit=kind
		assert(is_same(Targets.field_target([flag,special],3),special))
	var heads := []
	for id in [35,36,38]:
		var hero:=copy_unit(700+id,3,Vector2.ZERO,31)
		hero.officer={"index":id-1};hero.team_kind="combat";hero.A=79;hero.B=5
		heads.append(hero)
	var reserve:=copy_unit(750,3,Vector2.ZERO,29)
	reserve.officer={"index":39};reserve.team_kind="combat";reserve.A=49;reserve.B=80
	for i in 3:
		assert(is_same(Targets.wulin_target([reserve]+heads,3,100),heads[0]),"A later priority officer beats a fallback")
		heads.append(heads.pop_front())
	assert(is_same(Targets.wulin_target([reserve],3,100),reserve))
	reserve.A=50;reserve.B=1
	assert(Targets.wulin_target([reserve],3,100).is_empty(),"Half-map check is strict and uses A")
	reserve.A=10;reserve.team_kind="worker"
	assert(Targets.wulin_target([reserve],3,100).is_empty())

func assault_checks() -> void:
	var t:=copy_unit(801,3,Vector2(1000,1000))
	var ship:=copy_unit(802,3,Vector2(800,800),47)
	var dock:=copy_unit(803,3,Vector2(500,600),20)
	var fleet:=copy_unit(804,2,Vector2(800,500),46)
	var idle:=copy_unit(805,2,Vector2(660,660))
	var busy:=copy_unit(806,2,Vector2(670,660))
	var later:=copy_unit(807,2,Vector2(680,660))
	var captain:=copy_unit(808,2,Vector2(700,660),52)
	captain.officer={"index":12}
	var orders=b.world.ai_orders
	b.scenario_mission=17
	b.scenario_sides[1].init=[0,1,1]
	b.units=[t,ship,dock,busy,idle,fleet,later,captain];b.world.spatial_index._rebuild_unit_index()
	busy.state="move"
	orders.ai_order_assault(2)
	assert(busy.state=="move" and is_same(idle.target,t),"Busy land units skip only their own turn")
	assert(is_same(fleet.target,dock) and later.state=="idle","First successful naval order ends the scan")
	cancel();fleet.state="move"
	orders.ai_order_assault(2)
	assert(is_same(idle.target,t) and later.state=="idle","Busy ship cannot undo earlier land orders")
	cancel();dock.alive=false;ship.alive=false
	orders.ai_order_assault(2)
	assert(fleet.state=="idle" and is_same(later.target,t),"No naval target continues the scan")
	ship.alive=true
	assert(is_same(Targets.select(b.units,captain,3,17,100),ship))
	dock.alive=true
	assert(is_same(Targets.select(b.units,captain,3,17,100),dock))

func field_slot_checks() -> void:
	# Reuse C1 deployment with a synthetic tier-1 behavior switch. Its second
	# land commander (Zhou Cang) overwrites Guan Ping in slot three.
	var orders=b.world.ai_orders
	assert(orders.opening_land_group(2)==37 and orders.opening_land_group(2,true)==36)
	b.scenario_sides[1].init=[1,1,1]
	var lead:=copy_unit(910,2,Vector2(550,440))
	var member:=copy_unit(911,2,Vector2(590,440))
	member.group_officer=36
	var tail:=copy_unit(912,2,Vector2(620,440))
	b.units=[lead,member,tail]
	for i in 7: b.units.append(copy_unit(920+i,3,Vector2(930,440+i*30)))
	b.world.spatial_index._rebuild_unit_index()
	orders.ai_order_assault(2)
	assert(lead.state=="attack" and member.state=="idle" and tail.state=="idle","Seven survivors stop the scan at a registered squad")
	cancel();b.units.back().alive=false
	orders.ai_order_assault(2)
	assert(lead.state=="attack" and member.state=="idle" and tail.state=="attack","Six survivors skip the registered member but continue")
	cancel()
	var rec: Dictionary=b.ai.slots.record(2,2)
	rec.members=[lead.uid];rec.ready=true
	orders.ai_order_assault(2)
	assert(lead.state=="idle" and tail.state=="attack","Tier one excludes trained slot members after formation")

func intercept_checks() -> void:
	var base: Dictionary=hq.duplicate(true);base.uid=500;base.ax=1000;base.ay=1000
	var target:=copy_unit(501,3,Vector2(4000,2000))
	var focus:=copy_unit(502,2,Vector2(2500,2000))
	var near:=copy_unit(503,2,Vector2(1089,1089))
	var far:=copy_unit(504,2,Vector2(1091,1000))
	var worker:=copy_unit(505,2,Vector2(1050,1000),30)
	b.units=[base,focus,near,far,worker,target];b.world.spatial_index._rebuild_unit_index();b.ai=AI.new(b.world)
	assert(b.world.ai_orders.ai_focus_unit(2).is_empty(),"An idle unit is not evidence of enemy contact")
	focus.target=target;focus.state="attack"
	for thought in range(15):
		b.ai._intercept_near(2);b.ai._intercept_near(1)
	assert(near.state=="idle")
	var snapshot: Dictionary=b.ai.snapshot();b.ai.restore(snapshot)
	b.ai._intercept_near(2)
	assert(near.state=="attack" and near.target.uid==target.uid,"Warmup expires once; square +/-90px includes the corner")
	assert(far.state=="idle" and worker.state=="idle","No 8x radius expansion or worker hijack")
	near.state="idle";near.target=null;b.ai._intercept_near(2)
	assert(near.state=="attack","Interception stays enabled after warmup")
	focus.target=null;near.target=null;near.state="idle";b.ai._intercept_near(2)
	assert(near.state=="idle","No global target scan when the army has no contact")
	var second:=copy_unit(506,3,Vector2(1001,1000))
	assert(Targets.select([target,second],near,3,17,270).uid==target.uid)
	print("AI RESEARCH INTERCEPT PASS shared saturating warmup / HQ square90px / existing contact / ordinary troops / no remote auto-target")
