extends SceneTree
## Mat yerlestirme testleri (masaustu yedek modunda, OpenXR olmadan):
## - TASI: cimdikle kaydirma / dondurme / yere yapisma / ONAYLA kilidi
## - SEC: uzaktan kosegen surukleyerek kare secimi
## - OTO: sentetik kamera karesinden tespit + onayda duzeltme ogrenme
## godot -s tests/test_placement.gd   (pencereli; sentetik goruntu icin GPU gerekir)
var fails := 0

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

func near(a: Vector3, b: Vector3, eps := 0.002) -> bool:
	return a.distance_to(b) < eps

func hand_at(pos: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), pos)

func center_of(s) -> Vector3:
	return s.table.global_transform * Vector3(0.5, 0, 0.5)

func yaw_deg(t: Transform3D) -> float:
	return rad_to_deg(atan2(-t.basis.x.z, t.basis.x.x))

## Sentetik kamera karesi: 1 m beyaz-turuncu mat (merkez c, donus yaw) koyu zeminde.
func render_mat(c: Vector3, yaw: float, cam_xf: Transform3D, hfov: float) -> Image:
	var vp := SubViewport.new()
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
	var mat := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	mat.mesh = pm
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var n := 280
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	img.fill(Color(0.95, 0.95, 0.93))
	for k in 8:
		var p := clampi(int(k * (n - 1) / 7.0), 0, n - 1)
		for t in range(-2, 3):
			var q := clampi(p + t, 0, n - 1)
			for i in n:
				img.set_pixel(q, i, Color(1.0, 0.45, 0.1))
				img.set_pixel(i, q, Color(1.0, 0.45, 0.1))
	mm.albedo_texture = ImageTexture.create_from_image(img)
	mat.material_override = mm
	vp.add_child(mat)
	mat.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), c)
	var cam := Camera3D.new()
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.fov = hfov
	vp.add_child(cam)
	cam.global_transform = cam_xf
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var out := vp.get_texture().get_image()
	vp.queue_free()
	return out

func head_looking(head_pos: Vector3, target: Vector3) -> Transform3D:
	var flat := target
	flat.y = head_pos.y
	var h := Transform3D(Basis.looking_at(flat - head_pos, Vector3.UP), head_pos)
	return Transform3D(h.basis * Basis(Vector3.RIGHT, deg_to_rad(-25)), head_pos)

