extends Object
## command model: presentation component.
const UIState = preload("res://presentation/battle/view/battle_view_state.gd")
# Stable slots on the 3 × 3 building panel, indexed by research row.
# Unavailable actions leave their square empty until the prerequisite is met.
# Bank rows 12..17 are wood/food/iron. Both visible tiers put food first.
const RESEARCH_SLOTS := [1,2,3, 0,1,2, 0,1,2,3,4,5, 1,0,2,4,3,5, 1,2, 3,4,5]
const SHIP_SLOTS := {46:0, 48:1, 47:2, 49:6}
var _ui: UIState
var surface: Node2D
var _dep_command_actions: Object
var _dep_command_art: Object
var _dep_hud_build: Object
var _dep_hud_layout: Object
var _dep_selection_info: Object


func _init(data: UIState, node: Node2D) -> void:
	_ui = data
	surface = node

func update_panel() -> void:
	var sel: Array = _ui.host.queries.unit.selection_views()
	var kind:=panel_kind()
	if kind!="combat":_ui.art_sub=""
	if kind!="worker":_ui.build_menu=false
	_dep_hud_layout._refresh_metrics()
	_dep_selection_info._refresh_banner()
	_dep_selection_info._refresh_sel_frame()
	_dep_selection_info._refresh_troop()
	_refresh_cmd_panel()
	_refresh_hotkeys()
	if _ui.minimap != null:
		_ui.minimap.queue_redraw()
	if _ui.ornament != null:
		_ui.ornament.queue_redraw()
	_dep_selection_info._rebuild_stats_text()
	if _ui.classic_panel != null:
		_ui.classic_panel.sync_selection()

func panel_kind() -> String:
	return str(_ui.host.queries.commands.selection_description().kind)

