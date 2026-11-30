extends Node3D
## Quest 3S ana sahnesi: passthrough + el takibi.
## - SEC / OTO / TASI matin sag on kosesinin onunde (sagdan sola TASI, OTO, SEC), ikonlu. Uzaktan basilir:
##   sag elinle butonu goster (isik), buton parlar ve adini gosterir, cimdik yap. Parmakla dokunmak da olur.
## - OKU / CALISTIR / SIFIRLA / KAMERA sol bilekte, buyuk ve aralikli; sag isaret parmagiyla basilir.
## - Mat yerlestirme (TASI): sag elle cimdik yap (basparmak + isaret), tutarken elini kaydir = mat kayar,
##   elini cevir = mat doner, yukari/asagi = yukseklik (yere yaklasinca yere yapisir). Bitince ONAYLA.
##   Uygulama acilinca mat onunde yerde belirir ve onay bekler; onaylanmadan oyun baslamaz.
## - SEC: uzaktan kare secimi. Sag elle yerdeki matin bir kosesini goster, cimdik yap, karsi koseye
##   surukle, birak: secilen karenin kosegeni matin yerini, boyutunu ve donusunu belirler.
## - OTO: gozluk kamerasindan mati bulup otomatik yerlestirir (PC gerekmez), sonra onay ister.
##   Onaydan once TASI ile duzeltirsen fark ogrenilir; sonraki OTO'lar daha isabetli olur.
## - Acilista mat gorunmez; onde buyuk bir BASLA butonu vardir. Basinca mat gelir.
## - OKU: basinca 2 sn geri sayar, sonra o an BAKILAN yerdeki komut bloklarini (ornegin elde tutulan
##   tahtanin ustundekileri) okur ve program listesine yazar (emin olunamayanlar "?"). Sonra CALISTIR.
## - OTO da basinca 2 sn geri sayar, sonra mati bulup yerlestirir.
## - KAMERA: gelistirme araci (kamera karelerini Wi-Fi ile PC'ye gonderir).
## OpenXR yoksa (masaustu) yedek kamera + klavye: oklar, Backspace, Enter, R.

const MAT_SIZE := 1.0           # m (Board 7 x 1/7 m)
const MAT_AHEAD := 1.0          # ilk yerlesim: mat merkezinin bastan yatay uzakligi (yerde)
const MAX_PROGRAM := 24

# SEC (uzaktan kare)
const SELECT_MIN_DIAG := 0.4    # bundan kisa kosegen gecersiz (m)
# OTO ogrenme
const CONFIG_PATH := "user://kayip_balik.cfg"
const LEARN_RATE := 0.7
const LEARN_MAX := 0.3          # bundan buyuk duzeltmeler (yanlis tespit) ogrenilmez (m)

# cimdikle tasima
const PINCH_ON := 0.032         # basparmak-isaret ucu mesafesi: bunun altinda cimdik basladi
const PINCH_OFF := 0.050        # bunun ustunde birakildi
const FLOOR_SNAP := 0.04        # mat yere bu kadar yaklasinca yere yapisir (local-floor: zemin y = 0)

# bilek paneli
const MAT_BTN_SCALE := 1.4      # mat butonlari 7.5 cm -> 10.5 cm
## Elde tutulan program tahtasi (MDF, A4, yatay). OKU'da gozun onunde bu boyutta bir cerceve cikar.
const BOARD_W := 0.297
const BOARD_H := 0.21
## OKU cercevesi (basa sabit): gozden READ_FRAME_D ileride, biraz asagida; tahta rahat tutulunca icine girer.
const READ_FRAME_D := 0.5
const READ_FRAME_Y := -0.10
const READ_FRAME_W := 0.38
const READ_FRAME_H := 0.27
const READ_COUNTDOWN := 3.0     # cerceve gorununce tahtayi yerlestirmek icin sure
const ROI_GROW := [0.25, 0.5]   # kamerada cerceve bolgesi bu oranlarda buyutulerek aranir (kalibrasyon payi)
const DEFAULT_CAM_HINT := {"hfov": 90.0, "pitch": -10.0}  # OTO hic yapilmadiysa kamera modeli
var _read_frame: Node3D

var xr: XRInterface
var game: Game
var table: Node3D               # Board'un ebeveyni; yerlestirme sadece bunu tasir
var origin: XROrigin3D
var camera: Camera3D
var program: Array[String] = []

var moving := false             # TASI modu: onay bekleniyor
var selecting := false          # SEC modu

var _buttons: Array[PokeButton] = []
var _btn := {}                  # yazi -> buton
var _panel: Node3D
var _program_label: IconText
var _hint_label: IconText
var _status_label: IconText
var _frame_outline: Node3D      # TASI modunda matin cevresinde sari cerceve
var _finger_dots: Array[MeshInstance3D] = []
var _placed := false
var _frames := 0
var _xr_active := false

# cimdik
var _pinching := false
var _drag_start_hand := Transform3D()
var _drag_start_table := Transform3D()

# SEC
var _sel_dragging := false
var _sel_a := Vector3.ZERO
var _sel_cursor: MeshInstance3D
var _sel_outline: Node3D

# OTO
var _oto_busy := false
var _oto_recent := false        # son yerlesim OTO'dan geldi ve otomatik onaylandi (TASI ile duzeltilirse ogrenilir)
var _oto_pending := false       # son yerlesim OTO'dan geldi, onay bekliyor (ogrenme icin)
var _oto_detected := Transform3D()
var _oto_head_yaw := 0.0
var _surface_y := -1.0          # OTO'nun buldugu mat yuzeyi yuksekligi (TASI bu yuzeye yapisir)
var corrections := {}           # kamera -> ogrenilmis duzeltme (kafa yonune gore, m)
var cam_hints := {}             # kamera -> ogrenilmis {hfov, pitch}
var _oto_cam := "0"             # son OTO hangi kameranin karesiyle yapildi
## birincil kamera ("0") icin kisayollar
var correction: Vector3:
	get: return corrections.get("0", Vector3.ZERO)
	set(v): corrections["0"] = v
var cam_hint: Dictionary:
	get: return cam_hints.get("0", {})
	set(v): cam_hints["0"] = v
var qcam: QuestCamera           # gozluk kamerasi (KAMERA, OTO ve OKU ortak)
var _read_busy := false
var _unsure: Array[bool] = []   # okunan programda emin olunamayan adimlar
var started := false            # BASLA'ya basildi mi
var _start_btn: PokeButton
var _mat_ui: Node3D             # matin sag onundeki butonlar (mati takip eder, mat gizliyken de gorunur)
var _mat_buttons: Array[PokeButton] = []
var _far_pinch := false         # uzaktan basma: cimdik su an kapali mi
var _consume_pinch := false     # bu cimdik bir butona basti; tasima/secim baslatmasin
var _count_label: Label3D       # gozun onunde geri sayim
var ICON := {}
const COUNTDOWN := 2.0          # OKU / OTO: basildiktan sonra bekleme (sn)
const READ_CONF_OK := 0.05      # bunun altindaki okumalar "emin degil" (kirmizi)

# kamera denemesi
var _cam_quad: MeshInstance3D
var _cam_info: Label3D


func _ready() -> void:
	_setup_xr()
	_setup_world()

	table = Node3D.new()
	table.name = "Table"
	add_child(table)

	game = Game.new()
	game.name = "Game"
	add_child(game)
	game.setup(table, Game.LEVEL_5)
	game.status_changed.connect(func(t): _status_label.text = t)
	game.step_changed.connect(_highlight_step)
	game.step_failed.connect(_fail_at)
	game.won.connect(_on_won)

	for n in ["tasi", "oto", "sec", "oku", "calistir", "sifirla", "kamera", "onayla", "ok", "debug", "basla", "geri", "ileri", "ekle", "liste", "iptal", "yildiz", "yildiz_bos"]:
		ICON[n] = load("res://assets/icons/%s.png" % n)
	IconText.ICONS = ICON
	IconText.ICON_COLORS = {"oku": COLOR_OKU, "calistir": COLOR_CALISTIR, "sifirla": COLOR_SIFIRLA, "tasi": COLOR_TASI,
		"oto": COLOR_OTO, "sec": COLOR_SEC, "onayla": COLOR_GIR, "geri": COLOR_NAV, "ileri": COLOR_NAV, "liste": COLOR_NAV,
		"ekle": COLOR_EKLE, "iptal": COLOR_IPTAL, "debug": COLOR_KAMERA, "basla": Color8(60, 170, 80),
		"yildiz": Color(0, 0, 0, 0), "yildiz_bos": Color(0, 0, 0, 0)}
	IconText.ICON_TINT = {"yildiz": COLOR_YILDIZ, "yildiz_bos": Color8(120, 130, 150)}
	Sfx._pool(self)  # ses havuzu (ilk seste hazir olsun)
	_build_status()
	_build_outline()
	_build_mat_buttons()
	_build_panel()
	_build_level_select()
	_build_countdown()
	_build_read_frame()
	_build_camera_view()
	qcam = QuestCamera.new()
	qcam.name = "QuestCamera"
	add_child(qcam)
	_build_select_visuals()
	_build_ray()
	# arka plan is parcaciklari ayni anda yuklemeye kalkmasin: sablonlar / tablolar simdi
	BlockReader._load_templates()
	BlockReader._load_block_templates()
	QrDecoder._gf_init()
	_build_start_button()
	_load_config()
	_refresh_program()
	table.visible = false  # BASLA'ya basilana kadar mat gorunmez
	_mat_ui.visible = false
	if not _xr_active:
		_place_start_button(camera.global_transform)


# --- XR -------------------------------------------------------------------

func _setup_xr() -> void:
	origin = XROrigin3D.new()
	add_child(origin)
	xr = XRServer.find_interface("OpenXR")
	if xr and xr.is_initialized():
		_xr_active = true
		var cam := XRCamera3D.new()
		origin.add_child(cam)
		camera = cam
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().transparent_bg = true
		xr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
		for i in 2:
			_finger_dots.append(_make_sphere(0.006, Color8(255, 255, 255)))
	else:
		push_warning("OpenXR yok: masaustu yedek modu (klavye).")
		camera = Camera3D.new()
		origin.add_child(camera)
		camera.position = Vector3(0, 1.4, 0)
		camera.rotation_degrees = Vector3(-38, 0, 0)
		camera.near = 0.02


