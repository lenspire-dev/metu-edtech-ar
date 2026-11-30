class_name PokeButton
extends Node3D
## Parmak ucuyla basilan 3D buton (el takibi icin). Kumanda gerekmez.
## Ust yuzeyi yerel +Y'ye bakar. update_fingers() her karede parmak uclarinin dunya konumlariyla cagrilir.
## Ikonlu olabilir (ust yuzde piksel art ikon); o zaman yazi ust yuzde gosterilmez, sadece uzerine
## gelindiginde (set_hover) baslik olarak cikar. Uzaktan basma icin: ray_hit() + set_hover() + press().

signal pressed

const SIZE := Vector2(0.075, 0.075)  # m (x, z)
const HEIGHT := 0.018
const PRESS_DEPTH := 0.010           # parmak ust yuzeyden bu kadar asagi inince basilmis sayilir
const HOVER_HEIGHT := 0.03           # bu yukseklikten asagisi "yakin"
const COOLDOWN := 0.35
const MARGIN := 0.012           # parmak butonun kenarindan bu kadar tasarsa da sayilir (kolay basma)
const FLASH := 0.18             # basilinca kisa parlama (geri bildirim)

## flat: gercek bir yuzeyin (elde tutulan tahta) ustune yatan ince buton. Parmak yuzeye dokununca
## (parmak ucu eklemi yuzeyin ~8 mm ustunde) basilmis sayilir; yuzeyin icine girmek gerekmez.
var flat := false
const FLAT_CAP := 0.004
const FLAT_PRESS := 0.012       # ust yuzun bu kadar ustune inen parmak basmis sayilir
const FLAT_RELEASE := 0.025     # bu yukseklige cikinca birakilmis (titresim cift basmasin)
const FLAT_NEAR := 0.05

var text := ""
var color := Color8(70, 130, 220)
var icon: Texture2D

var _cap: MeshInstance3D
var _mat: StandardMaterial3D
var _label: Label3D
var _caption: Label3D           # ikonlu butonda: uzerine gelince cikan baslik
var _icon_sprite: Sprite3D
var _down := false
var _cool := 0.0
var _hover := false
var _flash := 0.0


func _init(p_text: String = "", p_color: Color = Color8(70, 130, 220), p_icon: Texture2D = null) -> void:
	text = p_text
	color = p_color
	icon = p_icon


func _ready() -> void:
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(SIZE.x + 0.008, 0.006, SIZE.y + 0.008)
	var basemat := StandardMaterial3D.new()
	basemat.albedo_color = Color8(28, 32, 40)
	bm.material = basemat
	base.mesh = bm
	base.position.y = 0.003
	add_child(base)

	_cap = MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(SIZE.x, _cap_h(), SIZE.y)
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = color
	cm.material = _mat
	_cap.mesh = cm
	_cap.position.y = _cap_h() / 2 + 0.006
	add_child(_cap)

	_label = Label3D.new()
	_label.font = IconText.ui_font()
	_label.text = text
	_label.font_size = 40
	_label.pixel_size = 0.0006
	_label.outline_size = 8
	_label.rotation_degrees = Vector3(-90, 0, 0)  # ust yuzeye yatik, okunur
	_label.position = Vector3(0, _cap_h() / 2 + 0.0005, 0)
	_cap.add_child(_label)

	if icon:
		_label.visible = false
		_icon_sprite = Sprite3D.new()
		_icon_sprite.texture = icon
		_icon_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_icon_sprite.shaded = false
		_icon_sprite.pixel_size = SIZE.x * 0.8 / icon.get_width()
		_icon_sprite.rotation_degrees = Vector3(-90, 0, 0)
		_icon_sprite.position = Vector3(0, _cap_h() / 2 + 0.0008, 0)
		_cap.add_child(_icon_sprite)
	_caption = Label3D.new()
	_caption.font = IconText.ui_font()
	_caption.text = text
	_caption.font_size = 44
	_caption.pixel_size = 0.0005
	_caption.outline_size = 10
	_caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_caption.no_depth_test = true
	_caption.position = Vector3(0, 0.07, 0)
	_caption.visible = false
	add_child(_caption)


