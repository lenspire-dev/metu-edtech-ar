extends SceneTree
## MatDetector sentetik testi: bilinen pozdaki matin kamera goruntusu uretilir (detektorun bilmedigi
## gorus acisi, egim ve kafa-kamera kaymasiyla), detektorun buldugu Board pozu gercegiyle karsilastirilir.
## godot -s tests/test_mat_detector.gd   (pencereli; goruntu uretimi icin GPU gerekir)
var fails := 0
var vp: SubViewport
var cam: Camera3D
var mat_node: MeshInstance3D

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

func mat_texture() -> ImageTexture:
	var n := 280
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	img.fill(Color(0.95, 0.95, 0.93))
	var orange := Color(1.0, 0.45, 0.1)
	for k in 8:
		var p := clampi(int(k * (n - 1) / 7.0), 0, n - 1)
		for t in range(-2, 3):
			var q := clampi(p + t, 0, n - 1)
			for i in n:
				img.set_pixel(q, i, orange)
				img.set_pixel(i, q, orange)
	return ImageTexture.create_from_image(img)

func setup() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(640, 480)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.1, 0.12)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var floor := MeshInstance3D.new()
	var fm := PlaneMesh.new()
	fm.size = Vector2(20, 20)
	floor.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.albedo_color = Color(0.22, 0.2, 0.2)
	floor.material_override = fmat
	floor.position.y = -0.001
	vp.add_child(floor)
	mat_node = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	mat_node.mesh = pm
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.albedo_texture = mat_texture()
	mat_node.material_override = mm
	vp.add_child(mat_node)
	cam = Camera3D.new()
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.near = 0.05
	vp.add_child(cam)

## Matin merkezi + donusu (yere yatik), kafa konumu; kamera = kafa * egim + kayma.
func run_case(name: String, mat_center: Vector3, mat_yaw_deg: float, head_pos: Vector3, look_at: Vector3,
		true_hfov: float, true_pitch: float, cam_offset: Vector3, expect_ok := true, known_offset := Vector3.ZERO, tol_cm := 4.0) -> void:
	mat_node.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(mat_yaw_deg)), mat_center)
	var flat := look_at
	flat.y = head_pos.y
	var head := Transform3D(Basis.looking_at(flat - head_pos, Vector3.UP), head_pos)
	# kafa hafif asagi bakiyor (mata dogru); detektor bu egimi bilmiyor
	head = Transform3D(head.basis * Basis(Vector3.RIGHT, deg_to_rad(-25)), head_pos)
	var cam_xf := Transform3D(head.basis * Basis(Vector3.RIGHT, deg_to_rad(true_pitch)), head * cam_offset)
	cam.global_transform = cam_xf
	cam.fov = true_hfov
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var t0 := Time.get_ticks_msec()
	var r := MatDetector.detect(img, head, 0.0, 1.0, {}, known_offset)
	var ms := Time.get_ticks_msec() - t0
	if not expect_ok:
		check(name + " (bulunmamali)", not r.ok, "sebep: %s" % r.reason)
		return
	if not r.ok:
		check(name, false, "bulunamadi: %s" % r.reason)
		img.save_png("res://fail_%s.png" % name.replace(" ", "_"))
		return
	var t: Transform3D = r.transform
	var got_c := t * Vector3(0.5, 0, 0.5)
	var dc := Vector2(got_c.x - mat_center.x, got_c.z - mat_center.z).length()
	# donus farki (90 derece katlari esdeger)
	var gy := rad_to_deg(atan2(-t.basis.x.z, t.basis.x.x))
	var dy := fposmod(gy - mat_yaw_deg + 45.0, 90.0) - 45.0
	check(name, dc < tol_cm / 100.0 and absf(dy) < 2.5,
		"merkez farki %.1f cm, donus farki %.1f, hfov %.1f (gercek %.0f), egim %.1f (gercek %.0f), hata %.3f, %d ms"
		% [dc * 100, dy, r.hfov, true_hfov, r.pitch, true_pitch, r.err, ms])
	# on kenar (row 6) kullaniciya yakin olmali
	var near_mid := t * Vector3(0.5, 0, 1.0)
	var far_mid := t * Vector3(0.5, 0, 0.0)
	check(name + ": on kenar kullaniciya yakin", near_mid.distance_to(head_pos) < far_mid.distance_to(head_pos))

func _init() -> void:
	setup()
	await process_frame
	var off := Vector3(0.03, -0.02, -0.06)
	# kamera kaymasi bilinmiyor: birkac cm sapma beklenir (OTO sonrasi onay/duzeltme ogrenmesi bunu kapatir)
	await run_case("kayma bilinmiyor: onden", Vector3(0, 0, 0), 0.0, Vector3(0.0, 1.5, 1.7), Vector3(0, 0, 0), 90.0, -10.0, off, true, Vector3.ZERO, 10.0)
	await run_case("kayma bilinmiyor: yandan", Vector3(0, 0, 0), 10.0, Vector3(1.5, 1.6, 1.2), Vector3(0, 0, 0), 85.0, -5.0, off, true, Vector3.ZERO, 10.0)
	# kamera kaymasi biliniyor (ogrenilmis): sapma kucuk olmali
	await run_case("onden", Vector3(0, 0, 0), 0.0, Vector3(0.0, 1.5, 1.7), Vector3(0, 0, 0), 90.0, -10.0, off, true, off, 4.0)
	await run_case("donuk mat 25", Vector3(0.3, 0, -0.2), 25.0, Vector3(0.1, 1.45, 1.5), Vector3(0.3, 0, -0.2), 90.0, -10.0, off, true, off, 2.5)
	await run_case("yandan bakis", Vector3(0, 0, 0), 10.0, Vector3(1.5, 1.6, 1.2), Vector3(0, 0, 0), 85.0, -5.0, off, true, off, 2.5)
	await run_case("oturarak yakin", Vector3(0, 0, 0), -15.0, Vector3(0.0, 1.1, 1.3), Vector3(0, 0, 0), 100.0, -15.0, off, true, off, 2.5)
	await run_case("donuk mat 40 uzak", Vector3(-0.4, 0, -0.8), 40.0, Vector3(0.0, 1.6, 1.4), Vector3(-0.4, 0, -0.8), 95.0, -8.0, off, true, off, 3.0)
	await run_case("kadraja sigmiyor", Vector3(0, 0, 0), 0.0, Vector3(0.0, 1.2, 0.6), Vector3(0, 0, 0), 70.0, -10.0, off, false)
	mat_node.visible = false
	await run_case("mat yok", Vector3(0, 0, 0), 0.0, Vector3(0.0, 1.5, 1.7), Vector3(0, 0, 0), 90.0, -10.0, off, false)
	print("FAILS: ", fails)
	quit(1 if fails else 0)
