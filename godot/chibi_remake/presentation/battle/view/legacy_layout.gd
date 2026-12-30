extends Object
## legacy layout: presentation component.
const UIState = preload("res://presentation/battle/view/battle_view_state.gd")
const Typography = preload("res://presentation/battle/hud/hud_typography.gd")
const Metrics = preload("res://presentation/battle/hud/hud_metrics.gd")
var _ui: UIState
var surface: Node2D
var _dep_camera_controller: Object
var _dep_command_art: Object
var _dep_hud_layout: Object
var _orders_frame: Panel
func _init(data: UIState, node: Node2D) -> void:
	_ui = data
	surface = node

func _apply_metrics_original(vp: Vector2, s: float) -> void:
	var bar_h := Metrics.HEADER_HEIGHT * s
	var side := Metrics.SIDEBAR_WIDTH * s
	var bottom := 24.0 * s
	var left := 24.0 * s
	_ui.top_bar.offset_bottom = bar_h
	_ui.bar_tile_tex.hide(); _ui.top_left_tex.hide(); _ui.top_right_tex.hide()
	if _ui.left_strip_tex != null: _ui.left_strip_tex.hide()
	if _ui.panel_bg_tex != null: _ui.panel_bg_tex.hide()
	if _ui.bottom_tex != null: _ui.bottom_tex.hide()
	if _ui.chrome == null:
		_ui.chrome = load("res://presentation/battle/hud/battle_chrome.gd").new()
		_ui.ui_layer.add_child(_ui.chrome)
		_ui.ui_layer.move_child(_ui.chrome, 0)
	_ui.hud_metrics.update(vp, bar_h, left, side, bottom)
	var plate := Metrics.banner_rect(vp.x, s)
	_ui.chrome.arrange(vp, _ui.hud_metrics.battle_rect, s, plate)
	if _ui.banner_tex != null:
		_dep_hud_layout._place_left(_ui.banner_tex, plate.position.x, plate.position.y, plate.size.x, plate.size.y)
	var slot_w := minf(104 * s, vp.x * 0.125)
	var slot_y := (bar_h - 25.0 * s) * 0.5
	var positions := [14.0 * s, 18.0 * s + slot_w, vp.x - 18.0 * s - 2 * slot_w, vp.x - 14.0 * s - slot_w]
	for i in range(_ui.res_slots.size()):
		_dep_hud_layout._place_left(_ui.res_slots[i].panel, positions[i], slot_y, slot_w, 25 * s)
		_ui.res_slots[i].icon.position = Vector2(4, 3) * s
		_ui.res_slots[i].icon.size = Vector2(23, 19) * s
		var amount:Label=_ui.res_value_labels[i]
		_dep_hud_layout._place_left(amount,positions[i]+29*s,slot_y,slot_w-33*s,25*s)
		amount.add_theme_font_override("font",Typography.numerals())
		amount.add_theme_color_override("font_color",Color("fff8df"))
		amount.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		amount.add_theme_font_size_override("font_size",maxi(9,roundi(16*s)))
		_dep_hud_layout._decorate_frame(_ui.res_slots[i].panel, 2.5 * s)
	for i in range(_ui.hot_buttons.size()):
		var entry: Dictionary = _ui.hot_buttons[i]
		_dep_hud_layout._place_left(entry.btn, 2 * s, (228 + 16 * i) * s, 18 * s, 16 * s)
		entry.btn.add_theme_font_size_override("font_size", maxi(8, int(11 * s)))
		entry.btn.add_theme_font_override("font",Typography.numerals())
		entry.pip.hide()
	if _ui.btn_special_tex != null: _dep_hud_layout._place_left(_ui.btn_special_tex, 2 * s, 166 * s, 18 * s, 17 * s)
	if _ui.btn_next_tex != null: _dep_hud_layout._place_left(_ui.btn_next_tex, 2 * s, 390 * s, 18 * s, 17 * s)
	_ui.right_panel.anchor_bottom = 0
	_ui.right_panel.offset_left = -side; _ui.right_panel.offset_right = 0
	_ui.right_panel.offset_top = bar_h; _ui.right_panel.offset_bottom = vp.y - bottom
	_arrange_sidebar(vp,s)
	_ui.sel_frame.hide(); _ui.troop_frame.hide(); _ui.panel_label.hide(); _ui.cmd_title.hide(); _ui.cmd_hint.hide()
	_ui.status_sub.visible = _ui.host.show_debug
	_dep_hud_layout._layout_status_labels(vp, s)
	_ui.ornament.hide()
	_dep_command_art._layout_cmd_art()
	if _ui.cam != null: _dep_camera_controller.clamp_camera()
	if _ui.minimap != null: _ui.minimap.queue_redraw()

func _arrange_sidebar(vp: Vector2,s: float) -> void:
	var layout = _ui.hud_metrics
	layout.arrange_sidebar(vp,s)
	var mini: Rect2 = layout.minimap_frame
	_dep_hud_layout._place_left(_ui.minimap_box,mini.position.x,mini.position.y,mini.size.x,mini.size.y)
	_ui.minimap.position = Vector2.ONE * roundf(4 * s)
	_ui.minimap.size = mini.size - 2 * _ui.minimap.position
	_dep_hud_layout._decorate_frame(_ui.minimap_box,layout.RIM*s)
	if _ui.classic_panel != null:
		_ui.classic_panel.position = layout.details_frame.position
		_ui.classic_panel.set_ui_scale(s)
	if _orders_frame == null:
		_orders_frame = Panel.new()
		_orders_frame.name = "OrdersFrame"
		_orders_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style:=StyleBoxFlat.new()
		style.bg_color = Color(0.06,0.02,0.01,0.88)
		_orders_frame.add_theme_stylebox_override("panel",style)
		_ui.ui_layer.add_child(_orders_frame)
		_ui.ui_layer.move_child(_orders_frame,_ui.cmd_buttons[0].get_index())
		_ui.classic_panel.visibility_changed.connect(_sync_frame)
	_sync_frame()
	_orders_frame.position = layout.actions_frame.position
	_orders_frame.size = layout.actions_frame.size
	_dep_hud_layout._decorate_frame(_orders_frame,layout.RIM*s)
	for i in _ui.cmd_buttons.size():
		var r: Rect2 = layout.command_text_slot(i,s)
		_dep_hud_layout._place_left(_ui.cmd_buttons[i],r.position.x,r.position.y,r.size.x,r.size.y)
		_ui.cmd_buttons[i].add_theme_font_size_override("font_size",maxi(8,roundi(10*s)))
	var inner: Rect2 = layout.actions_frame.grow(-4*s)
	var step := (inner.size.x + 2*s)/3.0
	var pager := [_ui.cmd_prev,_ui.cmd_next,_ui.back_button]
	for i in pager.size():
		_dep_hud_layout._place_left(pager[i],inner.position.x+step*i,inner.end.y-21*s,step-2*s,21*s)
		pager[i].add_theme_font_size_override("font_size",maxi(8,roundi(10*s)))
	_dep_hud_layout._place_left(_ui.cmd_page_label,inner.position.x,inner.end.y-12*s,inner.size.x,12*s)

func _sync_frame() -> void:
	if is_instance_valid(_orders_frame) and is_instance_valid(_ui.classic_panel):
		_orders_frame.visible = _ui.classic_panel.visible

func bind_dependencies(components: Object) -> void:
	_dep_camera_controller = components.camera_controller
	_dep_command_art = components.command_art
	_dep_hud_layout = components.hud_layout