func _init() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://kayip_balik.cfg"))
	var s = load("res://xr_main.tscn").instantiate()
	root.add_child(s)
	await process_frame
	var B: Dictionary = s._btn

	# --- BASLA ---
	check("acilista mat yok, BASLA butonu var", not s.table.visible and s._start_btn.visible and not s.started)
	check("debug butonlari kaldirildi", not B.has("YUKARI") and not B.has("AŞAĞI") and not B.has("SAĞ") and not B.has("SOL") and not B.has("SİL"), str(B.keys()))
	s._start_btn.press()
	await process_frame
	check("BASLA -> mat gorunur, buton gizli", s.table.visible and not s._start_btn.visible and s.started)

	# --- MAT BUTONLARI ---
	var xs := {}
	for k in ["TAŞI", "OTO", "SEÇ"]:
		xs[k] = (s.table.global_transform.affine_inverse() * B[k].global_position).x
	check("mat butonlari sagdan sola TASI, OTO, SEC", xs["TAŞI"] > xs["OTO"] and xs["OTO"] > xs["SEÇ"], str(xs))
	var zl: float = (s.table.global_transform.affine_inverse() * B["OTO"].global_position).z
	check("mat butonlari matin onunde", zl > 1.0 and zl < 1.2, "%.2f" % zl)
	check("her butonun ikonu var", B["TAŞI"].icon != null and B["OTO"].icon != null and B["SEÇ"].icon != null)
	check("oyun butonlari OKU/CALISTIR/SIFIRLA/DEBUG + LEVELLER", s._buttons.size() == 5 and s._btn.has("DEBUG") and s._btn.has("LEVELLER") and not s._btn.has("KAMERA"), str(s._buttons.size()))
	check("DEBUG digerleriyle ayni boyda", s._btn["DEBUG"].scale.is_equal_approx(s._btn["OKU"].scale) and s._btn["DEBUG"].icon != null)

	# --- TASI ---
	check("acilista TASI modu, onay bekliyor", s.moving and B["TAŞI"].text == "TAMAM")
	check("mat yerde (y = 0)", absf(s.table.global_transform.origin.y) < 0.001)
	s._add_cmd("SAĞ")
	check("onaydan once komut eklenmez", s.program.is_empty())
	var c0: Vector3 = center_of(s)
	var h0 := hand_at(Vector3(0.1, 1.0, -0.3), 0.0)
	s.begin_drag(h0)
	s.update_drag(hand_at(h0.origin + Vector3(0.3, 0, -0.2), 0.0))
	check("cimdikle kaydirma", near(center_of(s), c0 + Vector3(0.3, 0, -0.2)))
	s.update_drag(hand_at(h0.origin + Vector3(0.3, 0, -0.2), deg_to_rad(40)))
	check("elini cevirince mat doner", absf(absf(yaw_deg(s.table.global_transform)) - 40.0) < 0.5)
	s.update_drag(hand_at(h0.origin + Vector3(0.3, 0.03, -0.2), deg_to_rad(40)))
	check("yere yapisir", absf(center_of(s).y) < 0.001)
	s.end_drag()
	B["TAŞI"].press()
	check("ONAYLA -> mod kapandi", not s.moving and B["TAŞI"].text == "TAŞI")
	s._add_cmd("SAĞ")
	check("onaydan sonra komut eklenir", s.program.size() == 1)
	B["SIFIRLA"].press()

	# --- uzaktan basma: sag el SEC butonunu gosterip cimdik yapar ---
	var head_o: Vector3 = s.shoulder_point()
	var target: Vector3 = B["SEÇ"].global_position + Vector3(0, 0.03, 0)
	var hand_p := head_o + (target - head_o).normalized() * 0.6
	var palm := Transform3D(Basis(), hand_p)  # avuc asagi bakiyor (isaret eden el)
	var open_hand := {"index": hand_p + Vector3(0.025, 0, 0), "thumb": hand_p - Vector3(0.025, 0, 0), "palm": palm}
	for k in 5:
		s._update_far_press(open_hand)
	check("uzaktan: isin SEC'in uzerinde -> parlar", B["SEÇ"]._hover and not B["OTO"]._hover)
	check("uzaktan: isin ve imlec gorunur", s._ray_beam.visible and s._ray_dot.visible and s._ray_dot.global_position.distance_to(B["SEÇ"].global_position) < 0.1)
	var t_before: Transform3D = s.table.global_transform
	var pinch := {"index": hand_p + Vector3(0.005, 0, 0), "thumb": hand_p - Vector3(0.005, 0, 0), "palm": palm}
	s._update_far_press(pinch)
	check("uzaktan: cimdik -> SEC basildi", s.selecting)
	check("uzaktan: basan cimdik mati suruklemez", s._consume_pinch and s.table.global_transform.is_equal_approx(t_before))
	s._update_far_press(open_hand)
	check("uzaktan: cimdik birakilinca serbest", not s._consume_pinch)
	B["TAŞI"].press()  # TASI'ya don (onay modu)
	B["TAŞI"].press()  # ONAYLA

	# --- SEC ---
	B["SEÇ"].press()
	check("SEC modu: mat gizli", s.selecting and not s.table.visible)
	# yerdeki mat: merkez (0.2, 0, -1.0), 30 derece donuk; kosegen = sol uzak -> sag yakin
	var mc := Vector3(0.2, 0, -1.0)
	var bx := Basis(Vector3.UP, deg_to_rad(30))
	var a := mc + bx * Vector3(-0.5, 0, -0.5)
	var b := mc + bx * Vector3(0.5, 0, 0.5)
	s.begin_select(a)
	s.update_select(b)
	check("surukleme sirasinda sari cerceve", s._sel_outline.visible)
	s.end_select(b + Vector3(0.02, 0, -0.01))  # elle seciminde kucuk hata
	check("SEC: merkez", Vector2(center_of(s).x - mc.x, center_of(s).z - mc.z).length() < 0.02, str(center_of(s)))
	var dy := fposmod(yaw_deg(s.table.global_transform) - 30.0 + 45.0, 90.0) - 45.0
	check("SEC: donus", absf(dy) < 2.0, "%.1f" % dy)
	check("SEC sonrasi onay bekler", s.moving and s.table.visible and not s.selecting)
	var t: Transform3D = s.table.global_transform
	check("SEC: on kenar kullaniciya yakin", (t * Vector3(0.5, 0, 1)).distance_to(s.camera.global_position) < (t * Vector3(0.5, 0, 0)).distance_to(s.camera.global_position))
	B["SEÇ"].press()
	s.begin_select(a)
	s.end_select(a + Vector3(0.1, 0, 0.1))
	check("SEC: cok kucuk secim reddedilir", s.selecting)

	# --- OTO ---
	var off := Vector3(0.03, -0.02, -0.06)  # gercek kamera kafaya gore kayik (detektor bilmiyor)
	var true_c := Vector3(-0.1, 0, -0.4)
	var head := head_looking(Vector3(0.1, 1.5, 1.2), true_c)
	var cam_xf := Transform3D(head.basis * Basis(Vector3.RIGHT, deg_to_rad(-10)), head * off)
	var img: Image = await render_mat(true_c, 15.0, cam_xf, 90.0)
	var r: Dictionary = s.oto_with_image(img, head)
	check("OTO: mat bulundu", r.ok, str(r.get("reason", "")))
	var err1 := Vector2(center_of(s).x - true_c.x, center_of(s).z - true_c.z).length()
	check("OTO: ilk tespit birkac cm icinde", err1 < 0.10, "%.1f cm" % (err1 * 100))
	check("OTO: otomatik onaylandi (onay istemez)", not s.moving and B["TAŞI"].text == "TAŞI")
	# kullanici TASI ile dogru yere kaydirir ve ONAYLA'ya basar -> fark ogrenilir
	B["TAŞI"].press()
	check("OTO sonrasi TASI: elle ayarda onay ister", s.moving and B["TAŞI"].text == "TAMAM")
	var cur: Transform3D = s.table.global_transform
	var fix := Vector3(true_c.x, 0, true_c.z) - center_of(s)
	fix.y = 0
	s._set_table(Transform3D(cur.basis, cur.origin + fix))
	B["TAŞI"].press()
	check("OTO: duzeltme ogrenildi", s.correction.length() > 0.005, str(s.correction))
	# ayni yerden tekrar OTO: hata kuculmeli
	img = await render_mat(true_c, 15.0, cam_xf, 90.0)
	r = s.oto_with_image(img, head)
	var err2 := Vector2(center_of(s).x - true_c.x, center_of(s).z - true_c.z).length()
	check("OTO: ogrenmeden sonra daha isabetli", r.ok and err2 < err1 * 0.5, "%.1f cm -> %.1f cm" % [err1 * 100, err2 * 100])
	check("OTO: kamera ipucu kaydedildi", s.cam_hint.has("hfov"), str(s.cam_hint))
	# ayarlar diske yazildi
	var cf := ConfigFile.new()
	check("OTO: ogrenilenler kaydedildi", cf.load("user://kayip_balik.cfg") == OK and cf.get_value("oto", "correction", Vector3.ZERO) == s.correction)
	# mat yokken
	var empty: Image = await render_mat(Vector3(50, 0, 50), 0.0, cam_xf, 90.0)
	var before: Transform3D = s.table.global_transform
	r = s.oto_with_image(empty, head)
	check("OTO: mat yoksa yerlestirme degismez", not r.ok and s.table.global_transform.is_equal_approx(before), str(r.get("reason", "")))

	# --- yukseklik: dokunma gerekmez; OTO yuksekligi kameradan bulur, zeminin altina inmez ---
	check("yukseklik adaylari zemin..1 m (dokunma yok)", s._floor_candidates().size() >= 21 and not ("mat_height" in s))
	check("mat zeminin altinda degil", s.table.global_transform.origin.y >= 0.0)
	# --- oyun butonlari matin onunde, program kutusunda ok sekilleri ---
	var ok_row := true
	var tz: Transform3D = s.table.global_transform
	for nm in ["OKU", "ÇALIŞTIR", "SIFIRLA"]:
		var lp: Vector3 = tz.affine_inverse() * (B[nm].global_position as Vector3)
		var sec_lp: Vector3 = tz.affine_inverse() * (B["SEÇ"].global_position as Vector3)
		if absf(lp.z - sec_lp.z) > 0.01 or lp.x >= sec_lp.x - 0.05 or lp.z < s.MAT_SIZE:
			ok_row = false
	check("OKU/CALISTIR/SIFIRLA matin onunde, SEC'in solunda ayni sirada", ok_row)
	s._reset()
	check("program bos: kutuda yazi, ok yok", s._program_label.text != "" and not s._prog_icons[0].visible)
	s.program.assign(["SAĞ", "YUKARI", "SOL"])
	s._unsure.assign([false, true, false])
	s._refresh_program()
	var shown := 0
	for pv in s._prog_icons:
		if pv.visible:
			shown += 1
	check("program kutusunda 3 ok", shown == 3 and s._program_label.text == "")
	check("SAG oku saga doner", absf(s._prog_icons[0].rotation_degrees.y + 90.0) < 0.1)
	check("emin olunamayan komut turuncu", (s._prog_icons[1].get_child(0) as Sprite3D).modulate.g < 0.8)
	var bl: Vector3 = tz.affine_inverse() * (s._prog_icons[0].global_position as Vector3)
	var okl: Vector3 = tz.affine_inverse() * (B["OKU"].global_position as Vector3)
	check("program kutusu butonlarin hemen onunde", bl.z > okl.z and bl.z < okl.z + 0.25)
	s._reset()

	# --- BASLA sonrasi otomatik bulma: mat karede gorununce kendiliginden yerlesir ---
	s._auto_finding = true
	s._show_count("", "MATA BAK")
	var placed: bool = s.auto_place_from(empty, head)
	check("mat gorunmuyorsa yerlestirmez, aramaya devam", not placed and s._auto_finding)
	var img3: Image = await render_mat(true_c, 15.0, cam_xf, 90.0)
	placed = s.auto_place_from(img3, head)
	var e3 := Vector2(center_of(s).x - true_c.x, center_of(s).z - true_c.z).length()
	check("mat gorununce kendiliginden yerlesir ve onaylanir", placed and not s._auto_finding and not s.moving and s._mat_ui.visible and e3 < 0.05, "%.1f cm" % (e3 * 100))
	check("MATA BAK talimati kapandi", not s._count_title.visible)
	# OTO yuksekligi tespitin 5 cm altinda (zeminin altina inmez)
	var saved_corr: Dictionary = s.corrections
	s.corrections = {}
	s.apply_detection(Transform3D(Basis(), Vector3(0, 0.30, -1)), head)
	check("OTO yuksekligi tespit edilen (5 cm asagi alma geri alindi)", absf(s.table.global_transform.origin.y - 0.30) < 0.001, "%.3f" % s.table.global_transform.origin.y)
	s.apply_detection(Transform3D(Basis(), Vector3(0, -0.03, -1)), head)
	check("OTO zeminin altina inmez", absf(s.table.global_transform.origin.y) < 0.001)
	s.corrections = saved_corr
	s.confirm_move()

	# --- calisirken o anki komut program kutusunda vurgulanir ---
	if s.moving:
		s.confirm_move()
	s.program.assign(["SAĞ", "SAĞ", "AŞAĞI"])
	s._unsure.clear()
	s._refresh_program()
	B["ÇALIŞTIR"].press()
	await create_timer(0.2).timeout
	check("1. adimda 1. ok vurgulu", s._hl_step == 0 and s._prog_icons[0].scale.x > 1.2 and s._prog_icons[1].scale.x < 1.01)
	await create_timer(0.75).timeout
	check("2. adimda 2. ok vurgulu", s._hl_step == 1 and s._prog_icons[1].scale.x > 1.2 and s._prog_icons[0].scale.x < 1.01)
	B["SIFIRLA"].press()
	check("SIFIRLA vurguyu kaldirir", s._hl_step == -1)

	# --- yedek sanal el (Meta el modeli gelmezse): parcalar iki eklemin arasinda ---
	s._build_stick_hands()
	var seg: MeshInstance3D = s._stick_hands[0][0]
	var ja := Vector3(0.1, 1.0, -0.3)
	var jb := Vector3(0.13, 1.04, -0.32)
	s._place_segment(seg, ja, jb)
	check("cizilen el: 2 el x (24 parca + 25 eklem), parca eklemler arasinda", s._stick_hands.size() == 2 and s._stick_hands[1].size() == 49
		and (seg.global_transform * Vector3(0, 0.5, 0)).distance_to(jb) < 1e-4 and (seg.global_transform * Vector3(0, -0.5, 0)).distance_to(ja) < 1e-4)

	# --- el izleniyor ama Meta modeli gorunmuyor -> cizilen el elin yerinde gorunur ---
	s._stick_hands.clear()
	check("eller henuz kurulmadi", not s._hands_ready)
	var ht := XRHandTracker.new()
	ht.name = "/user/hand_tracker/left"
	ht.hand = XRPositionalTracker.TRACKER_HAND_LEFT
	ht.has_tracking_data = true
	var wrist_p := Vector3(-0.2, 1.1, -0.35)
	for jn in XRHandTracker.HAND_JOINT_MAX:
		ht.set_hand_joint_transform(jn, Transform3D(Basis(), wrist_p + Vector3(0.004 * jn, 0, -0.006 * jn)))
		ht.set_hand_joint_flags(jn, XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_VALID)
	XRServer.add_tracker(ht)
	s._update_hand_fallback(0.016)
	var lp: Array = s._stick_hands[0]
	var wrist_ball: MeshInstance3D = lp[24]
	var origin_xf: Transform3D = s.origin.global_transform
	check("model yoksa cizilen sol el gorunur, bilek yerinde", lp[0].visible and wrist_ball.visible
		and wrist_ball.global_position.distance_to(origin_xf * (wrist_p + Vector3(0.004, 0, -0.006))) < 0.001)  # eklem 1 = bilek
	check("izlenmeyen sag el gizli", not (s._stick_hands[1][0] as MeshInstance3D).visible)
	check("eller ilk guncellemede kendiliginden kuruldu (Meta modeli dahil)", s._hands_ready and s._hand_meshes.size() == 2)
	check("DEBUG el bilgisi", s.hands_debug().sol.izleniyor and not s.hands_debug().sol.model_var)
	XRServer.remove_tracker(ht)

	# --- OTO dogrudan baslar (once dokunma istemez) ---
	s.start_oto()
	check("OTO: dokunma istemeden fotografa gecer", s._oto_busy)

	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://kayip_balik.cfg"))
	print("FAILS: ", fails)
	quit(1 if fails else 0)
