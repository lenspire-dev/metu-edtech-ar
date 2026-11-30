class_name QuestCamera
extends Node
## Quest (ve masaustu) kameralarini guvenilir sekilde acar. Godot'nun Android kamera ornegine
## (shiena/godot-camerafeed-demo) gore sira onemli:
##   1) CAMERA iznini iste ve SONUCUNU BEKLE (+ HorizonOS HEADSET_CAMERA icin tum izinler).
##   2) Izin geldikten sonra kamera listesini YENIDEN tara (izinden once taranirsa liste bos/eksik kalir).
##   3) Formati AYARLA, sonra ac (once acilirsa siyah ekran). En GENIS format secilir (en buyuk alan;
##      1280x720 sensorun kirpilmis hali, dikeyde dar gorur).
##   4) Ilk kareyi (frame_changed) BEKLE; veri tipi ancak o zaman belli olur. Tipe gore dokulari kur.
## Gorus alani icin odaya bakan (FEED_BACK) IKI kamera birden acilir (Quest: sol + sag). Acilamayan
## kamera atlanir. Android cogunlukla ayri duzlemli YCbCr (Y + CbCr) ve "video araligi" (16-235) verir.

signal log_line(text: String)

const SHADER_MODE_RGB := 0
const SHADER_MODE_YCBCR_SEP := 1
const SHADER_MODE_YCBCR := 2
const MAX_WIDTH := 1280
const MAX_CAMERAS := 2


## Tek bir kameranin durumu ve dokulari.
class Slot:
	var feed: CameraFeed
	var datatype := -1
	var color_range := 0
	var shader_mode := 0
	var frame_seen := false
	var tex_rgb := CameraTexture.new()
	var tex_y := CameraTexture.new()
	var tex_cbcr := CameraTexture.new()
	var tex_ycbcr := CameraTexture.new()
	var format := {}

	func on_frame() -> void:
		frame_seen = true


var slots: Array = []           # acik kameralar (Slot); 0 = birincil
var ready_ok := false
var info := {}                  # tani bilgileri (ekranda / PC'ye)
var last_error := ""
var _starting := false

# birincil kamera icin kisayollar (eski kodla uyum)
var feed: CameraFeed:
	get: return slots[0].feed if not slots.is_empty() else null
var datatype: int:
	get: return slots[0].datatype if not slots.is_empty() else -1
var color_range: int:
	get: return slots[0].color_range if not slots.is_empty() else 0


func _log(t: String) -> void:
	log_line.emit(t)


func count() -> int:
	return slots.size()


func camera_id(i: int) -> String:
	if i < 0 or i >= slots.size():
		return ""
	return slots[i].feed.get_name().split(" | ")[0].strip_edges()


## Kameralari baslatir; en az biri acildiysa true. Zaten aciksa hemen doner.
func start() -> bool:
	if ready_ok and not slots.is_empty() and slots[0].feed.feed_is_active:
		return true
	if _starting:
		while _starting:
			await get_tree().process_frame
		return ready_ok
	_starting = true
	ready_ok = false
	last_error = ""
	var ok := await _start_impl()
	_starting = false
	ready_ok = ok
	return ok


