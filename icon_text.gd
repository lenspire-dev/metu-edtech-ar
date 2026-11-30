class_name IconText
extends Node3D
## Icinde buton ikonlari olan 3B yazi. Metinde {oku}, {calistir}... yazilan yere o butonun ikonu (kendi
## renginde kare uzerinde) gelir; cocuk yazidaki ikonla matin onundeki butonu eslestirir.
## Satirlar "\n" ile; her satir ortalanir. anchor_bottom: son satir dugumun hizasinda, yazi yukari buyur
## (matin ustundeki yazilar mata gomulmesin). billboard: her karede kameraya doner.

const FONT_PATH := "res://assets/fonts/ui_font.tres"
static var ICONS := {}        # ad -> Texture2D (xr_main doldurur)
static var ICON_COLORS := {}  # ad -> Color (butonun rengi); alfa 0 = arka plan karesi yok
static var ICON_TINT := {}    # ad -> Color (ikonun kendi rengi; yoksa beyaz)
static var _font: Font

var text := "":
	set(v):
		if v != text:
			text = v
			_rebuild()
var font_size := 48
var pixel_size := 0.001
var modulate := Color(1, 1, 1)
var outline_size := 12
var billboard := true
var anchor_bottom := true
var no_depth_test := false
var pop := true                 # yazi degisince kucuk bir "pop" (buyuyup yerine oturur)
var _pop_tw: Tween
var _base_scale := Vector3.ZERO  # pop'un dondugu asil boyut (pop sirasinda tekrar degisirse kuculmesin)


static func ui_font() -> Font:
	if _font == null:
		_font = load(FONT_PATH)
	return _font


func _ready() -> void:
	_rebuild()


func _process(_delta: float) -> void:
	if not billboard or not is_visible_in_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var away := global_position - cam.global_position
	if away.length() < 0.001:
		return
	var s := global_transform.basis.get_scale()
	global_transform.basis = Basis.looking_at(away, Vector3.UP).scaled(s)  # +Z kameraya: yazi okunur


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for c in get_children():
		c.queue_free()
	if text == "":
		return
	if pop and is_inside_tree():
		if _pop_tw:
			_pop_tw.kill()
		if _base_scale == Vector3.ZERO:
			_base_scale = scale
		scale = _base_scale * 0.82
		_pop_tw = create_tween()
		_pop_tw.tween_property(self, "scale", _base_scale, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var font := ui_font()
	var lines := text.split("\n")
	var line_h := font_size * pixel_size * 1.35
	var icon_s := font_size * pixel_size * 1.25
	var n := lines.size()
	for li in n:
		var segs := _segments(lines[li])
		var widths := []
		var total := 0.0
		for sg in segs:
			var wv: float = icon_s * 1.15 if sg[0] == "icon" else font.get_string_size(sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * pixel_size
			widths.append(wv)
			total += wv
		var y := (n - 1 - li) * line_h if anchor_bottom else -li * line_h
		var x := -total / 2.0
		for k in segs.size():
			var sg: Array = segs[k]
			var wv: float = widths[k]
			if sg[0] == "icon":
				_add_icon(sg[1], Vector3(x + wv / 2.0, y, 0), icon_s)
			else:
				var lb := Label3D.new()
				lb.font = font
				lb.text = sg[1]
				lb.font_size = font_size
				lb.pixel_size = pixel_size
				lb.outline_size = outline_size
				lb.outline_modulate = Color(0.04, 0.06, 0.12)
				lb.modulate = modulate
				lb.no_depth_test = no_depth_test
				lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
				lb.position = Vector3(x, y, 0)
				add_child(lb)
			x += wv


## "Metin {ikon} metin" -> [["text", "Metin "], ["icon", "ikon"], ["text", " metin"]]
static func _segments(line: String) -> Array:
	var out := []
	var i := 0
	while i < line.length():
		var a := line.find("{", i)
		if a < 0:
			out.append(["text", line.substr(i)])
			break
		var b := line.find("}", a)
		if b < 0:
			out.append(["text", line.substr(i)])
			break
		if a > i:
			out.append(["text", line.substr(i, a - i)])
		var name := line.substr(a + 1, b - a - 1)
		if ICONS.has(name):
			out.append(["icon", name])
		else:
			out.append(["text", line.substr(a, b - a + 1)])
		i = b + 1
	return out


func _add_icon(name: String, pos: Vector3, s: float) -> void:
	var holder := Node3D.new()
	holder.position = pos
	add_child(holder)
	var bgc: Color = ICON_COLORS.get(name, Color8(60, 70, 90))
	if bgc.a > 0.0:
		var bg := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(s, s)
		bg.mesh = qm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = bgc
		m.no_depth_test = no_depth_test
		bg.material_override = m
		holder.add_child(bg)
	var sp := Sprite3D.new()
	var tex: Texture2D = ICONS[name]
	sp.texture = tex
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sp.shaded = false
	sp.no_depth_test = no_depth_test
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sp.pixel_size = s * 0.82 / tex.get_width()
	sp.modulate = ICON_TINT.get(name, Color(1, 1, 1))
	sp.position = Vector3(0, 0, 0.001)
	holder.add_child(sp)
