extends SceneTree
## Ok sablonunu (assets/arrow_template.png) tek YUKARI bloğu fotografindan uretir.
## Calistirma: godot --headless -s tools/make_arrow_template.gd
func _init() -> void:
	var photo := Image.load_from_file("res://tests/block_photos/tek_yukari.jpg")
	var t := BlockReader.build_template(photo)
	t.save_png("res://assets/arrow_template.png")
	print("ok ", t.get_size())
	quit()
