extends SceneTree
## Piksel art uygulama ikonu: deniz zemininde yavru palyaco baligi. 32x32 -> 512x512.
## Calistirma: godot --headless -s tools/make_icon.gd
func _init() -> void:
	var rows := [
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"..............OOO...............",
		".............OOOOO..............",
		"...........OOWOOOWOO.......FF...",
		".........OOOOWOOOOWOOO....FFF...",
		"........OOOOOWOOOOOWOOOO.FFFF...",
		".......OOKKOOWOOOOOWOOOOOFFFF...",
		"......OOOKKOOWOOOOOWOOOOOOFFF...",
		"......OOOOOOOWOOOOOWOOOOOOFFF...",
		".......OOOOOOWOOOOOWOOOOOFFFF...",
		"........OOOOOWOOOOOWOOOO.FFFF...",
		".........OOOOWOOOOWOOO....FFF...",
		"...........OOWOOOWOO.......FF...",
		".............OOOOO..............",
		"..............OOO...............",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
		"................................",
	]
	var pal := {"O": Color8(255, 140, 30), "W": Color8(255, 255, 255), "K": Color8(20, 20, 30), "F": Color8(230, 100, 20)}
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var deep := Color8(28, 92, 168) if (x / 8 + y / 8) % 2 == 0 else Color8(34, 104, 182)
			img.set_pixel(x, y, deep)
	for p in [Vector2i(4, 26), Vector2i(5, 25), Vector2i(6, 26), Vector2i(20, 28), Vector2i(21, 27), Vector2i(22, 28), Vector2i(25, 4), Vector2i(26, 3), Vector2i(27, 4)]:
		img.set_pixelv(p, Color8(96, 176, 232))
	for y in rows.size():
		for x in 32:
			var ch: String = rows[y][x]
			if pal.has(ch):
				img.set_pixel(x, y, pal[ch])
	img.resize(512, 512, Image.INTERPOLATE_NEAREST)
	img.save_png("res://assets/icon.png")
	print("ok")
	quit()