func _setup_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	add_child(sun)
	var env := Environment.new()
	if _xr_active:
		env.background_mode = Environment.BG_CLEAR_COLOR
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.16, 0.17, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _process(delta: float) -> void:
	if not _xr_active:
		return
	_frames += 1
	var left := _hand("/user/hand_tracker/left")
	var right := _hand("/user/hand_tracker/right")
	_update_hand_fallback(delta)  # sanal eller (BASLA'dan once de)
	if not started:
		# bas pozu gecerli olunca BASLA butonunu onune koy; iki elin isaret parmagi da basabilir
		if not _start_btn.visible and _frames > 30 and camera.global_position.y > 0.3:
			_place_start_button(camera.global_transform)
		var tips0 := []
		for hnd in [left, right]:
			if hnd.has("index"):
				tips0.append(hnd["index"])
		_start_btn.update_fingers(tips0)
		_update_far_press(right)
		return
	var tips := [left.get("index"), right.get("index")]
	for i in 2:
		_finger_dots[i].visible = tips[i] != null
		if tips[i] != null:
			_finger_dots[i].global_position = tips[i]
	var all_tips: Array = []
	for t in tips:
		if t != null:
			all_tips.append(t)
	for b in _buttons:
		b.update_fingers(all_tips if _panel.visible else [])
	for b in _sel_buttons:
		b.update_fingers(all_tips if _sel_ui.visible else [])
	for b in _mat_buttons:
		b.update_fingers(all_tips)
	_update_far_press(right)
	if _consume_pinch:
		return  # bu cimdik bir butona basti
	if moving:
		_update_pinch(right)
	elif selecting:
		_update_select(right)


## Bir elin isaret ucu, basparmak ucu, bilek ve avuc (dunya). Izlenmiyorsa bos sozluk.
func _hand(path: String) -> Dictionary:
	var t := XRServer.get_tracker(path) as XRHandTracker
	if not t or not t.has_tracking_data:
		return {}
	var out := {}
	var g := origin.global_transform
	var J := {"index": XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP, "thumb": XRHandTracker.HAND_JOINT_THUMB_TIP,
		"wrist": XRHandTracker.HAND_JOINT_WRIST, "palm": XRHandTracker.HAND_JOINT_PALM}
	for k in J:
		var flags := t.get_hand_joint_flags(J[k])
		if flags & XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID:
			var xf := g * t.get_hand_joint_transform(J[k])
			out[k] = xf.origin if k in ["index", "thumb"] else xf
	return out


# --- sanal eller --------------------------------------------------------------
## Meta'nin kendi el modeli (XR_FB_hand_tracking_mesh): gozluk eklemleri dogrudan isler. Gercek el
## acik mavi. Model gorunmuyorsa eklemlerden cizilen el (cubuk + eklem toplari).
const HAND_COLOR := Color(0.8, 0.9, 1.0)
const HAND_CHAINS := [[1, 2, 3, 4, 5], [1, 6, 7, 8, 9, 10], [1, 11, 12, 13, 14, 15], [1, 16, 17, 18, 19, 20], [1, 21, 22, 23, 24, 25]]
var _hand_meshes: Array = []        # OpenXRFbHandTrackingMesh (sol, sag)
var _hand_mesh_ok := false
var _stick_hands: Array = []        # yedek: [el][parca] MeshInstance3D
var _hands_ready := false
func _setup_hands() -> void:
	_hands_ready = true
	if not ClassDB.class_exists("OpenXRFbHandTrackingMesh"):
		return  # Meta el modeli yok: sadece cizilen el
	var mat := StandardMaterial3D.new()
	mat.albedo_color = HAND_COLOR
	mat.rim_enabled = true
	mat.rim = 0.6
	mat.roughness = 0.6
	for h in 2:
		var path := "/user/hand_tracker/left" if h == 0 else "/user/hand_tracker/right"
		var node := XRNode3D.new()
		node.tracker = path
		node.show_when_tracked = true
		origin.add_child(node)
		var mesh := OpenXRFbHandTrackingMesh.new()
		mesh.hand = h
		mesh.material = mat
		node.add_child(mesh)
		var mod := XRHandModifier3D.new()
		mod.hand_tracker = path
		mesh.add_child(mod)
		_hand_meshes.append(mesh)


## Her el icin: Meta modeli GERCEKTEN elin yerinde gorunuyorsa o; degilse eklemlerden cizilen el.
## (Model olusmus ama gorunmuyor / yanlis yerde olabilir: v1.10'da eller hic gorunmedi.)
func _update_hand_fallback(_delta: float) -> void:
	if not _hands_ready:
		_setup_hands()  # ilk karede kurulur (v1.10-1.11'de kurulum cagrisi hic yapilmiyordu)
	if _stick_hands.is_empty():
		_build_stick_hands()
	var any_meta := false
	for h in 2:
		var t := XRServer.get_tracker("/user/hand_tracker/left" if h == 0 else "/user/hand_tracker/right") as XRHandTracker
		var ok := t != null and t.has_tracking_data
		var meta_ok := ok and h < _hand_meshes.size() and _meta_hand_visible(h, t)
		any_meta = any_meta or meta_ok
		var parts: Array = _stick_hands[h]
		var k := 0
		for chain in HAND_CHAINS:
			for j in chain.size() - 1:
				var seg: MeshInstance3D = parts[k]
				k += 1
				seg.visible = ok and not meta_ok
				if seg.visible:
					var a := origin.global_transform * t.get_hand_joint_transform(chain[j]).origin
					var b := origin.global_transform * t.get_hand_joint_transform(chain[j + 1]).origin
					_place_segment(seg, a, b)
		for jn in range(k, parts.size()):  # eklem toplari
			var ball: MeshInstance3D = parts[jn]
			ball.visible = ok and not meta_ok
			if ball.visible:
				ball.global_position = origin.global_transform * t.get_hand_joint_transform(jn - k + 1).origin
	_hand_mesh_ok = any_meta


## Meta el modeli gorunur ve bileğin 15 cm yakininda mi?
func _meta_hand_visible(h: int, t: XRHandTracker) -> bool:
	var m: OpenXRFbHandTrackingMesh = _hand_meshes[h]
	var mi := m.get_mesh_instance()
	if mi == null or not mi.is_visible_in_tree() or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return false
	var wrist := origin.global_transform * t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_WRIST).origin
	var c := mi.global_transform * mi.get_aabb().get_center()
	return c.distance_to(wrist) < 0.15


## Hata ayiklama (DEBUG yuklemesi): eller neden gorunmuyor?
func hands_debug() -> Dictionary:
	var out := {}
	for h in 2:
		var d := {}
		var t := XRServer.get_tracker("/user/hand_tracker/left" if h == 0 else "/user/hand_tracker/right") as XRHandTracker
		d["izleniyor"] = t != null and t.has_tracking_data
		if h < _hand_meshes.size():
			var m: OpenXRFbHandTrackingMesh = _hand_meshes[h]
			var mi := m.get_mesh_instance()
			d["model_var"] = mi != null
			d["dugum_gorunur"] = (m.get_parent() as Node3D).visible
			d["kemik_sayisi"] = m.get_bone_count()
			if mi != null:
				d["model_gorunur"] = mi.is_visible_in_tree()
				d["yuzey"] = mi.mesh.get_surface_count() if mi.mesh else -1
				d["model_merkez"] = str(mi.global_transform * mi.get_aabb().get_center())
			if d.izleniyor:
				d["bilek"] = str(origin.global_transform * t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_WRIST).origin)
				d["meta_gorunuyor"] = _meta_hand_visible(h, t)
		out["sol" if h == 0 else "sag"] = d
	return out


func _build_stick_hands() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.9, 1.0)
	mat.rim_enabled = true
	mat.rim = 0.5
	for h in 2:
		var parts := []
		for chain in HAND_CHAINS:
			for j in chain.size() - 1:
				var seg := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.007
				cm.bottom_radius = 0.008
				cm.height = 1.0
				cm.radial_segments = 8
				cm.rings = 1
				cm.material = mat
				seg.mesh = cm
				seg.visible = false
				add_child(seg)
				parts.append(seg)
		for jn in 25:  # eklem toplari (bilek..serce parmak ucu)
			var ball := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.009
			sm.height = 0.018
			sm.radial_segments = 8
			sm.rings = 4
			sm.material = mat
			ball.mesh = sm
			ball.visible = false
			add_child(ball)
			parts.append(ball)
		_stick_hands.append(parts)


## Silindir parcayi a-b arasina yerlestir (boy = uzunluk).
func _place_segment(seg: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var v := b - a
	var L := maxf(v.length(), 0.017)
	var y := v.normalized() if v.length() > 1e-5 else Vector3.UP
	var x := y.cross(Vector3.UP)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y).normalized()
	seg.global_transform = Transform3D(Basis(x, y * L, z), (a + b) / 2.0)


# --- sol bilek paneli -------------------------------------------------------

# --- TASI: cimdikle tutup tasima -------------------------------------------

func start_move(hint := "") -> void:
	selecting = false
	_sel_dragging = false
	_sel_outline.visible = false
	_sel_cursor.visible = false
	moving = true
	_pinching = false
	table.visible = true
	_frame_outline.visible = true
	game.reset()
	_btn["TAŞI"].set_label("TAMAM", Color8(46, 184, 92))
	_btn["TAŞI"].set_icon(ICON["onayla"])
	if hint != "":
		_set_hint(hint)
	else:
		_set_hint("Matı taşı: çimdikle tut ve kaydır.\nGerçek matın üstüne gelince {onayla} bas.", "mat_tasi")


func confirm_move() -> void:
	if _oto_pending:
		_learn_from_confirm()
	_oto_recent = false
	moving = false
	_pinching = false
	_frame_outline.visible = false
	_btn["TAŞI"].set_label("TAŞI", COLOR_TASI)
	_btn["TAŞI"].set_icon(ICON["tasi"])
	_set_hint("")
	game._set_status("Mat hazır!", "mat_hazir")
	Sfx.play(self, "tamam")
	if not _select_started:
		_select_started = true
		_enter_select()  # ilk yerlesimden sonra: level secimi


func _toggle_move() -> void:
	if moving:
		confirm_move()
	else:
		_oto_pending = _oto_recent  # OTO yerlesimini elle duzeltiyor: ONAYLA'da fark ogrenilsin
		start_move()


func _update_pinch(right: Dictionary) -> void:
	if not (right.has("index") and right.has("thumb") and right.has("palm")):
		if _pinching:
			end_drag()
		return
	var d: float = right["index"].distance_to(right["thumb"])
	var palm: Transform3D = right["palm"]
	if not _pinching and d < PINCH_ON:
		var mid: Vector3 = (right["index"] + right["thumb"]) / 2.0
		begin_drag(palm)
	elif _pinching and d > PINCH_OFF:
		end_drag()
	elif _pinching:
		update_drag(palm)


## Elin yatay yon acisi (avucun parmaklara dogru -Z ekseni yere izdusumu).
static func hand_yaw(h: Transform3D) -> float:
	var f := -h.basis.z
	return atan2(-f.x, -f.z)


