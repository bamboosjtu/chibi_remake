extends SceneTree
var done := false
var b: Node2D
func _initialize() -> void:
 create_timer(75).timeout.connect(func():
  if not done: quit(1))
 run.call_deferred()
func open_battle(id := "chibil1") -> void:
 root.get_node("Game").current_map = id
 b = load("res://main.tscn").instantiate()
 root.add_child(b); b.set_process(false); b.cli_mode = true; b.ai = null
func depot(uid: int, owner: int = -1, site := false) -> Dictionary:
 if owner < 0: owner = b.player_owner
 var base: Dictionary = b.units.filter(func(u): return int(u.unit) in [0,1] and int(u.owner)==b.player_owner)[0]
 var d: Dictionary = {}
 for dy in [0,200,-200,400,-400,600,-600]:
  for dx in [0,300,-300,600,-600,900,-900]:
   d = b.world.construction_orders._place_building(owner, uid, Vector2(base.ax+dx,base.ay+dy), site)
   if not d.is_empty(): break
  if not d.is_empty(): break
 assert(not d.is_empty(), "fixture warehouse placement")
 return d
func snapshot() -> Dictionary:
 var game := root.get_node("Game")
 assert(game.save_game(b.units, b.world.economy.player_resources(), b.scene_controller._save_extra()))
 return game.load_save()
