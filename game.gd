class_name Game
extends Node
## Oyun akisi: Level + Interpreter + Board animasyonlari. Masaustu demo ve VR ortak kullanir.
## Kullanim: add_child(game); game.setup(board_parent); game.run_commands(...) / game.reset().
## Board, board_parent'in altina eklenir; AR'da sadece o parent'in transform'u degisir.

signal status_changed(text: String)
signal step_changed(index: int)  # su an oynatilan komutun programdaki sirasi; -1: calismiyor
signal step_failed(index: int)   # bu komutta kayaya / girdaba / kilitli kapiya carpti
signal won(stars: int, used: int, best: int)  # aileye ulasildi: yildiz (1-3), kullanilan blok, en kisa

## Kayip Yavru Balik: once batik gemideki anahtari (B) al, sonra kapiyi (K) ac, ailene (F) ulas.
const LEVEL_1 := [
	">...#..",
	"###.#..",
	"....*..",
	"..*....",
	"B.##...",
	".....##",
	".....KF",
]

## Hazir 5x5 bolum (elimizdeki bloklarla: 2 AŞAĞI, 3 YUKARI, 4 SAĞ, 6 SOL). Tek cozum (12 blok):
## SAĞ x4, YUKARI x3 (batik gemi: anahtar), SOL x4 (kapi acilir), AŞAĞI x1 (aile).
const LEVEL_5 := [
	".#.#.",
	".K..B",
	"F#*..",
	"##.#.",
	">....",
]

const STEP_TIME := 0.75  # her komut (adim) tam bu kadar surer
const TURN_TIME := 0.2   # donus, adimin basinda hareketle ayni anda
const FAIL_RESET_TIME := 3.0

var level: Level
var board: Board
var interp: Interpreter
var status := ""

var _events: Array = []
var _run_id := 0
var _tween: Tween  # baligin o anki animasyonu; Sifirla / Calistir'da durdurulur
var optimal := -1       # levelin en kisa cozumu (blok)
var _cur_step := -1
var _prog_len := 0


func setup(board_parent: Node3D, rows: Array = LEVEL_1) -> void:
	board = Board.new()
	board.name = "Board"
	board_parent.add_child(board)
	load_level(rows)


## Levele gec (3x3 / 5x5 / 7x7): tahta yeniden kurulur, yorumlayici yenilenir. Mat boyutu ayni kalir.
func load_level(rows: Array) -> void:
	_run_id += 1
	_events.clear()
	_stop_anim()
	level = Level.from_rows(PackedStringArray(rows))
	optimal = level.shortest_solution()
	board.build(level)
	board.piece.visible = true
	interp = Interpreter.new(level)
	interp.moved.connect(func(f, t, d): _events.append(["move", f, t, d]))
	interp.bumped.connect(func(a, w, d): _events.append(["bump", a, w, d]))
	interp.hazard_hit.connect(func(a): _events.append(["hazard", a]))
	interp.goal_reached.connect(func(a): _events.append(["goal", a]))
	interp.program_ended.connect(func(a): _events.append(["ended", a]))
	interp.key_picked.connect(func(a): _events.append(["key", a]))
	interp.door_opened.connect(func(a): _events.append(["door_open", a]))
	interp.door_locked.connect(func(a, k, d): _events.append(["locked", a, k, d]))
	interp.reset_done.connect(func(p, d):
		board.place_piece(p, d)
		board.reset_level_state())
	interp.parse_error.connect(func(i, tok): _set_status("%d. bloğu tanımadım." % [i + 1]))
	step_changed.emit(-1)


## Level yokken: bos deniz (balik gizli).
func show_blank() -> void:
	load_level([">......", ".......", ".......", ".......", ".......", ".......", "......."])
	board.piece.visible = false


## Komut listesini calistirir (YUKARI / AŞAĞI / SAĞ / SOL). Gecersizse false.
func run_commands(commands: Array[String]) -> bool:
	_run_id += 1
	_events.clear()
	_stop_anim()
	if not interp.load_program(commands):
		return false
	_prog_len = commands.size()
	_set_status("Balık yüzüyor...", "yuzuyor")
	_run(_run_id)
	return true


func run_text(text: String) -> bool:
	return run_commands(Interpreter.split_text(text))


func reset() -> void:
	_run_id += 1
	_events.clear()
	_stop_anim()
	interp.reset()
	_set_status("")
	step_changed.emit(-1)


func _set_status(t: String, voice := "") -> void:
	status = t
	status_changed.emit(t)
	Sfx.say(self, voice)