func begin_drag(hand: Transform3D) -> void:
	_pinching = true
	_drag_start_hand = hand
	_drag_start_table = table.global_transform


## Elin baslangica gore kaymasi mati kaydirir; yon degisimi mati merkezi etrafinda dondurur.
func update_drag(hand: Transform3D) -> void:
	var dpos := hand.origin - _drag_start_hand.origin
	var dyaw := wrapf(hand_yaw(hand) - hand_yaw(_drag_start_hand), -PI, PI)
	var t := _drag_start_table
	var center := t * Vector3(MAT_SIZE / 2, 0, MAT_SIZE / 2)
	var rot := Basis(Vector3.UP, dyaw)
	var new_center := center + dpos
	if absf(new_center.y) < FLOOR_SNAP:
		new_center.y = 0.0  # yere yapis
	elif _surface_y > 0.0 and absf(new_center.y - _surface_y) < FLOOR_SNAP:
		new_center.y = _surface_y  # OTO'nun buldugu yuzeye (platform/masa) yapis
	var b := rot * t.basis
	var corner := new_center - b * Vector3(MAT_SIZE / 2, 0, MAT_SIZE / 2)
	_set_table(Transform3D(b, corner))


func end_drag() -> void:
	_pinching = false


# --- SEC: uzaktan kare secimi ---------------------------------------------

func start_select() -> void:
	moving = false
	_pinching = false
	_oto_pending = false
	_oto_recent = false
	_frame_outline.visible = false
	_btn["TAŞI"].set_label("TAŞI", COLOR_TASI)
	_btn["TAŞI"].set_icon(ICON["tasi"])
	selecting = true
	_sel_dragging = false
	table.visible = false  # gercek mat net gorunsun
	game.reset()
	_set_hint("Matın bir köşesini göster.\nÇimdikle tut, karşı köşeye çek, bırak.", "mat_sec")


func _update_select(right: Dictionary) -> void:
	if not (right.has("index") and right.has("thumb")):
		_sel_cursor.visible = false
		return
	var mid: Vector3 = (right["index"] + right["thumb"]) / 2.0
	var hit = ray_floor_hit()
	_sel_cursor.visible = hit != null
	if hit == null:
		return
	_sel_cursor.global_position = hit
	var d: float = right["index"].distance_to(right["thumb"])
	if not _sel_dragging and d < PINCH_ON:
		begin_select(hit)
	elif _sel_dragging and d > PINCH_OFF:
		end_select(hit)
	elif _sel_dragging:
		update_select(hit)


## Kosegeni a-b olan karenin 4 kosesi (cevre sirasiyla, yerde).
static func square_from_diagonal(a: Vector3, b: Vector3) -> Array:
	a.y = 0.0
	b.y = 0.0
	var c := (a + b) / 2.0
	var h := (b - a) / 2.0
	var p := Vector3(-h.z, 0, h.x)
	return [a, c + p, b, c - p]


func begin_select(p: Vector3) -> void:
	_sel_dragging = true
	_sel_a = p
	update_select(p)


func update_select(p: Vector3) -> void:
	var q := square_from_diagonal(_sel_a, p)
	_sel_outline.visible = true
	for i in 4:
		_set_bar(_sel_outline.get_child(i), q[i], q[(i + 1) % 4])


func end_select(p: Vector3) -> void:
	_sel_dragging = false
	_sel_outline.visible = false
	var diag := Vector2(p.x - _sel_a.x, p.z - _sel_a.z).length()
	if diag < SELECT_MIN_DIAG:
		_set_hint("Biraz daha büyük çiz:\nbir köşeden karşı köşeye.", "mat_sec_buyuk")
		return
	var q := square_from_diagonal(_sel_a, p)
	_set_table(MatDetector._board_transform(q, camera.global_position, MAT_SIZE))
	table.visible = true
	start_move("Mat buraya geldi.\nDoğruysa {onayla} bas.")
	Sfx.say(self, "mat_onayla")


func _set_bar(bar: MeshInstance3D, p: Vector3, q: Vector3) -> void:
	var v := q - p
	var L := v.length()
	if L < 0.001:
		bar.visible = false
		return
	bar.visible = true
	var x := v / L
	var z := x.cross(Vector3.UP).normalized()
	bar.global_transform = Transform3D(Basis(x * L, Vector3.UP, z), (p + q) / 2.0 + Vector3(0, 0.005, 0))


func _build_select_visuals() -> void:
	_sel_cursor = _make_sphere(0.02, Color8(255, 210, 40))
	_sel_outline = Node3D.new()
	add_child(_sel_outline)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color8(255, 210, 40)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 4:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1, 0.01, 0.015)
		bm.material = m
		bar.mesh = bm
		_sel_outline.add_child(bar)
	_sel_outline.visible = false


# --- OKU: program seridindeki bloklari kameradan okuma ------------------------

func start_read() -> void:
	if _read_busy:
		return
	_read_busy = true
	Sfx.say(self, "tahtayi_tut")
	_read_frame.scale = Vector3.ONE
	_read_frame.visible = true
	var shots := await _capture_after_countdown("Tahtayı çerçeveye tut", READ_COUNTDOWN)
	_read_frame.visible = false
	if shots.is_empty():
		game._set_status("Kamera açılmadı. Tekrar {oku} bas.", "kamera_yok")
		_read_busy = false
		return
	var best := {}
	var best_shot := {}
	for sh in shots:
		if sh.planes.is_empty():
			continue
		var ref: Image = sh.planes.get("y", sh.planes.get("rgb"))
		if ref == null:
			continue
		var base := frame_roi(sh.cam, ref.get_width(), ref.get_height())
		var planes: Dictionary = sh.planes
		game._set_status("Okuyorum...", "okuyorum")
		var r: Dictionary = await run_bg(func(): return read_rois(planes, base))
		if best.is_empty() or _read_score(r) > _read_score(best):
			best = r
			best_shot = sh
	if best.is_empty():
		game._set_status("Göremedim. Tekrar {oku} bas.", "goremedim")
		_read_busy = false
		return
	_apply_read(best)
	if best.get("image") is Image:
		_upload("oku_%d.png" % Time.get_ticks_msec(), (best.image as Image).save_png_to_buffer())
	if best_shot.get("image") is Image and best.has("roi"):  # cerceve kamerada nereye dustu (ayar icin)
		_upload("okuroi_%d.png" % Time.get_ticks_msec(), roi_preview(best_shot.image, best.roi).save_png_to_buffer())
	_read_busy = false


## Sadece OKU cercevesinin kameradaki bolgesinde oku (kalibrasyon payi icin buyutulmus; bulamazsa daha da).
func read_in_frame(planes: Dictionary, cam := "0") -> Dictionary:
	var ref: Image = planes.get("y", planes.get("rgb"))
	if ref == null:
		return {"dirs": [], "confs": [], "reason": "görüntü yok"}
	return read_rois(planes, frame_roi(cam, ref.get_width(), ref.get_height()))


## Cerceve bolgesinde (kalibrasyon payi icin buyutulerek) oku. Sahneye dokunmaz: arka planda calisabilir.
static func read_rois(planes: Dictionary, base: Rect2) -> Dictionary:
	var ref: Image = planes.get("y", planes.get("rgb"))
	var r := {}
	for g in ROI_GROW:
		var roi := base.grow_individual(base.size.x * g, base.size.y * g, base.size.x * g, base.size.y * g)
		roi = roi.intersection(Rect2(0, 0, ref.get_width(), ref.get_height()))
		r = ViewReader.read(planes, roi)
		r["roi"] = roi
		if not r.dirs.is_empty():
			break
	if r.dirs.is_empty():
		r["reason"] = "çerçevenin içinde blok yok. Tahtayı sarı çerçevenin içine al"
	return r


## OKU cercevesinin (basa sabit) kamera goruntusundeki dikdortgeni (piksel). Kamera modeli OTO'nun
## ogrendigi gorus acisi ve egim (yoksa varsayilan); kamera bas pozunda kabul edilir.
func frame_roi(cam: String, W: int, H: int, fw := READ_FRAME_W, fh := READ_FRAME_H) -> Rect2:
	var hint: Dictionary = cam_hints.get(cam, cam_hints.get("0", DEFAULT_CAM_HINT))
	var f := (W / 2.0) / tan(deg_to_rad(float(hint.hfov)) / 2.0)
	var inv := Basis(Vector3.RIGHT, deg_to_rad(float(hint.pitch))).inverse()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var d := inv * Vector3(sx * fw / 2, READ_FRAME_Y + sy * fh / 2, -READ_FRAME_D)
			var px := Vector2(W / 2.0 + f * d.x / -d.z, H / 2.0 - f * d.y / -d.z)
			lo = lo.min(px)
			hi = hi.max(px)
	return Rect2(lo, hi - lo)


## Kamera karesi (kucuk) + aranan bolge cizili: cercevenin kamerada nereye dustugunu gormek icin.
static func roi_preview(img: Image, roi: Rect2) -> Image:
	var im := img.duplicate() as Image
	im.convert(Image.FORMAT_RGB8)
	var k := 480.0 / im.get_width()
	im.resize(480, int(im.get_height() * k))
	var r := Rect2i(roi.position * k, roi.size * k)
	for x in range(r.position.x, r.end.x):
		for y in [r.position.y, r.end.y - 1]:
			if x >= 0 and y >= 0 and x < im.get_width() and y < im.get_height():
				im.set_pixel(x, y, Color(1, 0.85, 0.1))
	for y in range(r.position.y, r.end.y):
		for x in [r.position.x, r.end.x - 1]:
			if x >= 0 and y >= 0 and x < im.get_width() and y < im.get_height():
				im.set_pixel(x, y, Color(1, 0.85, 0.1))
	return im


## OKU cercevesi: gozun onunde (basa sabit) sari kose isaretleri + baslik.
func _build_read_frame() -> void:
	_read_frame = Node3D.new()
	_read_frame.name = "ReadFrame"
	_read_frame.position = Vector3(0, READ_FRAME_Y, -READ_FRAME_D)
	camera.add_child(_read_frame)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color8(255, 215, 40)
	m.no_depth_test = true
	m.render_priority = 10
	var hw := READ_FRAME_W / 2
	var hh := READ_FRAME_H / 2
	var arm := 0.06
	var t := 0.006
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for horiz in [true, false]:
				var bar := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(arm, t, 0.001) if horiz else Vector3(t, arm, 0.001)
				bm.material = m
				bar.mesh = bm
				bar.position = Vector3(sx * (hw - arm / 2), sy * hh, 0) if horiz else Vector3(sx * hw, sy * (hh - arm / 2), 0)
				_read_frame.add_child(bar)
	_read_frame.visible = false


