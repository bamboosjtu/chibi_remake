extends Control
const Config = preload("res://simulation/definitions/battle_config.gd")
const Progression = preload("res://simulation/definitions/officer_grades.gd")
const Roles = preload("res://simulation/definitions/unit_roles.gd")
const Technology = preload("res://simulation/definitions/technology_rules.gd")
const Typography = preload("res://presentation/battle/hud/hud_typography.gd")
## 原版右侧信息区：人物像、竖排姓名、经验／谋略／士气／粮数。
var host: Node2D
var view: Node2D
var portrait: TextureRect
var faction_line: ColorRect
var name_label: Label
var rank_label: Label
var detail: Label
var values: Array[Label] = []
var captions: Array[Label] = []
var row_frames: Array[Panel] = []
var backdrop: Panel
var portrait_frame: Panel
var work_icon: TextureRect
var progress_bar: ProgressBar
var work_badge: Label
var _scale_factor := 1.0
var _showing_officer := false

func _init(h: Node2D, v: Node2D) -> void:
	host = h; view = v
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	backdrop = _frame(Color(0.06, 0.02, 0.01, 0.88))
	portrait_frame = _frame(Color("080707"))
	portrait = TextureRect.new()
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.clip_contents = true
	portrait.position = Vector2(2, 2); portrait.size = Vector2(59, 74)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(portrait)
	faction_line=ColorRect.new()
	faction_line.mouse_filter=Control.MOUSE_FILTER_IGNORE
	faction_line.hide()
	add_child(faction_line)
	name_label = _label(Vector2(67, 2), Vector2(70, 76), 14)
	rank_label = _label(Vector2.ZERO,Vector2.ONE,9)
	name_label.add_theme_color_override("font_color",Color("fff6d7"))
	rank_label.add_theme_color_override("font_color",Color("f3d990"))
	for item in [name_label,rank_label]:
		item.add_theme_color_override("font_shadow_color",Color("130901"))
		item.add_theme_constant_override("shadow_offset_y",2)
	detail = _label(Vector2(0, 81), Vector2(141, 18), 12)
	for i in range(6):
		row_frames.append(_frame(Color(0.06, 0.02, 0.01, 0.82)))
		captions.append(_label(Vector2.ZERO, Vector2.ONE, 12))
		var label := _label(Vector2.ZERO, Vector2.ONE, 12)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		values.append(label)
	work_icon = TextureRect.new()
	work_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	work_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	work_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	work_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(work_icon)
	work_badge = _label(Vector2.ZERO, Vector2.ONE, 9)
	progress_bar = ProgressBar.new()
	progress_bar.show_percentage = false
	progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for key in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("00852b") if key == "fill" else Color("211b13")
		style.border_color = Color("b18b41")
		style.set_border_width_all(1)
		progress_bar.add_theme_stylebox_override(key, style)
	add_child(progress_bar)

func _frame(color: Color) -> Panel:
	var panel := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("b18b41")
	style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	return panel

func _label(pos: Vector2, dimensions: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position = pos; label.size = dimensions
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("f2df9a"))
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label

func set_ui_scale(s: float) -> void:
	scale = Vector2.ONE
	_scale_factor = s
	size = view.hud_metrics.details_frame.size
	backdrop.size = size
	view.hud_layout._decorate_frame(backdrop, view.hud_metrics.RIM * s)
	portrait_frame.position = Vector2(6, 6) * s
	view.hud_layout._decorate_frame(portrait_frame, 2 * s)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.hide()
	work_icon.position = Vector2(8, 93) * s
	work_icon.size = Vector2(40, 40) * s
	work_badge.position = Vector2(8, 123) * s
	work_badge.size = Vector2(40, 13) * s
	work_badge.add_theme_font_size_override("font_size", maxi(8, int(9 * s)))
	progress_bar.position = Vector2(7, 139) * s
	progress_bar.size = Vector2(114, 17) * s
	_layout_details()