func run() -> void:
 open_battle()
 for source in b.units:
  if int(source.unit)==22:assert(source.stock==source.tail_value and int(source.stock) in [15000,30000])
  if int(source.unit) in [24,25]:assert(source.stock==source.tail_value and source.stock_max==source.stock)
 var initial: Dictionary = b.world.economy.player_resources()
 for i in range(120): b.world.battle_simulation._sim_step(b.SIM_DT)
 assert(b.world.economy.player_resources() == initial, "no player passive income")
 var workers: Array = b.units.filter(func(u): return int(u.unit) == 30 and int(u.owner)==b.player_owner)
 var w: Dictionary = workers[0]
 var trees: Array = b.decor_targets.filter(func(t): return int(t.unit) == 100 and t.alive)
 var target: Dictionary = trees[0]
 var tep: Vector2 = b.world.interaction_paths._edge_point(target, Vector2(workers[0].ax, workers[0].ay))
 for worker in workers:
  worker.ax = tep.x; worker.ay = tep.y
  b.world.harvest_orders._begin_gather(worker, target, [Vector2(worker.ax,worker.ay)])
 for tick in range(99):
  for worker in workers: b.world.unit_actions._step_unit(worker,b.SIM_DT)
 assert(workers.all(func(worker): return worker.carry == 0))
 for worker in workers: b.world.unit_actions._step_unit(worker,b.SIM_DT)
 var total := 0.0
 for worker in workers: total += float(worker.carry)
 assert(total == 200 and target.stock == 0 and not target.alive and target.phase == 1, "shared cell extracts exactly 200 once and leaves stump")
 assert(workers.any(func(worker): return worker.gather_obj != target and worker.gather_obj != null and int(worker.gather_obj.unit) == 100), "depleted cell retargets same kind")
 var carrier: Dictionary = workers.filter(func(worker): return worker.carry > 0)[0]
 # 大本营是通用卸货点；此时只有 HQ，没有木材场，也应能作为 wood 的交付点。
 var wood_deps: Array = b.world.harvest_orders._deposits_for(carrier,"wood")
 assert(wood_deps.any(func(depot): return int(depot.unit) in [0,1] and int(depot.owner) == b.player_owner))
 assert(not b.world.harvest_orders._deposit_carry(carrier) and carrier.carry == 200)
 var enemy := depot(4, b.player_owner+1)
 assert(not b.world.harvest_orders._deposits_for(carrier,"wood").any(func(depot): return int(depot.owner) != b.player_owner), "enemy warehouse rejected")
 var unfinished := depot(4,-1,true)
 assert(not b.world.harvest_orders._deposits_for(carrier,"wood").any(func(depot): return bool(depot.get("site",false))), "unfinished warehouse rejected")
 unfinished.site = false; unfinished.hp = unfinished.maxhp
 var uep: Vector2 = b.world.interaction_paths._edge_point(unfinished, Vector2(carrier.ax, carrier.ay), b.DEPOSIT_EDGE_PX)
 carrier.ax = uep.x; carrier.ay = uep.y
 carrier.state = "deliver"; carrier.delivery_ticks = 0
 for tick in range(3): b.world.unit_actions._step_unit(carrier,b.SIM_DT)
 assert(carrier.carry == 200)
 b.world.unit_actions._step_unit(carrier,b.SIM_DT)
 assert(carrier.carry == 0 and b.wood == initial.wood+200, "correct depot credits once on fourth poll")
 # 再验一次：工人直接站在大本营旁，wood 也应入账（早期关卡只有 HQ）。
 var hq2: Dictionary = b.units.filter(func(u): return u.alive and int(u.owner) == b.player_owner and int(u.unit) in [0,1])[0]
 var hep: Vector2 = b.world.interaction_paths._edge_point(hq2, Vector2(carrier.ax, carrier.ay), b.DEPOSIT_EDGE_PX)
 carrier.ax = hep.x; carrier.ay = hep.y; carrier.path = []; carrier.carry = 200; carrier.carry_kind = "wood"
 var wood_before_hq: float = b.wood
 assert(b.world.harvest_orders._deposit_carry(carrier) and b.wood == wood_before_hq + 200, "HQ accepts wood as universal drop-off")
 var saved := snapshot()
 var cell: String = target.cell
 assert(b.saver.apply_snapshot(saved))
 assert(not b.decor_cells[cell].alive and b.decor_cells[cell].phase == 1 and b.decor_cells[cell].stock == 0)
 var invalid: Dictionary = saved.duplicate(true)
 invalid.simulation.decorResources[cell].stock = 201
 assert(not b.saver.apply_snapshot(invalid))
 assert(b.decor_cells[cell].stock == 0, "invalid snapshot is atomic")
 w = b.units.filter(func(u): return int(u.owner)==b.player_owner and int(u.unit)==30)[0]
 var grain := depot(10)
 var gep: Vector2 = b.world.interaction_paths._edge_point(grain, Vector2(w.ax, w.ay), b.DEPOSIT_EDGE_PX)
 w.ax=gep.x; w.ay=gep.y; w.carry=200; w.carry_kind="food"
 b.food=b.world.harvest_orders._food_capacity(b.player_owner)
 assert(not b.world.harvest_orders._deposit_carry(w) and w.carry==200)
 b.food-=200
 assert(not b.world.harvest_orders._deposit_carry(w) and w.carry==200)
 b.food-=1
 assert(b.world.harvest_orders._deposit_carry(w) and w.carry==0)
 grain.die_t=0
 assert(not b.world.harvest_orders._deposits_for(w,"food").any(func(depot): return depot == grain), "destroyed depot rejected immediately")
 for u in b.units:
  if int(u.owner)==b.player_owner and int(u.unit) in [0,1,10,11]: u.die_t=0
 w.carry=200; w.carry_kind="food";b.food=0
 assert(b.world.harvest_orders._food_capacity(b.player_owner)==0 and not b.world.harvest_orders._deposit_carry(w) and w.carry==200)
 # 民居三次装载严格为200+200+100，最后一次立即进入消失流程。
 var house:Dictionary=b.units.filter(func(u):return int(u.unit)==24 and u.stock==500)[0]
 var money_before:float=b.gold
 var gold_depot:Dictionary=b.units.filter(func(u):return int(u.owner)==b.player_owner and int(u.unit) in [0,1])[0]
 gold_depot.die_t=-1
 w.carry=0;w.carry_kind=""
 for amount in [200,200,100]:
  w.gather_ticks=0
  for tick in range(100): b.harvesting.extract(w,house)
  assert(w.carry==amount)
  if amount==100:
   w.gather_obj=house
   var worker_uid:int=w.uid
   b.world.battle_simulation._free_unit_at(b.units.find(house))
   var spent_save:=snapshot()
   assert(b.saver.apply_snapshot(spent_save))
   w=b.units.filter(func(u):return u.uid==worker_uid)[0]
   assert(w.carry==100 and w.gather_obj is Dictionary and not w.gather_obj.alive and int(w.gather_obj.unit) in [24,25],"depleted source context survives pruning and save")
   gold_depot=b.units.filter(func(u):return int(u.owner)==b.player_owner and int(u.unit) in [0,1])[0]
  var gep2: Vector2 = b.world.interaction_paths._edge_point(gold_depot, Vector2(w.ax, w.ay), b.DEPOSIT_EDGE_PX)
  w.ax=gep2.x;w.ay=gep2.y
  assert(b.world.harvest_orders._deposit_carry(w))
 assert(house.stock==0 and house.die_t>=0 and b.gold==money_before+500)
 print("ECONOMY HARVEST PASS finite200 / remnant / retarget / no duplication / strict depot / cap0 / save")
 b.free()
 for map_id in ["chibil1","chibic1"]:
  open_battle(map_id)
  var variant := 0 if map_id=="chibil1" else 1
  var houses:Array=b.units.filter(func(u):return int(u.unit) in [24,25])
  if variant==1: assert(houses.map(func(u):return int(u.stock))==[500,1000,800,600])
  else:
   var empty:Dictionary=houses.filter(func(u):return u.A==23 and u.B==182)[0]
   b.world.construction_orders._process_sites(b.SIM_DT)
   assert(empty.alive and empty.build_frame==0,"an initially empty house stays intact")
   assert(empty.stock==0 and b.world.harvest_orders.player_resource_at(Vector2(empty.ax,empty.ay-empty.h*0.5)).is_empty())
   assert(houses.filter(func(u):return u.A==20 and u.B==186)[0].stock==700)
  assert(b.selected.is_empty() and b.world.command_groups.control_group_size(1)==5)
  var slots := {}
  for option in b.build_types: slots[int(option.menu_slot)]=int(option.unit)
  assert(slots[6]==18+variant and slots[7]==14+variant and slots[11]==6+variant and slots[12]==26 and not slots.has(8))
  for price in [[10,200,100,100],[4,500,300,200],[2,600,400,400],[6,700,400,300]]:
   assert(b.world.ai_economy.ai_unit_cost(price[0]+variant)=={"gold":float(price[1]),"wood":float(price[2]),"food":0.0,"stone":float(price[3])})
  var confirmed:Dictionary={30:[400,50,50,0],32:[600,0,100,100],36:[800,100,200,100],45:[500,100,100,50],38:[1200,0,200,200],37:[1600,200,400,200],39:[1000,200,200,100]}
  for uid in confirmed:
   var c:Array=confirmed[uid]
   assert(b.world.ai_economy.ai_unit_cost(uid)=={"gold":float(c[0]),"wood":float(c[1]),"food":float(c[2]),"stone":float(c[3])},"user confirmed production cost")
  for locked in [6,12,14,18]: assert(b.world.construction_orders.building_block_reason(locked+variant)!="")
  var granary := depot(10+variant,-1,true)
  assert(b.world.construction_orders.building_block_reason(12+variant)!="")
  granary.site=false;granary.hp=granary.maxhp
  assert(b.world.construction_orders.building_block_reason(12+variant)=="")
  var lumber := depot(4+variant)
  assert(b.world.construction_orders.building_block_reason(14+variant)=="" and b.world.construction_orders.building_block_reason(18+variant)=="")
  assert(b.world.construction_orders.building_block_reason(6+variant)!="", "L1: granary and lumber alone do not unlock cavalry")
  var armory := depot(2+variant)
  assert(b.world.construction_orders.building_block_reason(6+variant)=="")
  lumber.die_t=0
  assert(b.world.construction_orders.building_block_reason(6+variant)=="","C1: armory and granary suffice")
  granary.die_t=0
  assert(b.world.construction_orders.building_block_reason(6+variant)!="","C1: armory alone is insufficient")
  granary.die_t=-1
  lumber.die_t=-1
  for kind in [8+variant,16,20]: assert(b.world.construction_orders.building_block_reason(kind)!="")
  assert(b.world.construction_orders.building_block_reason(21)!="")
  for kind in [6,12,14]:
   b.player_tech.level=0
   assert(b.world.production.train_types_for(kind+variant).size()==1)
   b.player_tech.level=1
   var roster: Array=b.world.production.train_types_for(kind+variant)
   assert(roster.size()==2 and b.map_data.units[str(roster[1].unit)].hp==200)
  b.player_tech.level=0
  b.gold=10000;b.wood=10000;b.food=10000;b.stone=10000
  var hq: Dictionary=b.units.filter(func(u): return int(u.owner)==b.player_owner and int(u.unit) in [0,1])[0]
  var cash: Dictionary=b.world.economy.player_resources()
  assert(not b.world.production._queue_train(b.player_owner,hq,38) and b.world.economy.player_resources()==cash)
  assert(b.world.production._queue_train(b.player_owner,hq,30))
  var paid: Dictionary=b.world.economy.player_resources()
  assert(not b.world.production._queue_train(b.player_owner,hq,30) and b.world.economy.player_resources()==paid)
  for tick in range(99):b.world.production._process_trainings(b.SIM_DT)
  assert(b.trainings.size()==1 and b.trainings[0].t==1)
  var training_save:=snapshot()
  assert(b.saver.apply_snapshot(training_save) and b.trainings[0].t==1)
  hq=b.trainings[0].b
  assert(b.world.production._cancel_training(hq) and not b.world.production._cancel_training(hq))
  assert(b.gold==cash.gold-100 and b.wood==cash.wood-13 and b.food==cash.food-13)
  var trained_before:int=b.units.size()
  assert(b.world.production._queue_train(b.player_owner,hq,30))
  for tick in range(100):b.world.production._process_trainings(b.SIM_DT)
  assert(b.trainings.is_empty() and b.units.size()==trained_before+1 and b.units.back().officer.is_empty() and int(b.units.back().group_officer)==-1,"new production does not silently assign an officer")
  var barracks:=depot(12+variant)
  paid=b.world.economy.player_resources()
  assert(b.world.production._queue_train(b.player_owner,barracks,32))
  assert(b.gold==paid.gold-600 and b.wood==paid.wood and b.food==paid.food-100 and b.stone==paid.stone-100)
  assert(b.world.production._cancel_training(barracks))
  assert(b.gold==paid.gold-150 and b.wood==paid.wood and b.food==paid.food-25 and b.stone==paid.stone-25)
  var site:=depot(10+variant,-1,true)
  site.build_cost={"gold":200,"wood":100,"food":0,"stone":100}
  site.hp=0
  var site_uid:int=site.uid
  var zero_save:=snapshot()
  assert(b.saver.apply_snapshot(zero_save))
  site=b.units.filter(func(u):return u.uid==site_uid)[0]
  assert(site.alive and site.site and site.hp==0,"zero HP site survives save/load")
  paid=b.world.economy.player_resources()
  assert(b.world.construction_orders._cancel_site(site) and not b.world.construction_orders._cancel_site(site))
  assert(b.gold==paid.gold+150 and b.wood==paid.wood+75 and b.stone==paid.stone+75)
  print("ECONOMY UNLOCK PASS ",map_id," prerequisites / HQ roster / researched types / production ticks / 75% refunds / zero-HP site")
  b.free()
 upgrade_rules()
 limits()
 done=true;quit()


