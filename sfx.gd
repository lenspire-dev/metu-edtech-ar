class_name Sfx
extends RefCounted
## Ses efektleri (assets/sfx/*.wav, tools/make_sfx.py ile sentezlendi) ve sesli okuma
## (assets/voice/<anahtar>.ogg|.mp3|.wav; kayit yoksa sessiz gecer).
## Sfx.play(node, "kazan")  /  Sfx.say(node, "okudum")

const SFX_DIR := "res://assets/sfx/"
const VOICE_DIR := "res://assets/voice/"
const POOL := 6

static var _streams := {}
static var _missing := {}
static var muted := false     # testler / sessiz mod


static func _pool(ctx: Node) -> Node:
	var root := ctx.get_tree().root
	var p := root.get_node_or_null("SfxPool")
	if p == null:
		p = Node.new()
		p.name = "SfxPool"
		root.add_child.call_deferred(p)
		for i in POOL:
			var a := AudioStreamPlayer.new()
			p.add_child(a)
		var v := AudioStreamPlayer.new()
		v.name = "Voice"
		v.volume_db = 2.0
		p.add_child(v)
	return p


static func _load(path_noext: String, exts: Array) -> AudioStream:
	if _streams.has(path_noext):
		return _streams[path_noext]
	if _missing.has(path_noext):
		return null
	for e in exts:
		var path: String = path_noext + "." + e
		if ResourceLoader.exists(path):
			var st: AudioStream = load(path)
			_streams[path_noext] = st
			return st
	_missing[path_noext] = true
	return null


## Kisa ses efekti. pitch: 1 = normal (yildizlarda yukselen ton icin).
static func play(ctx: Node, name: String, pitch := 1.0, db := 0.0) -> void:
	if muted or ctx == null or not ctx.is_inside_tree():
		return
	var st := _load(SFX_DIR + name, ["wav", "ogg"])
	if st == null:
		return
	var p := _pool(ctx)
	if not p.is_inside_tree():
		return  # ilk kare: havuz henuz eklenmedi
	for c in p.get_children():
		var a := c as AudioStreamPlayer
		if a and a.name != "Voice" and not a.playing:
			a.stream = st
			a.pitch_scale = pitch
			a.volume_db = db
			a.play()
			return


## Sesli okuma: o anahtarin kaydi varsa calar (onceki konusmayi keser).
static func say(ctx: Node, key: String) -> void:
	if muted or key == "" or ctx == null or not ctx.is_inside_tree():
		return
	var st := _load(VOICE_DIR + key, ["ogg", "mp3", "wav"])
	if st == null:
		return
	var p := _pool(ctx)
	if not p.is_inside_tree():
		return
	var v := p.get_node("Voice") as AudioStreamPlayer
	v.stop()
	v.stream = st
	v.play()


static func has_voice(key: String) -> bool:
	return _load(VOICE_DIR + key, ["ogg", "mp3", "wav"]) != null
