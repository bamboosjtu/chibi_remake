extends Object
## command art: presentation component.
const UIState = preload("res://presentation/battle/view/battle_view_state.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
var _ui: UIState
var surface: Node2D
var _dep_command_actions: Object
var _dep_command_model: Object
var _dep_hud_build: Object
var _dep_selection_info: Object
const Textures = preload("res://presentation/battle/resources/runtime_textures.gd")

const CMD_HOT_NAMES = preload("res://simulation/definitions/battle_config.gd").JIMOU_NAMES

const CMD_FORM_NAMES = preload("res://simulation/definitions/battle_config.gd").FORM_NAMES

var _refresh_selection: Dictionary={}
var _refreshing := false
var _refresh_jimou: Array=[]
var _refresh_formations: Array=[]

func _init(data: UIState, node: Node2D) -> void:
	_ui = data
	surface = node

func _build_cmd_art() -> void:
	if _ui.art_panel != null:
		return
	_ui.art_atlas = Textures.load_texture("res://art/full/ui/cmd-icons-redraw-v3.png")
	if _ui.art_atlas == null:
		return
	# Ungrouping a worker switches to these two larger textures immediately.
	# Load them with the command panel so the first switch reuses GPU resources.
	_ui.command_catalog.icon(167)
	_ui.command_catalog.icon(168)
	_ui.art_panel = Control.new()
	_ui.art_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.ui_layer.add_child(_ui.art_panel)
	# 主组：3×3 固定格位（内容由 _apply_panel_type 按分型填）
	for i in range(9):
		_add_art_button(0, "", "", _on_panel_slot.bind(i))
	# 计谋子菜单（sub="hot"）9 项
	for i in range(CMD_HOT_NAMES.size()):
		_add_art_button(i, CMD_HOT_NAMES[i], "hot", _on_art_hot.bind(i))
	# 阵型子菜单（sub="form"）10 项
	for i in range(CMD_FORM_NAMES.size()):
		_add_art_button(9 + i, CMD_FORM_NAMES[i], "form", _on_art_form.bind(i))
	# Legacy handle/index stays hidden; ability menus dismiss on world clicks.
	_add_art_button(0, "返回", "back", _close_art_sub)
	_ui.art_back = _ui.art_buttons.back().btn
	_ui.art_back.texture = null
	var back_bg := ColorRect.new()
	back_bg.color = Color("28190f")
	back_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.art_back.add_child(back_bg)
	var back_label = _dep_hud_build._mk_label(_ui.art_back, 14, _ui.c_gold, HORIZONTAL_ALIGNMENT_CENTER)
	back_label.text = "返回"
	back_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for page in ["form_next", "form_prev"]:
		_add_art_button(0, "下一页" if page == "form_next" else "上一页", page, _formation_page.bind(page == "form_next"))
		_ui.art_buttons.back().btn.texture = _ui.command_catalog.icon(123 if page == "form_next" else 124)
		_ui.art_buttons.back().btn.set_meta("source_frame", 123 if page == "form_next" else 124)
	# 组建入口：原版由"组建/生产"对话框（16140 → 0x11210）承担，
	# 本工程把它作为图标面板旁的小按钮保留（否则工人无法组建部队）。
	_ui.worker_button = _dep_hud_build._mk_button(_ui.ui_layer, 12)
	_ui.worker_button.text = ""
	_ui.worker_button.tooltip_text = "组建"
	_ui.worker_button.text = "组建"
	_ui.worker_button.icon = null
	_ui.worker_button.expand_icon = true
	_ui.worker_button.pressed.connect(_dep_selection_info._act_open_officer_pick)
	_ui.join_button = _dep_hud_build._mk_button(_ui.ui_layer,12)
	_ui.join_button.text="加入"
	_ui.join_button.pressed.connect(func():_ui.host.actions.begin_target("join"))
	# 悬停提示
	_ui.art_tip = Label.new()
	_ui.art_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.art_tip.visible = false
	_ui.art_tip.add_theme_color_override("font_color", Color(1.0, 0.93, 0.62))
	_ui.art_tip.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_ui.art_tip.add_theme_constant_override("shadow_offset_x", 1)
	_ui.art_tip.add_theme_constant_override("shadow_offset_y", 1)
	_ui.art_panel.add_child(_ui.art_tip)

func _command_icon(cell: int) -> Texture2D:
	var frame := cell+98 if cell<9 else (cell+104 if cell<19 else cell+135)
	return _ui.command_catalog.icon(frame)

func _set_art_state(index: int, state: int) -> void:
	if index<0 or index>=_ui.art_buttons.size(): return
	var entry: Dictionary=_ui.art_buttons[index]
	var button: TextureRect=entry.btn
	if bool(button.get_meta("cmd_disabled",false)): return
	var frame := int(button.get_meta("source_frame",0))
	var visual_key:=Vector2i(frame,state)
	if button.get_meta("visual_key",Vector2i(-1,-1))==visual_key:return
	button.set_meta("visual_key",visual_key)
	if frame>0:button.texture=_ui.command_catalog.icon(frame,state)
	button.modulate=[Color.WHITE,Color(0.68,0.68,0.68),Color(1.18,1.12,1.04)][clampi(state,0,2)]
	button.set_meta("visual_state",state)

func _add_art_button(cell: int, name: String, sub: String, act: Callable) -> void:
	var tr := TextureRect.new()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.texture = _command_icon(cell)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_meta("cmd_name", name)
	tr.set_meta("source_frame",cell+98 if cell<9 else (cell+104 if cell<19 else cell+135))
	_ui.art_panel.add_child(tr)
	var control := Button.new()
	control.flat = true
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.add_child(control)
	control.button_down.connect(func(): control.set_meta("activation_cancelled", false))
	control.mouse_exited.connect(func():
		if control.is_pressed(): control.set_meta("activation_cancelled", true))
	control.pressed.connect(func():
		if not bool(control.get_meta("activation_cancelled", false)) and not bool(tr.get_meta("cmd_disabled", false)):
			if _ui.host.sfx != null: _ui.host.sfx.play("click.wav")
			act.call())
	_ui.art_buttons.append({"btn": tr, "control": control, "sub": sub, "idx": _ui.art_buttons.size()})
	_ui.art_actions.append(act)

func _panel_specs() -> Array:
	var selection: Dictionary=_selection_description()
	var specs:=[]
	for id in selection.ids:
		var spec: Dictionary=_ui.command_catalog.spec(int(id))
		spec.disabled=int(id) in selection.disabled
		specs.append(spec)
	return specs

func _selection_description() -> Dictionary:
	return _refresh_selection if _refreshing else _ui.host.queries.commands.selection_description()

func _panel_kind() -> String:
	return str(_refresh_selection.kind) if _refreshing else _dep_command_model.panel_kind()

func _unlocked_indices(formation: bool) -> Array:
	if _refreshing:return _refresh_formations if formation else _refresh_jimou
	return _compute_unlocked_indices(formation)

func _compute_unlocked_indices(formation: bool) -> Array:
	var level := -1
	for unit in _ui.host.queries.unit.selection_views():
		if not bool(unit.get("alive", false)) or float(unit.get("die_t", -1)) >= 0.0:
			continue
		if int(unit.get("owner", -1)) != int(_ui.host.queries.player_owner) or bool(unit.get("attached", false)) or bool(unit.get("is_building", false)):
			continue
		var officer: Dictionary = unit.get("officer", {})
		if not officer.is_empty():
			level = clampi(int(officer.get("level", 0)), 0, 9)
			break
	if level < 0:
		return []
	var masks: Array = Config.FORM_LV_MASK if formation else Config.JIMOU_LV_MASK
	var mask := int(masks[level])
	var out: Array = []
	for index in range(CMD_FORM_NAMES.size() if formation else CMD_HOT_NAMES.size()):
		if (mask & (1 << index)) != 0:
			out.append(index)
	return out

func _jimou_indices() -> Array:
	return _unlocked_indices(false)

func _formation_page(next: bool) -> void:
	_ui.art_sub = "form_more" if next and _unlocked_indices(true).has(9) else "form"
	_refresh_cmd_art()

func _apply_panel_type() -> void:
	var kind := _panel_kind()
	var specs: Array = _panel_specs()
	# 签名 = 分型 + 第 8/9 格命令 + 下船可用性（载员变化时也要换图）。
	var sig := kind + "|" + JSON.stringify(specs)
	if sig == _ui._panel_sig:
		return
	_ui._panel_sig = sig
	for i in range(9):
		var tr: TextureRect = _ui.art_buttons[i].btn
		tr.set_meta("visual_key",Vector2i(-1,-1))
		if i >= specs.size():
			tr.texture = null
			tr.set_meta("cmd_name", "")
			tr.set_meta("cmd_disabled", true)
			tr.modulate = Color(1, 1, 1, 0.4)
			continue
		var sp: Dictionary = specs[i]
		var disabled := bool(sp.get("disabled", false))
		if str(sp.get("n", "")) == "":
			tr.texture = null
			tr.set_meta("cmd_name", "")
			tr.set_meta("cmd_disabled", true)
			tr.modulate = Color(1, 1, 1, 0.4)
			continue
		tr.set_meta("source_frame",int(sp.f))
		tr.set_meta("command_id",int(sp.get("id",0)))
		tr.texture = _ui.command_catalog.icon(int(sp.f))
		tr.set_meta("cmd_name", str(sp.n))
		tr.set_meta("cmd_disabled", disabled)
		tr.modulate = Color(1, 1, 1, 0.4 if disabled else 1.0)

func _close_art_sub() -> void:
	_ui.art_sub = ""
	_ui.build_menu = false
	_dep_command_model._refresh_cmd_panel()

func _layout_cmd_art() -> void:
	_build_cmd_art()
	if _ui.art_panel == null:
		return
	_apply_panel_type()
	var vp: Vector2 = surface.get_viewport_rect().size
	var s: float = _ui.ui_scale
	var gap: float = 1.5 * s
	var cell: float = (132.0 * s - 2.0 * gap) / 3.0
	var base_x: float = vp.x - 138.0 * s
	var bottom_y: float = vp.y - _ui.hud_metrics.bottom_inset - 1.0 * s
	var auxiliary := false # Independent workers use the original four icon commands.
	var auxiliary_y := bottom_y-20*s
	if auxiliary:bottom_y-=22*s
	if not _ui._topbar_original and _ui.classic_panel != null:
		var top_y: float = _ui.classic_panel.position.y + _ui.classic_panel.size.y + 4.0 * s
		cell = minf(cell, maxf(8.0 * s, (bottom_y - top_y - 2.0 * gap) / 3.0))
	base_x += (132.0 * s - (3.0 * cell + 2.0 * gap)) * 0.5
	var base_y: float = bottom_y - (3.0 * cell + 2.0 * gap)
	for e in _ui.art_buttons:
		var tr: TextureRect = e.btn
		var sub: String = str(e.sub)
		var idx: int = int(e.idx)
		if sub == "back":
			tr.hide()
			continue
		# Locked commands keep their original cell. The last two formations
		# use cells 0/1 on page two, with a navigation arrow in cell 8.
		var k := idx
		if sub == "hot": k -= 9
		elif sub == "form": k = (idx - 18) % 8
		elif sub in ["form_next", "form_prev"]: k = 8
		if _ui._topbar_original:
			var rect: Rect2 = _ui.hud_metrics.command_slot(k)
			tr.position = rect.position
			tr.size = rect.size
		else:
			tr.size = Vector2(cell,cell)
			tr.position = Vector2(base_x + (k % 3) * (cell + gap), base_y + floori(float(k) / 3.0) * (cell + gap))
		tr.visible = _art_visible(sub)
	if _ui.worker_button != null:
		_ui.worker_button.visible=auxiliary
		_ui.join_button.visible=auxiliary
		_ui.worker_button.position=Vector2(vp.x-138*s,auxiliary_y)
		_ui.join_button.position=Vector2(vp.x-71*s,auxiliary_y)
		_ui.worker_button.size=Vector2(65,20)*s
		_ui.join_button.size=Vector2(65,20)*s
	if _ui.art_tip != null and not _ui.art_tip.has_meta("footer_layout"):
		# 原版将命令名显示在左下状态栏；避免悬停提示盖住武将属性。
		_ui.art_tip.position = _ui.info.position
		if _ui.art_tip.get_theme_font_size("font_size") != maxi(9, int(12 * s)):
			_ui.art_tip.add_theme_font_size_override("font_size", maxi(9, int(12 * s)))

func _art_visible(sub: String) -> bool:
	if _ui.art_panel == null:
		return false
	if _panel_kind() == "" or _ui.officer_pick or _ui.build_menu or placing_building():
		return false
	if sub == "":
		return _ui.art_sub == ""
	if sub == "back": return false
	if sub == "form": return _ui.art_sub.begins_with("form")
	if sub == "form_next": return _ui.art_sub == "form" and _unlocked_indices(true).has(9)
	if sub == "form_prev": return _ui.art_sub == "form_more"
	return _ui.art_sub == sub

func placing_building() -> bool:
	return _ui.host.queries.commands.cmd_pending_kind() == "build"

func art_panel_active() -> bool:
	return _ui.art_panel != null and not _ui.officer_pick and not _ui.build_menu and _panel_kind() != "" and not placing_building()

func _refresh_cmd_art() -> void:
	if _ui.art_panel == null and not ResourceLoader.exists("res://art/full/ui/cmd-icons-redraw-v3.png"):
		return
	# One synchronous refresh observes one selection. Never retain world objects
	# or cache across input events, loads, command changes, or simulation ticks.
	_refresh_selection=_ui.host.queries.commands.selection_description()
	_refresh_jimou=_compute_unlocked_indices(false);_refresh_formations=_compute_unlocked_indices(true)
	_refreshing=true
	_refresh_cmd_art_core()
	_refreshing=false;_refresh_selection={};_refresh_jimou=[];_refresh_formations=[]

func _refresh_cmd_art_core() -> void:
	if _ui.art_sub == "form_more" and not _unlocked_indices(true).has(9): _ui.art_sub = "form"
	_layout_cmd_art()
	if _ui.art_panel == null:
		return
	_apply_panel_type()
	var active := art_panel_active()
	var active_specs: Array=_panel_specs()
	var jimou_indices: Array = _jimou_indices()
	if _ui.art_sub != "": active_specs = _submenu_specs()
	var page_size: int = _dep_command_model.cmd_page_size()
	_ui.command_panel=_ui.command_catalog.configure(active_specs if active else _ui.cmd_capsules.slice(_ui.cmd_page*page_size,(_ui.cmd_page+1)*page_size))
	var specs_now: Array = _panel_specs()
	for e in _ui.art_buttons:
		var tr2: TextureRect = e.btn
		e.control.disabled = bool(tr2.get_meta("cmd_disabled", false))
		if str(e.sub) == "" and (int(e.idx) >= specs_now.size() or str(specs_now[int(e.idx)].get("n",""))==""):
			tr2.visible = false                  # 工人组第 9 格为空（原版就是空位）
			continue
		tr2.visible = active and _art_visible(str(e.sub))
		if str(e.sub) == "hot":
			tr2.visible = tr2.visible and jimou_indices.has(int(e.idx) - 9)
		elif str(e.sub) == "form":
			var index: int = int(e.idx) - 18
			tr2.visible = tr2.visible and _unlocked_indices(true).has(index) and ((index >= 8) == (_ui.art_sub == "form_more"))
	if active:
		for button in _ui.cmd_buttons:
			button.hide()
		# REQ-005：图像面板整体接管时，文字面板的分页/返回脚行一并隐藏，
		# 等下一次 _apply_cmd_specs 按当前状态重新给出可见性。
		if _ui.cmd_prev != null:
			_ui.cmd_prev.hide()
		if _ui.cmd_next != null:
			_ui.cmd_next.hide()
		if _ui.cmd_page_label != null:
			_ui.cmd_page_label.hide()
		if _ui.back_button != null:
			_ui.back_button.hide()

func _submenu_specs() -> Array:
	var specs: Array = []
	for slot in range(9): specs.append({"id":0,"n":"","disabled":true})
	if _ui.art_sub == "hot":
		for i in _jimou_indices(): specs[i] = {"id":16210+i,"n":CMD_HOT_NAMES[i]}
	else:
		for i in _unlocked_indices(true):
			if (i >= 8) == (_ui.art_sub == "form_more"):
				specs[i - 8 if i >= 8 else i] = {"id":16190+i,"n":CMD_FORM_NAMES[i]}
		if _ui.art_sub == "form_more": specs[8] = {"id":16200,"n":"上一页"}
		elif _unlocked_indices(true).has(9): specs[8] = {"id":16201,"n":"下一页"}
	return specs

func _on_panel_slot(i: int) -> void:
	var specs: Array = _panel_specs()
	if i < 0 or i >= specs.size():
		return
	if i < _ui.art_buttons.size() and bool(_ui.art_buttons[i].btn.get_meta("cmd_disabled", false)):
		return
	match str(specs[i].cmd):
		"attack": _ui.host.actions.begin_target("attack")
		"move": _ui.host.actions.begin_target("move")
		"transport": _ui.host.actions.begin_target("transport")
		"build": _open_build_menu()
		"repair": _ui.host.actions.begin_target("repair")
		"rest": _dep_command_actions._act_rest()
		"disband":
			_dep_command_actions._act_disband()
			_ui.art_sub = ""
			_dep_command_model.update_panel()
		"board": _ui.host.actions.begin_target("board")
		"unload": _ui.host.actions.begin_target("unload")
		"form": _dep_selection_info._act_open_officer_pick()
		"join": _ui.host.actions.begin_target("join")
		"return": _ui.host.actions.submit_command("return_cargo")
		"watch": _dep_command_actions._act_watch()
		"formation":
			_ui.art_sub = "" if _ui.art_sub == "form" else "form"
			_refresh_cmd_art()
		"jimou":
			_ui.art_sub = "" if _ui.art_sub == "hot" else "hot"
			_refresh_cmd_art()
		"duel":
			_ui.host.actions.begin_target("duel")
			_ui.art_sub = ""
			_refresh_cmd_art()

func _open_build_menu() -> void:
	if not _ui.host.queries.commands.can_build_selected():
		_ui.host.actions.feedback("建造由麾下带工人的武将发起；独立工人请先组建队伍")
		return
	if _ui.host.queries.commands.build_options().is_empty():
		_ui.host.actions.feedback("本关没有可建造的建筑")
		return
	_ui.build_menu = true
	_ui.art_sub = ""
	_dep_command_model._refresh_cmd_panel()

func _on_art_hot(i: int) -> void:
	if not _jimou_indices().has(i):
		return
	_ui.host.actions.begin_target("jimou", i)
	_ui.art_sub = ""
	_refresh_cmd_art()

func _on_art_form(i: int) -> void:
	if not _unlocked_indices(true).has(i): return
	_ui.host.actions.submit_command("formation", -1, i)
	_ui.art_sub = ""
	_refresh_cmd_art()

func _handle_cmd_key(k: InputEvent) -> bool:
	if k.is_echo():return false
	if not k.is_pressed():
		if _ui._hot_pressed>=0 and k.is_action_released("battle_slot_%d" % _ui._hot_keycode):
			_set_art_state(_ui._hot_pressed,0);_ui._hot_pressed=-1;_ui._hot_keycode=0;return true
		return false
	if k.is_action_pressed("battle_page_previous"):
		if _ui.art_sub == "form_more": _formation_page(false); return true
		return _dep_command_model._on_cmd_page(-1)
	if k.is_action_pressed("battle_page_next"):
		if _ui.art_sub == "form" and _unlocked_indices(true).has(9): _formation_page(true); return true
		return _dep_command_model._on_cmd_page(1)
	if _ui.officer_pick:
		if k.is_action_pressed("battle_cancel"):
			_dep_selection_info._act_close_officer_pick()
			return true
		if k is InputEventKey and k.keycode >= KEY_1 and k.keycode <= KEY_6:
			var slot := int(k.keycode) - int(KEY_1)
			var idx := _ui.cmd_page * UIState.CMD_PAGE + slot
			if idx < _ui.cmd_capsules.size() and bool((_ui.cmd_capsules[idx] as Dictionary).get("enabled", false)):
				_dep_command_actions._on_cmd(slot)          # 与按钮同一路径：槽位动作 + 页内偏移
				return true
	var hot_slot := -1
	for slot in range(9):
		if k.is_action_pressed("battle_slot_%d" % (slot + 1)):
			hot_slot = slot
			break
	if hot_slot >= 0 and not _ui.officer_pick and (_ui.build_menu or _ui.cmd_capsules.any(func(item): return item.has("building_slot") or item.get("icon_command",false))):
		# Use the current page's actual slots, including the sparse technology
		# rows and the single cancel icon during production.
		if hot_slot < _ui.cmd_buttons.size():
			var button: Button = _ui.cmd_buttons[hot_slot]
			if button.is_visible_in_tree() and not button.disabled and _ui.cmd_actions[hot_slot].is_valid():
				_dep_command_actions._on_cmd(hot_slot)
				if _ui.host.sfx != null: _ui.host.sfx.play("click.wav")
		return true
	if art_panel_active() and hot_slot>=0:
		var button_index: int=hot_slot+(9 if _ui.art_sub=="hot" else (18 if _ui.art_sub=="form" else 0))
		if _ui.art_sub == "form" and hot_slot == 8: button_index = 29
		elif _ui.art_sub == "form_more": button_index = 30 if hot_slot == 8 else (26 + hot_slot if hot_slot < 2 else -1)
		if button_index<0 or button_index>=_ui.art_buttons.size() or not _ui.art_buttons[button_index].btn.visible or bool(_ui.art_buttons[button_index].btn.get_meta("cmd_disabled",false)):return false
		_ui._hot_pressed=button_index
		_ui._hot_keycode=hot_slot+1
		if _ui.art_sub=="hot":_on_art_hot(hot_slot)
		elif button_index >= 29: _formation_page(button_index == 29)
		elif _ui.art_sub.begins_with("form"):_on_art_form(button_index - 18)
		else:
			var specs: Array=_panel_specs()
			if hot_slot>=specs.size() or str(specs[hot_slot].get("cmd",""))=="" or bool(specs[hot_slot].get("disabled",false)):return false
			_on_panel_slot(hot_slot)
		_set_art_state(button_index,1)
		if _ui.host.sfx!=null:_ui.host.sfx.play("click.wav")
		return true
	return false

func bind_dependencies(components: Object) -> void:
	_dep_command_actions = components.command_actions
	_dep_command_model = components.command_model
	_dep_hud_build = components.hud_build
	_dep_selection_info = components.selection_info
