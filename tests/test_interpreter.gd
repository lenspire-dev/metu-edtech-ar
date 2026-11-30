extends SceneTree
## godot --headless -s tests/test_interpreter.gd

const ROWS := [".......", ".####..", "....G#.", "..X....", "...X...", ".^X..#.", "......."]
var fails := 0
const ROWS_K := [">...#..", "###.#..", "....*..", "..*....", "B.##...", ".....##", ".....KF"]
const SOLUTION_K := "SAĞ SAĞ SAĞ AŞAĞI AŞAĞI SOL SOL SOL AŞAĞI AŞAĞI AŞAĞI AŞAĞI SAĞ SAĞ SAĞ SAĞ SAĞ SAĞ"

func run_k(prog: String) -> Array:
	var it := Interpreter.new(Level.from_rows(PackedStringArray(ROWS_K)))
	var log := []
	it.key_picked.connect(func(_a): log.append("key"))
	it.door_opened.connect(func(_a): log.append("door"))
	it.door_locked.connect(func(_a, _k, _d): log.append("locked"))
	it.goal_reached.connect(func(_a): log.append("goal"))
	it.bumped.connect(func(_a, _w, _d): log.append("bump"))
	it.hazard_hit.connect(func(_a): log.append("hazard"))
	it.program_ended.connect(func(_a): log.append("ended"))
	if it.load_program(Interpreter.split_text(prog)):
		while it.step():
			pass
	return [log, it.pos]

func run(prog: String) -> Array:
	var it := Interpreter.new(Level.from_rows(PackedStringArray(ROWS)))
	var log := []
	it.goal_reached.connect(func(_a): log.append("goal"))
	it.bumped.connect(func(_a, _w, _d): log.append("bump"))
	it.hazard_hit.connect(func(_a): log.append("hazard"))
	it.program_ended.connect(func(_a): log.append("ended"))
	it.parse_error.connect(func(_i, _t): log.append("parse_error"))
	if it.load_program(Interpreter.split_text(prog)):
		while it.step():
			pass
	return [log, it.pos]

func check(name: String, got, want) -> void:
	if got == want:
		print("OK   ", name)
	else:
		fails += 1
		print("FAIL ", name, " got=", got, " want=", want)

func _init() -> void:
	check("cozum", run("YUKARI YUKARI YUKARI SAĞ SAĞ SAĞ"), [["goal"], Vector2i(4, 2)])
	check("kucuk harf + virgul", run("yukarı, yukarı, yukarı, sağ, sağ, sağ"), [["goal"], Vector2i(4, 2)])
	check("hazard", run("SAĞ"), [["hazard"], Vector2i(2, 5)])
	check("duvar", run("YUKARI YUKARI YUKARI YUKARI"), [["bump"], Vector2i(1, 2)])
	check("grid disi", run("SOL SOL"), [["bump"], Vector2i(0, 5)])
	check("bitti", run("AŞAĞI"), [["ended"], Vector2i(1, 6)])
	check("parse", run("ZIPLA"), [["parse_error"], Vector2i(1, 5)])
	check("yaw up", is_equal_approx(Board.dir_to_yaw(Level.UP), 0.0), true)
	check("yaw right", is_equal_approx(Board.dir_to_yaw(Level.RIGHT), -PI / 2), true)
	# --- anahtar / kapi levelı ---
	check("anahtarli cozum", run_k(SOLUTION_K), [["key", "door", "goal"], Vector2i(6, 6)])
	check("anahtarsiz kapi", run_k("SAĞ SAĞ SAĞ AŞAĞI AŞAĞI AŞAĞI SAĞ AŞAĞI AŞAĞI AŞAĞI SAĞ"), [["locked"], Vector2i(4, 6)])
	check("girdap", run_k("SAĞ SAĞ SAĞ AŞAĞI AŞAĞI SAĞ"), [["hazard"], Vector2i(4, 2)])
	check("anahtar bir kez", run_k("SAĞ SAĞ SAĞ AŞAĞI AŞAĞI SOL SOL SOL AŞAĞI AŞAĞI YUKARI AŞAĞI"), [["key", "ended"], Vector2i(0, 4)])
	var it := Interpreter.new(Level.from_rows(PackedStringArray(ROWS_K)))
	it.load_program(Interpreter.split_text(SOLUTION_K))
	while it.step():
		pass
	it.reset()
	check("reset anahtari ve kapiyi sifirlar", [it.has_key, it.door_open], [false, false])
	print("FAILS: ", fails)
	quit(1 if fails else 0)
