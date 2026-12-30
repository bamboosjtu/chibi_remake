extends SceneTree
const Clock = preload("res://simulation/movement/action_clock.gd")
var done := false
var b: Node2D
var game: Node

func _initialize() -> void:
	create_timer(60).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()

func sample(rate: int, length: int) -> Dictionary:
	var frames: Array=[]
	for i in range(length): frames.append(i)
	return {"rate":rate,"clips":{"walk":[frames]},"dir":0}

func save() -> Dictionary:
	assert(game.save_game(b.units,b.world.economy.player_resources(),b.scene_controller._save_extra()))
	return game.load_save()

func find(uid: int) -> Dictionary:
	return b.units.filter(func(u):return int(u.uid)==uid)[0]

func run() -> void:
	for length in [0,1,2,3,4]:
		var u:=sample(30,length)
		var hits: Array=[]
		for tick in range(1,111):
			if Clock.step(u,"attack",1): hits.append(tick)
		assert(hits.is_empty() if length<3 else hits==([35,71,107] if length==3 else [35,72,109]),str(hits))
	var fast:=sample(30,3);fast.haste_t=800
	var slow:=sample(31,3);slow.slow_t=800
	assert(Clock.period(fast)==16 and Clock.period(slow)==66)
	for tick in range(1,19): assert(Clock.step(fast,"attack",1)==(tick==18))
	var tower:=sample(25,0)
	for tick in range(1,83): assert(Clock.step(tower,"attack",1,true)==(tick in [41,82]))
	Clock.step(fast,"attack",2);assert(fast.action_wait==1 and fast.action_phase==0)
	print("ACTION CLOCK PASS floor1000-rate / first35 / continuing phase / Nbelow3 / haste-slow / tower / target replacement")
	game=root.get_node("Game");game.current_map="chibil1"
	b=load("res://main.tscn").instantiate();root.add_child(b)
	b.set_process(false);b.cli_mode=true;b.ai=null
	for unit in b.units: b.world.command_groups._cancel_unit_command(unit)
	var workers: Array=b.units.filter(func(u):return u.owner==b.player_owner and int(u.unit)==30)
	var worker: Dictionary=workers[0];var target: Dictionary=workers[1]
	worker.group_officer=-1;worker.ax=target.ax;worker.ay=target.ay
	var worker_uid: int=worker.uid;var target_uid: int=target.uid
	b.gold=1000;b.food=1000;b.wood=1000;b.stone=1000
	target.hp=target.maxhp-40;b.selected=[worker];assert(b.world.construction_orders._order_repair(target)==1)
	for tick in range(9): b.world.unit_actions._step_unit(worker,b.SIM_DT)
	assert(target.hp==target.maxhp-40 and worker.action_wait==9)
	var saved:=save();assert(saved.v==game.SAVE_VERSION and b.saver.apply_snapshot(saved))
	worker=find(worker_uid);target=find(target_uid)
	b.world.unit_actions._step_unit(worker,0.001);assert(target.hp==target.maxhp-40 and worker.action_phase==1)
	b.world.unit_actions._step_unit(worker,0.1);assert(target.hp==target.maxhp-24 and worker.action_phase==2 and worker.state=="repair")
	for tick in range(28): b.world.unit_actions._step_unit(worker,b.SIM_DT)
	assert(target.hp==target.maxhp and worker.state=="idle" and b.gold==952 and b.food==952 and b.wood==952 and b.stone==952)
	for tick in range(50): b.world.unit_actions._step_unit(worker,b.SIM_DT)
	assert(b.gold==952,"full target cannot cause extra repair payments")
	print("ACTION REPAIR PASS first11 / continuous14tick / save9 / capped40HP for48 resources / idle at full")
	# 四资源不足的任一种都结束订单，不继续等待或反复扣款。
	for kind in ["gold","wood","food","stone"]:
		var funds: Dictionary={"gold":100.0,"wood":100.0,"food":100.0,"stone":100.0};funds[kind]=15.0
		b.economy.write(b.player_owner,funds);target.hp=target.maxhp-20;b.selected=[worker]
		assert(b.world.construction_orders._order_repair(target)==1)
		for tick in range(11):b.world.unit_actions._step_unit(worker,b.SIM_DT)
		assert(worker.state=="idle" and target.hp==target.maxhp-20 and b.world.economy.player_resources()==funds,str([kind,worker.state,target.hp,target.maxhp,b.world.economy.player_resources(),funds]))
	b.selected=[worker];b.world.construction_orders._order_repair(target)
	for tick in range(9):b.world.unit_actions._step_unit(worker,b.SIM_DT)
	b.selected=[worker];b.world.world_orders._move_selected_to(Vector2(worker.ax,worker.ay))
	assert(worker.action_wait==0 and worker.action_phase==0 and not worker.action_started and worker.repair_target==null)
	print("ACTION REPAIR STOP PASS four resource shortages / no debit / immediate new move resets phase")
	assert(b.world.entity_factory._spawn_unit(32,b.player_owner,worker.ax,worker.ay,true))
	var attacker: Dictionary=b.units.back()
	var enemy: Dictionary=b.units.filter(func(u):return u.owner!=0 and u.owner!=b.player_owner and not u.is_building)[0]
	enemy.ax=attacker.ax+22;enemy.ay=attacker.ay;enemy.hp=1000;enemy.maxhp=1000;enemy.base_maxhp=1000
	b.selected=[attacker];assert(b.world.world_orders._attack_selected(enemy)==1)
	for tick in range(11):b.world.unit_actions._step_unit(attacker,b.SIM_DT)
	assert(enemy.hp==1000 and attacker.action_phase==1)
	b.world.unit_actions._step_unit(attacker,b.SIM_DT)
	assert(enemy.hp==1000-b.world.combat._damage(attacker,enemy) and enemy.last_attacker_uid==attacker.uid)
	b.world.command_groups._cancel_unit_command(attacker);attacker.state="attack";attacker.target=enemy
	enemy.ax+=600
	for tick in range(11):b.world.unit_actions._step_unit(attacker,b.SIM_DT)
	assert(attacker.state=="attack" and is_same(attacker.target,enemy) and attacker.action_wait==0 and not attacker.action_started)
	print("ACTION ATTACK PASS real infantry first12 / last attacker / pursuit does not wind up")
	# 新计时非法值在交换世界前拒绝；旧版缺字段从动作首tick开始。
	b.world.command_groups._cancel_unit_command(worker);saved=save()
	for field in ["action_wait","action_phase","action_target_uid"]:
		var bad: Dictionary=saved.duplicate(true);bad.units[0].simulation[field]=0.5
		assert(not b.saver.apply_snapshot(bad))
	for change in [{"action_wait":1001},{"action_phase":24},{"action_started":1},{"action_kind":"gather"}]:
		var bad: Dictionary=saved.duplicate(true)
		bad.units[0].simulation.merge(change,true);assert(not b.saver.apply_snapshot(bad))
	var incomplete: Dictionary=saved.duplicate(true)
	incomplete.units[0].simulation.erase("action_wait")
	assert(not b.saver.apply_snapshot(incomplete))
	print("ACTION SAVE PASS v%d / invalid atomic / missing clock rejected"%game.SAVE_VERSION)
	check_lost_contact_save()
	done=true;b.queue_free();await process_frame;quit(0)

