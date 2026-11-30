extends SceneTree
## Tam blok sablonlarini (assets/block_templates/*.png) tek blok fotograflarindan uretir.
## Calistirma: godot --headless -s tools/make_block_templates.gd
func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/block_templates"))
	for n in ["yukari", "asagi", "sag", "sol"]:
		var photo := Image.load_from_file("res://tests/block_photos/tek_%s.jpg" % n)
		var t := BlockReader.build_block_template(photo)
		if t == null:
			print("HATA ", n)
			continue
		t.save_png("res://assets/block_templates/%s.png" % n)
		print("ok ", n)
	quit()
