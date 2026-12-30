extends SceneTree
# REQ-006（review.md R-06）回归夹具：唯一战场矩形（HudMetrics）。
#
# 验收：640×480 / 1280×720 / 1600×900 / 窄窗口，四条地图边缘都能滚进**可操作**
# 战场矩形；小地图取景框与实际可见区域一致；矩形==视口时与旧公式逐值等价。
# 运行：隔离 APPDATA + --headless --path godot/chibi_remake \
#   --script ../../tools/gd/test_hud_metrics.gd   （**不带** --noview：活体接线也要验）

var _done := false

const HUD = preload("res://presentation/battle/hud/hud_metrics.gd")
const Type = preload("res://presentation/battle/hud/hud_typography.gd")

func _fits(label:Label,content:String) -> void:
	var face:=label.get_theme_font("font")
	var pixels:=label.get_theme_font_size("font_size")
	var lines:=content.split("\n")
	for line in lines:
		assert(face.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x<=label.size.x+0.5,
			"Clipped text %s at %s" % [content,label.size])
	assert(label.get_line_height()*lines.size()+label.get_theme_constant("line_spacing")*(lines.size()-1)<=label.size.y+0.5,
		"Clipped row %s at %s" % [content,label.size])

func _officer_labels(view) -> void:
	var panel = view.classic_panel
	assert(Type.single_line("刘  备")=="刘　备" and Type.single_line("夏侯惇")=="夏侯惇")
	assert(Type.officer_rank("屯骑中郎将")=="屯　骑\n中郎将")
	assert(Type.officer_rank("牙门将军")=="牙　门\n将　军")
	var officers:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/db/officers.json"))
	var people:=0
	for block in officers.blocks:
		for person in block.officers:
			_fits(panel.name_label,Type.single_line(person.name))
			people+=1
	assert(people==117)
	var grade:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/db/officer_progression.json"))
	for row in grade.gradeTable:
		for cell in row.cells:_fits(panel.rank_label,Type.officer_rank(cell.rank))
	for i in range(2,6):
		_fits(panel.captions[i],panel.captions[i].text)
		_fits(panel.values[i],"18888")
	assert(panel.backdrop.size.y-panel.values[5].get_rect().end.y>=view.ui_scale*8.0,"Officer row needs air above the inner frame")

func _header(view: Node2D) -> void:
	var vp: Vector2 = view.get_viewport_rect().size
	var centre := Vector2(vp.x, view.battle_rect().position.y) * 0.5
	var plate: Rect2 = view.banner_tex.get_global_rect()
	var well: Rect2 = view.chrome.cartouche
	assert(plate.get_center().is_equal_approx(centre))
	assert(well.get_center().is_equal_approx(centre) and is_equal_approx(well.size.x,plate.size.x))
	assert(well.encloses(plate))
	for i in 2:
		var left: Rect2 = view.res_slots[i].panel.get_global_rect()
		var right: Rect2 = view.res_slots[3-i].panel.get_global_rect()
		assert(((left.get_center()+right.get_center())*0.5).is_equal_approx(centre))
		assert(left.end.x<plate.position.x and right.position.x>plate.end.x)

func _sidebar(battle: Node2D) -> void:
	var view = battle.view
	var layout = view.hud_metrics
	var orders: Panel = view.ui_layer.get_node("OrdersFrame")
	var map_box: Rect2 = view.minimap_box.get_global_rect()
	var details: Rect2 = view.classic_panel.backdrop.get_global_rect()
	var commands: Rect2 = orders.get_global_rect()
	assert(map_box.is_equal_approx(layout.minimap_frame))
	assert(details.is_equal_approx(layout.details_frame))
	assert(commands.is_equal_approx(layout.actions_frame))
	assert(map_box.position.x==details.position.x and details.position.x==commands.position.x)
	assert(map_box.end.x==details.end.x and details.end.x==commands.end.x)
	var gap_left: float = map_box.position.x - view.battle_rect().end.x
	var gap_right: float = view.get_viewport_rect().size.x - map_box.end.x
	assert(absf(gap_left-gap_right)<=1.0)
	for edge:float in [gap_left,gap_right]:
		assert(absf(edge-7.0*view.ui_scale)<=1.0, "Right column should clear only the carving and its inner seam")
	assert(absf(map_box.size.x-128.0*view.ui_scale)<=0.5,"Narrowing the rail must not shrink the content")
	assert(map_box.end.y<details.position.y and details.end.y<commands.position.y)
	assert(absf((details.position.y-map_box.end.y)-(commands.position.y-details.end.y))<=1.0)
	assert(commands.end.y<battle.view.battle_rect().end.y)
	assert(orders.visible==view.classic_panel.visible)
	assert(map_box.encloses(view.minimap.get_global_rect()))
	assert(map_box.get_center().is_equal_approx(view.minimap.get_global_rect().get_center()))
	var pad: float = float(layout.RIM)*float(view.ui_scale)
	for i in 9:
		var r: Rect2 = layout.command_slot(i)
		assert(is_equal_approx(r.size.x,r.size.y) and commands.grow(-pad).encloses(r))
		assert(view.art_buttons[i].btn.get_global_rect().is_equal_approx(r))
		assert(view.art_buttons[i].control.get_global_rect().is_equal_approx(r))
		assert(view.art_buttons[9+i].btn.get_global_rect().is_equal_approx(r))
		if i<8:assert(view.art_buttons[18+i].btn.get_global_rect().is_equal_approx(r))
		if view.build_menu and view.cmd_buttons[i].visible:
			assert(view.cmd_buttons[i].get_global_rect().is_equal_approx(r))
		for j in i:assert(not r.intersects(layout.command_slot(j)))
	assert(layout.command_slot(4).get_center().is_equal_approx(commands.get_center()))
	for part in [view.classic_panel.portrait_frame,view.classic_panel.name_label,view.classic_panel.rank_label]:
		assert(details.encloses(part.get_global_rect()),str(part.get_global_rect()))
	for label in view.classic_panel.values+view.classic_panel.captions:
		if label.visible:assert(details.grow(-pad).encloses(label.get_global_rect()),str(label.get_global_rect()))

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		if not _done:
			printerr("HUD-METRICS TIMEOUT: 断言失败即此表现")
			quit(1))
	_run.call_deferred()

