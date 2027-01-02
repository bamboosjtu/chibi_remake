extends RefCounted
## Read-only death sampling shared by simulation completion and restored views.
static func frames(unit: Dictionary) -> Array:
	var clips = unit.get("clips",{})
	var directions = clips.get("die",[]) if clips is Dictionary else []
	if not directions is Array or directions.is_empty(): return []
	var result = directions[(int(unit.get("dir",0)) & 7) % directions.size()]
	return result if result is Array else []
static func frame(unit: Dictionary, elapsed: float) -> int:
	# The HQ's eight frames are four upgrade pairs, never a death clip.
	# Buildings share the two rubble stages, including when restored mid-fade.
	if unit.get("is_building",false) and int(unit.unit) not in [16,17]:
		if elapsed >= 0.64: return -1
		return 1 if elapsed < 0.36 else 2
	var step := int(elapsed / 0.08)
	var sequence := frames(unit)
	if not sequence.is_empty(): return int(sequence[step]) if step < sequence.size() else -1
	var count := int(unit.get("count",0))
	var span := maxi(1,count / maxi(1,int(unit.get("grid",8))))
	if step >= 8: return -1
	var result := maxi(0,count-mini(8,span*maxi(1,int(unit.get("grid",8))))) + step
	return result if result < count else -1
static func alpha(unit: Dictionary, elapsed: float) -> float:
	if unit.get("is_building",false): return 1.0 - smoothstep(0.36,0.64,elapsed)
	return maxf(0.0,1.0-elapsed*0.55) if frames(unit).is_empty() else 1.0