func _start_impl() -> bool:
	# 1) izinler
	if OS.get_name() == "Android":
		var granted := await _request_camera_permission()
		info["izin_camera"] = granted
		OS.request_permissions()  # manifestteki diger tehlikeli izinler (HorizonOS HEADSET_CAMERA dahil)
		await get_tree().create_timer(0.3).timeout
		info["izinler"] = OS.get_granted_permissions()
		if not granted:
			last_error = "kamera izni verilmedi"
			return false
	# 2) listeyi (yeniden) tara
	if CameraServer.monitoring_feeds:
		CameraServer.monitoring_feeds = false
		await get_tree().process_frame
	CameraServer.monitoring_feeds = true
	var t := 0.0
	while CameraServer.get_feed_count() == 0 and t < 3.0:
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	var feeds := CameraServer.feeds()
	var names := []
	for f in feeds:
		var fl := []
		for fm in f.get_formats():
			fl.append("%dx%d" % [fm.get("width", 0), fm.get("height", 0)])
		names.append("%s (konum %d, formatlar %s)" % [f.get_name(), f.get_position(), ", ".join(fl)])
	info["kameralar"] = names
	_log("Kameralar: %s" % str(names))
	if feeds.is_empty():
		last_error = "kamera bulunamadı"
		return false
	# 3) odaya bakan kameralar (FEED_BACK); yoksa ilk kamera
	var chosen := []
	for f in feeds:
		if f.get_position() == CameraFeed.FEED_BACK and chosen.size() < MAX_CAMERAS:
			chosen.append(f)
	if chosen.is_empty():
		chosen.append(feeds[0])
	slots.clear()
	for f in chosen:
		var sl := Slot.new()
		sl.feed = f
		if f.feed_is_active:
			f.feed_is_active = false
			await get_tree().create_timer(0.1).timeout
		var formats: Array = f.get_formats()
		var pick := -1
		var best_area := 0
		for j in formats.size():
			var w: int = formats[j].get("width", 0)
			var h: int = formats[j].get("height", 0)
			if w <= MAX_WIDTH and w * h > best_area:
				best_area = w * h
				pick = j
		if pick < 0 and not formats.is_empty():
			pick = 0
		if pick >= 0:
			f.set_format(pick, {})
			sl.format = formats[pick]
			sl.color_range = _color_range(formats[pick])
		else:
			sl.color_range = 1 if OS.get_name() == "Android" else 0
		slots.append(sl)
	await get_tree().process_frame
	# 4) ac ve ilk kareleri bekle
	for sl in slots:
		sl.frame_seen = false
		if not sl.feed.frame_changed.is_connected(sl.on_frame):
			sl.feed.frame_changed.connect(sl.on_frame)
		sl.feed.feed_is_active = true
	t = 0.0
	while t < 4.0:
		var all_seen := true
		for sl in slots:
			all_seen = all_seen and sl.frame_seen
		if all_seen:
			break
		await get_tree().create_timer(0.05).timeout
		t += 0.05
	var alive := []
	for sl in slots:
		if sl.frame_seen:
			_setup_textures(sl)
			if sl.datatype in [CameraFeed.FEED_RGB, CameraFeed.FEED_YCBCR_SEP, CameraFeed.FEED_YCBCR]:
				alive.append(sl)
				continue
		sl.feed.feed_is_active = false  # kare gelmedi ya da desteklenmeyen tip: kapat
	slots = alive
	if slots.is_empty():
		last_error = "kamera açıldı ama kare gelmedi"
		return false
	var opened := []
	for sl in slots:
		opened.append("%s %s tip %d" % [sl.feed.get_name(), str(sl.format.get("width", 0)) + "x" + str(sl.format.get("height", 0)), sl.datatype])
	info["acik"] = opened
	_log("Açık: %s" % str(opened))
	return true


func stop() -> void:
	for sl in slots:
		if sl.feed.feed_is_active:
			sl.feed.feed_is_active = false
	ready_ok = false


func _request_camera_permission() -> bool:
	const CAMERA := "android.permission.CAMERA"
	if CAMERA in OS.get_granted_permissions():
		return true
	if OS.request_permission("CAMERA"):
		return true
	var t := 0.0
	var result := [false]
	var cb := func(name: String, granted: bool):
		if name == CAMERA:
			result[0] = granted
			result.append(true)
	get_tree().on_request_permissions_result.connect(cb)
	while result.size() < 2 and t < 30.0:  # kullanici izin penceresine cevap verene kadar
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	get_tree().on_request_permissions_result.disconnect(cb)
	return result[0] or CAMERA in OS.get_granted_permissions()


func _color_range(fmt: Dictionary) -> int:
	var cr: String = fmt.get("color_range", "")
	if cr == "full":
		return 0
	if cr == "video":
		return 1
	return 1 if OS.get_name() in ["Android", "Windows"] else 0


func _setup_textures(sl: Slot) -> void:
	sl.datatype = sl.feed.get_datatype()
	var id := sl.feed.get_id()
	sl.tex_rgb.which_feed = CameraServer.FEED_RGBA_IMAGE
	sl.tex_y.which_feed = CameraServer.FEED_Y_IMAGE
	sl.tex_cbcr.which_feed = CameraServer.FEED_CBCR_IMAGE
	sl.tex_ycbcr.which_feed = CameraServer.FEED_YCBCR_IMAGE
	for tx in [sl.tex_rgb, sl.tex_y, sl.tex_cbcr, sl.tex_ycbcr]:
		tx.camera_feed_id = id
		tx.camera_is_active = true
	match sl.datatype:
		CameraFeed.FEED_RGB:
			sl.shader_mode = SHADER_MODE_RGB
		CameraFeed.FEED_YCBCR_SEP:
			sl.shader_mode = SHADER_MODE_YCBCR_SEP
		CameraFeed.FEED_YCBCR:
			sl.shader_mode = SHADER_MODE_YCBCR


func texture_size(i := 0) -> Vector2:
	if i >= slots.size():
		return Vector2.ZERO
	var sl: Slot = slots[i]
	match sl.datatype:
		CameraFeed.FEED_YCBCR_SEP:
			return sl.tex_y.get_size()
		CameraFeed.FEED_YCBCR:
			return sl.tex_ycbcr.get_size()
	return sl.tex_rgb.get_size()


## Gosterim icin ShaderMaterial parametrelerini doldurur (camera_view.gdshader).
func apply_to(mat: ShaderMaterial, i := 0) -> void:
	if i >= slots.size():
		return
	var sl: Slot = slots[i]
	mat.set_shader_parameter("rgb_texture", sl.tex_rgb)
	mat.set_shader_parameter("y_texture", sl.tex_y)
	mat.set_shader_parameter("cbcr_texture", sl.tex_cbcr)
	mat.set_shader_parameter("ycbcr_texture", sl.tex_ycbcr)
	mat.set_shader_parameter("mode", sl.shader_mode)
	mat.set_shader_parameter("color_range", sl.color_range)


