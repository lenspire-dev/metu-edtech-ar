class_name Board
extends Node3D
## Level matrisinden 3D sahneyi kurar. Orijin = (col 0, row 0) kosesi.
## col -> +X, row -> +Z. 1 birim = 1 m. AR'da sadece bu node'un transform'u degisir.
## Tema: Kayip Yavru Balik. Yavru balik, batik gemideki anahtari alip kapiyi acarak
## ailesinin mercan evine donmeye calisir.

const MAT := 1.0           # gercek mat 1 m x 1 m; level 3x3 / 5x5 / 7x7 olabilir
var CELL := 1.0 / 7.0     # hucre kenari = MAT / level boyutu (build'de ayarlanir)
const VOX := 8           # hucre basina voxel (bir kenarda)

## Gorunum tablosu. Temaya ait her sey burada.
const LOOK := {
	"sea_texture": "res://assets/sea.png",
	"voxel_fill": 0.94,  # voxeller arasi ince bosluk -> voxel gorunumu
	# kaya (duvar)
	"rock": [Color8(112, 112, 120), Color8(128, 126, 132), Color8(96, 96, 104)],
	# mercan (kaya ustu ve ev)
	"coral": [Color8(255, 120, 160), Color8(170, 90, 200), Color8(255, 120, 80)],
	"sand": [Color8(236, 208, 140), Color8(222, 192, 122)],
	# balik
	"fish_body": Color8(255, 140, 30),
	"fish_stripe": Color8(255, 255, 255),
	"fish_fin": Color8(230, 100, 20),
	"fish_eye": Color8(20, 20, 30),
	"baby_scale": 0.6,
	"mom_scale": 0.68,
	"dad_scale": 0.75,
	# girdap (tehlike)
	"swirl": [Color8(150, 214, 245), Color8(40, 110, 190)],
	"swirl_core": Color8(14, 44, 96),
	"swirl_speed": 1.6,  # rad/s
	# batik gemi
	"wreck": [Color8(92, 62, 40), Color8(112, 76, 48), Color8(74, 50, 34)],
	"algae": Color8(70, 140, 80),
	# anahtar
	"key": Color8(255, 205, 50),
	"key_scale": 0.7,
	"key_spin_speed": 2.0,
	"key_hud_gap": 0.08,   # anahtar isareti: matin yakin kenarindan bu kadar onde (m)
	"bob_amount": 0.006,
	"bob_speed": 2.2,
	# kapi
	"door_frame": [Color8(112, 112, 120), Color8(96, 96, 104)],
	"door_wood": [Color8(150, 98, 52), Color8(126, 80, 42)],
	"door_band": Color8(60, 60, 70),
	"door_lock": Color8(255, 205, 50),
	# kaybetme isaretleri
	"alert": Color8(255, 70, 60),
	"question": Color8(255, 220, 60),
	# efektler
	"firework_sets": [
		[Color8(255, 80, 80), Color8(255, 200, 60), Color8(255, 255, 255)],
		[Color8(90, 220, 255), Color8(160, 120, 255), Color8(255, 255, 255)],
		[Color8(120, 255, 120), Color8(255, 240, 90), Color8(255, 130, 220)],
	],
	"splash": [Color8(255, 255, 255), Color8(170, 225, 250), Color8(110, 190, 240)],
	"crash": [Color8(130, 130, 138), Color8(255, 230, 90), Color8(255, 255, 200)],
}

## Balik: katmanlar alttan uste, her katmanda satirlar onden (-Z, agiz) arkaya (kuyruk).
const FISH_LAYERS := [
	[".....", "..O..", ".OOO.", ".WWW.", ".OOO.", "..O..", ".....", "..T.."],
	["..O..", ".OOO.", "KOOOK", ".WWW.", ".OOO.", "..O..", "..T..", "..T.."],
	["..O..", ".OOO.", ".OOO.", ".WWW.", ".OOO.", "..O..", "..T..", "..T.."],
	[".....", "..O..", "..T..", "..W..", "..T..", ".....", ".....", "..T.."],
]

