extends RefCounted
## Reuse the baked wall pixels at their own depth. Ground outside the wall slab
## stays in the terrain plane; the same aperture shader leaves the passage open.
static func install(parent:Node2D,patch:Sprite2D,opening:Vector2,slope:float,height:float,rear:float,material:ShaderMaterial) -> void:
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
		face.z_index=clampi(roundi((c+d)*0.5),-4096,4094)
		parent.add_child(face)
