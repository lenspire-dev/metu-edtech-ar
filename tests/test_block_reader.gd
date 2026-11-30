extends SceneTree
## BlockReader testi: gercek blok fotograflari (tek bloklar + 8 blokluk serit), farkli cozunurluklerde.
## godot --headless -s tests/test_block_reader.gd
var fails := 0

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

func scaled(img: Image, block_px: int, block_frac: float) -> Image:
	# block_frac: bir bloğun goruntu genisligine orani
	var target_w := int(block_px / block_frac)
	var im := img.duplicate() as Image
	if target_w < im.get_width():
		im.resize(target_w, int(im.get_height() * float(target_w) / im.get_width()), Image.INTERPOLATE_LANCZOS)
	return im

func _init() -> void:
	var singles := {"tek_yukari": "YUKARI", "tek_asagi": "AŞAĞI", "tek_sag": "SAĞ", "tek_sol": "SOL"}
	for f in singles:
		var img := Image.load_from_file("res://tests/block_photos/%s.jpg" % f)
		for bp in [0, 30, 22]:
			var im := img if bp == 0 else scaled(img, bp, 0.5)
			var r := BlockReader.read(im)
			var ok: bool = r.dirs.size() == 1 and r.dirs[0] == singles[f]
			check("%s blok~%s px" % [f, "orijinal" if bp == 0 else str(bp)], ok, "%s %s" % [str(r.dirs), r.reason])
	var truth := ["SAĞ", "SOL", "SOL", "YUKARI", "SOL", "SAĞ", "AŞAĞI", "SOL"]
	var strip := Image.load_from_file("res://tests/block_photos/serit_tepeden.jpg")
	for bp in [0, 30, 22]:
		var im := strip if bp == 0 else scaled(strip, bp, 0.105)
		var t0 := Time.get_ticks_msec()
		var r := BlockReader.read(im)
		check("8 blok serit, blok~%s px" % ("orijinal" if bp == 0 else str(bp)), r.dirs == truth,
			"%s (%d ms, %dx%d)" % [" ".join(r.dirs), Time.get_ticks_msec() - t0, im.get_width(), im.get_height()])
	# Gozlukten gelen gercek serit goruntuleri. Kural: bloğun YAZISI (cevrilmis olsa da kimligi).
	var real := {
		"oku_a": ["SAĞ", "AŞAĞI", "AŞAĞI"],    # Move Right + yan cevrilmis iki Move Down
		"oku_c": ["SAĞ", "AŞAĞI", "AŞAĞI"],    # ucuncu Move Down cevrilmis (oku sola) -> yine AŞAĞI
		"oku_d": ["SAĞ"],
	}
	for f in real:
		var img := Image.load_from_file("res://tests/real_strips/%s.png" % f)
		var r := BlockReader.read(img)
		check("gercek serit %s (yazi/kimlik)" % f, r.dirs == real[f], " ".join(r.dirs))
	# v1.4 gozlukten gelen tahta okumalari (duzeltilmis zincir goruntusu): 11 ve 5 blok
	var c11 := ["SAĞ", "SAĞ", "SAĞ", "AŞAĞI", "AŞAĞI", "SOL", "SOL", "SOL", "SOL", "SOL", "SOL"]
	var v14 := {"v14_111691": c11, "v14_162789": c11, "v14_187377": c11.slice(0, 5)}
	for f in v14:
		var r := BlockReader.read(Image.load_from_file("res://tests/quest_frames/%s.png" % f))
		check("gozluk tahta zinciri %s" % f, r.dirs == v14[f], " ".join(r.dirs))
	print("FAILS: ", fails)
	quit(1 if fails else 0)