## Isaretler: ustten alta satirlar, kameraya (+Z) bakar.
const GLYPH_ALERT := ["#", "#", "#", ".", "#"]
const GLYPH_QUESTION := [".##.", "#..#", "...#", "..#.", "....", "..#."]
## Anahtar: ustten alta, kameraya (+Z) bakar. Ayni desen hem nesne hem ipucu isareti.
const KEY_ROWS := ["###.....", "#.######", "###..#.#"]

var level: Level
var piece: Node3D
var _bobbers: Array[Node3D] = []
var _spinners: Array[Node3D] = []
var _key_root: Node3D       # anahtar; gemiden isaret yerine ucar
var _key_home := Vector3.ZERO
var _key_tween: Tween
var _door_gate: Node3D      # kapinin acilan kanadi
var _door_cell := Vector2i(-1, -1)
var _door_tween: Tween
var _piece_tween: Tween          # kaybetme animasyonu; place_piece() iptal eder
var _fx_nodes: Array[Node3D] = []  # "!" / "?" isaretleri; place_piece() temizler
var _time := 0.0
var swimming := false            # balik yuzerken kuyruk sallar (Game ayarlar)


func build(p_level: Level) -> void:
	level = p_level
	CELL = MAT / maxi(level.width, level.height)  # mat boyutu sabit; kareler ve modeller olceklenir
	_bobbers.clear()
	_spinners.clear()
	_fx_nodes.clear()
	_key_root = null
	_door_gate = null
	for c in get_children():
		c.queue_free()
	_build_sea()
	_build_bubbles()
	for r in level.height:
		for c in level.width:
			_build_cell(Vector2i(c, r))
	piece = _build_baby_fish()
	place_piece(level.start, level.start_dir)
	reset_level_state()


## Anahtari gemiye geri koyar, kapiyi kapatir (level bastan baslarken).
func reset_level_state() -> void:
	if _key_tween:
		_key_tween.kill()
	if _key_root:
		_key_root.position = _key_home
	if _door_tween:
		_door_tween.kill()
	if _door_gate:
		_door_gate.position = Vector3.ZERO
		_door_gate.visible = true


## Anahtar isaretinin yeri: matin sag kenarinin disi, yakin koseye yakin (matin onunde butonlar var).
func key_hud_position() -> Vector3:
	return Vector3(level.width * CELL + 0.08, _vsize() * 2, level.height * CELL - 0.12)


func cell_to_local(p: Vector2i) -> Vector3:
	return Vector3((p.x + 0.5) * CELL, 0.0, (p.y + 0.5) * CELL)


## Godot ileri yonu -Z. UP (0,-1) -> 0, RIGHT (1,0) -> -PI/2.
static func dir_to_yaw(d: Vector2i) -> float:
	return atan2(-float(d.x), -float(d.y))


func place_piece(p: Vector2i, d: Vector2i) -> void:
	if _piece_tween:
		_piece_tween.kill()
		_piece_tween = null
	for n in _fx_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_fx_nodes.clear()
	piece.position = cell_to_local(p)
	piece.rotation = Vector3(0, dir_to_yaw(d), 0)


func _process(delta: float) -> void:
	_time += delta
	for i in _bobbers.size():
		_bobbers[i].position.y = sin(_time * LOOK.bob_speed + i * 1.7) * LOOK.bob_amount
	for s in _spinners:
		s.rotation.y += s.get_meta("speed", LOOK.swirl_speed) * delta
	# balik: yuzerken kuyruk sallar (govde saga sola), dururken hafifce suzulur
	if piece and piece.get_child_count() > 0:
		var fish := piece.get_child(0) as Node3D
		var wag := sin(_time * 16.0) * 0.28 if swimming else sin(_time * 2.5) * 0.06
		fish.rotation.y = lerpf(fish.rotation.y, wag, minf(1.0, delta * 12.0))
		fish.position.y = sin(_time * 2.2) * _vsize() * 0.6