func _layout_details() -> void:
	var s := _scale_factor
	portrait_frame.size = (Vector2(65,83) if _showing_officer else Vector2(49,59))*s
	portrait.position = portrait_frame.position + Vector2(2,2)*s
	portrait.size = portrait_frame.size - Vector2(4,4)*s
	faction_line.position = portrait.position+Vector2(0,portrait.size.y-2*s)
	faction_line.size = Vector2(portrait.size.x,2*s)
	var x := 73 if _showing_officer else 60
	var span := 124 - x
	var align := HORIZONTAL_ALIGNMENT_CENTER if _showing_officer else HORIZONTAL_ALIGNMENT_LEFT
	name_label.horizontal_alignment=align
	rank_label.horizontal_alignment=align
	name_label.position = Vector2(x,14 if _showing_officer else 8)*s
	rank_label.position = Vector2(x,43 if _showing_officer else 34)*s
	var rank_size:=maxi(9,roundi(14.5*s))
	var name_size:=maxi(9,roundi((16 if _showing_officer else 14.5)*s))
	rank_label.add_theme_font_override("font",Typography.line_font(Typography.text(),rank_size,19.5*s,0 if _showing_officer else roundi(12*s)))
	name_label.add_theme_font_override("font",Typography.line_font(Typography.headings(),name_size,23*s))
	rank_label.add_theme_constant_override("line_spacing",roundi(2*s))
	rank_label.add_theme_font_size_override("font_size",rank_size)
	name_label.add_theme_font_size_override("font_size",name_size)
	name_label.size = Vector2(span,24)*s
	rank_label.size = Vector2(span,43 if _showing_officer else 24)*s
	var pitch := 16.0 if _showing_officer else 14.0
	var words := maxi(8,roundi((14 if _showing_officer else 11)*s))
	var digits:=maxi(8,roundi(15*s)) if _showing_officer else words
	var caption_font:=Typography.line_font(Typography.text(),words,pitch*s,roundi(13*s) if _showing_officer else 0)
	var value_font:=Typography.line_font(Typography.numerals() if _showing_officer else Typography.text(),digits,pitch*s)
	# Leave six design pixels between the rows and the carved inner edge.
	# Keep the portrait full size and the four officer baselines equidistant.
	var row_end: float = size.y / s - view.hud_metrics.RIM - 6.0
	for i in range(values.size()):
		var top:float = row_end - (6-i)*pitch
		row_frames[i].position = Vector2(5,top)*s
		row_frames[i].size = Vector2(118,pitch)*s
		captions[i].position = Vector2(12 if _showing_officer else 8,top)*s
		values[i].position = Vector2(77 if _showing_officer else 54,top)*s
		values[i].horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _showing_officer else HORIZONTAL_ALIGNMENT_RIGHT
		values[i].add_theme_font_override("font",value_font)
		captions[i].add_theme_font_override("font",caption_font)
		captions[i].add_theme_color_override("font_color",Color("f6d27d"))
		values[i].add_theme_color_override("font_color",Color("fff8df"))
		values[i].add_theme_font_size_override("font_size",digits)
		captions[i].add_theme_font_size_override("font_size",words)
		values[i].size=Vector2(45 if _showing_officer else 66,pitch)*s
		captions[i].size=Vector2(60 if _showing_officer else 46,pitch)*s

func sync_selection() -> void:
	var selection: Array = host.queries.unit.selection_views()
	visible = not selection.is_empty()
	if not visible: return
	var u: Dictionary = selection[0]
	var leader: Dictionary = view.selection_info._officer_selection()
	if not leader.is_empty(): u = leader
	var officer: Dictionary = u.get("officer", {})
	work_icon.hide()
	work_icon.material = null
	view.command_catalog.decorate_sale(work_icon, false)
	work_badge.hide()
	work_badge.remove_theme_stylebox_override("normal")
	progress_bar.hide()
	for row in row_frames: row.show()
	for label in captions: label.show()
	for label in values: label.show()
	var original_officer: bool = not officer.is_empty()
	if _showing_officer != original_officer:
		_showing_officer=original_officer
		_layout_details()
	rank_label.visible=not officer.is_empty()
	if not officer.is_empty():
		var rank:String=host.queries.unit.officer_rank_name(officer)
		rank_label.text=Typography.officer_rank(rank)
		rank_label.tooltip_text="%d级 · %s" % [int(officer.level),rank]
	faction_line.hide()
	portrait.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if officer.is_empty():
		var painting:Texture2D = null if u.is_building else host.remaster_art.recruitment_portrait(int(u.unit))
		if painting!=null:
			# Portraits have their own painted palette. A separate edge shows
			# ownership without applying the field sprite shader to face or sky.
			portrait.texture=painting
			portrait.material=null
			faction_line.color=host.remaster_art.faction_color(int(u.owner))
			faction_line.show()
		else:
			portrait.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			portrait.texture = view.selection_info._unit_icon(u)
			var skin=view.unit_nodes(u).get("skin")
			portrait.material=skin.material if skin!=null else null
		name_label.text = str(u.name)
		detail.text = "已选 %d 个单位" % selection.size()
	else:
		portrait.texture = host.remaster_art.officer_texture(int(officer.index))
		portrait.material = null
		name_label.text = Typography.single_line(str(officer.get("name","")))
		detail.text = "官职 %s" % str(host.queries.unit.officer_rank_name(officer))
	var soldiers: int = host.queries.unit.team_soldiers(int(u.owner), int(officer.index)) if not officer.is_empty() else 0
	var titles := ["武力", "智力", "经验", "谋略", "士气", "兵数"]
	var data := [str(int(u.get("officer_might", 0))), str(int(u.get("officer_intellect", 0))),
		Progression.progress_text(officer), str(int(u.get("mou", 0))), str(int(u.get("display_morale", 70))), str(soldiers)]
	if original_officer:
		# The original field panel lists four values beneath the portrait.
		for row in row_frames: row.hide()
		for i in range(2):
			row_frames[i].hide()
			captions[i].hide()
			values[i].hide()
		titles[5] = "人数"
		data[2] = str(int(officer.get("exp", 0)))
	if officer.is_empty():
		titles = ["归属", "攻击力", "防御力", "射程", "视野", "携带"]
		var carry := 0
		for member in selection: carry += int(member.get("carry", 0))
		var commander: String = host.queries.unit.commander_name(int(u.owner), int(u.get("group_officer", -1)))
		data = [commander, str(int(u.attack)), str(int(u.defence)), str(int(u.atk_range)), str(int(u.vision)), str(carry)]
	if bool(u.is_building):
		_sync_building(u)
		return
	elif Roles.is_transport(int(u.unit)):
		titles=["生命","状态","载员","载员兵力","视野","装卸"]
		var status: String="卸载中" if str(u.state)=="unload" else ("航行中" if str(u.state)=="move" else "待命")
		data=["%d/%d"%[int(u.hp),int(u.maxhp)],status,"%d/16"%int(u.carry_n),str(int(u.carry_hp)),str(int(u.vision)),"载有部队" if int(u.carry_n)>0 else "空载"]
	for i in range(6):
		captions[i].text = titles[i]
		values[i].text = data[i]

