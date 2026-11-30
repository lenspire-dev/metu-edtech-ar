extends SceneTree
## Bakilan yerden okuma (ViewReader): bloklar elde tutulan bir tahtanin ustunde, sanal kameranin
## onunde farkli aci/egimlerle. Gercek blok fotograflarindan kirpilmis dokular kullanilir.
## godot -s tests/test_view_reader.gd   (pencereli; GPU gerekir)
var fails := 0
var vp: SubViewport
var cam: Camera3D
var board_node: Node3D
var tex := {}

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

func block_texture(file: String) -> ImageTexture:
	var img := Image.load_from_file("res://tests/block_photos/%s.jpg" % file)
	img.convert(Image.FORMAT_RGB8)
	var w := img.get_width()
	var h := img.get_height()
	var m := PackedByteArray()
	m.resize(w * h)
	for y in h:
		for x in w:
			m[y * w + x] = 1 if BlockReader.is_blue(img.get_pixel(x, y)) else 0
	return ImageTexture.create_from_image(img.get_region(BlockReader._components(m, w, h)[0].rect))

func setup() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.35, 0.33, 0.3)  # oda
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	cam = Camera3D.new()
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.fov = 80.0
	cam.near = 0.02
	vp.add_child(cam)
	tex["YUKARI"] = block_texture("tek_yukari")
	tex["AŞAĞI"] = block_texture("tek_asagi")
	tex["SAĞ"] = block_texture("tek_sag")
	tex["SOL"] = block_texture("tek_sol")

## Tahta (kahverengi) + uzerinde bloklar. Tahta kameranin onunde: dist m uzakta, pitch (geri yatik),
## roll (yana egik) derece. Bloklar tahtanin uzerinde soldan saga; rot: her bloğun kendi donusu.
func build(prog: Array, size_m: float, dist: float, pitch: float, roll: float, rots: Array = []) -> void:
	if board_node:
		board_node.queue_free()
	board_node = Node3D.new()
	vp.add_child(board_node)
	var plank := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(size_m * prog.size() * 1.3 + 0.06, 0.012, size_m * 2.2)
	plank.mesh = pm
	var wm := StandardMaterial3D.new()
	wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wm.albedo_color = Color(0.45, 0.32, 0.2)
	plank.material_override = wm
	board_node.add_child(plank)
	for i in prog.size():
		var q := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(size_m, size_m)
		q.mesh = plane
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = tex[prog[i]]
		q.material_override = m
		board_node.add_child(q)
		var x := (i - (prog.size() - 1) / 2.0) * size_m * 1.1
		var r: float = rots[i] if i < rots.size() else 0.0
		q.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(-r)), Vector3(x, 0.007, 0))
	# tahta kameraya bakiyor (ust yuzu +Y -> kameraya dogru yatik), kameranin dist onunde
	cam.global_transform = Transform3D(Basis(), Vector3(0, 1.2, 0))
	var b := Basis(Vector3.RIGHT, deg_to_rad(90 - pitch)) * Basis(Vector3.UP, 0)
	b = Basis(Vector3.FORWARD, deg_to_rad(roll)) * b
	board_node.global_transform = Transform3D(b, Vector3(0, 1.2 - dist * 0.25, -dist))

func shot() -> Image:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()

func run(name: String, prog: Array, expect: Array, size_m: float, dist: float, pitch: float, roll: float, rots: Array = [], max_err := 0) -> void:
	build(prog, size_m, dist, pitch, roll, rots)
	var img: Image = await shot()
	if OS.get_environment("SAVE_SHOTS") != "":
		img.save_png(OS.get_environment("SAVE_SHOTS") + "/syn_%s.png" % name.left(12).replace(" ", "_"))
	var t0 := Time.get_ticks_msec()
	var r := ViewReader.read({"rgb": img})
	var ms := Time.get_ticks_msec() - t0
	var err := 0
	if r.dirs.size() != expect.size():
		err = 99
	else:
		for i in expect.size():
			if r.dirs[i] != expect[i]:
				err += 1
	check(name, err <= max_err, "%s  (%d ms) %s" % [" ".join(r.dirs), ms, r.get("reason", "")])
	if err > max_err and r.get("image") is Image:
		(r.image as Image).save_png("res://view_fail_%s.png" % name.replace(" ", "_"))

