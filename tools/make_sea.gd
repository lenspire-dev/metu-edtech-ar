extends SceneTree
## Piksel art deniz dokulari: 7x7 (sea.png), 5x5 (sea_5.png), 3x3 (sea_3.png); hucre basina 16 px.
## Hafif dama deseni kareleri saymayi kolaylastirir. Godot'da "Nearest" filtre ile kullanilir.
## Calistirma: godot --headless -s tools/make_sea.gd

const PX := 16
const DEEP := Color8(28, 92, 168)
const DEEP_ALT := Color8(34, 104, 182)
const WAVE := Color8(96, 176, 232)
const FOAM := Color8(210, 240, 255)
const EDGE := Color8(22, 76, 142)

func _init() -> void:
	for cells in [7, 5, 3]:
		_make(cells)
	quit()


func _make(CELLS: int) -> void:
	var n := CELLS * PX
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for cy in CELLS:
		for cx in CELLS:
			var base := DEEP if (cx + cy) % 2 == 0 else DEEP_ALT
			for y in PX:
				for x in PX:
					var c := base
					if x == 0 or y == 0:
						c = EDGE  # 1 px hucre siniri, gozle sayilabilir ama baskin degil
					img.set_pixel(cx * PX + x, cy * PX + y, c)
			# her hucreye 1-2 kucuk dalga: "~" seklinde 5 piksel
			for k in rng.randi_range(1, 2):
				var wx := cx * PX + rng.randi_range(2, PX - 7)
				var wy := cy * PX + rng.randi_range(3, PX - 3)
				for i in 5:
					var dy := 0 if i in [0, 4] else (-1 if i in [1, 3] else 0)
					if i == 2:
						dy = 0
					img.set_pixel(wx + i, wy + (1 if i == 2 else dy), WAVE)
				img.set_pixel(wx + 1, wy - 1, FOAM)
	# dis cerceve
	for i in n:
		img.set_pixel(i, n - 1, EDGE)
		img.set_pixel(n - 1, i, EDGE)
	if CELLS == 7:
		img.save_png("res://assets/sea.png")
		var big := img.duplicate()
		big.resize(n * 6, n * 6, Image.INTERPOLATE_NEAREST)
		big.save_png("res://assets/sea_preview.png")
	else:
		img.save_png("res://assets/sea_%d.png" % CELLS)
	print("ok ", n, "x", n)