## Yildiz: en kisa cozum kadar blok = 3, en fazla 2 fazla = 2, daha fazla = 1.
static func stars_for(used: int, best: int) -> int:
	if best <= 0 or used <= best:
		return 3
	return 2 if used <= best + 2 else 1


## Yeni bir tween baslatir ve kaydeder; oncekini durdurur.
func _new_tween() -> Tween:
	_stop_anim()
	_tween = create_tween()
	return _tween


func _stop_anim() -> void:
	if _tween:
		_tween.kill()
		_tween = null


func _run(id: int) -> void:
	while true:
		var idx := interp.pc
		var cont := interp.step()
		if interp.pc > idx:
			_cur_step = idx
			step_changed.emit(idx)
		var batch := _events.duplicate()
		_events.clear()
		for ev in batch:
			await _play(ev, id)
			if id != _run_id:
				return
		if not cont:
			break
	step_changed.emit(-1)


## Kaybedince: olay yerinde bekle, sonra (bu calisma hala gecerliyse) bastan basla.
func _restart_after_delay(id: int) -> void:
	await get_tree().create_timer(FAIL_RESET_TIME).timeout
	if id != _run_id:
		return  # bu arada Sifirla / Calistir'a basildi
	interp.reset()
	_set_status("")


func _play(ev: Array, id: int) -> void:
	var piece := board.piece
	match ev[0]:
		"move":
			Sfx.play(self, "yuz", randf_range(0.9, 1.15))
			board.swimming = true
			var tw := _new_tween().set_parallel(true)
			_add_turn(tw, ev[3])
			tw.tween_property(piece, "position", board.cell_to_local(ev[2]), STEP_TIME) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			await tw.finished
			board.swimming = false
		"bump":
			step_failed.emit(_cur_step)
			await _bump(ev[1], ev[2], ev[3], func():
				Sfx.play(self, "carp")
				board.play_dizzy(ev[1], ev[2]))
			_set_status("Ah! Kayaya çarptı.\nBaştan başlıyoruz...", "carpti")
			await _restart_after_delay(id)
		"locked":
			step_failed.emit(_cur_step)
			await _bump(ev[1], ev[2], ev[3], func():
				Sfx.play(self, "kilit")
				board.play_door_locked())
			_set_status("Kapı kilitli!\nÖnce gemideki anahtarı al.", "kapi_kilitli")
			await _restart_after_delay(id)
		"key":
			board.play_key_pickup()  # beklemeden: balik yoluna devam eder
			Sfx.play(self, "anahtar")
			_set_status("Anahtarı aldın!\nŞimdi kapıya git.", "anahtar")
		"door_open":
			board.play_door_open()  # beklemeden: kapi acilirken balik ilerler
			Sfx.play(self, "kapi")
			_set_status("Kapı açıldı!", "kapi_acildi")
		"hazard":
			step_failed.emit(_cur_step)
			board.play_splash(ev[1])
			board.play_swirled()
			Sfx.play(self, "girdap")
			_set_status("Eyvah! Girdaba kapıldı.\nBaştan başlıyoruz...", "girdap")
			await _restart_after_delay(id)
		"goal":
			board.play_fireworks(ev[1])
			Sfx.play(self, "kazan")
			var st := stars_for(_prog_len, optimal)
			_set_status("Yaşasın!\nYavru balık ailesini buldu!")  # sesli okuma: yildizla birlikte (kazan_N)
			won.emit(st, _prog_len, optimal)
		"ended":
			board.play_lost()
			Sfx.play(self, "uzgun")
			_set_status("Bloklar bitti, aile yok.\nBaştan başlıyoruz...", "bitti")
			await _restart_after_delay(id)


## Engele dogru kisa bir hamle ve geri donus (toplam bir adim). Temas aninda on_hit calisir.
func _bump(at: Vector2i, wall: Vector2i, d: Vector2i, on_hit: Callable) -> void:
	var piece := board.piece
	var home := board.cell_to_local(at)
	var toward := home.lerp(board.cell_to_local(wall), 0.3)
	var tw := _new_tween()
	_add_turn(tw.parallel(), d)
	tw.parallel().tween_property(piece, "position", toward, STEP_TIME * 0.4) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(on_hit)
	tw.tween_property(piece, "position", home, STEP_TIME * 0.6) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	await tw.finished


## Baligi yeni yone dondurur (kisa yoldan), verilen tween'e eklenir.
func _add_turn(tw: Tween, d: Vector2i) -> void:
	var piece := board.piece
	var cur := piece.rotation.y
	var target := cur + wrapf(Board.dir_to_yaw(d) - cur, -PI, PI)
	if not is_equal_approx(cur, target):
		tw.tween_property(piece, "rotation:y", target, TURN_TIME)
