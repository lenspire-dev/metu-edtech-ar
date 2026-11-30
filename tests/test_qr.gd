extends SceneTree
## QR okuyucu: kullanicinin QR'i (ortada logo), qrencode ile uretilmis 3x3 / 5x5 / 7x7 leveller; logo,
## donme, perspektif, kucuk, gurultu, sahne icinde. Ve level metni ayristirma.
## godot --headless -s tests/test_qr.gd
var fails := 0

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

const T3 := "KAYIPBALIK|OKYANUS-7X7|29E3|>...#..|###.#..|....*..|..*....|..##...|.....##|......F"
const T5 := "KAYIPBALIK|MERCAN-5X5|7C3D|>..#.|.#.*.|...#.|*...B|..K.F"
const T1 := "KAYIPBALIK|MINI-3X3|A1B2|>.#|.*.|..F"

func _init() -> void:
	var cases := {
		"okyanus_logo": T3, "okyanus_q": T3, "okyanus_l": T3, "okyanus_q_logo": T3, "okyanus_rot23": T3,
		"okyanus_persp": T3, "okyanus_small": T3, "okyanus_scene": T3,
		"mercan_m": T5, "mercan_rot180": T5, "mercan_noisy": T5,
		"mini_h": T1, "mini_logo": T1,
	}
	for f in cases:
		var img := Image.load_from_file("res://tests/qr/%s.png" % f)
		var t0 := Time.get_ticks_msec()
		var r := QrDecoder.decode(img)
		check("QR %s" % f, r.ok and r.text == cases[f], "%s (%d ms) %s" % [r.get("reason", ""), Time.get_ticks_msec() - t0, str(r.get("version", ""))])
	var empty := Image.create(400, 300, false, Image.FORMAT_RGB8)
	empty.fill(Color(0.5, 0.45, 0.4))
	check("QR yoksa okunmaz", not QrDecoder.decode(empty).ok)
	print("FAILS: ", fails)
	quit(1 if fails else 0)
