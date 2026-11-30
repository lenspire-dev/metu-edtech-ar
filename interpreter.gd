class_name Interpreter
extends RefCounted
## Scratch Jr tarzi hareket: YUKARI / ASAGI / SAG / SOL (mutlak yonler).
## Saf mantik: zamanlama ve animasyon disarida. Her step() bir komut calistirir
## ve sonucu sinyal ile bildirir. Gorunum animasyonu bitince step()'i tekrar cagirir.

signal moved(from: Vector2i, to: Vector2i, dir: Vector2i)
signal bumped(at: Vector2i, wall: Vector2i, dir: Vector2i)  # duvar / grid disi: program durur
signal hazard_hit(at: Vector2i)                            # level baştan baslar
signal goal_reached(at: Vector2i)
signal program_ended(pos: Vector2i)                        # komutlar bitti, hedefe varilmadi
signal reset_done(pos: Vector2i, dir: Vector2i)
signal key_picked(at: Vector2i)                            # anahtar alindi (bir kez)
signal door_opened(at: Vector2i)                           # anahtarla kapi acildi
signal door_locked(at: Vector2i, door: Vector2i, dir: Vector2i)  # anahtarsiz kapi: program durur
signal parse_error(line: int, token: String)

enum State { READY, RUNNING, DONE }

const COMMANDS := {
	"YUKARI": Level.UP,
	"ASAGI": Level.DOWN,
	"AŞAĞI": Level.DOWN,
	"SAG": Level.RIGHT,
	"SAĞ": Level.RIGHT,
	"SOL": Level.LEFT,
}

var level: Level
var pos: Vector2i
var dir: Vector2i
var program: Array[Vector2i] = []
var pc: int = 0
var state: State = State.READY
var has_key := false
var door_open := false


func _init(p_level: Level) -> void:
	level = p_level
	reset()


func reset() -> void:
	pos = level.start
	dir = level.start_dir
	pc = 0
	state = State.READY
	has_key = false
	door_open = false
	reset_done.emit(pos, dir)


## Komut listesini yukler. Gecersiz komut varsa false doner ve parse_error yayar.
func load_program(commands: Array[String]) -> bool:
	var parsed: Array[Vector2i] = []
	for i in commands.size():
		var tok := commands[i].strip_edges().to_upper()
		if tok.is_empty():
			continue
		if not COMMANDS.has(tok):
			parse_error.emit(i, commands[i])
			return false
		parsed.append(COMMANDS[tok])
	program = parsed
	reset()
	return true


## Metni satir/bosluk/virgulle bolup komut listesine cevirir.
static func split_text(text: String) -> Array[String]:
	var out: Array[String] = []
	for tok in text.replace(",", " ").replace("\n", " ").split(" ", false):
		out.append(tok)
	return out


func is_running() -> bool:
	return state == State.RUNNING


## Bir komut calistirir. Program bittiyse/durduysa false doner.
func step() -> bool:
	if state == State.DONE:
		return false
	state = State.RUNNING
	if pc >= program.size():
		state = State.DONE
		program_ended.emit(pos)
		return false

	var d: Vector2i = program[pc]
	pc += 1
	dir = d
	var target := pos + d
	match level.get_cell(target):
		Level.Cell.WALL:
			state = State.DONE
			bumped.emit(pos, target, d)
			return false
		Level.Cell.HAZARD:
			var from := pos
			pos = target
			moved.emit(from, target, d)
			state = State.DONE
			hazard_hit.emit(target)
			return false
		Level.Cell.DOOR:
			if not has_key and not door_open:
				state = State.DONE
				door_locked.emit(pos, target, d)
				return false
			if not door_open:
				door_open = true
				door_opened.emit(target)
			var from := pos
			pos = target
			moved.emit(from, target, d)
			return true
		Level.Cell.KEY:
			var from := pos
			pos = target
			moved.emit(from, target, d)
			if not has_key:
				has_key = true
				key_picked.emit(target)
			return true
		Level.Cell.GOAL:
			var from := pos
			pos = target
			moved.emit(from, target, d)
			state = State.DONE
			goal_reached.emit(target)
			return false
		_:
			var from := pos
			pos = target
			moved.emit(from, target, d)
			return true