## Blok okuma icin renkli duzlemler: {"y", "cbcr", "video_range"} ya da {"rgb"}. Alinamazsa bos.
func grab_planes(i := 0) -> Dictionary:
	if not ready_ok or i >= slots.size():
		return {}
	var sl: Slot = slots[i]
	match sl.datatype:
		CameraFeed.FEED_YCBCR_SEP:
			var y := sl.tex_y.get_image()
			var c := sl.tex_cbcr.get_image()
			if y == null or y.is_empty():
				return {}
			return {"y": y, "cbcr": c, "video_range": sl.color_range == 1}
		CameraFeed.FEED_RGB:
			var rgb := sl.tex_rgb.get_image()
			return {} if rgb == null or rgb.is_empty() else {"rgb": rgb}
	return {}


## Mat tespiti icin parlaklik (ya da RGB) goruntusu. Alinamazsa null.
func grab_image(i := 0) -> Image:
	if not ready_ok or i >= slots.size():
		return null
	var sl: Slot = slots[i]
	var img: Image = null
	match sl.datatype:
		CameraFeed.FEED_YCBCR_SEP:
			img = sl.tex_y.get_image()
		CameraFeed.FEED_YCBCR:
			img = sl.tex_ycbcr.get_image()  # Y kanali R'de (YUYV): parlaklik icin yeterli
			if img and not img.is_empty():
				img = _r_channel(img)
		_:
			img = sl.tex_rgb.get_image()
	if img == null or img.is_empty():
		return null
	return img


## Android Camera2 kamera ozelliklerinden lens kalibrasyonu (Meta'nin Passthrough Camera API'sinin
## onerdigi yol): ic parametreler [fx, fy, cx, cy, s], lens konumu/acisi, sensor boyutu.
## Godot'nun Java koprusu (JavaClassWrapper / AndroidRuntime) ile okunur. Basarisizsa "hata" anahtari.
const LENS_KEYS := ["android.lens.intrinsicCalibration", "android.lens.poseTranslation",
	"android.lens.poseRotation", "android.lens.poseReference", "android.lens.distortion",
	"android.lens.radialDistortion", "android.sensor.info.activeArraySize", "android.sensor.info.pixelArraySize",
	"android.sensor.info.preCorrectionActiveArraySize", "com.meta.extra_metadata.position",
	"com.meta.extra_metadata.camera_source"]

func read_lens_info() -> Dictionary:
	var out := {}
	if OS.get_name() != "Android":
		out["hata"] = "Android değil"
		return out
	if not feed:
		out["hata"] = "kamera açık değil"
		return out
	var cam_id := feed.get_name().split(" | ")[0].strip_edges()
	out["kamera_id"] = cam_id
	if not Engine.has_singleton("AndroidRuntime"):
		out["hata"] = "AndroidRuntime yok"
		return out
	var rt = Engine.get_singleton("AndroidRuntime")
	var ctx = rt.getApplicationContext()
	var mgr = ctx.getSystemService("camera") if ctx else null
	if mgr == null:
		out["hata"] = "CameraManager alınamadı"
		return out
	var ch = mgr.getCameraCharacteristics(cam_id)
	if ch == null:
		out["hata"] = "özellikler alınamadı: %s" % str(JavaClassWrapper.get_exception())
		return out
	var keys = ch.getKeys()
	if keys == null:
		out["hata"] = "anahtar listesi yok"
		return out
	var n: int = keys.size()
	out["anahtar_sayisi"] = n
	var arrays = JavaClassWrapper.wrap("java.util.Arrays")
	for i in n:
		var k = keys.get(i)
		if k == null:
			continue
		var name: String = str(k.getName())
		if not name in LENS_KEYS:
			continue
		var v = ch.get(k)
		out[name] = _java_value(v, arrays)
	var ex = JavaClassWrapper.get_exception()
	if ex != null:
		out["java_istisna"] = str(ex)
	return out


## Java degerini GDScript'e cevir: dizi zaten donustuyse oldugu gibi; JavaObject ise metne cevirip sayilari ayikla.
func _java_value(v, arrays) -> Variant:
	if v == null:
		return null
	if v is PackedFloat32Array or v is PackedFloat64Array or v is PackedInt32Array or v is Array or v is int or v is float or v is String:
		return v
	var text := ""
	if arrays:
		text = str(arrays.toString(v))
	if text == "" or text == "null":
		text = str(v.toString()) if v.has_method("toString") else str(v)
	var nums := []
	var rx := RegEx.create_from_string("-?\\d+(\\.\\d+)?([eE]-?\\d+)?")
	for m in rx.search_all(text):
		nums.append(float(m.get_string()))
	return {"metin": text, "sayilar": nums}


func _r_channel(img: Image) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_R8)
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			out.set_pixel(x, y, Color(img.get_pixel(x, y).r, 0, 0))
	return out