func _refresh_cmd_panel() -> void:
	if not cmd_box_ready():
		return
	var sel: Array = _ui.host.queries.unit.selection_views()
	var specs: Array = []
	var hint: String = ""
	if _dep_command_art.placing_building():
		_apply_cmd_specs([{"text":"取消选址", "icon":_ui.command_catalog.icon(170), "icon_command":true,
			"enabled":true, "tip":"取消选址", "act":_ui.host.actions.cancel_placement}], "")
		return
	# 「选择将领」子面板：列出**尚未被占用**的武将（原版列表就是这个集合）
	if _ui.officer_pick and not sel.is_empty():
		_apply_cmd_specs(_officer_pick_specs(), "选择将领 · 指派后该武将即被占用")
		return
	# 建造清单与主命令共用格位；建筑缩略图来自已接入的高清帧。
	if _ui.build_menu and not sel.is_empty():
		_build_specs(specs)
		_apply_cmd_specs(specs, "建造：选择要盖的建筑，然后点地图上的空地")
		return
	if sel.is_empty():
		hint = "左键点兵 / 拖框选择我军\n右键地面：移动；右键敌方单位：攻击\n（选中后这里会出现行动按钮）"
	else:
		var site: Dictionary = _dep_selection_info._selected_site()
		var b: Dictionary = _dep_selection_info._selected_building()
		if not site.is_empty():
			# 工地（模式 0x13）：只显示进度与取消；生产/研究要等完工。
			var hp := float(site.get("hp", 0.0))
			var mx := maxf(1.0, float(site.get("maxhp", 1.0)))
			hint = "工地：%s  %d / %d（%d%%）\n选择带工人的武将队伍，右键工地继续施工" % [
				str(site.get("name", "?")), int(hp), int(mx), int(100.0 * hp / mx)]
			specs.append(_cancel_spec("取消建造", _dep_command_actions._act_cancel_site.bind(site)))
		elif not b.is_empty():
			var busy: bool = bool(_ui.host.queries.unit.building_work(int(b.uid)).busy)
			if busy:
				_apply_cmd_specs([_cancel_work_spec(b)], "")
				return

			_append_production_specs(specs, b)
		elif _dep_selection_info._mobile_count(sel) > 0:
			# 图标面板（原版 3×3）接管时这段文字会被 _refresh_cmd_art 隐藏；
			# 没有图集时它就是等价的可点击清单（同一批 main 命令入口）。
			if _dep_selection_info._worker_count(sel) > 0:
				specs.append({"text": "运输", "enabled": true, "tip": "点资源点：工人往返搬运（载重 200）。", "act": _dep_command_actions._act_transport})
				specs.append({"text": "建造", "enabled": _ui.host.queries.commands.can_build_selected(), "tip": "带工人的武将发起建造；工人到位后每4tick施工。", "act": _dep_command_art._open_build_menu})
				specs.append({"text": "修理", "enabled": true, "tip": "点我方单位/建筑：+16 兵力，四资源各 −16。", "act": _dep_command_actions._act_repair})
			else:
				specs.append({"text": "警戒", "enabled": true, "tip": "取消当前命令、原地待命（不再自动索敌）。", "act": _dep_command_actions._act_watch})
				specs.append({"text": "列阵", "enabled": true, "tip": "十阵法：纯队形，无攻防加成。", "act": _dep_command_actions._act_form_menu})
				specs.append({"text": "计谋", "enabled": true, "tip": "九计谋：按等级解锁，消耗谋略值。", "act": _dep_command_actions._act_hot_menu})
				specs.append({"text": "单挑", "enabled": true, "tip": "点敌方武将部队（10 格内）。", "act": _dep_command_actions._act_duel})
			specs.append({"text": "移动", "enabled": true, "tip": "点地面移动（多选按阵法偏移展开）。", "act": _dep_command_actions._act_move})
			specs.append({"text": "攻击", "enabled": true, "tip": "点敌方单位。", "act": _dep_command_actions._act_attack})
			specs.append({"text": "休息", "enabled": true, "tip": "主将原地休息恢复生命。部下受伤时，可用恢复计谋点选该单位。", "act": _dep_command_actions._act_rest})
			specs.append({"text": "解散部队", "enabled": true, "tip": "解除武将编组（无资源返还）。", "act": _dep_command_actions._act_disband})
			specs.append({"text": "上船", "enabled": true, "tip": "点自己的运输船（本关无水军则不可用）。", "act": _dep_command_actions._act_board})
		else:
			hint = "选中的对象没有可用命令"
	_apply_cmd_specs(specs, hint)

func _build_specs(specs: Array) -> void:
	var bts0: Array = _ui.host.queries.commands.build_options()
	if bts0.is_empty(): return
	specs.resize(2 * UIState.BUILD_PAGE)
	specs.fill({})
	for page in range(2):
		var next := page == 0
		var label := "下一页" if next else "上一页"
		specs[(page+1)*UIState.BUILD_PAGE-1] = {
			"text": label, "tip": label, "enabled": true,
			"icon": _ui.command_catalog.icon(123 if next else 124),
			"act": _on_cmd_page.bind(1 if next else -1)}
	for bi in range(bts0.size()):
		var bopt0: Dictionary = bts0[bi]
		var reason: String = _ui.host.queries.commands.building_block_reason(int(bopt0.unit))
		if not reason.is_empty(): continue
		var affordable: bool = _dep_selection_info._can_afford(bopt0)
		# 没有可用模型的建筑保留空槽，不移动后面的建筑。
		var slot: int = int(bopt0.get("menu_slot", bi))
		while specs.size() <= slot:
			specs.append({})
		specs[slot] = {
			"text": "建造 %s   %s" % [str(bopt0.get("name", "?")), _dep_selection_info._cost_text(bopt0)],
			"enabled": true,
			"tip": "%s · %s。选择后点击空地开始建造。%s" % [str(bopt0.name), _dep_selection_info._cost_text(bopt0), "" if affordable else "资源不足。"],
			"icon": _ui.host.remaster_art.unit_icon(int(bopt0.unit)),
			"act": _dep_command_actions._act_build.bind(bi),
		}