# --- kaybetme ve kazanma ----------------------------------------------------

## Girdaba girince: balik girdapla birlikte donup biraz cekilir, ustunde "!" cikar. Yerinde kalir.
func play_swirled() -> void:
	_show_glyph(GLYPH_ALERT, LOOK.alert)
	_new_piece_tween()
	_piece_tween.tween_property(piece, "rotation:y", piece.rotation.y + TAU * 3.0, 1.8) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_piece_tween.parallel().tween_property(piece, "position:y", -_vsize() * 1.5, 1.2)
	_piece_tween.parallel().tween_property(piece, "rotation:z", 0.4, 0.8)


## Anahtari alinca: anahtar gemiden kalkar, kavis cizerek matin altindaki isaret yerine ucar.
func play_key_pickup() -> void:
	if not _key_root:
		return
	if _key_tween:
		_key_tween.kill()
	var start := _key_root.position
	var end := key_hud_position()
	var peak := start.lerp(end, 0.5) + Vector3(0, 0.15, 0)
	_burst(start, [LOOK.key, Color8(255, 255, 255)], 24, 0.35, 0.7, 0.4, _vsize() * 0.5, 180.0)
	_key_tween = create_tween()
	_key_tween.tween_property(_key_root, "position", peak, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_key_tween.tween_property(_key_root, "position", end, 0.45).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)


## Anahtarla kapi acilir: kanat kumun icine iner.
func play_door_open() -> void:
	if not _door_gate:
		return
	if _door_tween:
		_door_tween.kill()
	_burst(cell_to_local(_door_cell) + Vector3(0, _vsize() * 4, 0), [LOOK.door_lock, Color8(255, 255, 255)],
		20, 0.3, 0.6, 0.4, _vsize() * 0.5, 180.0)
	_door_tween = create_tween()
	_door_tween.tween_property(_door_gate, "position:y", -_vsize() * 7, 0.4) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_door_tween.tween_callback(func(): _door_gate.visible = false)  # mat kenarinin altindan gorunmesin


## Anahtarsiz kapiya gelince: kapi sarsilir, baligin ustunde anahtar ipucu cikar.
func play_door_locked() -> void:
	_show_glyph(KEY_ROWS, LOOK.key)
	if not _door_gate:
		return
	if _door_tween:
		_door_tween.kill()
	var v := _vsize()
	_door_tween = create_tween()
	for i in 3:
		_door_tween.tween_property(_door_gate, "position:x", v * 0.6, 0.05)
		_door_tween.tween_property(_door_gate, "position:x", -v * 0.6, 0.1)
	_door_tween.tween_property(_door_gate, "position:x", 0.0, 0.05)


## Kayaya carpinca: tas parcalari ve yildizlar, balik sersemleyip yerinde doner.
func play_dizzy(from: Vector2i, to: Vector2i) -> void:
	var p := cell_to_local(from).lerp(cell_to_local(to), 0.45) + Vector3(0, _vsize() * 2, 0)
	_burst(p, LOOK.crash, 32, 0.5, 0.9, 1.4, _vsize() * 0.85, 70.0)
	_new_piece_tween()
	_piece_tween.tween_property(piece, "rotation:y", piece.rotation.y + TAU * 2.0, 1.4) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_piece_tween.parallel().tween_property(piece, "rotation:z", 0.35, 0.7)


## Komutlar bitti, eve varamadi: balik saga sola bakinir, ustunde "?" cikar.
func play_lost() -> void:
	_new_piece_tween()
	_show_glyph(GLYPH_QUESTION, LOOK.question)
	var y := piece.rotation.y
	_piece_tween.set_loops(2)
	_piece_tween.tween_property(piece, "rotation:y", y + 0.7, 0.35).set_trans(Tween.TRANS_SINE)
	_piece_tween.tween_property(piece, "rotation:y", y - 0.7, 0.6).set_trans(Tween.TRANS_SINE)
	_piece_tween.tween_property(piece, "rotation:y", y, 0.35).set_trans(Tween.TRANS_SINE)


