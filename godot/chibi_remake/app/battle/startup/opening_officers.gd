extends RefCounted
## Each world owns its mutable officer progression, copied once at creation.
static func pool(sides: Array) -> Array:
	var data := preload("res://simulation/definitions/rule_catalog.gd").get_catalog("officers.json")
	var result: Array=[[],[],[],[]]
	for block in data.blocks:
		var officers: Array = block.officers.duplicate(true)
		result[int(block.faction)-1] = officers
	apply_ranks(result, sides)
	return result

## Positive BATTLE.EXP ranks replace the level but preserve earned XP.
## Zero ranks use the officer's existing level, including after a retry.
static func apply_ranks(blocks: Array, sides: Array) -> void:
	var by_id := {}
	for officers in blocks:
		for officer in officers: by_id[int(officer.index)+1]=officer
	for side in sides:
		var roster: Array = side.get("roster", [])
		var ranks: Array = side.get("ranks", [])
		for i in range(mini(roster.size(), ranks.size())):
			var id := int(roster[i])
			if not by_id.has(id): continue
			# 0042BCF0–0042BD2D applies the Wu default only inside the
			# zero-rank roster branch. C16/C17's extra Chen Wu stays at 0.
			if int(ranks[i]) > 0:
				by_id[id].level = clampi(int(ranks[i]) - 1, 0, 9)
			elif id <= 33 and int(by_id[id].level) == 0:
				by_id[id].level = 5
