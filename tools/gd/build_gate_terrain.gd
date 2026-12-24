extends "bake_full_terrain.gd"
## Gate and corner patches use the full-map tile preparation, ground phase
## and authored geometry masks. --output= must point to a staging directory.
const ASSET_ROOT := "res://art/full/gate_terrain/"
const WALL := 0xf620
const EMPTY := 65535
var _tiles: Dictionary
var _ground: Dictionary
var _heights: Array
var _coverage_bake := preload("wall_coverage.gd").new()

func _bake_maps(index: Dictionary,_catalog: Dictionary,scale: int,tiles: Dictionary,flats: Dictionary,_coverage: Dictionary) -> void:
	assert(scale==4)
	_tiles=tiles
	_ground=flats
	_heights=index.grounds
	var manifest := {"schemaVersion":3,"source":"Shared HD ground, wall and road surfaces","maps":{},"corners":{},"wallDepth":{}}
	var count := 0
	var turns := 0
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bake-map="):only=arg.substr(11)
	for map_id in index.maps:
		if not only.is_empty() and str(map_id)!=only:continue
		var level := _json("res://data/%s.json" % map_id)
		var gates: Array = level.objects.filter(func(u):return int(u.unit) in [16,17])
		var map := _json(SOURCE+str(map_id)+".json")
		_trim_wall_corners(map)
		_coverage_bake.reset()
		var wall_layer: Array = map.layers[1].duplicate(true)
		var by_cell := {}
		for gate in gates:by_cell[Vector2i(int(gate.A),int(gate.B))]=int(gate.unit)
		var patches := []
		var corners := []
		for group in ([] if gates.is_empty() else _platforms(map)):
			var point: Vector2i=group.keys()[0]
			var kind := 0
			for cell in group:
				if by_cell.has(cell):
					assert(kind==0,"Platform contains two gates")
					kind=by_cell[cell]
					point=cell
			var changes := _straight_connections(map,point,kind,group) if kind else _corner(map,group)
			for p in changes:wall_layer[p.x][p.y]=changes[p]
			if kind:
				patches.append(_patch(map_id,map,point,kind,group,changes,-2))
			elif not changes.is_empty():
				corners.append(_patch(map_id,map,point,0,group,changes,corners.size()))
		assert(patches.size()==gates.size(),str(map_id))
		count+=patches.size()
		turns+=corners.size()
		if not patches.is_empty():manifest.maps[map_id]=patches
		if not corners.is_empty():manifest.corners[map_id]=corners
		var has_walls := false
		for a in range(int(map.rows)):
			for b in range(int(map.cols)):
				var v := int(wall_layer[a][b])
				var ground := (v>>8)&15
				if ground!=6 and ground!=12:continue
				has_walls=true
				var cell := Vector2i(a,b)
				_coverage_bake.add_tile(v,_tile(v,cell),_position(cell,ground)/4)
		if not has_walls:
			assert(patches.is_empty())
			continue
		var depth_file := str(map_id)+"-depth.json"
		_coverage_bake.write(OUTPUT+depth_file)
		manifest.wallDepth[map_id]=ASSET_ROOT+depth_file
		print("WALL BAKE ",map_id," gates=",patches.size()," corners=",corners.size())
	var file := FileAccess.open(OUTPUT+"manifest.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest,"  ")+"\n")
	file.close()
	assert(not only.is_empty() or count==67)
	print("GATE TERRAIN PASS ",count," gates / ",turns," corner joins")
	quit()

func _platforms(map: Dictionary) -> Array:
	var pending := {}
	for layer in map.layers:
		for a in range(int(map.rows)):
			for b in range(int(map.cols)):
				var v:=int(layer[a][b])
				if ((v>>8)&15)==9:pending[Vector2i(a,b)]=v
	var groups := []
	while not pending.is_empty():
		var frontier := [pending.keys()[0]]
		var group := {}
		while not frontier.is_empty():
			var cell: Vector2i=frontier.pop_back()
			if not pending.has(cell):continue
			group[cell]=pending[cell]
			pending.erase(cell)
			for x in range(-1,2):
				for y in range(-1,2):
					var neighbor:=cell+Vector2i(x,y)
					if pending.has(neighbor):frontier.append(neighbor)
		groups.append(group)
	return groups

func _diamond(p: Vector2i) -> Vector2i:
	var v: int = (p.y>>1)-p.x
	return Vector2i(p.y-v,v)

func _cell(u: int,v: int) -> Vector2i:
	return Vector2i(((u+v)>>1)-v,u+v)

func _brick(map: Dictionary,u: int,v: int) -> bool:
	var p:=_cell(u,v)
	return p.x>=0 and p.y>=0 and p.x<map.rows and p.y<map.cols and ((int(map.layers[1][p.x][p.y])>>8)&15)==6

## Only regular corner platforms bounded by two actual two-tile walls qualify.
## A stair, end cap, pier or a break at the map edge must retain its geometry.
func _corner(map: Dictionary,group: Dictionary) -> Dictionary:
	if group.size()<16 or group.size()>18:return {}
	var lo:=Vector2i(10000,10000)
	var hi:=-lo
	for p in group:
		lo=lo.min(_diamond(p))
		hi=hi.max(_diamond(p))
	if maxi(hi.x-lo.x,hi.y-lo.y)>4:return {}
	var us: Array[int]=[]
	var vs: Array[int]=[]
	var from_left:=false
	var from_top:=false
	for u in range(lo.x,hi.x+1):
		if _brick(map,u,lo.y-1) and _brick(map,u,lo.y-2):
			us.append(u);from_top=true
		if _brick(map,u,hi.y+1) and _brick(map,u,hi.y+2):us.append(u)
	for v in range(lo.y,hi.y+1):
		if _brick(map,lo.x-1,v) and _brick(map,lo.x-2,v):
			vs.append(v);from_left=true
		if _brick(map,hi.x+1,v) and _brick(map,hi.x+2,v):vs.append(v)
	if us.size()!=2 or vs.size()!=2 or us[1]!=us[0]+1 or vs[1]!=vs[0]+1:return {}
	var changes:={}
	for p in group:
		var q:=_diamond(p)
		var along_u:bool=vs.has(q.y) and (q.x<=us[1] if from_left else q.x>=us[0])
		var along_v:bool=us.has(q.x) and (q.y<=vs[1] if from_top else q.y>=vs[0])
		if ((int(map.layers[1][p.x][p.y])>>8)&15)!=6:return {}
		changes[p]=WALL if along_u or along_v else EMPTY
	return changes

func _position(cell: Vector2i,ground: int) -> Vector2i:
	return Vector2i(44*cell.x+22*(cell.y&1),11*cell.y-(int(_heights[ground].H)-22))*4

func _tile(value: int,cell: Vector2i) -> Image:
	var key:="%d/%d/%d"%[(value>>8)&15,(value>>4)&15,value&15]
	if _ground.has(key):return _ground[key][(cell.y%8)*4+cell.x%4]
	return _tiles.get(key)

func _patch(map_id: String,map: Dictionary,gate: Vector2i,kind: int,component: Dictionary,changes: Dictionary,owner: int) -> Dictionary:
	var area:=Rect2i(_position(gate,9),Vector2i(176,200))
	for cell in component:area=area.merge(Rect2i(_position(cell,9),Vector2i(176,200)))
	for cell in changes:area=area.merge(Rect2i(_position(cell,6),Vector2i(176,308)))
	if kind:area=area.grow_individual(88,176,88,88)
	var canvas:=Image.create(area.size.x,area.size.y,false,Image.FORMAT_RGBA8)
	var road:=Image.create(area.size.x,area.size.y,false,Image.FORMAT_RGBA8)
	var wall:=Image.create(area.size.x,area.size.y,false,Image.FORMAT_RGBA8)
	var mask:=Image.create(area.size.x,area.size.y,false,Image.FORMAT_RGBA8)
	var bounds:=Rect2i(Vector2i.ZERO,area.size)
	for k in map.layers.size():
		for b in range(maxi(0,gate.y-30),mini(int(map.cols),gate.y+31)):
			for a in range(maxi(0,gate.x-10),mini(int(map.rows),gate.x+11)):
				var point:=Vector2i(a,b)
				var initial:=int(map.layers[k][a][b])
				var value:=initial
				if k==1 and changes.has(point):
					value=changes[point]
					if initial!=EMPTY:
						var original:=_tile(initial,point)
						mask.blend_rect(original,Rect2i(Vector2i.ZERO,original.get_size()),_position(point,6)-area.position)
				if value==EMPTY:continue
				var ground:=(value>>8)&15
				var image:=_tile(value,point)
				if image==null:continue
				var where:=_position(point,ground)-area.position
				if not Rect2i(where,image.get_size()).intersects(bounds):continue
				var src:=Rect2i(Vector2i.ZERO,image.get_size())
				if ground==9 and component.has(point):
					mask.blend_rect(image,src,where)
					continue
				canvas.blend_rect(image,src,where)
				if ground==6:
					wall.blend_rect(image,src,where)
					if kind or changes.has(point):mask.blend_rect(image,src,where)
				elif ground!=9:road.blend_rect(image,src,where)
	var final:=Image.create(area.size.x,area.size.y,false,Image.FORMAT_RGBA8)
	final.blit_rect_mask(canvas,mask,bounds,Vector2i.ZERO)
	_coverage_bake.add_surface(mask,area.position/4,owner)
	var name:="%s-%d-%d"%[map_id,gate.x,gate.y]
	if not kind:name="corner-"+name
	assert(final.save_png(OUTPUT+name+".png")==OK)
	var entry:={"cell":[gate.x,gate.y],"texture":ASSET_ROOT+name+".png","position":[area.position.x/4.0,area.position.y/4.0],"scale":4,"platformTiles":component.size(),"connectorTiles":changes.size()}
	if not kind:return entry
	# The road only shows through the aperture; omit off-screen texels.
	var floor_area:=Rect2i(_position(gate,6)-area.position-Vector2i(176,88),Vector2i(528,572)).intersection(bounds)
	var floor_image:=road.get_region(floor_area)
	assert(floor_image.save_png(OUTPUT+name+"-road.png")==OK)
	entry["roadPosition"]=[(area.position.x+floor_area.position.x)/4.0,(area.position.y+floor_area.position.y)/4.0]
	entry["roadTexture"]=ASSET_ROOT+name+"-road.png"
	_add_profile(entry,gate,kind,area,wall)
	return entry

func _add_profile(entry: Dictionary,gate: Vector2i,kind: int,area: Rect2i,wall: Image) -> void:
	var architecture = preload("res://presentation/battle/world/gate_module.gd")
	var anchor:=Vector2(44*gate.x+22*(gate.y&1)+22,11*gate.y+22)
	var top:Vector2=anchor-Vector2(44,88)+architecture.base_origin(kind)+Vector2(architecture.LEGACY_WIDTH*0.5,architecture.LEGACY_WIDTH*0.5*architecture.slope(kind))
	var footing:float=top.y+architecture.HEIGHT+architecture.FOOT_DEPTH
	var wall_floor:float=-INF
	var rim:=[]
	# Each depth strip carries its own top and bottom. Never cover road or sky.
	for x in range(0,wall.get_width(),8):
		var xx:=mini(x+4,wall.get_width()-1)
		var y0:=0
		var y1:=wall.get_height()-1
		while y0<=y1 and wall.get_pixel(xx,y0).a<0.5:y0+=1
		while y1>=y0 and wall.get_pixel(xx,y1).a<0.5:y1-=1
		rim.append_array([y0,y1+1] if y1>=y0 else [0,0])
	for x in range(maxi(0,roundi((top.x-22)*4)-area.position.x),mini(area.size.x,roundi((top.x+22)*4)-area.position.x)):
		for y in range(area.size.y-1,-1,-1):
			if wall.get_pixel(x,y).a>0.5:
				var wx:=(x+area.position.x)/4.0
				wall_floor=maxf(wall_floor,(y+area.position.y)/4.0-architecture.slope(kind)*(wx-top.x))
				break
	assert(wall_floor!=-INF)
	entry["foundationDrop"]=clampf(roundf(wall_floor-footing),-44,44)
	entry["wallProfile"]=rim

func _straight_connections(map: Dictionary, gate: Vector2i, unit_id: int, component: Dictionary) -> Dictionary:
	var sign_b := 1 if unit_id == 16 else -1
	var constants := []
	var layer: Array = map.layers[1]
	for offset in [-8,-7,-6,6,7,8]:
		var b: int = gate.y+int(offset)
		if b < 0 or b >= int(map.cols): continue
		var expected := gate.x+int(roundf(sign_b*offset*0.5))
		var best := INF
		var intercept := 0
		for a in range(maxi(0,expected-3),mini(int(map.rows)-1,expected+4)):
			if (int(layer[a][b])&4095) != 0x620 or (int(layer[a+1][b])&4095) != 0x620: continue
			if absf(a-expected) >= best: continue
			best = absf(a-expected)
			intercept = 2*a-sign_b*b+(b&1)
		if best != INF: constants.append(intercept)
	if constants.is_empty(): return {}
	constants.sort()
	var intercept: int = constants[constants.size()/2]
	var first := gate.y
	var last := gate.y
	for cell in component:
		first = mini(first,cell.y); last = maxi(last,cell.y)
	var result := {}
	for b in range(first,last+1):
		var a0 := int(floorf((sign_b*b+intercept)/2.0))
		for a in range(maxi(0,a0-1),mini(int(map.rows),a0+3)):
			var value := int(layer[a][b])
			var ground := (value>>8)&15
			if value != 65535 and ground != 6: continue
			var wanted := 0xf620 if a in [a0,a0+1] else 65535
			if value != wanted: result[Vector2i(a,b)] = wanted
	return result