## Su sicramasi (girdap hucresinde).
func play_splash(cell: Vector2i) -> void:
	_burst(cell_to_local(cell) + Vector3(0, _vsize(), 0), LOOK.splash, 40, 0.7, 1.0, 1.6, _vsize() * 1.0, 35.0)


## Kazaninca: evin ustunde sirayla 3 havai fisek. Bir kez calar, kendini temizler.
func play_fireworks(cell: Vector2i) -> void:
	var base := cell_to_local(cell)
	var v := _vsize()
	var sets: Array = LOOK.firework_sets
	var offsets := [Vector3(0, 0, 0), Vector3(-0.08, 0, 0.05), Vector3(0.08, 0, -0.04)]
	for i in sets.size():
		var start: Vector3 = base + offsets[i] + Vector3(0, v * 3, 0)
		var top: Vector3 = start + Vector3(0, 0.30 + 0.07 * i, 0)
		var rocket := MeshInstance3D.new()
		var rb := BoxMesh.new()
		rb.size = Vector3.ONE * v * 0.8
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.albedo_color = sets[i][1]
		rb.material = rm
		rocket.mesh = rb
		rocket.position = start
		add_child(rocket)
		var tw := create_tween()
		tw.tween_property(rocket, "position", top, 0.45).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_callback(func():
			rocket.queue_free()
			_burst(top, sets[i], 70, 0.32, 1.3, 0.18, v * 0.7, 180.0))
		await get_tree().create_timer(0.35).timeout


func _new_piece_tween() -> void:
	if _piece_tween:
		_piece_tween.kill()
	_piece_tween = create_tween()


## Baligin ustunde bir isaret gosterir (kameraya, +Z'ye bakar).
func _show_glyph(rows: Array, color: Color) -> void:
	var vox := []
	var w: int = rows[0].length()
	for r in rows.size():
		for x in w:
			if rows[r][x] == "#":
				vox.append([Vector3i(x - w / 2, rows.size() - 1 - r, 0), color])
	var g := _voxel_node(vox, true)
	var holder := Node3D.new()
	holder.add_child(g)
	holder.position = piece.position + Vector3(0, _vsize() * 6, 0)
	holder.scale = Vector3.ONE * 0.01
	add_child(holder)
	_fx_nodes.append(holder)
	var final := 1.0 if w <= 4 else 0.7
	var t := create_tween()
	t.tween_property(holder, "scale", Vector3.ONE * final, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Tek seferlik voxel parcacik patlamasi.
func _burst(pos: Vector3, colors: Array, amount: int, speed: float, life: float,
		gravity: float, size: float, spread: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.6
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -gravity, 0)
	p.damping_min = speed * 0.4
	p.damping_max = speed * 0.8
	var box := BoxMesh.new()
	box.size = Vector3.ONE * size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	box.material = mat
	p.mesh = box
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for i in colors.size():
		g.add_point(float(i) / colors.size(), colors[i])
	p.color_initial_ramp = g
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(0.7, 0.8))
	shrink.add_point(Vector2(1, 0))
	p.scale_amount_curve = shrink
	p.position = pos
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)


# --- kurulum ---------------------------------------------------------------

func _build_sea() -> void:
	var w := level.width * CELL
	var h := level.height * CELL
	var mi := MeshInstance3D.new()
	mi.name = "Sea"
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, h)
	mi.mesh = pm
	var m := StandardMaterial3D.new()
	var n := maxi(level.width, level.height)
	m.albedo_texture = load(LOOK.sea_texture if n == 7 else "res://assets/sea_%d.png" % n)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mi.material_override = m
	mi.position = Vector3(w / 2, 0, h / 2)
	add_child(mi)