func _officer_pick_specs() -> Array:
	var specs: Array = []
	# 候选 = 未被占用的 + **选中部队自己持有的**（可移出再指派，原版 CTRL_GROUP_Sub）。
	# 只用 available_officers 的话，名单分完之后这里永远是"没有可用的将领"。
	var avail: Array = _ui.host.queries.unit.officer_candidates()
	if avail.is_empty():
		specs.append({
			"text": "没有可用的将领", "enabled": false,
			"tip": "名单上的武将都已被占用 —— 原版一个武将只能带一支部队。",
			"act": Callable(),
		})
	else:
		# REQ-005：不再 8 人封顶——完整名单进分页，全部可达
		for o in avail:
			specs.append({
				"text": str(o.get("name", "?")).replace(" ", ""),
				"enabled": true,
				"tip": "武力 %d · 智力 %d。带领选中的成员组建部队。" % [int(o.get("might", 0)), int(o.get("intellect", 0))],
				"act": _dep_selection_info._act_assign_officer.bind(int(o.get("index", -1))),
			})
	# 返回不再进清单——它是分页脚行的**固定按钮**（officer_pick 期间恒可见）
	return specs

func _append_production_specs(specs: Array, b: Dictionary) -> void:
	var tts: Array = _ui.host.queries.commands.train_types_for(int(b.unit))
	for i in range(tts.size()):
		var tt: Dictionary = tts[i]
		var ok: bool = _dep_selection_info._can_afford(tt)
		var name := "训练%s" % str(tt.name)
		var unit := int(tt.unit)
		var ship := SHIP_SLOTS.has(unit)
		var portrait: Texture2D = _ui.host.remaster_art.recruitment_portrait(unit)
		if ship: name = {46:"赶造快船",48:"赶造战船",47:"赶造运输船",49:"赶造连船"}[unit]
		_place_production_spec(specs, int(SHIP_SLOTS.get(unit, i)), {
			"text":name, "icon":portrait if portrait != null else _ui.host.remaster_art.unit_icon(int(tt.unit)),
			"production":true, "unit":unit, "recruitment_portrait":portrait != null,
			"capacity":int(_ui.host.queries.unit.unit_capacity(int(tt.unit))),
			"progress_label":"" if ship else "%d人" % int(_ui.host.queries.unit.unit_capacity(unit)),
			"hover":"%s  %s" % [name, _dep_selection_info._cost_text(tt)], "enabled":ok,
			"tip":"%s  %s\n快捷键 %d%s" % [name, _dep_selection_info._cost_text(tt), i + 1, "" if ok else "  资源不足"],
			"act":_dep_command_actions._act_train.bind(i),
		})
	_add_tech_specs(specs, int(b.unit))

func _place_production_spec(specs: Array, slot: int, spec: Dictionary) -> void:
	while specs.size() <= slot: specs.append({})
	spec["building_slot"] = slot
	specs[slot] = spec

func cmd_page_size() -> int:
	if _ui.build_menu and not _ui.officer_pick: return UIState.BUILD_PAGE
	if _ui.cmd_capsules.any(func(item): return item.has("building_slot")): return UIState.BUILD_PAGE
	return UIState.CMD_PAGE