## Okuma kalitesi: once blok sayisi, sonra ortalama guven.
static func _read_score(r: Dictionary) -> float:
	var n: int = r.get("dirs", []).size()
	var c := 0.0
	for v in r.get("confs", []):
		c += v
	return n * 10.0 + (c / maxf(1.0, n))


## Geri sayim basar basmaz baslar (kol indirilebilsin); kamera paralelde acilir. Fotograf tam
## COUNTDOWN saniye sonra, butun kameralardan ayni anda cekilir. Donus: [{planes, image, head, cam}]
func _capture_after_countdown(title: String, secs := COUNTDOWN) -> Array:
	var state := [false, false]  # [bitti, basarili]
	_start_camera_bg(state)
	var left := secs
	while left > 0.0:
		_show_count("%d" % ceili(left), title)
		Sfx.play(self, "bip")
		var step := minf(1.0, left)
		await get_tree().create_timer(step).timeout
		left -= step
	while not state[0]:  # kamera ilk acilista biraz gecikebilir
		_show_count("...", title)
		await get_tree().process_frame
	if not state[1]:
		_hide_count()
		return []
	var head := camera.global_transform
	var out := []
	for i in qcam.count():
		out.append({"planes": qcam.grab_planes(i), "image": qcam.grab_image(i), "head": head, "cam": str(i)})
	_show_count("ÇEKTİM!", "")
	Sfx.play(self, "foto")
	get_tree().create_timer(0.6).timeout.connect(_hide_count)
	return out


func _start_camera_bg(state: Array) -> void:
	state[1] = await qcam.start()
	state[0] = true


## Geri sayim: kucuk baslik + rakam (gorus alanini kaplamasin: baslik ~20 derece, rakam ~6 derece).
var _count_title: IconText
func _build_countdown() -> void:
	_count_label = Label3D.new()
	_count_label.font = IconText.ui_font()
	_count_label.font_size = 160
	_count_label.pixel_size = 0.0004
	_count_label.outline_size = 24
	_count_label.no_depth_test = true
	_count_label.modulate = Color8(255, 230, 120)
	_count_label.visible = false
	camera.add_child(_count_label)
	_count_title = IconText.new()
	_count_title.font_size = 48
	_count_title.pixel_size = 0.0004
	_count_title.billboard = false
	_count_title.no_depth_test = true
	_count_title.modulate = Color8(255, 230, 120)
	_count_title.visible = false
	camera.add_child(_count_title)


func _show_count(big: String, title: String) -> void:
	_count_label.text = big
	_count_title.text = title
	# OKU cercevesi aciksa sayac cercevenin ustunde (tahtanin onunu kapatmasin)
	var p := Vector3(0, READ_FRAME_Y + READ_FRAME_H * _read_frame.scale.y / 2 + 0.05, -READ_FRAME_D) if _read_frame.visible else Vector3(0, -0.08, -0.6)
	_count_label.position = p
	_count_title.position = p + Vector3(0, 0.05, 0)
	_count_label.visible = true
	_count_title.visible = title != ""


func _hide_count() -> void:
	_count_label.visible = false
	_count_title.visible = false


## Kamera duzlemleriyle okuma: bakilan yerdeki bloklar (masaustu testleri de bunu cagirir).
func read_with_planes(planes: Dictionary) -> Dictionary:
	var r := read_in_frame(planes)
	_apply_read(r)
	return r


func _apply_read(r: Dictionary) -> void:
	if r.dirs.is_empty():
		game._set_status("Blokları göremedim.\nTahtayı çerçeveye tut, tekrar {oku} bas.", "goremedim")
		Sfx.play(self, "hata")
		return
	_fail_step = -1
	program.clear()
	_unsure.clear()
	var unsure := 0
	for i in r.dirs.size():
		program.append(r.dirs[i])
		var u: bool = r.confs[i] < READ_CONF_OK
		_unsure.append(u)
		if u:
			unsure += 1
	_refresh_program()
	var msg := "%d blok okudum.\nDoğruysa {calistir} bas." % r.dirs.size()
	if unsure > 0:
		msg = "%d blok okudum. Turuncu oklardan emin değilim.\nDoğruysa {calistir}, yanlışsa {oku} bas." % r.dirs.size()
	game._set_status(msg, "emin_degilim" if unsure > 0 else "okudum")
	Sfx.play(self, "tamam")


# --- OTO: kameradan otomatik yerlestirme (gozluk icinde) ---------------------

static func yaw_of(t: Transform3D) -> float:
	var f := -t.basis.z
	return atan2(-f.x, -f.z)


func start_oto() -> void:
	if _oto_busy:
		return
	_oto_busy = true
	selecting = false
	_set_hint("Matın hepsine bak.", "mata_bak_oto")
	var shots := await _capture_after_countdown("Matın hepsine bak")
	if shots.is_empty():
		_set_hint("Kamera açılmadı.\n{sec} ya da {tasi} ile yerleştir.", "kamera_yok")
		_oto_busy = false
		return
	# her kameranin karesinde ara; en tutarli (en kucuk hata) sonucu sec
	var best := {}
	var best_shot := {}
	var reasons := []
	for sh in shots:
		if sh.image == null:
			continue
		_set_hint("Matı arıyorum...")
		var r: Dictionary = await detect_bg(sh.image, sh.head, sh.cam)
		if r.ok and (best.is_empty() or r.err < best.err):
			best = r
			best_shot = sh
		elif not r.ok:
			reasons.append(r.reason)
	if best.is_empty():
		_set_hint("Matı bulamadım.\nMatın hepsine bak, tekrar {oto} bas.", "mat_bulunamadi")
		_oto_busy = false
		return
	_apply_oto(best, best_shot.head, best_shot.cam)
	_oto_busy = false