## Denizden ara ara yukselen kucuk kabarciklar (canli dursun).
func _build_bubbles() -> void:
	var pt := CPUParticles3D.new()
	pt.name = "Bubbles"
	pt.amount = 14
	pt.lifetime = 2.4
	pt.preprocess = 2.0
	pt.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	var w := level.width * CELL
	var h := level.height * CELL
	pt.emission_box_extents = Vector3(w / 2 * 0.95, 0.005, h / 2 * 0.95)
	pt.position = Vector3(w / 2, 0.01, h / 2)
	pt.direction = Vector3.UP
	pt.spread = 12.0
	pt.gravity = Vector3(0, 0.02, 0)
	pt.initial_velocity_min = 0.03
	pt.initial_velocity_max = 0.07
	pt.scale_amount_min = 0.6
	pt.scale_amount_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.2))
	curve.add_point(Vector2(0.15, 1.0))
	curve.add_point(Vector2(0.85, 1.0))
	curve.add_point(Vector2(1, 0.0))
	pt.scale_amount_curve = curve
	var sm := SphereMesh.new()
	sm.radius = 0.006
	sm.height = 0.012
	sm.radial_segments = 6
	sm.rings = 3
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.8, 0.95, 1.0, 0.7)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.material = m
	pt.mesh = sm
	add_child(pt)


func _build_cell(p: Vector2i) -> void:
	var model: Node3D = null
	match level.get_cell(p):
		Level.Cell.WALL:
			model = _voxel_node(_rock_voxels(p))
		Level.Cell.HAZARD:
			model = _voxel_node(_swirl_voxels())
			model.position.y = -_vsize() * 0.5  # sadece ince bir katman denizin ustunde
			_spinners.append(model)
		Level.Cell.GOAL:
			model = _build_home(p)
		Level.Cell.KEY:
			model = _build_wreck(p)
			_build_key(p)
		Level.Cell.DOOR:
			model = _build_door(p)
	if model:
		var holder := Node3D.new()
		holder.position = cell_to_local(p)
		holder.add_child(model)
		add_child(holder)


func _fish_node() -> Node3D:
	var pal := {"O": LOOK.fish_body, "W": LOOK.fish_stripe, "T": LOOK.fish_fin, "K": LOOK.fish_eye}
	var root := Node3D.new()
	var body := _voxel_node(_parse_layers(FISH_LAYERS, pal))
	body.position.y = _vsize()  # suyun biraz ustunde yuzer
	root.add_child(body)
	return root


func _build_baby_fish() -> Node3D:
	var root := Node3D.new()
	root.name = "Piece"
	var fish := _fish_node()
	fish.scale = Vector3.ONE * LOOK.baby_scale
	root.add_child(fish)
	add_child(root)
	return root


func _swirl_voxels() -> Array:
	var out := []
	var c := (VOX - 1) / 2.0
	var sw: Array = LOOK.swirl
	for f in _footprint():
		var d: float = f[2]
		if d > 3.9:
			continue
		var col: Color = LOOK.swirl_core
		if d > 0.9:
			var ang := atan2(f[1] + VOX / 2 - c, f[0] + VOX / 2 - c)
			var band := int(floor(ang / TAU * 4.0 + d * 0.7))
			col = sw[posmod(band, 2)]
		out.append([Vector3i(f[0], 0, f[1]), col])
	return out