func _apply_cmd_specs(specs: Array, hint: String) -> void:
	_ui.cmd_capsules = specs
	# 清单变化才回第一页：update_panel 以 10Hz 重放同一清单，不能每次把页码归零。
	# 签名 = 尺寸 + 首尾文本，足以识别列表身份变化（同名同尾的旧清单视为同一页序）。
	var sig := "%d|%d|%s|%s" % [
		cmd_page_size(), specs.size(),
		str((specs[0] as Dictionary).get("text", "")) if specs.size() > 0 else "",
		str((specs[specs.size() - 1] as Dictionary).get("text", "")) if specs.size() > 0 else ""]
	if sig != _ui.cmd_spec_sig:
		_ui.cmd_spec_sig = sig
		_ui.cmd_page = 0
	_ui.cmd_page_count = maxi(1, ceili(float(specs.size()) / float(cmd_page_size())))
	_ui.cmd_page = mini(_ui.cmd_page, _ui.cmd_page_count - 1)
	_apply_cmd_page()
	# 分页按钮：清单超出当前面板容量才出现；两端在首页/末页禁用（几何永远在场，可见性才稳定）
	var paging: bool = _ui.cmd_page_count > 1 and not (_ui.build_menu and not _ui.officer_pick)
	_ui.cmd_prev.visible = paging and _ui.cmd_prev != null
	_ui.cmd_next.visible = paging and _ui.cmd_next != null
	_ui.cmd_page_label.visible = paging and _ui.cmd_page_label != null and not _ui._topbar_original
	if paging and _ui.cmd_prev != null:
		_ui.cmd_prev.disabled = _ui.cmd_page == 0
		_ui.cmd_next.disabled = _ui.cmd_page == _ui.cmd_page_count - 1
		_ui.cmd_page_label.text = "%d/%d" % [_ui.cmd_page + 1, _ui.cmd_page_count]
	_ui.back_button.visible = _ui.officer_pick
	_ui.cmd_hint.visible = specs.is_empty()
	if specs.is_empty():
		_ui.cmd_hint.text = hint
	_ui.cmd_title.text = "命令" if not specs.is_empty() else "提示"
	_dep_command_art._refresh_cmd_art()

func _cancel_spec(title: String, action: Callable) -> Dictionary:
	return {"text":title, "icon":_ui.command_catalog.icon(170), "icon_command":true,
		"enabled":true, "tip":title + "，返还已付费用的75%", "act":action}

func _cancel_work_spec(building: Dictionary) -> Dictionary:
	if not _ui.host.queries.unit.building_work(int(building.uid)).training.is_empty():
		return _cancel_spec("取消生产", _dep_command_actions._act_cancel_train.bind(building))
	return _cancel_spec("取消出售" if int(building.unit) == 23 else "取消研究", _dep_command_actions._act_cancel_research)

func _apply_cmd_page() -> void:
	if _ui.cmd_buttons.is_empty():
		return
	var page_size := cmd_page_size()
	var start := _ui.cmd_page * page_size
	var end := mini(start + page_size, _ui.cmd_capsules.size())
	for i in range(_ui.cmd_buttons.size()):
		var btn: Button = _ui.cmd_buttons[i]
		var idx: int = start + i
		if idx >= end or (_ui.cmd_capsules[idx] as Dictionary).is_empty():
			btn.visible = false
			_ui.cmd_actions[i] = Callable()
			_ui.cmd_view[i] = false
			continue
		var sp: Dictionary = _ui.cmd_capsules[idx]
		btn.text = str(sp.text)
		btn.icon = sp.get("icon", null)
		btn.expand_icon = true
		_ui.command_catalog.decorate_sale(btn, bool(sp.get("sale", false)))
		var icon_width := _place_cmd_button(btn, sp, i)
		if btn.get_theme_constant("icon_max_width") != icon_width:
			btn.add_theme_constant_override("icon_max_width", icon_width)
		btn.disabled = not bool(sp.enabled)
		btn.set_meta("build_hint", str(sp.get("hover", sp.tip if _ui.build_menu or bool(sp.get("icon_command", false)) else "")))
		btn.tooltip_text = "" if _ui.build_menu or bool(sp.get("icon_command", false)) else str(sp.tip)
		btn.visible = true
		_ui.cmd_actions[i] = sp.act if bool(sp.enabled) else Callable()
		_ui.cmd_view[i] = true