func _process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
	if _flash > 0.0:
		_flash -= delta
		var k := clampf(_flash / FLASH, 0.0, 1.0)
		_cap.scale = Vector3.ONE * (1.0 + 0.15 * k)
		if _flash <= 0.0:
			_cap.scale = Vector3.ONE
			_refresh()


## fingers: parmak uclarinin dunya konumlari (gecersiz olanlar listeye konmaz).
func update_fingers(fingers: Array) -> void:
	var top := _cap_h() + 0.006
	var press_y := top + FLAT_PRESS if flat else top - PRESS_DEPTH
	var release_y := top + FLAT_RELEASE if flat else press_y
	var near_y := top + (FLAT_NEAR if flat else HOVER_HEIGHT)
	var near := false
	var press_now := false
	for f in fingers:
		var p: Vector3 = to_local(f)
		if absf(p.x) <= SIZE.x / 2 + MARGIN and absf(p.z) <= SIZE.y / 2 + MARGIN:
			if p.y < near_y and p.y > -0.04:
				near = true
			if p.y < (release_y if _down else press_y) and p.y > -0.04:
				press_now = true
	if press_now and not _down and _cool <= 0.0:
		_down = true
		_cool = COOLDOWN
		_start_flash()
		pressed.emit()
	elif not press_now:
		_down = false
	_cap.position.y = (_cap_h() / 2 + 0.006) - (0.0 if flat else (0.008 if _down else 0.0))
	_refresh(near)


func _cap_h() -> float:
	return FLAT_CAP if flat else HEIGHT


func _refresh(near := false) -> void:
	if _flash > 0.0:
		_mat.albedo_color = color.lightened(0.7)
	else:
		_mat.albedo_color = color.lightened(0.35) if (near or _down or _hover) else color
	if _caption:
		_caption.visible = _hover or (near and icon != null)


## Uzaktan (isin) uzerine gelme vurgusu: renk acilir, baslik gorunur.
func set_hover(on: bool) -> void:
	if on == _hover:
		return
	_hover = on
	_refresh()


## Isin (dunya) butonun ust yuzune degiyor mu? (uzaktan basma icin)
func ray_hit(origin_w: Vector3, dir_w: Vector3) -> bool:
	return ray_distance(origin_w, dir_w) >= 0.0


## Isinin butonun ust yuzune (biraz pay ile) degdigi noktaya dunya uzakligi; degmiyorsa -1.
func ray_distance(origin_w: Vector3, dir_w: Vector3) -> float:
	if not is_visible_in_tree():
		return -1.0
	var o := to_local(origin_w)
	var e := to_local(origin_w + dir_w)
	var d := e - o
	var top := _cap_h() + 0.006
	if absf(d.y) < 1e-6:
		return -1.0
	var t := (top - o.y) / d.y
	if t <= 0:
		return -1.0
	var p := o + d * t
	if absf(p.x) <= SIZE.x / 2 + 0.025 and absf(p.z) <= SIZE.y / 2 + 0.025:
		return (to_global(p) - origin_w).length()
	return -1.0


func set_label(t: String, c := Color(0, 0, 0, 0)) -> void:
	text = t
	if _label:
		_label.text = t
	if _caption:
		_caption.text = t
	if c.a > 0:
		color = c
		if _mat:
			_refresh()


func set_icon(tex: Texture2D) -> void:
	icon = tex
	if _icon_sprite:
		_icon_sprite.texture = tex


## Basildi (uzaktan basma, masaustu ve testler). Tek tetikleme cagiranin sorumlulugu.
func press() -> void:
	_start_flash()
	pressed.emit()


func _start_flash() -> void:
	_flash = FLASH
	Sfx.play(self, "tik")
	if _mat:
		_refresh()
