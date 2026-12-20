extends RefCounted
## Construction orders and progress.

static func clear_plan(unit: Dictionary) -> void:
	unit.erase("planned_build")
	unit.erase("build_leader")

static func set_site_follow_uid(unit: Dictionary, value: Variant) -> void:
	unit.site_follow_uid = value

static func set_build_target(unit: Dictionary, value: Variant) -> void:
	unit.build_target = value

static func set_build_t(unit: Dictionary, value: Variant) -> void:
	unit.build_t = value