func _place_cmd_button(btn: Button, sp: Dictionary, i: int) -> int:
	var icon_width := int(28 * _ui.ui_scale)
	var production := bool(sp.get("production", false))
	var icon_command := bool(sp.get("icon_command", false))
	var progress_badge := btn.get_node_or_null("ProductionProgress") as Label
	if progress_badge != null: progress_badge.hide()
	# The icon atlas is optional art: without it `art_buttons` stays empty and the
	# text layout below is the documented fallback. Never index the slots blindly.
	if _ui.build_menu and not _ui.officer_pick:
		var rect := _build_slot_rect(i)
		if not _ui._topbar_original and i < _ui.art_buttons.size():
			rect = _ui.art_buttons[i].btn.get_global_rect()
		_dep_hud_layout._place_left(btn, rect.position.x, rect.position.y, rect.size.x, rect.size.y)
		if btn.icon != null: btn.text = ""
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return maxi(1, int(rect.size.x))
	if (production or icon_command) and i < _ui.art_buttons.size():
		var slot: Rect2 = _ui.hud_metrics.command_slot(i) if _ui._topbar_original else _ui.art_buttons[i].btn.get_global_rect()
		_dep_hud_layout._place_left(btn,slot.position.x,slot.position.y,slot.size.x,slot.size.y)
		btn.text = ""
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon_width = int(slot.size.x - (0 if sp.has("building_slot") else 4 * _ui.ui_scale))
		if sp.has("building_slot"):
			btn.add_theme_color_override("icon_disabled_color", Color(0.55, 0.55, 0.55))
		else:
			btn.remove_theme_color_override("icon_disabled_color")
		if icon_command and str(sp.get("badge", "")) != "":
			if progress_badge == null:
				progress_badge = _dep_hud_build._mk_label(btn, 9, _ui.c_gold, HORIZONTAL_ALIGNMENT_CENTER)
				progress_badge.name = "ProductionProgress"
			progress_badge.remove_theme_stylebox_override("normal")
			progress_badge.text = str(sp.badge)
			progress_badge.position = Vector2(0, slot.size.y - 12 * _ui.ui_scale)
			progress_badge.size = Vector2(slot.size.x, 12 * _ui.ui_scale)
			if progress_badge.get_theme_font_size("font_size") != maxi(8, int(9 * _ui.ui_scale)):
				progress_badge.add_theme_font_size_override("font_size", maxi(8, int(9 * _ui.ui_scale)))
			progress_badge.show()
		if production and str(sp.get("progress_label", "")) != "":
			if progress_badge == null:
				progress_badge = _dep_hud_build._mk_label(btn, 9, _ui.c_gold, HORIZONTAL_ALIGNMENT_CENTER)
				progress_badge.name = "ProductionProgress"
			progress_badge.text = str(sp.get("progress_label", ""))
			progress_badge.position = Vector2(0, slot.size.y - 12 * _ui.ui_scale)
			progress_badge.size = Vector2(slot.size.x, 12 * _ui.ui_scale)
			if progress_badge.get_theme_font_size("font_size") != maxi(8, int(9 * _ui.ui_scale)):
				progress_badge.add_theme_font_size_override("font_size", maxi(8, int(9 * _ui.ui_scale)))
			_ui.command_catalog.capacity_label(progress_badge, int(sp.capacity), _ui.ui_scale)
		return icon_width
	var vp := surface.get_viewport_rect().size
	var s := _ui.ui_scale
	if _ui._topbar_original:
		var text_slot: Rect2 = _ui.hud_metrics.command_text_slot(i,s)
		_dep_hud_layout._place_left(btn,text_slot.position.x,text_slot.position.y,text_slot.size.x,text_slot.size.y)
	else:
		_dep_hud_layout._place_left(btn,vp.x - 138*s + (i % 2) * 67 * s,vp.y - 153.5*s + (i / 2)*28*s,65*s,26*s)
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return icon_width

