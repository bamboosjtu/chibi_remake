extends CanvasLayer
const SessionActions = preload("res://app/battle/session/session_actions.gd")
signal media_finished
signal duel_result_shown
var pause_token := 0
var host:Node
var cursor:=0
var player:VideoStreamPlayer
var backdrop:ColorRect
var text:Label
var result_panel: PanelContainer
var result_text: Label
var result_ok: Button
var events:Dictionary={}
var catalog:Dictionary={}
var active:=false
var completion:=Callable()
var media_path:=""
var segments:Array=[]
var segment_index:=0

func _init(h:Node) -> void:
	host=h
	if host.has_method("is_battle_context"):cursor=host.queries.status.event_count()
	events=JSON.parse_string(FileAccess.get_file_as_string("res://data/db/events.json")).events
	catalog=JSON.parse_string(FileAccess.get_file_as_string("res://data/db/video_catalog.json")).files

func _ready() -> void:
	layer=20;process_mode=Node.PROCESS_MODE_ALWAYS
	backdrop=ColorRect.new();backdrop.color=Color.BLACK
	backdrop.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(backdrop);backdrop.hide()
	player=VideoStreamPlayer.new();player.add_to_group("presentation_video_players");player.expand=false
	player.mouse_filter=Control.MOUSE_FILTER_IGNORE;player.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(player);player.finished.connect(_finish_media);player.hide()
	text=Label.new();text.position=Vector2(40,110);text.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(text)
	get_viewport().size_changed.connect(func():
		if active:_layout_video(media_path)
		elif result_open():_place_result.call_deferred())

func campaign_path(name:String) -> String:
	var file := name.get_file()
	if file != name or file.get_extension() != "mp4":return ""
	var entry:Dictionary=catalog.get(file,{})
	return str(entry.get("path","")) if entry.get("localOnly",false) else ""

func play_startup_intro() -> bool:
	return play_media(campaign_path("START.mp4"))

func _native_size(path:String) -> Vector2:
	var entry:Dictionary=catalog.get(path.get_file(),{})
	return Vector2(float(entry.get("width",320)),float(entry.get("height",240)))

func _layout_video(path:String) -> void:
	# Cancel the game's canvas stretch so ONE video pixel remains ONE window pixel.
	var stretch:Transform2D=get_viewport().get_stretch_transform()
	transform=stretch.affine_inverse()
	var physical:Vector2=get_viewport().get_visible_rect().size*stretch.get_scale()
	var native:Vector2=_native_size(path)
	backdrop.position=Vector2.ZERO;backdrop.size=physical
	var hd := path.get_extension() == "mp4"
	var fit := minf(1.0,minf(physical.x/native.x,physical.y/native.y)) if hd else 1.0
	player.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR if hd else CanvasItem.TEXTURE_FILTER_NEAREST
	player.scale=Vector2(fit,fit);player.expand=false;player.size=native
	player.position=((physical-native*fit)*0.5).floor()

func result_open() -> bool:
	return result_panel != null and result_panel.visible

func _place_result() -> void:
	if not result_open(): return
	var area: Rect2 = host.view.battle_rect()
	var scale_factor := clampf(area.size.x/1000.0, 1.0, 1.6)
	result_panel.custom_minimum_size = Vector2(minf(610.0 * scale_factor,area.size.x-16.0),90.0*scale_factor)
	result_text.add_theme_font_size_override("font_size",roundi(24.0*scale_factor))
	result_ok.custom_minimum_size = Vector2(120,46)*scale_factor
	result_ok.add_theme_font_size_override("font_size",roundi(22.0*scale_factor))
	result_panel.reset_size()
	result_panel.position = (area.position + area.size * Vector2(0.5,0.345) - result_panel.size*0.5).round()

func show_duel_result(message: String) -> void:
	if not is_inside_tree() or active or result_open(): return
	if result_panel == null:
		var menu: CanvasLayer = host.view.battle_menu
		result_panel = PanelContainer.new()
		add_child(result_panel)
		result_panel.add_theme_stylebox_override("panel",menu._surface_style(false))
		var row := HBoxContainer.new()
		result_panel.add_child(row)
		result_text = Label.new()
		result_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		result_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(result_text)
		result_ok = menu._wood_button("确定",dismiss_result)
		result_ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		result_ok.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(result_ok)
	transform = Transform2D.IDENTITY
	pause_token = SessionActions.pause(self,"duel result")
	result_text.text = message
	result_panel.show()
	_place_result()
	result_ok.grab_focus()
	duel_result_shown.emit()

func dismiss_result() -> void:
	if not result_open() or not SessionActions.owns_pause(pause_token): return
	result_panel.hide()
	SessionActions.resume(pause_token)
	pause_token=0
	media_finished.emit()

func restore_history() -> void:
	if host.has_method("is_battle_context"):
		if host.view!=null:host.view.opening_pending=false
		cursor=host.queries.status.event_count()
	active=false;completion=Callable();segments=[]
	if result_panel != null:result_panel.hide()
	player.stop();player.stream=null;player.hide();backdrop.hide();text.text=""
	SessionActions.resume(pause_token);pause_token=0

## Canonical MP4 / AVI bytes are read directly by the native FFmpeg decoder.
func play_media(path:String,completed:=Callable(),spans:Array=[]) -> bool:
	if path.is_empty() or active or result_open() or not FileAccess.file_exists(path) or not ClassDB.class_exists("VideoStreamFFmpeg"):return false
	var stream:VideoStream=ClassDB.instantiate("VideoStreamFFmpeg")
	stream.file=path;stream.resource_path=path
	player.stream=stream
	if player.get_video_texture()==null:player.stream=null;return false
	active=true;completion=completed;media_path=path;segments=spans.duplicate(true);segment_index=0
	pause_token=SessionActions.pause(self,"media playback")
	text.text=""
	_layout_video(path);backdrop.show();player.show();player.play()
	if not segments.is_empty():player.stream_position=float(segments[0][0])
	return true

func _finish_media() -> void:
	if not active:return
	active=false
	var finished:=completion;completion=Callable();segments=[]
	player.stop();player.stream=null;player.hide();backdrop.hide()
	SessionActions.resume(pause_token);pause_token=0
	if finished.is_valid():finished.call()
	if not result_open():media_finished.emit()

func _input(event:InputEvent) -> void:
	if result_open() and SessionActions.owns_pause(pause_token):
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_ESCAPE,KEY_SPACE]:
			get_viewport().set_input_as_handled()
			dismiss_result()
		return
	if not active or not SessionActions.owns_pause(pause_token):return
	var skip:bool=(event is InputEventMouseButton and event.pressed) or (event is InputEventKey and event.pressed and not event.echo)
	if skip:_finish_media();get_viewport().set_input_as_handled()

func _process(_delta:float) -> void:
	if active:
		if not segments.is_empty() and player.stream_position>=float(segments[segment_index][1]):
			segment_index+=1
			if segment_index>=segments.size():_finish_media();return
			player.stream_position=float(segments[segment_index][0])
		return
	if not get_tree().paused: play_pending_event()

## The final task event may share a tick with victory. A completion pause
## blocks the normal frame pump, so allow that owner to drain queued clips.
func play_pending_event() -> bool:
	if active or result_open(): return true
	if not host.has_method("is_battle_context"): return false
	while cursor < host.queries.status.event_count():
		var entry: Dictionary = events.get(str(host.queries.status.task_event_id(cursor)), {})
		cursor += 1
		if entry.has("video") and play_media(str(entry.video)): return true
		if entry.has("text"): text.text = str(entry.text)
	return false