func check_lost_contact_save() -> void:
	var enemy_owner: int=b.world.ai_economy.ai_owners()[0]
	var cell := Vector2i(-1,-1)
	for x in range(12,70):
		if [x,x+1,x+2].all(func(col):return b.world.spatial_index._unit_placement_free(Vector2i(col,140),32,0,-1)):
			cell=Vector2i(x,140);break
	assert(cell.x>=0)
	var at: Vector2=b.nav.anchor_of(cell.x,cell.y)
	assert(b.world.entity_factory._spawn_unit(32,b.player_owner,at.x,at.y,true))
	var actor: Dictionary=b.units.back()
	assert(b.world.entity_factory._spawn_unit(32,enemy_owner,at.x+44,at.y,true))
	var victim: Dictionary=b.units.back()
	var actor_uid: int=actor.uid;var victim_uid: int=victim.uid
	assert(b.world.world_orders._attack_units([actor],victim,b.player_owner)==1)
	for tick in 10:b.world.unit_actions._step_unit(actor,b.SIM_DT)
	victim.ax=at.x+88;victim.A=cell.x+2;b.world.battle_simulation._place_unit(victim)
	b.world.unit_actions._step_unit(actor,b.SIM_DT)
	assert(actor.action_kind=="attack_lost" and actor.action_phase==1)
	var snapshot:=save()
	assert(b.saver.apply_snapshot(snapshot))
	actor=find(actor_uid);victim=find(victim_uid)
	assert(actor.action_kind=="attack_lost" and actor.action_phase==1 and actor.action_wait==10)
	victim.ax=at.x+44;victim.A=cell.x+1;b.world.battle_simulation._place_unit(victim)
	var hp: float=victim.hp
	b.world.unit_actions._step_unit(actor,b.SIM_DT)
	assert(victim.hp==hp-b.world.combat._damage(actor,victim) and actor.action_phase==2)
	print("ACTION RESTORE PASS loss of contact at tick 11 / return to range and hit on tick 12")