func _init() -> void:
	setup()
	await process_frame
	var prog := ["SAĞ", "SAĞ", "AŞAĞI", "SOL", "YUKARI"]
	await run("tahta karsida, 3 cm bloklar, 45 cm", prog, prog, 0.03, 0.45, 60.0, 0.0)
	await run("tahta egik (yatik 35)", prog, prog, 0.03, 0.45, 35.0, 0.0)
	await run("tahta yana egik 12", prog, prog, 0.03, 0.45, 60.0, 12.0)
	# gercek bloklar ~2.5 cm (tahta A4: 29.7 x 21 cm, fotograflarda kisa kenar ~8.4 blok)
	await run("2.5 cm bloklar, 40 cm", prog, prog, 0.025, 0.40, 60.0, 0.0, [], 1)
	await run("cevrilmis blok yazisini korur", ["SAĞ", "AŞAĞI", "AŞAĞI"], ["SAĞ", "AŞAĞI", "AŞAĞI"], 0.03, 0.45, 60.0, 0.0, [0, 90, -90], 1)  # kucuk goruntude yan yazi zor okunur
	# gercek gozluk serit goruntuleri de bakilan yer olarak okunabilmeli
	# (eski mat seridi goruntuleri; oku_a'nin 3. bloğu yan cevrilmis, kucultulmus bolgede 1 hata kabul)
	var real := {"oku_a": ["SAĞ", "AŞAĞI", "AŞAĞI"], "oku_c": ["SAĞ", "AŞAĞI", "AŞAĞI"]}
	for f in real:
		var r := ViewReader.read({"rgb": Image.load_from_file("res://tests/real_strips/%s.png" % f)})
		var e := 0
		for i in mini(r.dirs.size(), 3):
			if r.dirs[i] != real[f][i]:
				e += 1
		check("gercek goruntu %s" % f, r.dirs.size() == 3 and e <= 1, " ".join(r.dirs))
	# goruste blok yok
	board_node.visible = false
	var none := ViewReader.read({"rgb": await shot()})
	check("blok yoksa okunmaz", none.dirs.is_empty(), none.reason)
	board_node.visible = true
	# uygulama: VR sahnesi okuneni program listesine yazar, CALISTIR baslatir
	build(prog, 0.03, 0.45, 60.0, 0.0)
	var img: Image = await shot()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://kayip_balik.cfg"))
	var xr = load("res://xr_main.tscn").instantiate()
	root.add_child(xr)
	await process_frame
	xr._start_btn.press()
	xr.confirm_move()
	xr.cam_hints = {"0": {"hfov": 80.0, "pitch": 0.0}}  # bu sahnenin kamerasi (OTO'nun ogrendigi model)
	var roi: Rect2 = xr.frame_roi("0", img.get_width(), img.get_height())
	check("OKU cercevesi kamerada tahtanin oldugu yere duser", roi.has_point(Vector2(img.get_width() / 2.0, img.get_height() * 0.62)), str(roi))
	# cerceve baska yere duserse (tahta cercevenin disinda) okunmaz
	xr.cam_hints = {"0": {"hfov": 80.0, "pitch": -45.0}}
	var off: Dictionary = xr.read_in_frame({"rgb": img})
	check("tahta cercevenin disindaysa okunmaz", off.dirs.is_empty(), "%s %s" % [off.reason, off.get("roi")])
	xr.cam_hints = {"0": {"hfov": 80.0, "pitch": 0.0}}
	xr.read_with_planes({"rgb": img})
	check("uygulama: program listesine yazildi", xr.program == prog, str(xr.program))
	check("uygulama: durum mesaji", xr._status_label.text.contains("blok okudum"), xr._status_label.text)
	xr._btn["ÇALIŞTIR"].press()
	await create_timer(0.3).timeout
	check("uygulama: CALISTIR baslatir", xr.game.status == "Balık yüzüyor...", xr.game.status)
	print("FAILS: ", fails)
	quit(1 if fails else 0)
