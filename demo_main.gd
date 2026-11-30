extends Node3D
## Sadece masaustu demo: kamera + isik + metin girisli program. Oyun akisi Game'de (game.gd).
## VR'da yerini xr_main alir.

var game: Game
# testler ve eski kod icin kisayollar
var level: Level
var board: Board
var interp: Interpreter

var _code: TextEdit
var _status: Label


func _ready() -> void:
	game = Game.new()
	game.name = "Game"
	add_child(game)
	game.setup(self)
	level = game.level
	board = game.board
	interp = game.interp

	_build_env()
	_build_ui()
	game.status_changed.connect(func(t): _status.text = t)


func _build_env() -> void:
	var w := level.width * game.board.CELL
	var h := level.height * game.board.CELL
	var center := Vector3(w / 2, 0, h / 2)

	var cam := Camera3D.new()
	add_child(cam)
	cam.position = center + Vector3(0, w * 1.05, w * 0.95)
	cam.look_at(center, Vector3.UP)
	cam.near = 0.01

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.17, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	panel.custom_minimum_size = Vector2(260, 0)
	layer.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)

	var hint := Label.new()
	hint.text = "Komutlar: YUKARI, AŞAĞI, SAĞ, SOL"
	box.add_child(hint)

	_code = TextEdit.new()
	_code.custom_minimum_size = Vector2(240, 260)
	_code.placeholder_text = "Her satıra bir komut"
	box.add_child(_code)

	var row := HBoxContainer.new()
	box.add_child(row)
	var run_btn := Button.new()
	run_btn.text = "Çalıştır"
	run_btn.pressed.connect(_on_run)
	row.add_child(run_btn)
	var reset_btn := Button.new()
	reset_btn.text = "Sıfırla"
	reset_btn.pressed.connect(_on_reset)
	row.add_child(reset_btn)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_status)


func _on_reset() -> void:
	game.reset()


func _on_run() -> void:
	game.run_text(_code.text)