func upgrade_rules() -> void:
 # 逐张检查项目关卡数据的门槛，与用户给出的两线开放关数对应。
 var directory:=DirAccess.open("res://data")
 var count:=0
 for filename in directory.get_files():
  if not filename.begins_with("chibi") or not filename.ends_with(".json"):continue
  var file:=FileAccess.open("res://data/"+filename,FileAccess.READ)
  var doc:Dictionary=JSON.parse_string(file.get_as_text())
  var chapter:int=filename.substr(6).to_int()
  var expected:int
  if filename.begins_with("chibic"):
   expected=1 if chapter<4 else (2 if chapter<9 else (3 if chapter<11 else 4))
  else:
   expected=1 if chapter<3 else (2 if chapter<8 else (3 if chapter<10 else 4))
  assert(int(doc.scenario.sides[0].init[1])==expected,"campaign upgrade gate "+filename)
  count+=1
 assert(count==34)
 open_battle()
 assert(b.world.technology.tech_rows_for_building(0).is_empty() and b.world.technology.tech_block_reason(0)!="")
 var hq:Dictionary=b.units.filter(func(u):return int(u.owner)==b.player_owner and int(u.unit)==0)[0]
 var w:Dictionary=b.units.filter(func(u):return int(u.owner)==b.player_owner and int(u.unit)==30)[0]
 var lumber:=depot(4)
 var armory:=depot(2)
 var tower:=depot(18)
 b.scenario_sides[0].init[1]=2
 assert(b.world.technology._player_unit_count()==0 and b.world.technology.tech_block_reason(0)=="","G2, mill and armory unlock HQ without combat units")
 assert(b.world.technology.tech_rows_for_building(0)==[0])
 armory.site=true
 assert(b.world.technology.tech_rows_for_building(0).is_empty(),"unfinished armory cannot unlock HQ")
 armory.site=false
 assert(b.world.technology.tech_rows_for_building(2).is_empty() and b.world.technology.tech_rows_for_building(4).is_empty())
 var barracks:=depot(12)
 assert(b.world.technology.tech_rows_for_building(2)==[6,9] and b.world.technology.tech_rows_for_building(4).is_empty())
 var archery:=depot(14)
 assert(b.world.technology.tech_rows_for_building(4)==[3] and b.world.technology.tech_rows_for_building(14).is_empty())
 b.player_tech.bow=1
 archery.die_t=0
 assert(b.world.technology.tech_rows_for_building(4).is_empty(),"G2 blocks second archery upgrade")
 b.scenario_sides[0].init[1]=3
 assert(b.world.technology.tech_rows_for_building(4)==[4],"only first archery upgrade needs archery range")
 b.player_tech.weapon=1
 assert(b.world.technology.tech_rows_for_building(2)==[7,9])
 barracks.die_t=0
 assert(b.world.technology.tech_rows_for_building(2).is_empty(),"each weapon and armor grade needs barracks")
 archery.die_t=-1;barracks.die_t=-1
 b.player_tech.bow=0;b.player_tech.weapon=0;b.scenario_sides[0].init[1]=2
 assert(b.world.technology.tech_rows_for_building(8).is_empty())
 assert(b.world.entity_factory._spawn_unit(47,b.player_owner,800,2200,true))
 assert(b.world.technology._player_unit_count()==0,"unarmed transport does not count as combat unit")
 for i in range(2):assert(b.world.entity_factory._spawn_unit(32,b.player_owner,400+i*44,2200,true))
 assert(b.world.technology._player_unit_count()==2 and b.world.technology.tech_block_reason(0)=="")
 b.gold=50000;b.wood=50000;b.stone=50000
 assert(b.world.technology.tech_cost(0)=={"gold":2000.0,"wood":1000.0,"stone":700.0,"food":0.0})
 var money:Dictionary=b.world.economy.player_resources()
 b.selected=[hq]
 assert(b.world.technology._start_tech(0))
 assert(b.world.technology._cancel_tech() and not b.world.technology._cancel_tech())
 assert(b.gold==money.gold-500 and b.wood==money.wood-250 and b.stone==money.stone-175)
 var worker_base:float=w.maxhp
 var tower_base:float=tower.maxhp
 var hq_base:float=hq.maxhp
 var hq_initial:float=hq.hp
 w.hp-=20
 b.selected=[hq]
 assert(b.world.technology._start_tech(0))
 for tick in range(199):b.world.technology._process_tech(b.SIM_DT)
 assert(w.maxhp==worker_base and b.player_tech.level==0)
 var save:=snapshot()
 assert(b.saver.apply_snapshot(save))
 w=b.units.filter(func(u):return u.uid==w.uid)[0]
 tower=b.units.filter(func(u):return u.uid==tower.uid)[0]
 hq=b.units.filter(func(u):return u.uid==hq.uid)[0]
 b.world.technology._process_tech(b.SIM_DT)
 assert(b.player_tech.level==1 and w.maxhp==worker_base and w.hp==worker_base-20)
 assert(hq.maxhp==hq_base+400 and hq.hp==hq_initial+400 and tower.maxhp==tower_base)
 assert(b.world.technology.tech_rows_for_building(8)==[18])
 b.player_tech.catapult=1
 assert(b.world.technology.tech_rows_for_building(8).is_empty())
 assert(b.world.entity_factory._spawn_unit(38,b.player_owner,600,2200,true))
 assert(b.units.back().maxhp==200 and b.units.back().hp==200,"200-man type keeps its original strength")
 assert(b.world.entity_factory._spawn_unit(18,b.player_owner,700,2200,true))
 assert(b.units.back().maxhp==tower_base,"new towers exempt")
 assert(b.world.technology.tech_rows_for_building(0).is_empty() and b.world.technology.tech_block_reason(1)!="")
 b.scenario_sides[0].init[1]=3
 assert(b.world.technology.tech_block_reason(1)!="")
 var stable:=depot(7)
 assert(b.world.technology.tech_block_reason(1)!="")
 var workshop:=depot(9)
 assert(b.world.technology.tech_rows_for_building(0)==[1])
 stable.die_t=0
 assert(b.world.technology.tech_rows_for_building(0).is_empty())
 stable.die_t=-1
 assert(b.world.technology.tech_block_reason(1)=="")
 b.selected=[hq]
 assert(b.world.technology._start_tech(1))
 for tick in range(200):b.world.technology._process_tech(b.SIM_DT)
 assert(w.maxhp==worker_base and tower.maxhp==tower_base)
 assert(hq.hp==hq_initial+800 and hq.maxhp==hq_base+400)
 assert(workshop.hp==workshop.base_maxhp+800 and workshop.maxhp==workshop.base_maxhp+400)
 assert(b.world.technology.tech_rows_for_building(8)==[19])
 b.scenario_sides[0].init[1]=4
 assert(b.world.technology.tech_block_reason(2)!="")
 assert(b.world.entity_factory._spawn_unit(32,b.player_owner,800,2200,true))
 b.player_tech.bow=2;b.player_tech.weapon=2
 assert(b.world.technology.tech_block_reason(2)=="" and b.world.technology._start_tech(2))
 for tick in range(200):b.world.technology._process_tech(b.SIM_DT)
 assert(w.maxhp==worker_base and tower.maxhp==tower_base and b.player_tech.level==3 and b.world.technology.tech_rows_for_building(0).is_empty())
 assert(hq.hp==hq_initial+1200 and hq.maxhp==hq_base+400)
 b.world.technology._apply_tech_effects(2)
 assert(hq.hp==hq_initial+1200 and hq.maxhp==hq_base+400,"repeat completion cannot heal twice")
 var upgraded:=snapshot()
 assert(b.saver.apply_snapshot(upgraded))
 assert(b.player_tech.level==3 and b.player_tech.bow==2 and b.player_tech.weapon==2,"named tech keys survive load")
 hq=b.units.filter(func(u):return u.uid==hq.uid)[0]
 assert(hq.hp==hq_initial+1200 and hq.maxhp==hq_base+400,"restore does not replay HQ grants or clamp current HP")
 assert(b.world.entity_factory._spawn_unit(38,b.player_owner,900,2200,true) and b.units.back().maxhp==200 and b.units.back().hp==200)
 var fresh:=depot(12)
 assert(fresh.hp==fresh.base_maxhp+400 and fresh.hp==fresh.maxhp)
 var site:=depot(4,-1,true)
 assert(site.hp==0 and site.maxhp==site.base_maxhp+400)
 print("ECONOMY HQ PASS 34 chapter gates / building prerequisites / costs / 200 ticks / 75% / existing+new HP / tower exemption")
 b.free()