## Batik gemi: yan yatmis, kirik direkli, yosunlu govde.
func _build_wreck(p: Vector2i) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p) + 3
	var wood: Array = LOOK.wreck
	var vox := []
	for x in range(-3, 4):
		var half := 1 if absi(x) < 3 else 0  # burun ve kic sivri
		for z in range(-half, half + 1):
			vox.append([Vector3i(x, 0, z), wood[rng.randi() % wood.size()]])
			if (absi(z) == half or x == -3) and rng.randf() > 0.25:  # kenar tahtalari, bazilari eksik
				vox.append([Vector3i(x, 1, z), wood[rng.randi() % wood.size()]])
	for y in range(1, 4):
		vox.append([Vector3i(0, y, 0), wood[2]])  # kirik direk
	vox.append([Vector3i(1, 4, 0), wood[2]])
	for i in 5:  # yosun
		vox.append([Vector3i(rng.randi_range(-3, 3), 1 + rng.randi() % 2, rng.randi_range(-1, 1)), LOOK.algae])
	var n := _voxel_node(vox)
	n.rotation = Vector3(0, 0.45, 0.18)
	return n


## Anahtar: geminin ustunde doner ve sallanir. Alininca isaret yerine ucar.
func _build_key(p: Vector2i) -> void:
	var vox := []
	var w: int = KEY_ROWS[0].length()
	for r in KEY_ROWS.size():
		for x in w:
			if KEY_ROWS[r][x] == "#":
				vox.append([Vector3i(x - w / 2, KEY_ROWS.size() - 1 - r, 0), LOOK.key])
	var spin := Node3D.new()
	spin.set_meta("speed", LOOK.key_spin_speed)
	var mesh := _voxel_node(vox, true)
	mesh.scale = Vector3.ONE * LOOK.key_scale
	spin.add_child(mesh)
	var bob := Node3D.new()
	bob.add_child(spin)
	_key_root = Node3D.new()
	_key_root.name = "Key"
	_key_root.add_child(bob)
	_key_home = cell_to_local(p) + Vector3(0, _vsize() * 6, 0)
	_key_root.position = _key_home
	add_child(_key_root)
	_spinners.append(spin)
	_bobbers.append(bob)


## Kapi: kaya kemer ve altin kilitli ahsap kanat. Gecis yonune dik durur.
func _build_door(p: Vector2i) -> Node3D:
	_door_cell = p
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p)
	var frame_c: Array = LOOK.door_frame
	var wood: Array = LOOK.door_wood
	var frame := []
	for y in 7:
		for z in range(-1, 2):
			frame.append([Vector3i(-4, y, z), frame_c[rng.randi() % frame_c.size()]])
			frame.append([Vector3i(3, y, z), frame_c[rng.randi() % frame_c.size()]])
	for x in range(-3, 3):
		for z in range(-1, 2):
			frame.append([Vector3i(x, 6, z), frame_c[rng.randi() % frame_c.size()]])
	var gate := []
	for x in range(-3, 3):
		for y in 6:
			var c: Color = wood[posmod(x, 2)]
			if y == 1 or y == 4:
				c = LOOK.door_band
			gate.append([Vector3i(x, y, 0), c])
	for lp in [Vector3i(-1, 2, 1), Vector3i(0, 2, 1), Vector3i(-1, 2, -1), Vector3i(0, 2, -1)]:
		gate.append([lp, LOOK.door_lock])
	var root := Node3D.new()
	root.add_child(_voxel_node(frame))
	_door_gate = Node3D.new()
	_door_gate.add_child(_voxel_node(gate))
	root.add_child(_door_gate)
	# kapi XY duzleminde (gecis Z yonunde) kuruldu; gecis X yonundeyse 90 derece cevir
	if level.get_cell(p + Vector2i(1, 0)) != Level.Cell.WALL or level.get_cell(p + Vector2i(-1, 0)) != Level.Cell.WALL:
		root.rotation.y = PI / 2
	return root