func _run() -> void:
	# ---- 纯函数：合成视口四档 ----
	var map_size := Vector2(4048, 3130)          # chibic1 实测
	for size in [Vector2(640, 480), Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(1560, 1440), Vector2(900, 700)]:
		var m = HUD.new()
		var s := clampf(minf(size.y / 480.0, size.x / 640.0), 0.5, 3.0)
		var panel_w := clampf(size.x * 0.235, 210.0 * s, 300.0 * s)
		m.update(size, 40.0 * s, 28.0 * s, 12.0 + panel_w, 25.0 * s)
		var rect: Rect2 = m.battle_rect
		# 写回的内缩量逐边正确，且矩形非零
		assert(is_equal_approx(rect.position.y, 40.0 * s), "顶栏内缩")
		assert(is_equal_approx(rect.position.x, 28.0 * s), "左条内缩")
		assert(is_equal_approx(rect.end.x, size.x - (12.0 + panel_w)), "右面板内缩")
		assert(rect.size.x > 0.0 and rect.size.y > 0.0, "矩形零尺寸（内缩吞满视口）")
		for zoom in [Vector2(1.0, 1.0), Vector2(2.0, 2.0)]:
			# 相机无论初始在哪，夹紧后战场矩形里可见的世界必须整块落在地图内
			for cam_pos in [Vector2.ZERO, Vector2(9999, -500), map_size, map_size * 0.5, Vector2(-3, 5)]:
				var p := HUD.clamp_world_pos(cam_pos, map_size, rect, size, zoom)
				var vis := HUD.visible_world_rect(p, rect, size, zoom)
				if rect.size.x / zoom.x < map_size.x:
					assert(vis.position.x >= -0.01 and vis.end.x <= map_size.x + 0.01, "右面板挡住的条带仍在地图外(%s)" % size)
				else:
					assert(is_equal_approx(vis.get_center().x, map_size.x * 0.5), "视野大于地图必须居中")
				if rect.size.y / zoom.y < map_size.y:
					assert(vis.position.y >= -0.01 and vis.end.y <= map_size.y + 0.01)
			# 四条边都能单独滚进战场矩形（验收矩阵：地图四边）
			var vl := HUD.visible_world_rect(Vector2(HUD.clamp_world_pos(Vector2(-1e5, 0), map_size, rect, size, zoom).x, 0.0), rect, size, zoom)
			assert(is_equal_approx(vl.position.x, 0.0), "左缘进不了战场矩形(%s)" % size)
			var vr := HUD.visible_world_rect(Vector2(HUD.clamp_world_pos(Vector2(1e5, 0), map_size, rect, size, zoom).x, 0.0), rect, size, zoom)
			assert(is_equal_approx(vr.end.x, map_size.x), "右缘进不了战场矩形(原缺陷 R-06)(%s)" % size)
			var pt := HUD.clamp_world_pos(Vector2(0, -1e5), map_size, rect, size, zoom)
			var vt := HUD.visible_world_rect(pt, rect, size, zoom)
			assert(is_equal_approx(vt.position.y, 0.0), "上缘进不了战场矩形(%s)" % size)
			var pb := HUD.clamp_world_pos(Vector2(0, 1e5), map_size, rect, size, zoom)
			var vb := HUD.visible_world_rect(pb, rect, size, zoom)
			assert(is_equal_approx(vb.end.y, map_size.y), "下缘进不了战场矩形(%s)" % size)
	print("HUD-METRICS PASS: four sizes, both zooms, four map edges enter the battle rect")

	# ---- 矩形==视口时与旧整视口公式逐值等价（digest 不变的保底）----
	var vp := Vector2(1600, 900)
	var zz := Vector2(1.5, 1.5)
	var cam0 := Vector2(1234, 567)
	var half := Vector2(vp.x / (2 * zz.x), vp.y / (2 * zz.y))
	var old_p := Vector2(
		clampf(cam0.x, half.x, map_size.x - half.x),
		clampf(cam0.y, half.y, map_size.y - half.y))
	var new_p := HUD.clamp_world_pos(cam0, map_size, Rect2(Vector2.ZERO, vp), vp, zz)
	assert(is_equal_approx(new_p.x, old_p.x) and is_equal_approx(new_p.y, old_p.y), "矩形==视口必须等价旧公式")

	# ---- 窄窗护栏：top+bottom 不得盖满半屏以上 ----
	var narrow = HUD.new()
	narrow.update(Vector2(900, 700), 400.0, 0.0, 0.0, 300.0)   # 400+300 > 700/2 → 底部被压回
	assert(narrow.battle_rect.size.y > 0.0, "护栏失效：矩形仍被吞满")
	print("HUD-METRICS PASS: old-formula equivalence, narrow-window guard")

	# ---- 活体接线：headless 带 view 启动 → main.tscn 的布局写回矩形并消费 ----
	var game := root.get_node("Game")
	game.current_map = "chibic1"
	var battle: Node2D = load("res://main.tscn").instantiate()
	root.add_child(battle)
	battle.set_process(false)
	await process_frame
	await process_frame
	var view = battle.view
	assert(view != null)
	var vsize: Vector2 = view.get_viewport_rect().size
	var vrect: Rect2 = view.battle_rect()
	assert(vrect.size.x > 0.0 and vrect.size.y > 0.0, "布局未写回战场矩形")
	assert(vrect.position.y > 0.0 and vrect.position.x > 0.0, "顶栏/左条内缩未写回")
	assert(vrect.end.x < vsize.x - 1.0, "右面板内缩未写回")
	assert(vrect.end.y < vsize.y - 1.0, "底栏内缩未写回")
	var info_rect: Rect2 = view.info.get_global_rect()
	assert(info_rect.position.y >= vrect.end.y - 0.5 and info_rect.end.y <= vsize.y + 0.5, "状态提示必须完整落在底栏，不能盖住战场")
	battle.show_debug = true
	view.update_hud_text()
	await process_frame
	var debug_rect: Rect2 = view.status_sub.get_global_rect()
	info_rect = view.info.get_global_rect()
	assert(debug_rect.position.y >= vrect.end.y - 0.5 and debug_rect.end.y <= info_rect.position.y + 0.5, "调试状态行必须留在底栏并位于反馈文字上方 debug=%s info=%s battle=%s viewport=%s" % [debug_rect, info_rect, vrect, vsize])
	assert(info_rect.position.y >= vrect.end.y - 0.5 and info_rect.end.y <= vsize.y + 0.5, "反馈文字不能压进游戏画面")
	battle.show_debug = false
	view.update_hud_text()
	# clamp_camera 消费同一矩形：乱置相机后被夹回矩形可表示范围
	view.cam.position = Vector2(-99999, 99999)
	view.clamp_camera()
	var visv := HUD.visible_world_rect(view.cam.position, view.battle_rect(), vsize, view.cam.zoom)
	assert(visv.position.x >= -0.5 and visv.end.y <= float(battle.map_data.terrainH) + 0.5, "夹边未按战场矩形生效")
	print("HUD-METRICS PASS: live battle_view writes and consumes the rect")
	if view.briefing.is_open:view.briefing.close()
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
	for dimensions in [Vector2i(640,480),Vector2i(1080,720),Vector2i(1280,720),Vector2i(1560,1440),Vector2i(1561,1025),Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160)]:
		root.size=dimensions
		await process_frame
		view.hud_layout._apply_metrics()
		battle.selected=[battle.world.command_groups.control_group_leader(1)]
		view.update_panel()
		await process_frame
		_header(view)
		_sidebar(battle)
		_officer_labels(view)
		battle.feedback_text="上船：点击我方运输船（陆军靠近后自动装载）"
		view.update_hud_text()
		var guide: Rect2=view.info.get_global_rect()
		assert(view.info.has_theme_stylebox_override("normal"))
		assert(guide.position.y>=view.battle_rect().end.y and guide.end.y<dimensions.y)
		assert(guide.end.x<dimensions.x and guide.size.x>guide.size.y)
		battle.feedback_text="训练完成"
		view.update_hud_text()
		assert(view.info.visible and view.info.size.x<guide.size.x)
		battle.feedback_text=""
		view.update_hud_text()
		assert(not view.info.visible)
		view.command_art._open_build_menu()
		view.update_panel()
		assert(view.build_menu)
		_sidebar(battle)
		view.build_menu=false
		battle.selected=[]
		view.update_panel()
		_sidebar(battle)
	print("HEADER PASS centred plaque, dragons and paired resource slots")
	print("SIDEBAR PASS eight viewports / three aligned frames / nine square controls / selection and construction")
	print("HUD TYPE PASS 117 names / 40 ranks / five-digit values / bottom padding")
	print("FOOTER CAPTION PASS text width / lower rail / no idle shade")
	battle.free()
	_done = true
	quit()
