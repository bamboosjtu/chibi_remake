extends CanvasLayer
const SessionActions = preload("res://app/battle/session/session_actions.gd")
## Continue normal victories without displaying the end-of-campaign panel.
var host: Node2D
var panel: PanelContainer
var message: Label
var next_button: Button
var retry_button: Button
var defeat: TextureRect
var defeat_delay: Timer
var is_open := false
var pause_token := 0
var advancing := false
var automatic := true
var has_next_level := false
var _scripted := false

func _init(h: Node2D) -> void:
	host = h; layer = 46; process_mode = Node.PROCESS_MODE_ALWAYS
	# A movie script supplies player input. Keep the campaign's normal
	# transition even when the script controls the simulation clock.
	var recording := not Engine.get_write_movie_path().is_empty()
	automatic = DisplayServer.get_name() != "headless" and (recording or not "--script" in OS.get_cmdline_args()) \
		and not "--selftest" in OS.get_cmdline_user_args() and not "--demo" in OS.get_cmdline_user_args()

func _ready() -> void:
	panel = PanelContainer.new(); add_child(panel)
	panel.add_theme_stylebox_override("panel", host.view.battle_menu._surface_style(false))
	var box := VBoxContainer.new(); panel.add_child(box)
	box.add_theme_constant_override("separation", 12)
	message = Label.new(); message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.add_theme_font_size_override("font_size", 24); box.add_child(message)
	var buttons := HBoxContainer.new(); box.add_child(buttons)
	next_button = host.view.battle_menu._wood_button("下一关", advance)
	retry_button = host.view.battle_menu._wood_button("重试本关", retry_level)
	buttons.add_child(retry_button)
	buttons.add_child(next_button)
	buttons.add_child(host.view.battle_menu._wood_button("留在战场", stay))
	panel.hide(); get_viewport().size_changed.connect(_fit)
	defeat = TextureRect.new()
	defeat.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	defeat.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	defeat.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	defeat.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(defeat)
	defeat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	defeat.hide()
	defeat_delay = Timer.new()
	defeat_delay.one_shot = true
	defeat_delay.timeout.connect(retry_level)
	add_child(defeat_delay)

func _input(event: InputEvent) -> void:
	if not defeat.visible or not SessionActions.owns_pause(pause_token): return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		retry_level.call_deferred()

func open(kind: int) -> bool:
	if not automatic or (bool(host.queries.cli_mode) and Engine.get_write_movie_path().is_empty()): return false
	if is_open: return defeat.visible or (advancing and not panel.visible)
	is_open = true
	var map_id := str(host.queries.map_id)
	_scripted = host.queries.status.scripted_victory()
	retry_button.visible = kind == 2
	has_next_level = kind == 1 and not Game.next_level(map_id, _scripted).is_empty()
	pause_token = SessionActions.pause(self,"battle completion")
	if kind == 2:
		defeat.texture = host.remaster_art.defeat_background()
		if defeat.texture != null:
			if host.sfx != null: host.sfx.play("fail.wav")
			defeat.show()
			defeat_delay.start(4.0)
			return true
	if has_next_level:
		advancing = true
		# Finish the current simulation or restore callback before changing scenes.
		_load_next_level.call_deferred(map_id, pause_token)
		return true
	_show_panel("战役完成" if kind == 1 else "战役结束")
	return false

func _show_panel(text: String) -> void:
	next_button.text = "下一关" if has_next_level else "返回主菜单"
	message.text = text
	panel.show()
	_fit()
	if retry_button.visible: retry_button.grab_focus()
	else: next_button.grab_focus()

func _load_next_level(map_id: String, token: int) -> void:
	if not is_inside_tree() or not advancing or pause_token != token: return
	var events: CanvasLayer = host.view.event_view
	if events != null and events.play_pending_event():
		events.media_finished.connect(_load_next_level.bind(map_id, token), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		return
	if Game.advance_campaign(map_id, _scripted, host.queries.status.campaign_officers()): return
	advancing = false
	_show_panel("下一关无法载入，请重试。")

func _fit() -> void:
	var vp := get_viewport().get_visible_rect().size
	panel.reset_size()
	panel.position = ((vp-panel.size)*Vector2(0.5, 0.73)).floor()

func stay() -> void:
	SessionActions.resume(pause_token); pause_token = 0
	if not has_next_level:
		message.text = "战役结束，可返回主菜单。"

func reset() -> void:
	is_open = false; has_next_level = false; advancing = false; panel.hide()
	defeat_delay.stop()
	defeat.hide()
	SessionActions.resume(pause_token); pause_token = 0

func retry_level() -> void:
	if advancing or not is_open or not retry_button.visible: return
	advancing = true
	defeat_delay.stop()
	if pause_token == 0: pause_token = SessionActions.pause(self,"battle completion")
	if Game.retry_campaign(str(host.queries.map_id), host.queries.status.campaign_officers(true)): return
	advancing = false
	defeat.hide()
	_show_panel("本关无法重新载入，请重试。")

func advance() -> void:
	if advancing: return
	advancing = true
	if pause_token == 0: pause_token = SessionActions.pause(self,"battle completion")
	if has_next_level:
		_load_next_level(str(host.queries.map_id), pause_token)
	elif Game.return_to_menu() != OK:
		advancing = false; message.text = "主菜单无法载入，请重试。"