func _sync_building(u: Dictionary) -> void:
	if int(u.unit) == 22:
		var titles := ["生命", "归属", "资源", "存量", "工作", "视野"]
		var data := ["%d/%d" % [int(u.hp),int(u.maxhp)], "中立" if int(u.owner)==0 else ("我方" if int(u.owner)==host.queries.player_owner else "敌方"), "金币" if int(u.unit) in [24,25] else "铁矿", str(int(u.get("stock",0))), "可采集" if float(u.get("stock",0))>0 else "已采空", str(int(u.vision))]
		for i in range(6):
			captions[i].text = titles[i]
			values[i].text = data[i]
	else:
		_sync_building_work(u)

func _sync_building_work(u: Dictionary) -> void:
	for row in row_frames: row.hide()
	for label in captions: label.hide()
	for label in values: label.hide()
	var site: bool = u.get("site", false)
	rank_label.visible = not site
	var level := clampi(int(host.queries.status.ai_level(int(u.owner))), 0, 3) if int(u.unit) in Config.HQ_TYPES else 0
	rank_label.text = ["一级", "二级", "三级", "四级"][level]
	if not site and int(u.unit) in Config.HQ_TYPES:
		# During research the field shows scaffolding. The portrait continues
		# to identify the last completed tier until that upgrade finishes.
		portrait.texture = host.remaster_art.unit_icon(int(u.unit), 2 * level)
	progress_bar.visible = site
	progress_bar.value = 100.0 * float(u.hp) / maxf(1.0, float(u.maxhp)) if site else 0.0
	var work: Dictionary = host.queries.unit.building_work(int(u.uid))
	var training: Dictionary = work.training
	if not training.is_empty():
		var capacity: float = host.queries.unit.unit_capacity(int(training.unit))
		var recruitment: Texture2D = host.remaster_art.recruitment_portrait(int(training.unit))
		work_icon.texture = recruitment if recruitment != null else host.remaster_art.unit_icon(int(training.unit))
		work_icon.material = null if recruitment != null else portrait.material
		work_icon.show()
		if int(u.unit) != 20:
			view.command_catalog.capacity_label(work_badge, int(capacity), _scale_factor)
		progress_bar.show()
		progress_bar.value = 100.0 * (1.0 - float(training.t) / maxf(1.0, float(capacity)))
	var research: Dictionary = work.research
	if not research.is_empty():
		var selling: bool = host.queries.commands.tech_is_sell(int(research.tech))
		if selling:
			work_icon.texture = view.command_catalog.work_icon(host.queries.commands.tech_row(int(research.tech)))
		else:
			work_icon.texture = host.remaster_art.technology_icon(int(research.tech), int(u.unit))
			if work_icon.texture == null: work_icon.texture = view.selection_info._unit_icon(u)
		view.command_catalog.decorate_sale(work_icon, selling)
		work_icon.show()
		progress_bar.show()
		progress_bar.value = 100.0 * float(research.t) / float(Technology.ticks())
