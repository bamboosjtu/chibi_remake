extends RefCounted
## Reuse the baked wall pixels at their own depth. Ground outside the wall slab
## stays in the terrain plane; the same aperture shader leaves the passage open.
const LATERAL_MARGIN := 12.0
const BLEND := 32.0
const APPROACH := 48.0
const GROUND_Z := -6
const TUNNEL_DEPTH := preload("res://presentation/battle/world/gate_module.gd").WALL_DEPTH
# Projected boot/hoof span towards the far and near jamb respectively.
# Multi-figure sheets put the rear rank above the anchor. Reserve both
# rows as a rigid group; never stretch a frame or move a simulation cell.
const FOOT_ROOM := {
	37:Vector2(28,16), 38:Vector2(23,10), 39:Vector2(24,12),
	40:Vector2(35,19), 41:Vector2(32,16), 42:Vector2(32,16),
	43:Vector2(35,17), 44:Vector2(35,17),
	34:Vector2(19,15), 35:Vector2(14,14), 36:Vector2(14,14),
}
var sill: Vector2
var incline: float
var span: float
var half_width: float
var passage_height: float

func _init(opening: Vector2, slope: float, height: float, width: float) -> void:
	incline = slope
	sill = opening + Vector2(width*0.5,height + width*0.5*slope)
	half_width = width*0.5
	passage_height = height
	span = half_width+LATERAL_MARGIN

## Sort in the gate's frame of reference. A diagonal sill has a single
## depth, so the crossing cannot expose a different strip of roof per x.
## Return to ordinary Y sorting beyond the jambs.
func wall_depth(x: float, y: float) -> int:
	var weight := smoothstep(span,span+BLEND,absf(x-sill.x))
	return roundi(lerpf(sill.y,y,weight))

## Move along the wall only. The signed distance from the sill is
## invariant. Ease the visual correction in and out over the approach,
## including the diagonal segment between two valid navigation cells.
func floor_anchor(anchor: Vector2, half_height: float, kind: int) -> Vector2:
	var delta := anchor - Vector2(0,half_height) - sill
	var depth := delta.x*incline-delta.y
	if depth <= -24.0 or depth >= TUNNEL_DEPTH+24.0: return anchor
	var across := delta.x*incline+delta.y
	if absf(across)>=half_width+BLEND: return anchor
	var room: Vector2 = FOOT_ROOM.get(kind,Vector2(8,8))
	var fit := minf(1.0,2.0*half_width/(room.x+room.y))
	var lane := clampf(across,room.x*fit-half_width,half_width-room.y*fit)
	if is_equal_approx(across,lane): return anchor
	var weight := 1.0-smoothstep(half_width+8.0,half_width+BLEND,absf(across))
	weight *= smoothstep(-24.0,0.0,depth)*(1.0-smoothstep(TUNNEL_DEPTH,TUNNEL_DEPTH+24.0,depth))
	return anchor + Vector2(signf(incline),0.5)*(lane-across)*weight

func mobile_depth(anchor: Vector2, half_height: float) -> Vector2i:
	var dx := anchor.x-sill.x
	if absf(dx)>=span+BLEND: return Vector2i.ZERO
	var d := anchor.y-half_height-sill.y-dx*incline
	if absf(d)>=APPROACH*2: return Vector2i.ZERO
	var lateral := 1.0-smoothstep(span,span+BLEND,absf(dx))
	var weight := lateral*(1.0-smoothstep(APPROACH,APPROACH*2,absf(d)))
	var depth := roundi(lerpf(anchor.y,sill.y+d,weight))
	# When the feet cross the front face the entire unit is in front.
	# Ground markings always lie beneath the uprights and inside returns.
	if d>0.0 and lateral==1.0: depth=maxi(depth,roundi(sill.y)+2)
	return Vector2i(depth,GROUND_Z)

func install(parent:Node2D,patch:Sprite2D,opening:Vector2,slope:float,height:float,rear:float,material:ShaderMaterial) -> void:
	var scale:float=patch.scale.x
	var width:float=patch.texture.get_width()*scale
	var first:float=patch.position.y
	var last:float=first+patch.texture.get_height()*scale
	var profile: Array=patch.get_meta("wall_profile",[])
	for x in range(0,ceili(width),2):
		var left:float=patch.position.x+x
		var right:float=minf(left+2.0,patch.position.x+width)
		var y0:float=opening.y+(left-opening.x)*slope
		var y1:float=opening.y+(right-opening.x)*slope
		var a:=maxf(first,y0+rear)
		var b:=maxf(first,y1+rear)
		var c:=minf(last,y1+height)
		var d:=minf(last,y0+height)
		# The bake records the visible cap and the sill independently for
		# each two-world-pixel strip. Its outer ground pixels are never solid.
		if x+1 < profile.size():
			if profile[x+1] <= profile[x]:continue
			var cap := first + float(profile[x])*scale
			var floor_y := first + float(profile[x+1])*scale
			a=maxf(first,cap-slope)
			b=maxf(first,cap+slope)
			c=minf(last,floor_y+slope)
			d=minf(last,floor_y-slope)
		if d<=a or c<=b:continue
		var points:=PackedVector2Array([Vector2(left,a),Vector2(right,b),Vector2(right,c),Vector2(left,d)])
		var face:=Polygon2D.new();face.name="GateWallDepth"
		face.set_meta("gate_occluder",true)
		face.texture=patch.texture;face.material=material;face.polygon=points
		var uv:=PackedVector2Array()
		for point in points:uv.append((point-patch.position)/scale)
		face.uv=uv;face.z_as_relative=false
		face.z_index=clampi(wall_depth((left+right)*0.5,(c+d)*0.5),-4096,4094)
		parent.add_child(face)
