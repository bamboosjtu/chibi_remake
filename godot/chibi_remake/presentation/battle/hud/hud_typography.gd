extends RefCounted
## The portrait rail has three ideograph positions. A two-character name
## uses the outer pair. Rank names longer than three use a second line.
static var _script_face: SystemFont
static var _digits: SystemFont
static var _caption: SystemFont

static func _system(names: PackedStringArray) -> SystemFont:
	var font:=SystemFont.new()
	font.font_names=names
	if ResourceLoader.exists("res://assets/fonts/NotoSansCJKsc-Regular.otf"):
		font.fallbacks=[load("res://assets/fonts/NotoSansCJKsc-Regular.otf")]
	return font

static func headings() -> Font:
	if _script_face==null:
		_script_face=_system(PackedStringArray(["KaiTi","STKaiti","STKaiti SC","Noto Serif CJK SC"]))
	return _script_face

static func text() -> Font:
	if _caption==null:
		_caption=_system(PackedStringArray(["SimSun","STSong","Noto Serif CJK SC"]))
	return _caption

static func numerals() -> Font:
	if _digits==null:
		_digits=_system(PackedStringArray(["Cambria","Georgia","Times New Roman"]))
	return _digits

## CJK fallbacks contribute their full ascent and descent even for digits.
## Bound the line metrics without shrinking the ink or changing glyph widths.
static func line_font(face: Font, pixels: int, height: float, tracking := 0) -> Font:
	var excess:=maxi(0,ceili(face.get_height(pixels))-floori(height))
	if excess==0 and tracking==0:return face
	var font:=FontVariation.new()
	font.base_font=face
	font.spacing_glyph=tracking
	font.spacing_top=-(excess/2)
	font.spacing_bottom=-excess-font.spacing_top
	return font

static func single_line(value: String) -> String:
	var word:=value.replace(" ","").replace("　","")
	return word.left(1)+"　"+word.right(1) if word.length()==2 else word

static func officer_rank(value: String) -> String:
	var rank:=value.replace(" ","").replace("　","")
	if rank.length()<=3:return single_line(rank)
	return single_line(rank.left(2))+"\n"+single_line(rank.substr(2))

## The gold relief is part of the frame. Shade just the width of a live
## caption and stop above the lower rail. No separate always-on panel.
static func footer_caption(label: Label, band: Rect2, pixels: int, pad: int) -> void:
	if label==null:return
	var key: Array=[label.text,band,pixels,pad]
	if label.get_meta("footer_layout",[])==key:return
	label.set_meta("footer_layout",key)
	var face:=text()
	var available:=maxf(1.0,band.size.x-2*pad-2)
	var ink:=face.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	if ink>available:
		pixels=maxi(8,floori(pixels*available/ink))
		ink=face.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	label.add_theme_font_override("font",line_font(face,pixels,band.size.y-2))
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",Color("fff1c7"))
	label.add_theme_color_override("font_outline_color",Color("1c0f06"))
	label.add_theme_constant_override("outline_size",maxi(1,roundi(pixels*0.0625)))
	var backing:=StyleBoxFlat.new()
	backing.bg_color=Color("190b04df")
	backing.border_color=Color("b28642")
	backing.set_border_width_all(maxi(1,roundi(pixels/32.0)))
	backing.set_corner_radius_all(maxi(1,roundi(pixels/12.0)))
	backing.content_margin_left=pad
	backing.content_margin_right=pad
	backing.content_margin_top=0
	backing.content_margin_bottom=0
	label.add_theme_stylebox_override("normal",backing)
	label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	label.clip_text=true
	label.position=band.position
	label.size=Vector2(minf(ceili(ink)+2*pad+2,band.size.x),band.size.y)

static func clear_caption(label: Label) -> void:
	if label==null or not label.has_meta("footer_layout"):return
	label.remove_meta("footer_layout")
	label.remove_theme_stylebox_override("normal")
	label.remove_theme_font_override("font")
