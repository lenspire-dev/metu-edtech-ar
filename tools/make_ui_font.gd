extends SceneTree
## Arayuz fontu: Pixelify Sans (pixel, okunakli) yari kalin (wght 600). assets/fonts/ui_font.tres
func _init() -> void:
	var fv := FontVariation.new()
	fv.base_font = load("res://assets/fonts/PixelifySans.ttf")
	var ts := TextServerManager.get_primary_interface()
	fv.variation_opentype = {ts.name_to_tag("wght"): 600}
	print(ResourceSaver.save(fv, "res://assets/fonts/ui_font.tres"))
	quit()
