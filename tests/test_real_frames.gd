extends SceneTree
## Gozlukten gelen GERCEK kamera kareleriyle mat tespiti (tests/real_frames).
## Her karenin yaninda o anki kafa pozu ve elle onaylanmis mat pozu (meta.json) var.
## godot --headless -s tests/test_real_frames.gd
var fails := 0

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

func xf(a: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])), Vector3(a[9], a[10], a[11]))

## Yuklenen PNG'de parlaklik R kanalinda (Y duzlemi) -> gozlukteki gibi tek kanal R8.
func as_r8(img: Image) -> Image:
	img.convert(Image.FORMAT_RGB8)
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_R8)
	for y in img.get_height():
		for x in img.get_width():
			out.set_pixel(x, y, Color(img.get_pixel(x, y).r, 0, 0))
	return out

func _init() -> void:
	var floors := []
	for i in 26:
		floors.append(i * 0.01)  # 0..25 cm
	for i in range(1, 5):
		var base := "res://tests/real_frames/s%02d" % i
		var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base + "_meta.json"))
		var img := as_r8(Image.load_from_file(base + "_cam.png"))
		var head := xf(meta.head)
		var table := xf(meta.table)
		var t0 := Time.get_ticks_msec()
		var r := MatDetector.detect(img, head, 0.0, 1.0, {}, Vector3.ZERO, floors)
		var ms := Time.get_ticks_msec() - t0
		var line := "esik %s, %d ms" % [str(r.get("threshold")), ms]
		if r.has("quad"):
			line += ", kose(px) %s" % str(r.quad).replace("(", "").replace(")", "")
		if r.has("err"):
			line += ", hata %.3f, hfov %.1f, egim %.1f, yukseklik %.2f" % [r.err, r.hfov, r.pitch, r.floor_y]
		if r.ok:
			var c: Vector3 = r.transform * Vector3(0.5, 0, 0.5)
			var tc := table * Vector3(0.5, 0, 0.5)
			line += " | bulunan merkez %s, onayli mat merkezi %s, fark %.0f cm" % [str(c.snapped(Vector3.ONE * 0.01)), str(tc.snapped(Vector3.ONE * 0.01)), Vector2(c.x - tc.x, c.z - tc.z).length() * 100]
		print("kare %d: ok=%s %s %s" % [i, r.ok, r.reason, line])
	print("FAILS: ", fails)
	quit()
