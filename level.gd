class_name Level
extends RefCounted
## Level matrisi. Temadan bagimsiz saf veri.
## Koordinat: Vector2i(x = col, y = row), row 0 = matin uzak kenari.

enum Cell { EMPTY, WALL, HAZARD, GOAL, START, KEY, DOOR }

const UP := Vector2i(0, -1)
const DOWN := Vector2i(0, 1)
const RIGHT := Vector2i(1, 0)
const LEFT := Vector2i(-1, 0)

const START_DIRS := { "^": UP, ">": RIGHT, "v": DOWN, "<": LEFT }

var width: int = 0
var height: int = 0
var start: Vector2i = Vector2i.ZERO
var start_dir: Vector2i = UP
var _cells: Array = []  # _cells[row][col] -> Cell


static func from_rows(rows: PackedStringArray) -> Level:
	var lv := Level.new()
	lv.height = rows.size()
	lv.width = rows[0].length() if lv.height > 0 else 0
	var found_start := false
	for r in lv.height:
		var line: String = rows[r]
		assert(line.length() == lv.width, "Level satiri %d uzunlugu farkli" % r)
		var row: Array = []
		for c in lv.width:
			var ch := line[c]
			match ch:
				".": row.append(Cell.EMPTY)
				"#": row.append(Cell.WALL)
				"X", "*": row.append(Cell.HAZARD)
				"G", "F": row.append(Cell.GOAL)
				"B": row.append(Cell.KEY)
				"K": row.append(Cell.DOOR)
				_:
					assert(START_DIRS.has(ch), "Bilinmeyen sembol '%s' (%d,%d)" % [ch, c, r])
					assert(not found_start, "Birden fazla START")
					found_start = true
					lv.start = Vector2i(c, r)
					lv.start_dir = START_DIRS[ch]
					row.append(Cell.START)
		lv._cells.append(row)
	assert(found_start, "START yok")
	return lv


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height


## Grid disi = WALL.
func get_cell(p: Vector2i) -> Cell:
	if not in_bounds(p):
		return Cell.WALL
	return _cells[p.y][p.x]


## En kisa cozumun blok sayisi (BFS; anahtar ve kapi durumu dahil). Cozulemiyorsa -1. Yildizlar icin.
func shortest_solution() -> int:
	var dirs := [UP, DOWN, LEFT, RIGHT]
	var start_state := [start, false]
	var seen := {[start, false]: true}
	var q := [[start, false, 0]]
	var qi := 0
	while qi < q.size():
		var cur: Array = q[qi]
		qi += 1
		for d in dirs:
			var np: Vector2i = cur[0] + d
			var key: bool = cur[1]
			match get_cell(np):
				Cell.WALL, Cell.HAZARD:
					continue
				Cell.DOOR:
					if not key:
						continue
				Cell.KEY:
					key = true
				Cell.GOAL:
					return cur[2] + 1
			var st := [np, key]
			if seen.has(st):
				continue
			seen[st] = true
			q.append([np, key, cur[2] + 1])
	return -1