func _build_slot_rect(slot: int) -> Rect2:
	if _ui._topbar_original:return _ui.hud_metrics.command_slot(slot)
	# Keep all nine hit targets above the pager, including in a short window.
	var s := _ui.ui_scale
	var gap := 2.0 * s
	var vp := surface.get_viewport_rect().size
	var width := 132.0 * s
	var footer_y := _ui.back_button.position.y
	var top := maxf(0.0, footer_y - 132.0 * s)
	var cell := clampf((footer_y - top - 3.0 * gap) / 3.0, 8.0 * s, (width - 2.0 * gap) / 3.0)
	var grid := 3.0 * cell + 2.0 * gap
	var origin := Vector2(vp.x - 138.0 * s + (width - grid) * 0.5, footer_y - gap - grid)
	return Rect2(origin + Vector2(slot % 3, floori(float(slot) / 3.0)) * (cell + gap), Vector2(cell, cell))

func _on_cmd_page(dir: int) -> bool:
	if _ui.cmd_buttons.is_empty() or _ui.cmd_page_count <= 1:
		return false
	var np := _ui.cmd_page + dir
	if np < 0 or np >= _ui.cmd_page_count:
		return false
	_ui.cmd_page = np
	_apply_cmd_page()
	_ui.cmd_prev.disabled = _ui.cmd_page == 0
	_ui.cmd_next.disabled = _ui.cmd_page == _ui.cmd_page_count - 1
	if _ui.cmd_page_label != null and not _ui._topbar_original:
		_ui.cmd_page_label.text = "%d/%d" % [_ui.cmd_page + 1, _ui.cmd_page_count]
	return true

func cmd_box_ready() -> bool:
	return _ui.cmd_hint != null and _ui.cmd_buttons.size() > 0

func _refresh_hotkeys() -> void:
	var groups: Array=_ui.host.queries.commands.control_group_summaries()
	var b: Dictionary = _dep_selection_info._selected_building()
	var tts: Array = _ui.host.queries.commands.train_types_for(int(b.unit)) if not b.is_empty() else []
	for i in range(_ui.hot_buttons.size()):
		var e: Dictionary = _ui.hot_buttons[i]
		var btn: Button = e.btn
		var pip: ColorRect = e.pip
		var act: Callable = Callable()
		var tip: String = ""
		var usable: bool = false
		# 编队优先：原版左缘 1..10 就是编队热键（main 已实现 Ctrl+数字 编入 / 数字 呼出）。
		# **组为空时才回退到生产热键** —— 与 main 的按键回退规则完全一致，
		# 否则同一个数字键在 HUD 上和键盘上会有两种含义。
		var gsz: int = int(groups[i].count)
		var working_site: String=str(groups[i].workSiteName)
		var work_badge: Label = e.work_badge
		work_badge.visible = not working_site.is_empty()
		work_badge.position = Vector2(14, 12) * _ui.ui_scale
		if work_badge.get_theme_font_size("font_size") != maxi(8, int(7 * _ui.ui_scale)):
			work_badge.add_theme_font_size_override("font_size", maxi(8, int(7 * _ui.ui_scale)))
		# 选中建筑且该格有生产项时，1/2 优先生产；无建筑时才让编队占位。
		if gsz > 0 and (not working_site.is_empty() or b.is_empty() or i >= tts.size()):
			act = _dep_command_actions._act_group.bind(i + 1)
			usable = true
			tip = "呼出编队 %d（%d 个单位）· Ctrl+%d 把当前选择编入" % [i + 1, gsz, i + 1]
			if not working_site.is_empty(): tip += "\n正在建造%s（队伍在建筑内）" % working_site
		elif i < tts.size():
			var tt: Dictionary = tts[i]
			if b.is_empty():
				tip = "先选中我方建筑才能生产（同按键 %d）" % (i + 1)
			else:
				act = _dep_command_actions._act_train.bind(i)
				var busy: bool = bool(_ui.host.queries.unit.building_work(int(b.uid)).busy)
				usable = _dep_selection_info._can_afford(tt) and not busy
				tip = "生产 %s（%s）%s" % [str(tt.name), _dep_selection_info._cost_text(tt), " —— 建筑工作中" if busy else ("" if usable else " —— 资源不足")]
		else:
			tip = "编队 %d 为空 —— 选中部队后按 Ctrl+%d 编入" % [i + 1, i + 1]
		_ui.hot_actions[i] = act
		btn.disabled = not (act.is_valid() and usable)
		btn.tooltip_text = tip
		var sb: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null:
			if _ui._topbar_original:
				# 原版素材模式：可用=红底 #F30000，不可用=灰底 #828282（真机取色）
				sb.bg_color = Color(0.952, 0.0, 0.0) if (act.is_valid() and usable) else Color(0.51, 0.51, 0.51)
				sb.border_color = Color(0.62, 0.62, 0.62)
			elif act.is_valid() and usable:
				sb.bg_color = _ui.c_red            # 可用 = 红底（原版选中态就是红底）
			elif act.is_valid():
				sb.bg_color = Color(0.30, 0.14, 0.12)
			else:
				sb.bg_color = _ui.c_btn
		pip.color = _ui.c_ok if (act.is_valid() and usable) else _ui.c_no
		if _ui._topbar_original:
			pip.visible = false