## Agir goruntu isi arka plan is parcaciginda: oyun (cizim, el takibi, animasyon) donmaz. Sonucu bekler.
## fn sahneye dokunmamali (sadece goruntu + sayilar).
func run_bg(fn: Callable) -> Variant:
	var box := [null]
	var id := WorkerThreadPool.add_task(func(): box[0] = fn.call(), false, "goruntu")
	while not WorkerThreadPool.is_task_completed(id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(id)
	return box[0]


## Mat tespiti arka planda (OTO, otomatik bulma).
func detect_bg(img: Image, head: Transform3D, cam := "0") -> Dictionary:
	var hint: Dictionary = (cam_hints.get(cam, {}) as Dictionary).duplicate()
	var floors := _floor_candidates()
	return await run_bg(func(): return MatDetector.detect(img, head, 0.0, MAT_SIZE, hint, Vector3.ZERO, floors))


## Tespit (yerlestirmeden): o kameranin ogrenilmis gorus acisi/egimiyle.
func detect_only(img: Image, head: Transform3D, cam := "0") -> Dictionary:
	return MatDetector.detect(img, head, 0.0, MAT_SIZE, cam_hints.get(cam, {}), Vector3.ZERO, _floor_candidates())


## OTO yerlesimi otomatik onaylanir. Sonradan TASI ile duzeltilip ONAYLA'ya basilirsa fark ogrenilir.
func _apply_oto(r: Dictionary, head: Transform3D, cam: String) -> void:
	apply_detection(r.transform, head, cam)
	_surface_y = table.global_transform.origin.y
	cam_hints[cam] = {"hfov": r.hfov, "pitch": r.pitch}
	_save_config()
	_oto_pending = false
	confirm_move()
	_oto_recent = true
	if _sel_ui.visible:
		game._set_status(_select_status(), _select_voice())
	else:
		game._set_status("Mat yerleşti! Kaydıysa {tasi} ile düzelt.", "mat_hazir")


## Kameradan alinan kareyle tespit + yerlestirme (masaustu testleri de bunu cagirir).
func oto_with_image(img: Image, head: Transform3D, cam := "0") -> Dictionary:
	var r := detect_only(img, head, cam)
	if not r.ok:
		_set_hint("Matı bulamadım.\nMatın hepsine bak, tekrar {oto} bas.", "mat_bulunamadi")
		return r
	_apply_oto(r, head, cam)
	return r


## Mat yuksekligi adaylari: zemin (0) ile 1 m arasi (yer, alcak platform, masa); en tutarlisi secilir,
## sonra yarim santim adimlarla ince ayar.
func _floor_candidates() -> Array:
	var out := []
	for i in 21:
		out.append(i * 0.05)
	if _placed:
		out.append(table.global_transform.origin.y)  # son bilinen yukseklik
	return out


## Tespit edilen yerlesime ogrenilmis duzeltmeyi uygular, yerlestirir ve onay ister.
func apply_detection(t: Transform3D, head: Transform3D, cam := "0") -> void:
	_oto_cam = cam
	var yaw := yaw_of(head)
	var corr := Basis(Vector3.UP, yaw) * (corrections.get(cam, Vector3.ZERO) as Vector3)
	t.origin += corr  # yatay ve yukseklik duzeltmesi (correction.y = ogrenilmis yukseklik farki)
	t.origin.y = maxf(0.0, t.origin.y)  # zeminin altina inmez
	_set_table(t)
	table.visible = true
	_oto_detected = t
	_oto_head_yaw = yaw
	start_move("Mat buldum!\nDoğruysa {onayla} bas.")
	Sfx.say(self, "mat_onayla")
	_oto_pending = true  # start_move sifirlamasin diye sonra


## Onay aninda: kullanici OTO sonucunu kaydirdiysa farki (kafa yonune gore) ogren.
func _learn_from_confirm() -> void:
	_oto_pending = false
	var c_det := _oto_detected * Vector3(MAT_SIZE / 2, 0, MAT_SIZE / 2)
	var c_now := table.global_transform * Vector3(MAT_SIZE / 2, 0, MAT_SIZE / 2)
	var delta := c_now - c_det
	var dy := delta.y
	delta.y = 0
	if delta.length() > LEARN_MAX or absf(dy) > 0.1:
		return  # buyuk fark: muhtemelen yanlis tespit, ogrenme
	var local := Basis(Vector3.UP, -_oto_head_yaw) * delta
	local.y = dy  # yukseklik farki da ogrenilir (mat havada/icinde kaldiysa)
	corrections[_oto_cam] = (corrections.get(_oto_cam, Vector3.ZERO) as Vector3) + local * LEARN_RATE
	_save_config()


func _load_config() -> void:
	var cf := ConfigFile.new()
	if cf.load(CONFIG_PATH) != OK:
		return
	corrections = cf.get_value("oto", "corrections", {})
	cam_hints = cf.get_value("oto", "cam_hints", {})
	if corrections.is_empty() and cf.has_section_key("oto", "correction"):  # eski kayit
		corrections["0"] = cf.get_value("oto", "correction")
	if cam_hints.is_empty() and cf.has_section_key("oto", "cam_hint"):
		cam_hints["0"] = cf.get_value("oto", "cam_hint")
	stars_best = cf.get_value("levels", "yildiz", {})
	levels = [BUILTIN_LEVEL.duplicate(true)]
	if int(cf.get_value("levels", "surum", 1)) < LEVELS_VERSION:
		_save_config()  # eski surumde eklenen bolumler bir kez silinir
	else:
		for lv in cf.get_value("levels", "list", []):
			if not lv.get("builtin", false):
				levels.append(lv)


func _save_config() -> void:
	var cf := ConfigFile.new()
	cf.set_value("oto", "corrections", corrections)
	cf.set_value("oto", "cam_hints", cam_hints)
	cf.set_value("oto", "correction", correction)  # birincil kamera (eski surumlerle uyum)
	cf.set_value("oto", "cam_hint", cam_hint)
	cf.set_value("levels", "list", levels.filter(func(lv): return not lv.get("builtin", false)))
	cf.set_value("levels", "surum", LEVELS_VERSION)
	cf.set_value("levels", "yildiz", stars_best)
	cf.save(CONFIG_PATH)


# --- yerlesim ----------------------------------------------------------------

## BASLA: buton kaybolur, mat onunde belirir ve yerlestirme (TASI) baslar.
func start_game() -> void:
	if started:
		return
	started = true
	if _start_tw:
		_start_tw.kill()
	_start_btn.visible = false
	_start_title.visible = false
	if _xr_active:
		_auto_find_mat()  # mata bak: gorununce kendiliginden yerlesir
		return
	_place_in_front(camera.global_transform)
	table.visible = true
	_mat_ui.visible = true
	# masaustu: mati ve paneli birlikte gor
	camera.position += Vector3(0, 0.6, 1.1)
	camera.rotation_degrees = Vector3(-42, 0, 0)
	start_move("Matı yerleştir: {oto} bas ve mata bak.\nOturunca {onayla} bas.")


## BASLA'dan sonra: "MATA BAK" talimati; kamera kareleri surekli taranir, mat gorundugu anda OTO gibi
## yerlestirilir (onay beklenir). AUTO_FIND_SECS icinde bulunamazsa mat onune konur, elle yerlestirilir.
const AUTO_FIND_SECS := 25.0
var _auto_finding := false
func _auto_find_mat() -> void:
	_auto_finding = true
	_show_count("", "MATA BAK\nMat kendiliğinden yerleşecek")
	Sfx.say(self, "mata_bak")
	var cam_ok: bool = await qcam.start()
	var t0 := Time.get_ticks_msec()
	var tries := 0
	while cam_ok and _auto_finding and Time.get_ticks_msec() - t0 < AUTO_FIND_SECS * 1000.0:
		await get_tree().create_timer(0.5).timeout  # bir arama bittikten sonra kisa ara
		var i := tries % maxi(1, qcam.count())
		tries += 1
		var head := camera.global_transform
		var img: Image = qcam.grab_image(i)
		if img == null:
			continue
		var r: Dictionary = await detect_bg(img, head, str(i))
		if _auto_finding and _place_auto_result(r, head, str(i)):
			return
	_auto_finding = false
	_hide_count()
	_place_in_front(camera.global_transform)
	table.visible = true
	_mat_ui.visible = true
	start_move("Matı bulamadım. {oto} bas ve mata bak.\nYa da {sec} ile seç, {tasi} ile taşı.")
	Sfx.say(self, "mat_bulunamadi")


## Otomatik bulma adimi: karede mat varsa yerlestir (onay bekler) ve aramayi bitir.
func auto_place_from(img: Image, head: Transform3D, cam := "0") -> bool:
	return _place_auto_result(detect_only(img, head, cam), head, cam)


func _place_auto_result(r: Dictionary, head: Transform3D, cam: String) -> bool:
	if not r.ok:
		return false
	_auto_finding = false
	_hide_count()
	_mat_ui.visible = true
	_apply_oto(r, head, cam)
	return true


var _start_title: IconText
var _start_tw: Tween
func _build_start_button() -> void:
	_start_btn = PokeButton.new("BAŞLA", Color8(60, 170, 80), ICON["basla"])
	_start_btn.name = "StartButton"
	_start_btn.pressed.connect(start_game)
	add_child(_start_btn)
	_start_btn.visible = false
	_start_title = IconText.new()
	_start_title.font_size = 48
	_start_title.pixel_size = 0.0005
	_start_title.modulate = Color8(255, 220, 90)
	_start_title.text = "KAYIP YAVRU BALIK\nBaşlamak için {basla} dokun"
	_start_title.visible = false
	add_child(_start_title)


## BASLA butonu: basin onunde, kol mesafesinde (65 cm), gogus hizasinda, ust yuzu basa donuk, buyuk.
func _place_start_button(head: Transform3D) -> void:
	var fwd := -head.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, -1)
	var pos := head.origin + fwd * 0.65 + Vector3(0, -0.3, 0)
	var to_head := (head.origin - pos).normalized()
	var right := Vector3.UP.cross(to_head).normalized()
	var far := right.cross(to_head).normalized()
	_start_btn.global_transform = Transform3D(Basis(right, to_head, far).scaled(Vector3.ONE * 2.0), pos)
	_start_btn.visible = true
	_start_title.global_position = pos + Vector3(0, 0.16, 0)  # butonun yukarisinda (ustune binmesin)
	_start_title.visible = true
	if _start_tw:
		_start_tw.kill()
	_start_tw = create_tween().set_loops()  # BASLA "nefes alir": dikkat ceker
	_start_tw.tween_property(_start_btn, "scale", Vector3.ONE * 2.15, 0.8).set_trans(Tween.TRANS_SINE)
	_start_tw.tween_property(_start_btn, "scale", Vector3.ONE * 2.0, 0.8).set_trans(Tween.TRANS_SINE)
	Sfx.say(self, "baslangic")


## Ilk yerlesim: basin onunde, YERDE (local-floor referansinda zemin y = 0). Row 0 uzak kenar.
func _place_in_front(head: Transform3D) -> void:
	var fwd := -head.basis.z
	fwd.y = 0
	if fwd.length() < 0.01:
		fwd = Vector3(0, 0, -1)
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var center := head.origin + fwd * MAT_AHEAD
	center.y = 0.0
	var corner := center + fwd * (MAT_SIZE / 2) - right * (MAT_SIZE / 2)
	_set_table(Transform3D(Basis(right, Vector3.UP, -fwd), corner))


func _set_table(t: Transform3D) -> void:
	table.global_transform = t
	if _mat_ui:
		_mat_ui.global_transform = t
	_placed = true


# --- KAMERA: erisim + kare yakalama (gelistirme araci) ---------------------
## Her basista: izinleri ister, her kamerayi sirayla acar, formatina gore gosterir, bir kare yakalar
## ve Wi-Fi uzerinden PC'ye yollar (DEBUG_UPLOAD_URL). Kareyle birlikte kafa pozu ve (onaylanmissa)
## matin pozu da gider: elle dogru yerlestirilmis mat, kamera kalibrasyonu icin dogru cevaptir.

const DEBUG_UPLOAD_URL := "http://172.17.31.192:8000/upload"  # gelistirme PC'si (ayni Wi-Fi)

var _http: HTTPRequest
var _cam_busy := false
var _shot_no := 0


func _camera_test() -> void:
	if _cam_busy:
		return
	_cam_busy = true
	_show_cam_quad()
	_cam_info.text = "Kamera açılıyor... (izin sorarsa izin ver)"
	var ok := await qcam.start()
	_shot_no += 1
	var head_at_capture := camera.global_transform
	var lens := {}
	var lines: Array[String] = []
	lines.append("Kamera: %s" % ("AÇIK" if ok else "AÇILAMADI: " + qcam.last_error))
	for k in qcam.info:
		lines.append("%s: %s" % [k, str(qcam.info[k]).replace("android.permission.", "").replace("horizonos.permission.", "hz.")])
	if ok:
		qcam.apply_to(_cam_quad.material_override as ShaderMaterial)
		await get_tree().create_timer(1.0).timeout  # otomatik pozlama otursun
		var img := qcam.grab_image()
		head_at_capture = camera.global_transform  # kafa pozu: kare alindigi an
		lens = qcam.read_lens_info()
		var intr = lens.get("android.lens.intrinsicCalibration")
		lines.append("lens: %s" % (lens.get("hata", "") if lens.has("hata") else ("iç parametreler %s" % str(intr) if intr != null else "iç parametre anahtarı yok (%s anahtar)" % str(lens.get("anahtar_sayisi")))))
		lines.append("kare okuma: %s" % ("yok" if img == null else "%dx%d f%d" % [img.get_width(), img.get_height(), img.get_format()]))
		if img != null:
			var r := MatDetector.detect(img, head_at_capture, 0.0, MAT_SIZE, cam_hint, Vector3.ZERO, _floor_candidates())
			lines.append("mat tespiti: %s" % ("BULUNDU" if r.ok else r.reason))
			await _upload("s%02d_cam.png" % _shot_no, img.save_png_to_buffer())
	var hd := hands_debug()
	lines.append("el modeli: sol %s / sağ %s" % [str(hd.sol.get("meta_gorunuyor", hd.sol.get("model_var"))), str(hd.sag.get("meta_gorunuyor", hd.sag.get("model_var")))])
	_cam_info.text = "\n".join(lines)
	var meta := {"shot": _shot_no, "head": _xf_to_array(head_at_capture), "lens": lens,
		"table": _xf_to_array(table.global_transform), "table_confirmed": not moving and not selecting,
		"camera": qcam.info, "datatype": qcam.datatype, "error": qcam.last_error, "eller": hands_debug()}
	await _upload("s%02d_meta.json" % _shot_no, JSON.stringify(meta, "  ").to_utf8_buffer())
	lines.append("PC'ye gönderim (isteğe bağlı): " + str(get_meta("upload_result", "-")))
	_cam_info.text = "\n".join(lines)
	_cam_busy = false


func _upload(name: String, body: PackedByteArray) -> void:
	if not _http:
		_http = HTTPRequest.new()
		_http.timeout = 3.0
		add_child(_http)
	var err := _http.request_raw(DEBUG_UPLOAD_URL + "?name=" + name.uri_encode(), ["Content-Type: application/octet-stream"], HTTPClient.METHOD_POST, body)
	if err != OK:
		set_meta("upload_result", "hata %d" % err)
		return
	var res: Array = await _http.request_completed
	set_meta("upload_result", "tamam (HTTP %d)" % res[1] if res[0] == HTTPRequest.RESULT_SUCCESS else "başarısız (sonuç %d)" % res[0])


