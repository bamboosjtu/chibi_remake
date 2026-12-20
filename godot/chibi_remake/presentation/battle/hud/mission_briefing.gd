extends CanvasLayer
const SessionActions = preload("res://app/battle/session/session_actions.gd")
const Textures = preload("res://presentation/battle/resources/runtime_textures.gd")
const Metrics = preload("res://presentation/battle/hud/hud_metrics.gd")
const TABLET := "res://art/full/ui/mission-briefing-v1.png"
const WOOD := Rect2(476, 665, 896, 117)
const REFERENCE := Vector2(1850, 850)
var host: Node2D
var entries := {}
var overlay: ColorRect
var panel: Panel
var heading: Label
var title: Label
var body: Label
var done_button: Button
var is_open := false
var pause_token := 0
var opened_frame := -1
var _hidden_amounts := []

func _init(owner: Node2D) -> void:
	host=owner;layer=45;process_mode=Node.PROCESS_MODE_ALWAYS
	var data: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/db/startup_briefings.json"))
	for entry in data.levels:entries[str(entry.map)]=entry

func _ready() -> void:
	overlay=ColorRect.new();overlay.color=Color.TRANSPARENT
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(overlay)
	var art := Textures.load_texture(TABLET, ResourceLoader.CACHE_MODE_REUSE, "formal")
	panel=Panel.new()
	var frame:=StyleBoxTexture.new()
	frame.texture=art
	panel.add_theme_stylebox_override("panel",frame)
	overlay.add_child(panel)
	heading=_label(Color("fffbef"))
	heading.text="任　务"
	title=_label(Color("ffdf80"))
	body=_label(Color("f7f1e8"))
	body.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	body.vertical_alignment=VERTICAL_ALIGNMENT_TOP
	_make_button(art)
	get_viewport().size_changed.connect(_fit);overlay.hide()

func _label(color: Color) -> Label:
	var label:=Label.new()
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font",host.view.battle_menu.menu_font)
	label.add_theme_color_override("font_color",color)
	label.add_theme_color_override("font_shadow_color",Color("150f0d"))
	label.add_theme_constant_override("shadow_offset_y",2)
	panel.add_child(label)
	return label

func _make_button(art: Texture2D) -> void:
	done_button=Button.new()
	done_button.text="完　成"
	done_button.add_theme_font_override("font",host.view.battle_menu.menu_font)
	for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
		var style:=StyleBoxTexture.new()
		style.texture=art
		style.region_rect=WOOD
		if state=="hover":style.modulate_color=Color(1.18,1.16,1.12)
		if state in ["pressed","hover_pressed"]:style.modulate_color=Color(0.72,0.72,0.72)
		done_button.add_theme_stylebox_override(state,style if state!="focus" else StyleBoxEmpty.new())
	for color in ["font_color","font_focus_color","font_pressed_color"]:
		done_button.add_theme_color_override(color,Color("ffe491"))
	done_button.add_theme_color_override("font_hover_color",Color("fff7bb"))
	done_button.add_theme_color_override("font_outline_color",Color("481909"))
	done_button.pressed.connect(close)
	panel.add_child(done_button)

func open() -> void:
	var entry: Dictionary=entries.get(str(host.queries.map_id),{})
	if entry.is_empty():push_error("Missing opening briefing: "+str(host.queries.map_id));return
	if not is_open:
		pause_token = SessionActions.pause(self, "mission briefing")
		# The initial CD briefing has the four resource icons but no balances.
		# A manual review after play begins leaves the live amounts in view.
		if int(host.queries.sim_tick)==0:
			for amount in host.view.res_value_labels:
				if amount.visible:
					_hidden_amounts.append(amount)
					amount.hide()
	title.text=str(entry.title);body.text="　　"+str(entry.briefing)
	is_open=true;opened_frame=Engine.get_process_frames()
	overlay.show();_fit();done_button.grab_focus()

func close() -> void:
	if not is_open:return
	for amount in _hidden_amounts:
		if is_instance_valid(amount):amount.show()
	_hidden_amounts.clear()
	is_open=false;overlay.hide();SessionActions.resume(pause_token);pause_token=0

func _input(event: InputEvent) -> void:
	if not is_open or not SessionActions.owns_pause(pause_token) or opened_frame==Engine.get_process_frames():return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE,KEY_ESCAPE]:
		close();get_viewport().set_input_as_handled()

func _fit() -> void:
	if not is_inside_tree():return
	var vp:=get_viewport().get_visible_rect().size
	var field: Rect2=host.view.battle_rect()
	var s:=minf(Metrics.interface_scale(vp),minf((vp.x-16.0)/480.0,(vp.y-16.0)/220.0))
	panel.size=(Vector2(480,220)*s).round()
	var x:=field.get_center().x-panel.size.x*0.5
	panel.position=Vector2(x,102*s).clamp(Vector2(8,8),vp-panel.size-Vector2(8,8)).round()
	var font:=FontVariation.new()
	font.base_font=host.view.battle_menu.menu_font
	font.spacing_glyph=roundi(12*s)
	title.add_theme_font_override("font",font)
	_place(heading,Rect2(54,5,94,42),23,s)
	_place(title,Rect2(173,5,250,42),18,s)
	_place(body,Rect2(54,64,390,86),17,s)
	done_button.add_theme_font_size_override("font_size",maxi(10,roundi(20*s)))
	done_button.add_theme_constant_override("outline_size",maxi(1,roundi(s)))
	done_button.position=(WOOD.position/REFERENCE*panel.size).round()
	done_button.size=(WOOD.size/REFERENCE*panel.size).round()

func _place(label: Label, rect: Rect2, size: int, scale: float) -> void:
	label.add_theme_font_size_override("font_size",maxi(9,roundi(size*scale)))
	label.position=(rect.position*scale).round()
	label.size=(rect.size*scale).round()