func _add_tech_specs(specs: Array, bid: int) -> void:
	var ids: Array = _ui.host.queries.commands.tech_rows_for_building(bid)
	for id_v in ids:
		var idx := int(id_v)
		var row: Dictionary = _ui.host.queries.commands.tech_row(idx)
		var sell: bool = bool(_ui.host.queries.commands.tech_is_sell(idx))
		var next: bool = bool(_ui.host.queries.commands.tech_is_next(idx))
		var unlocked: bool = bool(_ui.host.queries.commands.tech_unlocked(idx))
		var cost: Dictionary = _ui.host.queries.commands.tech_cost(idx)
		var affordable: bool = _dep_selection_info._can_afford(cost)
		var busy: bool = not _dep_selection_info._selected_building().is_empty() and bool(_ui.host.queries.unit.building_work(int(_dep_selection_info._selected_building().uid)).busy)
		var ok: bool = next and unlocked and affordable and not busy
		var tip: String = "%s。%s" % [str(_ui.host.queries.commands.tech_effect_desc(idx)), str(_ui.host.queries.commands.tech_tip(idx))]
		if not unlocked or not next:
			tip += " —— " + str(_ui.host.queries.commands.tech_block_reason(idx))
		elif busy:
			tip += " —— 该建筑正在工作（完成或取消后才能再开始）"
		elif not affordable:
			tip += " —— 资源不足"
		var verb := "出售" if sell else "研究"
		var icon: Texture2D = _ui.command_catalog.work_icon(row) if sell else _ui.host.remaster_art.technology_icon(idx, bid)
		_place_production_spec(specs, RESEARCH_SLOTS[idx], {
			"text": str(row.get("name", "?")),
			"tech": idx,
			"icon": icon,
			"icon_command": icon != null,
			"sale": sell,
			"badge": ("5000" if idx >= 15 else "1000") if sell else "",
			"enabled": ok,
			"hover": "%s  %s%s" % [str(row.get("name","")), str(_ui.host.queries.commands.tech_cost_text(idx)), "" if ok else "  资源不足"],
			"tip": "%s %s\n费用 %s%s" % [verb, tip, str(_ui.host.queries.commands.tech_cost_text(idx)), "" if ok else "\n（当前不可用）"],
			"act": _dep_command_actions._act_research.bind(idx),
		})

func bind_dependencies(components: Object) -> void:
	_dep_command_actions = components.command_actions
	_dep_command_art = components.command_art
	_dep_hud_build = components.hud_build
	_dep_hud_layout = components.hud_layout
	_dep_selection_info = components.selection_info