func _show_cam_quad() -> void:
	var head := camera.global_transform
	var fwd := -head.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, -1)
	_cam_quad.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), head.origin + fwd * 0.8 + Vector3(0, -0.1, 0))
	_cam_quad.visible = true


static func _xf_to_array(t: Transform3D) -> Array:
	return [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z,
		t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z]


# --- arayuz ------------------------------------------------------------------

func _make_sphere(radius: float, color: Color, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = m
	mi.mesh = sm
	add_child(mi)
	mi.global_position = pos
	if pos == Vector3.ZERO:
		mi.visible = false
	return mi


func _build_status() -> void:
	_status_label = IconText.new()
	_status_label.font_size = 48
	_status_label.pixel_size = 0.0012
	_status_label.position = Vector3(MAT_SIZE / 2, 0.45, 0.3)
	table.add_child(_status_label)


## TASI modunda matin kenarlarinda sari cerceve.
func _build_outline() -> void:
	_frame_outline = Node3D.new()
	table.add_child(_frame_outline)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color8(255, 210, 40)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for spec in [[Vector3(MAT_SIZE / 2, 0.004, 0), Vector3(MAT_SIZE + 0.02, 0.008, 0.012)],
			[Vector3(MAT_SIZE / 2, 0.004, MAT_SIZE), Vector3(MAT_SIZE + 0.02, 0.008, 0.012)],
			[Vector3(0, 0.004, MAT_SIZE / 2), Vector3(0.012, 0.008, MAT_SIZE + 0.02)],
			[Vector3(MAT_SIZE, 0.004, MAT_SIZE / 2), Vector3(0.012, 0.008, MAT_SIZE + 0.02)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = spec[1]
		bm.material = m
		mi.mesh = bm
		mi.position = spec[0]
		_frame_outline.add_child(mi)
	_frame_outline.visible = false


## Oyun butonlari matin onunde, TASI/OTO/SEC ile ayni sirada (soldan): OKU, CALISTIR, SIFIRLA, DEBUG
## (gelistirme: kamera karesi + bilgi). Hemen onlerinde program kutusu: okunan komutlar ok sekilleriyle. Mati takip eder (_mat_ui).
const GAME_BTN_X := [0.08, 0.21, 0.34, 0.47]  # OKU, CALISTIR, SIFIRLA, DEBUG (SEC 0.65'te)
const PROG_BOX := Rect2(0.05, MAT_SIZE + 0.18, 0.9, 0.17)  # x, z (mat yerel), genislik, derinlik
const PROG_CELL := 0.074
const PROG_PER_ROW := 12
var _prog_box: Node3D
var _prog_icons: Array[Node3D] = []
func _build_panel() -> void:
	_panel = Node3D.new()
	_panel.name = "GameButtons"
	_mat_ui.add_child(_panel)
	var z := MAT_SIZE + 0.09
	_add_button("OKU", COLOR_OKU, Vector3(GAME_BTN_X[0], 0, z), start_read, ICON["oku"])
	_add_button("ÇALIŞTIR", COLOR_CALISTIR, Vector3(GAME_BTN_X[1], 0, z), _run, ICON["calistir"])
	_add_button("SIFIRLA", COLOR_SIFIRLA, Vector3(GAME_BTN_X[2], 0, z), _reset, ICON["sifirla"])
	_add_button("DEBUG", COLOR_KAMERA, Vector3(GAME_BTN_X[3], 0, z), _camera_test, ICON["debug"])
	_add_button("LEVELLER", COLOR_NAV, Vector3(-0.07, 0, z), _enter_select, ICON["liste"])  # matin sol onu
	for n in ["OKU", "ÇALIŞTIR", "SIFIRLA", "DEBUG", "LEVELLER"]:
		_btn[n].scale = Vector3.ONE * MAT_BTN_SCALE
	_btn["LEVELLER"].set_label("BÖLÜMLER")

	# program kutusu
	_prog_box = Node3D.new()
	_prog_box.name = "ProgramBox"
	_panel.add_child(_prog_box)
	var bg := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(PROG_BOX.size.x, 0.004, PROG_BOX.size.y)
	var mm := StandardMaterial3D.new()
	mm.albedo_color = Color(0.06, 0.1, 0.16)
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.material = mm
	bg.mesh = bm
	bg.position = Vector3(PROG_BOX.position.x + PROG_BOX.size.x / 2, 0.002, PROG_BOX.position.y + PROG_BOX.size.y / 2)
	_prog_box.add_child(bg)
	for i in MAX_PROGRAM:
		var pivot := Node3D.new()
		var col := i % PROG_PER_ROW
		var row := i / PROG_PER_ROW
		pivot.position = Vector3(PROG_BOX.position.x + 0.012 + PROG_CELL * (col + 0.5), 0.006,
			PROG_BOX.position.y + 0.045 + row * 0.08)
		var sp := Sprite3D.new()
		sp.texture = ICON["ok"]
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sp.shaded = false
		sp.pixel_size = 0.06 / ICON["ok"].get_width()
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD  # saydam siralama sorunu olmasin (net beyaz)
		sp.rotation_degrees = Vector3(-90, 0, 0)  # yatik; okun ucu matin uzak kenarina (YUKARI)
		pivot.add_child(sp)
		pivot.visible = false
		_prog_box.add_child(pivot)
		_prog_icons.append(pivot)
	_program_label = IconText.new()  # program bosken kutudaki yazi (yatik)
	_program_label.font_size = 40
	_program_label.pixel_size = 0.001
	_program_label.billboard = false
	_program_label.anchor_bottom = false
	_program_label.rotation_degrees = Vector3(-90, 0, 0)
	_program_label.position = Vector3(PROG_BOX.position.x + PROG_BOX.size.x / 2, 0.008, PROG_BOX.position.y + PROG_BOX.size.y / 2 - 0.015)
	_prog_box.add_child(_program_label)

	_hint_label = IconText.new()
	_hint_label.font_size = 40
	_hint_label.pixel_size = 0.0009
	_hint_label.modulate = Color8(255, 220, 90)
	_hint_label.position = Vector3(MAT_SIZE / 2, 0.3, MAT_SIZE + 0.1)
	_mat_ui.add_child(_hint_label)  # level secerken de oynarken de gorunur


# --- LEVELLER: QR ile eklenen leveller, matin onunde secim -------------------------
## Mat yerlesince once level secimi: <  GIR  >  + (level yoksa sadece +). Secili level matin uzerinde
## onizlenir (3x3 / 5x5 / 7x7; mat boyutu ayni). GIR'den sonra OKU / CALISTIR / SIFIRLA / DEBUG ve
## LEVELLER (secime don). + : gozun onunde cerceve, QR kod gorulunce level eklenir (cihazda saklanir).
const QR_TIMEOUT := 40.0
const QR_FRAME := 0.2           # QR cercevesi (basa sabit, 50 cm ileride 20 cm kare): OKU cercevesinden kucuk
const QR_ROI_GROW := 0.25       # kamerada sadece cercevenin bolgesi (+%25 kalibrasyon payi) aranir
const QR_PAUSE := 0.7           # bir deneme bittikten sonra bu kadar bekle (cok sik cekmesin)
## Hazir bolum (5x5, elimizdeki bloklarla cozulur): her zaman listenin basinda; kayda yazilmaz.
## QR ile eklenenler arkasinda.
const BUILTIN_LEVEL := {"id": "HAZIR5", "name": "KAYIP BALIK 5X5", "rows": Game.LEVEL_5, "builtin": true}
const LEVELS_VERSION := 2       # 2: eski kayitli bolumler silindi (sadece hazir 5x5 kalsin)
var levels: Array = [BUILTIN_LEVEL.duplicate(true)]  # [{id, name, rows}]
var level_index := 0
var in_level := false
var _select_started := false
var _sel_ui: Node3D
var _sel_buttons: Array[PokeButton] = []
var _qr_scanning := false
var _qr_tries := 0


func _build_level_select() -> void:
	_sel_ui = Node3D.new()
	_sel_ui.name = "LevelSelect"
	_mat_ui.add_child(_sel_ui)
	var z := MAT_SIZE + 0.09
	var specs := [["ÖNCEKİ", COLOR_NAV, "geri", GAME_BTN_X[0], prev_level], ["GİR", COLOR_GIR, "onayla", GAME_BTN_X[1], enter_level],
		["SONRAKİ", COLOR_NAV, "ileri", GAME_BTN_X[2], next_level], ["EKLE", COLOR_EKLE, "ekle", GAME_BTN_X[3], start_qr_scan]]
	for sp in specs:
		var b := PokeButton.new(sp[0], sp[1], ICON[sp[2]])
		b.name = "Sel_" + sp[2]
		b.scale = Vector3.ONE * MAT_BTN_SCALE
		b.position = Vector3(sp[3], 0, z)
		b.pressed.connect(sp[4])
		_sel_ui.add_child(b)
		_sel_buttons.append(b)
		_btn[sp[0]] = b
	_btn["GİR"].set_label("OYNA")
	_btn["EKLE"].set_label("EKLE")
	_sel_ui.visible = false


## Level secimine gec (oyun durur, program silinir).
func _enter_select() -> void:
	in_level = false
	_fail_step = -1
	_panel.visible = false
	_sel_ui.visible = true
	program.clear()
	_unsure.clear()
	_refresh_program()
	level_index = clampi(level_index, 0, maxi(0, levels.size() - 1))
	_show_selected()


func _select_status() -> String:
	if levels.is_empty():
		return "Hiç bölüm yok.\n{ekle} bas, QR kodu göster."
	var lv: Dictionary = levels[level_index]
	var nav := "{geri} {ileri} ile seç, " if levels.size() > 1 else ""
	var best: int = stars_best.get(lv.id, 0)
	var st := ("  " + star_tokens(best)) if best > 0 else ""
	return "Bölüm %d / %d: %s%s\n%s{onayla} ile oyna" % [level_index + 1, levels.size(), lv.name, st, nav]


## Secili leveli matin uzerinde goster; buton gorunurlukleri.
func _show_selected() -> void:
	var has := not levels.is_empty()
	for n in ["ÖNCEKİ", "GİR", "SONRAKİ"]:
		_btn[n].visible = has
	_btn["ÖNCEKİ"].visible = has and levels.size() > 1
	_btn["SONRAKİ"].visible = has and levels.size() > 1
	if has:
		game.load_level(levels[level_index].rows)
	else:
		game.show_blank()
	_bounce_board()
	game._set_status(_select_status(), _select_voice())


func _select_voice() -> String:
	return "bolum_yok" if levels.is_empty() else "bolum_sec"


func prev_level() -> void:
	if levels.size() > 1:
		level_index = posmod(level_index - 1, levels.size())
		Sfx.play(self, "vuus")
		_show_selected()


func next_level() -> void:
	if levels.size() > 1:
		level_index = posmod(level_index + 1, levels.size())
		Sfx.play(self, "vuus")
		_show_selected()


func enter_level() -> void:
	if levels.is_empty():
		return
	_stop_qr()
	in_level = true
	_sel_ui.visible = false
	_panel.visible = true
	game.load_level(levels[level_index].rows)
	program.clear()
	_unsure.clear()
	_refresh_program()
	_fail_step = -1
	game._set_status("Blokları tahtana diz.\nSonra {oku} bas.", "bloklari_diz")


## QR metninden level ekle (ayni kimlik + harita varsa onu sec). {ok, reason, index, new}
func add_level_text(text: String) -> Dictionary:
	var p := LevelCode.parse(text)
	if not p.ok:
		return p
	for i in levels.size():
		if levels[i].id == p.id and levels[i].rows == p.rows:
			level_index = i
			_show_selected()
			game._set_status("Bu bölüm zaten var.\n%s" % _select_status(), "qr_var")
			return {"ok": true, "index": i, "new": false, "reason": ""}
	levels.append({"id": p.id, "name": p.name, "rows": Array(p.rows)})
	level_index = levels.size() - 1
	_save_config()
	_show_selected()
	game._set_status("Yeni bölüm geldi: %s\n{onayla} ile oyna" % p.name, "qr_eklendi")
	Sfx.play(self, "tamam")
	return {"ok": true, "index": level_index, "new": true, "reason": ""}


## +: gozun onunde kucuk kare cerceve; kamera kareleri taranir (arka planda, oyun donmaz), QR gorulunce
## level eklenir. Tararken + butonu IPTAL olur.
func start_qr_scan() -> void:
	if _qr_scanning:
		_stop_qr()
		game._set_status(_select_status())
		return
	_qr_scanning = true
	_qr_tries = 0
	_btn["EKLE"].set_label("VAZGEÇ", COLOR_IPTAL)
	_btn["EKLE"].set_icon(ICON["iptal"])
	_read_frame.scale = Vector3(QR_FRAME / READ_FRAME_W, QR_FRAME / READ_FRAME_H, 1.0)
	_read_frame.visible = true
	_show_count("", "QR kodu çerçeveye tut")
	game._set_status("QR kodu sarı çerçeveye tut.\nVazgeçtiysen {iptal} bas.", "qr_goster")
	var cam_ok: bool = await qcam.start()
	var t0 := Time.get_ticks_msec()
	while cam_ok and _qr_scanning and Time.get_ticks_msec() - t0 < QR_TIMEOUT * 1000.0:
		await get_tree().create_timer(QR_PAUSE).timeout
		if not _qr_scanning:
			return
		var i := _qr_tries % maxi(1, qcam.count())  # her turda bir kamera
		var crop := qr_crop(qcam.grab_planes(i), str(i))
		if crop == null:
			continue
		var r: Dictionary = await run_bg(func(): return QrDecoder.decode(crop))
		if not _qr_scanning:
			return  # beklerken iptal edildi
		if r.get("text", "") != "":
			_stop_qr()
			var a := add_level_text(r.text)
			if not a.ok:
				game._set_status("Bu QR bir bölüm değil.\n%s" % _select_status(), "qr_degil")
				Sfx.play(self, "hata")
			return
	if _qr_scanning:
		_stop_qr()
		game._set_status(("Kamera açılmadı." if not cam_ok else "QR kodu göremedim.") + " Tekrar {ekle} bas.", "kamera_yok" if not cam_ok else "qr_goremedim")
		Sfx.play(self, "hata")


func _stop_qr() -> void:
	if not _qr_scanning:
		return
	_qr_scanning = false
	_read_frame.visible = false
	_read_frame.scale = Vector3.ONE
	_hide_count()
	_btn["EKLE"].set_label("EKLE", COLOR_EKLE)
	_btn["EKLE"].set_icon(ICON["ekle"])


## Kamera karesinden sadece QR cercevesinin bolgesi (dar: +%25 pay). Bos kare: null.
func qr_crop(planes: Dictionary, cam := "0") -> Image:
	var img: Image = planes.get("y", planes.get("rgb"))
	if img == null:
		return null
	_qr_tries += 1
	var W := img.get_width()
	var H := img.get_height()
	var base := frame_roi(cam, W, H, QR_FRAME, QR_FRAME)
	var g := QR_ROI_GROW
	var roi := base.grow_individual(base.size.x * g, base.size.y * g, base.size.x * g, base.size.y * g).intersection(Rect2(0, 0, W, H))
	if roi.size.x < 40 or roi.size.y < 40:
		return null
	return img.get_region(Rect2i(roi))


## Esz amanli (testler): kirp + coz.
func scan_qr_planes(planes: Dictionary, cam := "0") -> Dictionary:
	var crop := qr_crop(planes, cam)
	if crop == null:
		return {"ok": false, "reason": "QR çerçevesi kameranın dışında"}
	return QrDecoder.decode(crop)


## Renkler: her islevin kendi rengi (doygun, birbirinden ayrisan, beyaz ikonla okunakli).
const COLOR_TASI := Color8(24, 160, 168)      # camgobegi: tasi
const COLOR_OTO := Color8(242, 153, 36)       # kehribar: otomatik
const COLOR_SEC := Color8(139, 92, 220)       # mor: sec
const COLOR_OKU := Color8(40, 132, 220)       # mavi: oku
const COLOR_CALISTIR := Color8(46, 184, 92)   # yesil: calistir
const COLOR_SIFIRLA := Color8(226, 76, 72)    # mercan kirmizi: sifirla
const COLOR_KAMERA := Color8(96, 104, 124)    # gri: gelistirme
const COLOR_NAV := Color8(64, 112, 204)       # lacivert-mavi: level gecisi / leveller
const COLOR_GIR := Color8(46, 184, 92)        # yesil: levela gir
const COLOR_EKLE := Color8(214, 72, 150)      # pembe: QR ile level ekle
const COLOR_IPTAL := Color8(120, 120, 130)    # gri: QR okumayi iptal
const COLOR_YILDIZ := Color8(255, 210, 40)    # altin sari: yildiz


## Matin sag on kosesinin onunde, sagdan sola: TASI, OTO, SEC.
func _build_mat_buttons() -> void:
	_mat_ui = Node3D.new()
	_mat_ui.name = "MatButtons"
	add_child(_mat_ui)
	var specs := [["TAŞI", COLOR_TASI, "tasi", 0.93, _toggle_move], ["OTO", COLOR_OTO, "oto", 0.79, start_oto],
		["SEÇ", COLOR_SEC, "sec", 0.65, start_select]]
	for sp in specs:
		var b := PokeButton.new(sp[0], sp[1], ICON[sp[2]])
		b.name = "MatBtn_" + sp[2]
		b.scale = Vector3.ONE * MAT_BTN_SCALE
		b.position = Vector3(sp[3], 0.0, MAT_SIZE + 0.09)
		b.pressed.connect(sp[4])
		_mat_ui.add_child(b)
		_mat_buttons.append(b)
		_btn[sp[0]] = b


## Quest tarzi isaretci: omuzdan (bas pozundan tahmin) sag avuca giden isin, avuctan ileri gorunur
## bir cizgi ve ucunda imlec. Isinin degdigi buton parlar; cimdik kapaninca basilir. Basan cimdik
## tasima/secim baslatmaz (_consume_pinch). Avuc kullaniciya donukse ya da isaret parmagi tahtanin/
## panelin yakinindaysa (dokunarak basiyor) isin gizlenir.
const RAY_SMOOTH := 0.45        # yon yumusatma (titreme)
const RAY_LAG := 4              # imlec icin kac kare onceki yon (cimdik yaparken el kayar: tik kaymasin)
const RAY_SNAP_DEG := 7.0       # isin butonu iskalasa da bu acidan yakinsa o buton secilir
const RAY_LEN := 2.5
var _ray_dir := Vector3.ZERO
var _ray_hist: Array[Vector3] = []
var _ray_ok := false
var _ray_origin := Vector3.ZERO
var _ray_beam: MeshInstance3D
var _ray_dot: MeshInstance3D
var _ray_mat: StandardMaterial3D


## Omuz tahmini: basin yatay yonune gore sagda ve asagida.
func shoulder_point() -> Vector3:
	var head := camera.global_transform
	return head.origin + Basis(Vector3.UP, yaw_of(head)) * Vector3(0.17, -0.15, 0.0)


## Isini sag elden gunceller. Gecerliyse _ray_origin (avuc) ve stabil yon (gecikmeli) hazir.
func _update_ray(right: Dictionary) -> void:
	_ray_ok = false
	if not right.has("palm"):
		_ray_hist.clear()
		_ray_dir = Vector3.ZERO
		return
	var palm: Transform3D = right["palm"]
	var d := (palm.origin - shoulder_point()).normalized()
	_ray_dir = d if _ray_dir == Vector3.ZERO else _ray_dir.lerp(d, RAY_SMOOTH).normalized()
	_ray_hist.append(_ray_dir)
	if _ray_hist.size() > RAY_LAG:
		_ray_hist.pop_front()
	var to_head := (camera.global_position - palm.origin).normalized()
	if (-palm.basis.y.normalized()).dot(to_head) > 0.5:
		return  # avuc bana donuk: isaret etmiyor
	_ray_origin = palm.origin
	_ray_ok = true


func ray_dir_stable() -> Vector3:
	return _ray_hist[0] if not _ray_hist.is_empty() else _ray_dir


## Isinla secilebilen butonlar.
func _ray_targets() -> Array:
	if not started:
		return [_start_btn] if _start_btn.visible else []
	if not _mat_ui.visible:
		return []
	var out: Array = _mat_buttons.duplicate()
	if _panel.visible:
		out.append_array(_buttons)
	if _sel_ui.visible:
		out.append_array(_sel_buttons)
	return out


func _update_far_press(right: Dictionary) -> void:
	_update_ray(right)
	var d := 1.0
	if right.has("index") and right.has("thumb"):
		d = right["index"].distance_to(right["thumb"])
	var hovered: PokeButton = null
	var end := Vector3.ZERO
	if _ray_ok:
		var o := _ray_origin
		var dir := ray_dir_stable()
		var best_t := INF
		for b in _ray_targets():
			var t: float = b.ray_distance(o, dir)
			if t >= 0.0 and t < best_t:
				best_t = t
				hovered = b
		if hovered == null:  # iskaladiysa en yakin acidaki buton
			var best_a := deg_to_rad(RAY_SNAP_DEG)
			for b in _ray_targets():
				if not b.is_visible_in_tree():
					continue
				var to_b: Vector3 = b.global_position - o
				var ang := dir.angle_to(to_b)
				if ang < best_a:
					best_a = ang
					hovered = b
					best_t = to_b.length()
		if hovered:
			end = o + dir * best_t
		elif selecting:
			var fh = ray_floor_hit()
			end = fh if fh != null else o + dir * RAY_LEN
		else:
			end = o + dir * RAY_LEN
	for b in _ray_targets():
		b.set_hover(b == hovered)
	_draw_ray(end, hovered != null)
	if not _far_pinch and d < PINCH_ON:
		_far_pinch = true
		if hovered:
			_consume_pinch = true
			_pinching = false
			hovered.press()
	elif _far_pinch and d > PINCH_OFF:
		_far_pinch = false
		_consume_pinch = false


## Isinin zemine (y = 0) degdigi nokta; yoksa null. (SEC modu)
func ray_floor_hit() -> Variant:
	if not _ray_ok:
		return null
	var dir := ray_dir_stable()
	if dir.y > -0.05:
		return null
	return _ray_origin + dir * (-_ray_origin.y / dir.y)


func _draw_ray(end: Vector3, on_button: bool) -> void:
	if _ray_beam == null:
		return
	_ray_beam.visible = _ray_ok
	_ray_dot.visible = _ray_ok
	if not _ray_ok:
		return
	var v := end - _ray_origin
	var L := maxf(0.01, v.length())
	var y := v / L
	var x := y.cross(Vector3.UP)
	if x.length() < 0.01:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	_ray_beam.global_transform = Transform3D(Basis(x, y * L, z), _ray_origin + v / 2.0)
	_ray_dot.global_position = end
	_ray_dot.scale = Vector3.ONE * clampf(L, 0.4, 2.5)
	_ray_mat.albedo_color = Color(0.45, 0.85, 1.0, 0.85) if on_button else Color(1, 1, 1, 0.45)


func _build_ray() -> void:
	_ray_mat = StandardMaterial3D.new()
	_ray_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ray_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ray_mat.albedo_color = Color(1, 1, 1, 0.45)
	_ray_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0015
	cm.bottom_radius = 0.003
	cm.height = 1.0
	cm.radial_segments = 6
	cm.rings = 1
	cm.material = _ray_mat
	_ray_beam.mesh = cm
	_ray_beam.visible = false
	add_child(_ray_beam)
	_ray_dot = _make_sphere(0.008, Color8(255, 255, 255))
	_ray_dot.visible = false


func _build_camera_view() -> void:
	_cam_quad = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.4, 0.3)
	_cam_quad.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = load("res://camera_view.gdshader")
	_cam_quad.material_override = m
	_cam_quad.visible = false
	add_child(_cam_quad)
	_cam_info = Label3D.new()
	_cam_info.font = IconText.ui_font()
	_cam_info.font_size = 32
	_cam_info.pixel_size = 0.0004
	_cam_info.outline_size = 8
	_cam_info.width = 700
	_cam_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_cam_info.position = Vector3(0, 0.26, 0)
	_cam_quad.add_child(_cam_info)


func _set_hint(t: String, voice := "") -> void:
	_hint_label.text = t
	Sfx.say(self, voice)


func _add_button(label: String, color: Color, pos: Vector3, cb: Callable, icon: Texture2D = null) -> void:
	var b := PokeButton.new(label, color, icon)
	b.position = pos
	b.pressed.connect(cb)
	_panel.add_child(b)
	_buttons.append(b)
	_btn[label] = b


func _add_cmd(c: String) -> void:
	if moving or selecting:
		return
	if program.size() < MAX_PROGRAM:
		program.append(c)
		_refresh_program()


func _del_cmd() -> void:
	if not program.is_empty():
		program.pop_back()
		_refresh_program()


func _run() -> void:
	if moving or selecting:
		game._set_status("Önce matı yerleştir, sonra {onayla} bas.", "once_mat")
		return
	if program.is_empty():
		game._set_status("Önce blokları okut: {oku}", "once_oku")
		return
	_fail_step = -1
	_apply_highlight()
	game.run_commands(program)


func _reset() -> void:
	_fail_step = -1
	program.clear()
	_unsure.clear()
	_refresh_program()
	game.reset()


## Program kutusu: her komut bir ok (YUKARI = matin uzak kenarina). Emin olunamayanlar turuncu.
## Yeni program gelince oklar sirayla "pop" eder.
var _shown_program: Array = []
func _refresh_program() -> void:
	var yaw := {"YUKARI": 0.0, "SAĞ": -90.0, "AŞAĞI": 180.0, "SOL": 90.0}
	var changed := _shown_program != program
	for i in _prog_icons.size():
		var pv := _prog_icons[i]
		pv.visible = i < program.size()
		if pv.visible:
			pv.rotation_degrees = Vector3(0, yaw.get(program[i], 0.0), 0)
			if changed and is_inside_tree():
				var sp := pv.get_child(0) as Sprite3D
				sp.scale = Vector3.ONE * 0.01
				var tw := create_tween()
				tw.tween_interval(0.05 * i)
				tw.tween_property(sp, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_shown_program = program.duplicate()
	_program_label.text = "Okunan bloklar burada görünecek" if program.is_empty() else ""
	_apply_highlight()


## Balik hangi komuttaysa o ok sari, buyuk ve zipliyor (calismiyorsa -1: vurgu yok).
var _hl_step := -1
var _fail_step := -1            # balik bu komutta takildi: ok kirmizi (yeni calistirma / okuma / sifirlaya kadar)
func _highlight_step(i: int) -> void:
	_hl_step = i
	_apply_highlight()
	if i >= 0 and i < _prog_icons.size() and is_inside_tree():
		var sp := _prog_icons[i].get_child(0) as Sprite3D
		var tw := create_tween()
		tw.tween_property(sp, "position:y", 0.025, 0.12).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(sp, "position:y", 0.0, 0.18).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BOUNCE)


## Hatali adim: ok kirmizi olur ve titrer.
func _fail_at(i: int) -> void:
	_fail_step = i
	_apply_highlight()
	if i >= 0 and i < _prog_icons.size() and is_inside_tree():
		var sp := _prog_icons[i].get_child(0) as Sprite3D
		var tw := create_tween()
		for k in 6:
			tw.tween_property(sp, "position:x", 0.008 if k % 2 == 0 else -0.008, 0.05)
		tw.tween_property(sp, "position:x", 0.0, 0.05)


func _apply_highlight() -> void:
	for i in _prog_icons.size():
		var pv := _prog_icons[i]
		if not pv.visible:
			continue
		var sp := pv.get_child(0) as Sprite3D
		var u := i < _unsure.size() and _unsure[i]
		if i == _fail_step:
			sp.modulate = Color8(240, 60, 60)
			pv.scale = Vector3.ONE * 1.3
		elif i == _hl_step:
			sp.modulate = Color8(255, 215, 40)
			pv.scale = Vector3.ONE * 1.3
		else:
			sp.modulate = Color(1.0, 0.55, 0.15) if u else Color(1, 1, 1)
			pv.scale = Vector3.ONE


# --- YILDIZLAR ---------------------------------------------------------------------
## Aileye ulasinca: en kisa cozum kadar blok = 3 yildiz, 2 fazlasina kadar = 2, daha fazla = 1.
## Matin ustunde yildizlar sirayla patlayarak gelir; bolumun en iyisi saklanir.
var stars_best := {}            # bolum kimligi -> en iyi yildiz
var last_stars := 0
var _stars_node: Node3D


static func star_tokens(n: int) -> String:
	var t := ""
	for k in 3:
		t += "{yildiz}" if k < n else "{yildiz_bos}"
	return t


func _on_won(stars: int, used: int, best: int) -> void:
	last_stars = stars
	if not levels.is_empty() and in_level:
		var id: String = levels[level_index].id
		if stars > int(stars_best.get(id, 0)):
			stars_best[id] = stars
			_save_config()
	var tip := "" if stars == 3 else "\nDaha az blokla dene!"
	game._set_status("Yaşasın! Aileni buldun!\n%s%s" % [star_tokens(stars), tip], "kazan_%d" % stars)
	_show_stars(stars)


func _show_stars(n: int) -> void:
	if _stars_node:
		_stars_node.queue_free()
	_stars_node = Node3D.new()
	_stars_node.position = Vector3(MAT_SIZE / 2, 0.32, MAT_SIZE / 2)
	table.add_child(_stars_node)
	for k in 3:
		var sp := Sprite3D.new()
		sp.texture = ICON["yildiz"] if k < n else ICON["yildiz_bos"]
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		sp.modulate = COLOR_YILDIZ if k < n else Color8(120, 130, 150)
		sp.pixel_size = 0.16 / sp.texture.get_width()
		sp.position = Vector3((k - 1) * 0.2, 0.04 if k == 1 else 0.0, 0)
		sp.scale = Vector3.ONE * 0.01
		_stars_node.add_child(sp)
		var tw := create_tween()
		tw.tween_interval(0.5 + 0.35 * k)
		if k < n:
			tw.tween_callback(Sfx.play.bind(self, "yildiz", 1.0 + 0.12 * k))
		tw.tween_property(sp, "scale", Vector3.ONE * 1.25, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(sp, "scale", Vector3.ONE, 0.12)
		if k < n:  # dolu yildizlar hafifce doner
			tw.tween_property(sp, "rotation:z", TAU, 0.6).set_trans(Tween.TRANS_SINE)
	var out := create_tween()
	out.tween_interval(4.5)
	out.tween_property(_stars_node, "position:y", 0.6, 0.6).set_ease(Tween.EASE_IN)
	out.tween_callback(_stars_node.queue_free)


## Bolum degisince harita kucukten zipaylayarak gelir.
func _bounce_board() -> void:
	if not is_inside_tree() or game.board == null:
		return
	game.board.scale = Vector3.ONE * 0.85
	var tw := create_tween()
	tw.tween_property(game.board, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# --- masaustu yedek ----------------------------------------------------------

func _unhandled_key_input(e: InputEvent) -> void:
	if _xr_active or not (e is InputEventKey) or not e.pressed or e.echo:
		return
	match e.keycode:
		KEY_UP: _add_cmd("YUKARI")
		KEY_DOWN: _add_cmd("AŞAĞI")
		KEY_LEFT: _add_cmd("SOL")
		KEY_RIGHT: _add_cmd("SAĞ")
		KEY_BACKSPACE: _del_cmd()
		KEY_ENTER, KEY_KP_ENTER:
			if moving:
				confirm_move()
			else:
				_run()
		KEY_R: _reset()
