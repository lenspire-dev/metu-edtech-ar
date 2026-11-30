extends SceneTree
## Hareket animasyonu sirasinda Sifirla / Calistir'a basilinca tekne kaymamali.
## godot -s tests/test_reset_midmove.gd   (pencereli; animasyonlar gercek zamanli)
var s
var fails := 0

func check(name: String, ok: bool, info: String) -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

func at_start() -> bool:
	var want: Vector3 = s.board.cell_to_local(s.level.start)
	return s.board.piece.position.distance_to(want) < 0.001 \
		and is_equal_approx(s.board.piece.rotation.y, Board.dir_to_yaw(s.level.start_dir))

func _init() -> void:
	s = load("res://demo_main.tscn").instantiate()
	root.add_child(s)
	await process_frame
	# 1) ilk hareketin ortasinda Sifirla
	s._code.text = "SAĞ SAĞ SAĞ"
	s._on_run()
	await create_timer(0.15).timeout
	s._on_reset()
	await create_timer(0.6).timeout
	check("hareket ortasinda Sifirla", at_start(), "parca=%s" % s.board.piece.position)
	# 2) donus ortasinda Sifirla (4. adimda AŞAĞI -> doner)
	s._code.text = "SAĞ SAĞ SAĞ AŞAĞI"
	s._on_run()
	await create_timer(2.25 + 0.07).timeout
	s._on_reset()
	await create_timer(0.6).timeout
	check("donus ortasinda Sifirla", at_start(), "yaw=%.2f" % s.board.piece.rotation.y)
	# 3) hareket ortasinda yeni Calistir -> yeni program dogru bitmeli
	s._code.text = "SAĞ SAĞ"
	s._on_run()
	await create_timer(0.15).timeout
	s._code.text = "SAĞ SAĞ SAĞ AŞAĞI AŞAĞI SOL SOL SOL AŞAĞI AŞAĞI AŞAĞI AŞAĞI SAĞ SAĞ SAĞ SAĞ SAĞ SAĞ"
	s._on_run()
	await create_timer(18 * 0.75 + 1.0).timeout  # 18 adim x 0.75 sn
	var goal: Vector3 = s.board.cell_to_local(Vector2i(6, 6))
	check("hareket ortasinda yeni Calistir", s.interp.pos == Vector2i(6, 6) and s.board.piece.position.distance_to(goal) < 0.001,
		"pos=%s parca=%s" % [s.interp.pos, s.board.piece.position])
	print("FAILS: ", fails)
	quit(1 if fails else 0)