## Mercan ev: kum, renkli mercanlar, anne ve baba balik. Aile, evin girisine (yavrunun
## gelecegi bos komsu hucreye) doner; yavru ortaya, ikisinin arasina gelir.
func _build_home(p: Vector2i) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var vox := []
	var sand: Array = LOOK.sand
	for f in _footprint():
		if f[2] <= 3.9:
			vox.append([Vector3i(f[0], 0, f[1]), sand[rng.randi() % sand.size()]])
	var coral: Array = LOOK.coral
	# [x, z, yukseklik, renk, yan dal yonu]  (giris -Z tarafinda; mercanlar arkada ve yanlarda)
	for c in [[-3, 3, 5, 0, Vector3i(1, 0, 0)], [3, 3, 4, 1, Vector3i(-1, 0, 0)],
			[-3, 0, 3, 2, Vector3i(0, 0, 1)], [3, 0, 3, 0, Vector3i(0, 0, 1)]]:
		for y in range(1, c[2] + 1):
			vox.append([Vector3i(c[0], y, c[1]), coral[c[3]]])
		vox.append([Vector3i(c[0], c[2] - 1, c[1]) + c[4], coral[c[3]]])
	var root := Node3D.new()
	root.add_child(_voxel_node(vox))
	var v := _vsize()
	for spec in [[LOOK.mom_scale, -1.0], [LOOK.dad_scale, 1.0]]:
		var f := _fish_node()
		f.scale = Vector3.ONE * spec[0]
		f.position = Vector3(spec[1] * 2.0 * v, v * 1.0, v * 1.5)
		root.add_child(f)  # balik ileri = -Z = girise donuk
	# girisi bul: ilk bos (duvar olmayan) komsu
	for d in [Level.LEFT, Level.UP, Level.RIGHT, Level.DOWN]:
		var n: Vector2i = p + d
		if level.in_bounds(n) and level.get_cell(n) != Level.Cell.WALL:
			root.rotation.y = dir_to_yaw(d)
			break
	return root


# --- voxel yardimcilari ---------------------------------------------------

func _vsize() -> float:
	return CELL / VOX


## voxels: Array of [Vector3i(x, y, z), Color], x/z hucre merkezine gore (voxel birimi).
## Tek bir MultiMesh -> tek cizim cagrisi (Quest icin onemli).
func _voxel_node(voxels: Array, unshaded := false) -> MultiMeshInstance3D:
	var v := _vsize()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * v * LOOK.voxel_fill
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true  # Color8 degerleri sRGB; yoksa renkler soluk cikar
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = box
	mm.instance_count = voxels.size()
	for i in voxels.size():
		var p: Vector3i = voxels[i][0]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(p.x * v, (p.y + 0.5) * v, p.z * v)))
		mm.set_instance_color(i, voxels[i][1])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	return mmi


## Katman tanimini voxel listesine cevirir, ayak izini hucre merkezine ortalar.
func _parse_layers(layers: Array, pal: Dictionary) -> Array:
	var out := []
	var depth: int = layers[0].size()
	var width: int = layers[0][0].length()
	for y in layers.size():
		for z in depth:
			var row: String = layers[y][z]
			for x in width:
				var ch := row[x]
				if pal.has(ch):
					out.append([Vector3i(x - width / 2, y, z - depth / 2), pal[ch]])
	return out


## Yuvarlak ayak izi (VOX x VOX) icin hucre merkezine gore x/z ve merkezden uzaklik.
func _footprint() -> Array:
	var out := []
	var c := (VOX - 1) / 2.0
	for z in VOX:
		for x in VOX:
			var d := Vector2(x - c, z - c).length()
			out.append([x - VOX / 2, z - VOX / 2, d])
	return out


func _rock_voxels(p: Vector2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p)
	var out := []
	var rock: Array = LOOK.rock
	var coral: Array = LOOK.coral
	for f in _footprint():
		var d: float = f[2]
		if d > 3.7:
			continue
		var hgt := clampi(roundi((1.0 - d / 3.7) * 4.0 + rng.randf_range(-0.6, 0.8)), 1, 5)
		for y in hgt:
			var col: Color = rock[rng.randi() % rock.size()]
			if y == hgt - 1 and hgt >= 3 and rng.randf() < 0.3:
				col = coral[rng.randi() % coral.size()]
			out.append([Vector3i(f[0], y, f[1]), col])
	return out
