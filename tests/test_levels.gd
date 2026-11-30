extends SceneTree
## Leveller: mat yerlesince secim; level yoksa sadece +; QR ile ekleme (gercek QR goruntusu ve 3D sahnede
## cercevede tutulan QR), 3x3 / 5x5 / 7x7 onizleme, < > gecis, GIR -> oyun butonlari, LEVELLER -> geri,
## ayni QR tekrar eklenmez, gecersiz QR reddedilir, leveller cihazda saklanir.
## godot --path . -s tests/test_levels.gd
var fails := 0

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

const T5 := "KAYIPBALIK|MERCAN-5X5|7C3D|>..#.|.#.*.|...#.|*...B|..K.F"
const T1 := "KAYIPBALIK|MINI-3X3|A1B2|>.#|.*.|..F"

func vis(s, n: String) -> bool:
	return (s._btn[n] as PokeButton).is_visible_in_tree()

func _init() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://kayip_balik.cfg"))
	var s = load("res://xr_main.tscn").instantiate()
	root.add_child(s)
	await process_frame
	s._start_btn.press()
	s.confirm_move()
	check("mat yerlesince level secimi; oyun butonlari gizli", s._sel_ui.visible and not s._panel.visible and not s.in_level)
	check("hazir level hep var: GIR ve +, tek level oldugu icin < > yok", s.levels.size() == 1 and vis(s, "GİR") and vis(s, "EKLE") and not vis(s, "ÖNCEKİ") and not vis(s, "SONRAKİ"))
	check("secim yazisinda OYNA ikonu", s.game.status.contains("{onayla}") and IconText._segments("a {onayla} b")[1] == ["icon", "onayla"])
	check("hazir 5x5 bolum onizlenir", s.game.level.width == 5 and s.game.board.piece.visible and s.game.status.contains("KAYIP BALIK 5X5"), s.game.status)
	# hazir level olmasaydi: sadece +
	s.levels.clear()
	s._show_selected()
	check("level yokken sadece + (EKLE)", vis(s, "EKLE") and not vis(s, "GİR") and not vis(s, "ÖNCEKİ"))
	check("level yok mesaji, balik gizli", s.game.status.contains("bölüm yok") and not s.game.board.piece.visible, s.game.status)
	s.levels = [s.BUILTIN_LEVEL.duplicate(true)]
	s.level_index = 0
	s._show_selected()
	# gercek QR goruntusu -> level
	var q := QrDecoder.decode(Image.load_from_file("res://tests/qr/okyanus_logo.png"))
	var a: Dictionary = s.add_level_text(q.text)
	check("QR'dan level eklendi (7x7), hazir levelin arkasina", a.ok and a.new and s.levels.size() == 2 and s.level_index == 1 and s.game.level.width == 7, s.game.status)
	check("iki level: < > gorunur", vis(s, "GİR") and vis(s, "ÖNCEKİ") and vis(s, "EKLE"))
	s.add_level_text(T5)
	s.add_level_text(T1)
	check("dort level, son eklenen secili (3x3)", s.levels.size() == 4 and s.level_index == 3 and s.game.level.width == 3 and absf(s.game.board.CELL - 1.0 / 3.0) < 1e-6)
	check("< > gorunur", vis(s, "ÖNCEKİ") and vis(s, "SONRAKİ"))
	s._btn["SONRAKİ"].press()
	check("> ile basa (hazir 5x5) doner", s.level_index == 0 and s.game.level.width == 5, s.game.status)
	s._btn["ÖNCEKİ"].press()
	s._btn["ÖNCEKİ"].press()
	check("< < ile 5x5", s.level_index == 2 and s.game.level.width == 5 and absf(s.game.board.CELL - 0.2) < 1e-6)
	check("secim mesaji level adini gosterir", s.game.status.contains("MERCAN-5X5") and s.game.status.contains("3 / 4"), s.game.status)
	var d: Dictionary = s.add_level_text(T5)
	check("ayni QR tekrar eklenmez", d.ok and not d.new and s.levels.size() == 4)
	var bad: Dictionary = s.add_level_text("KAYIPBALIK|BOZUK|0000|>..|..|...")
	check("bozuk level reddedilir", not bad.ok and s.levels.size() == 4, bad.reason)
	check("baska QR reddedilir", not s.add_level_text("https://example.com").ok)
	# GIR -> oyun
	s._btn["GİR"].press()
	check("GIR: oyun butonlari gorunur, secim gizli", s.in_level and s._panel.visible and not s._sel_ui.visible and vis(s, "OKU") and vis(s, "LEVELLER"))
	s.program.assign(["SAĞ", "SAĞ"])
	s._btn["ÇALIŞTIR"].press()
	await create_timer(1.7).timeout
	check("5x5 levelda balik yuruyor", s.game.interp.pos == Vector2i(2, 0), str(s.game.interp.pos))
	s._btn["LEVELLER"].press()
	check("LEVELLER: secime doner, program silinir", s._sel_ui.visible and not s._panel.visible and s.program.is_empty())
	# kayit
	var s2 = load("res://xr_main.tscn").instantiate()
	root.add_child(s2)
	await process_frame
	check("leveller cihazda saklanir (hazir level basta, bir kez)", s2.levels.size() == 4 and s2.levels[0].get("builtin", false) and s2.levels[1].name == "OKYANUS-7X7")
	var cf := ConfigFile.new()
	cf.load("user://kayip_balik.cfg")
	check("hazir level kayda yazilmaz", (cf.get_value("levels", "list", []) as Array).size() == 3)
	check("yeniden acilista da ayni QR tekrar eklenmez", not s2.add_level_text(T5).new and s2.levels.size() == 4)
	s2.queue_free()
	# 3D sahne: elde tutulan QR karti OKU/QR cercevesinin oldugu yerde, kamera ile cekilmis
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 960)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.3, 0.28, 0.26)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.fov = 90.0
	vp.add_child(cam)
	var card := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.16, 0.16)
	card.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = ImageTexture.create_from_image(Image.load_from_file("res://tests/qr/mercan_m.png"))
	card.material_override = mat
	vp.add_child(card)
	card.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(20)) * Basis(Vector3.RIGHT, deg_to_rad(-15)), Vector3(0.03, s.READ_FRAME_Y, -s.READ_FRAME_D))
	for k in 3:
		await RenderingServer.frame_post_draw
	var shot: Image = vp.get_texture().get_image()
	s.cam_hints = {"0": {"hfov": 90.0, "pitch": 0.0}}
	s._qr_tries = 0
	var r: Dictionary = s.scan_qr_planes({"rgb": shot})
	check("cercevede tutulan QR okunur (3D sahne)", r.ok and r.text == T5, str(r.get("reason", "")))
	# + basilinca IPTAL olur, kucuk QR cercevesi; tekrar basinca iptal
	s._enter_select()
	s.start_qr_scan()
	check("+ basilinca IPTAL butonu ve kucuk cerceve", s._qr_scanning and s._btn["EKLE"].text == "VAZGEÇ" and s._read_frame.visible and s._read_frame.scale.x < 0.7)
	s._btn["EKLE"].press()
	check("IPTAL: tarama durur, + geri gelir", not s._qr_scanning and s._btn["EKLE"].text == "EKLE" and not s._read_frame.visible)
	# agir is arka planda: QR cozerken oyun kareleri akmaya devam eder
	var big := Image.load_from_file("res://tests/qr/okyanus_scene.png")
	var frames := [0]
	var counter := func(): frames[0] += 1
	process_frame.connect(counter)
	var rb: Dictionary = await s.run_bg(func(): return QrDecoder.decode(big))
	process_frame.disconnect(counter)
	check("QR arka planda cozulur, oyun donmaz", rb.ok and frames[0] >= 2, "%d kare" % frames[0])
	var det_img: Image = shot
	var r_sync: Dictionary = s.detect_only(det_img, s.camera.global_transform)
	var r_bg: Dictionary = await s.detect_bg(det_img, s.camera.global_transform)
	check("mat tespiti arka planda ayni sonucu verir", r_sync.ok == r_bg.ok and r_sync.reason == r_bg.reason)

	# hazir 5x5: eldeki bloklarla (2 AŞAĞI, 3 YUKARI, 4 SAĞ, 6 SOL) cozulur
	var sol := ["SAĞ", "SAĞ", "SAĞ", "SAĞ", "YUKARI", "YUKARI", "YUKARI", "SOL", "SOL", "SOL", "SOL", "AŞAĞI"]
	var have := {"AŞAĞI": 2, "YUKARI": 3, "SAĞ": 4, "SOL": 6}
	var fits := true
	for k in have:
		if sol.count(k) > have[k]:
			fits = false
	check("cozum eldeki bloklara sigar", fits)
	s.level_index = 0
	s._show_selected()
	s._btn["GİR"].press()
	s.program.assign(sol)
	s._btn["ÇALIŞTIR"].press()
	await create_timer(0.75 * sol.size() + 1.0).timeout
	check("en kisa cozum 12 blok (yildiz icin)", s.game.optimal == 12, str(s.game.optimal))
	check("12 blokla 3 yildiz, kaydedildi", s.last_stars == 3 and int(s.stars_best.get("HAZIR5", 0)) == 3, "%d" % s.last_stars)
	check("yildizlar matin ustunde", s._stars_node != null and s._stars_node.get_child_count() == 3)
	check("kazanma yazisinda yildiz ikonlari", s.game.status.contains("{yildiz}{yildiz}{yildiz}"), s.game.status)
	check("hazir 5x5: anahtar alinir, kapi acilir, aileye ulasilir", s.game.interp.has_key and s.game.interp.door_open
		and s.game.level.get_cell(s.game.interp.pos) == Level.Cell.GOAL, "%s %s" % [s.game.interp.pos, s.game.status])
	var wrong: Array[String] = []
	wrong.assign(sol)
	wrong.remove_at(4)  # bir YUKARI eksik: gemiye varmadan sola doner
	s.game.reset()
	s.game.run_commands(wrong)
	await create_timer(0.75 * wrong.size() + 0.5).timeout
	var s4 = load("res://xr_main.tscn").instantiate()
	root.add_child(s4)
	await process_frame
	check("en iyi yildiz cihazda saklanir", int(s4.stars_best.get("HAZIR5", 0)) == 3, str(s4.stars_best))
	s4.queue_free()
	check("yanlis program aileye ulasamaz", s.game.level.get_cell(s.game.interp.pos) != Level.Cell.GOAL)
	check("yildiz kurali: 12->3, 14->2, 15->1", Game.stars_for(12, 12) == 3 and Game.stars_for(14, 12) == 2 and Game.stars_for(15, 12) == 1)
	# hatali adim kirmizi: 5x5'te 1. adim YUKARI = kayaya carpar
	s.program.assign(["YUKARI", "SAĞ"])
	s._refresh_program()
	s._btn["ÇALIŞTIR"].press()
	await create_timer(0.6).timeout
	var red: Color = (s._prog_icons[0].get_child(0) as Sprite3D).modulate
	check("kayaya carpan adim kirmizi", s._fail_step == 0 and red.r > 0.9 and red.g < 0.4, str(red))
	await create_timer(3.5).timeout
	check("baştan baslayinca da kirmizi kalir", s._fail_step == 0)
	s._btn["SIFIRLA"].press()
	check("SIFIRLA kirmiziyi kaldirir", s._fail_step == -1)
	s._btn["LEVELLER"].press()
	# eski surumde kayitli bolumler bir kez silinir
	var cfo := ConfigFile.new()
	cfo.set_value("levels", "list", [{"id": "ESKI", "name": "ESKI-7X7", "rows": Array(Game.LEVEL_1)}])
	cfo.save("user://kayip_balik.cfg")
	var s3 = load("res://xr_main.tscn").instantiate()
	root.add_child(s3)
	await process_frame
	var cfn := ConfigFile.new()
	cfn.load("user://kayip_balik.cfg")
	check("eski kayitli bolumler silindi, sadece hazir 5x5", s3.levels.size() == 1 and s3.levels[0].name == "KAYIP BALIK 5X5"
		and (cfn.get_value("levels", "list", []) as Array).is_empty() and int(cfn.get_value("levels", "surum", 0)) == 2)
	s3.queue_free()

	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://kayip_balik.cfg"))
	print("FAILS: ", fails)
	quit(1 if fails else 0)