func limits() -> void:
 open_battle()
 var leader:Dictionary=b.world.command_groups.control_group_leader(1)
 var workers:Array=b.units.filter(func(u):return int(u.unit)==30 and int(u.owner)==b.player_owner)
 for i in range(19):
  var extra:Dictionary=leader.duplicate(true)
  extra.uid=1000+i;extra.officer.index=i
  b.units.append(extra)
 assert(b.world.production._commander_count(b.player_owner)==20)
 assert(not b.world.officer_teams._form_hero_unit(workers[0],39),"twenty commander limit")
 var cash:Dictionary=b.world.economy.player_resources()
 assert(not b.world.construction_orders._build_site_at(Vector2(600,2200),{"unit":21,"gold":0}),"scenario-only object cannot bypass menu")
 assert(b.world.economy.player_resources()==cash)
 var hq:Dictionary=b.units.filter(func(u):return int(u.owner)==b.player_owner and int(u.unit)==0)[0]
 while b.world.production._army_count(b.player_owner)<198:assert(b.world.entity_factory._spawn_unit(30,b.player_owner,500,2200,true))
 for n in [199,200]:
  assert(b.world.entity_factory._spawn_unit(30,b.player_owner,hq.ax,hq.ay))
  assert(b.world.production._army_count(b.player_owner)==n)
 assert(not b.world.entity_factory._spawn_unit(30,b.player_owner,500,2200),"spawn rejected at 200 objects")
 var queued:bool=b.world.production._queue_train(b.player_owner,hq,30)
 assert(queued,"orders stay available at the cap; the spawn is what waits for a slot")
 assert(b.world.economy.player_resources()!=cash,"accepted order pays its cost")
 assert(b.world.production._cancel_training(hq),"queued order can be cancelled")
 assert(b.world.production._queue_train(b.player_owner,hq,30))
 var charged:Dictionary=b.world.economy.player_resources().duplicate()
 b.trainings[0].t=1
 for tick in 3:b.world.production._process_trainings(b.SIM_DT)
 assert(b.trainings.size()==1 and b.world.economy.player_resources()==charged)
 var last:Dictionary=b.units.back()
 b.world.combat._kill(last)
 assert(last.die_t==0 and b.world.production._army_count(b.player_owner)==199)
 b.world.production._process_trainings(b.SIM_DT)
 assert(b.trainings.is_empty() and b.world.production._army_count(b.player_owner)==200)
 assert(b.world.economy.player_resources()==charged,"waiting for capacity must not charge twice")
 print("ECONOMY LIMIT PASS 20 commanders / 200 objects / cap rejects spawn but keeps orders")
 b.free()
