extends SceneTree
## Tahta ustundeki blok zincirini okuma: telefon fotograflari (tests/board_photos) ve gozlukten gelen
## gercek kareler (tests/quest_frames). Etraftaki mavi seyler (mat, zemin yansimalari, ekran) okunmamali.
## godot --headless -s tests/test_board_reading.gd        (ARROW_W=... ile agirlik denemesi)
var fails := 0
var blocks_ok := 0
var blocks_all := 0

const CHAIN_A := ["SOL", "AŞAĞI", "SAĞ", "SOL", "SAĞ"]
const CHAIN_Q2 := ["SAĞ", "AŞAĞI"]
const CHAIN_Q5 := ["SAĞ", "SAĞ", "AŞAĞI", "SOL", "SOL"]
const CASES := {
	"board_photos/b1.jpg": CHAIN_A, "board_photos/b4.jpg": CHAIN_A, "board_photos/b5.jpg": CHAIN_A,
	"board_photos/b6.jpg": CHAIN_A, "board_photos/b7.jpg": CHAIN_A, "board_photos/b8.jpg": CHAIN_A,
	"board_photos/top2.jpg": ["SOL", "AŞAĞI", "SOL", "SAĞ", "SAĞ"],
	"board_photos/top4.jpg": ["SOL", "SAĞ", "SOL", "AŞAĞI", "SAĞ"],
	"board_photos/top1.jpg": [],   # bos tahta
	"quest_frames/q16716643.png": CHAIN_Q2, "quest_frames/q16732155.png": CHAIN_Q2,
	"quest_frames/q16760644.png": CHAIN_Q2, "quest_frames/q16771732.png": CHAIN_Q2,
	"quest_frames/q16778897.png": CHAIN_Q2,
	"quest_frames/q16828457.png": CHAIN_Q5, "quest_frames/q16883251.png": CHAIN_Q5,
	"quest_frames/q16885791.png": CHAIN_Q5, "quest_frames/q16897927.png": CHAIN_Q5,
	"quest_frames/q16929709.png": CHAIN_Q5,
	"quest_frames/q16831580.png": [],  # ekran + zemin, blok yok
}
# bilinen zorluklar: bunlarda en fazla bu kadar blok hatasi kabul (tamamen kacirma yok)
# b6: tahta dikey (cocuklar yatay kullanir), en zor durum
const ALLOW := {"board_photos/b1.jpg": 2, "board_photos/b5.jpg": 1, "board_photos/b8.jpg": 2, "board_photos/b6.jpg": 3}

func check(name: String, ok: bool, info := "") -> void:
	print("OK   " if ok else "FAIL ", name, "  ", info)
	if not ok:
		fails += 1

func _init() -> void:
	if OS.get_environment("ARROW_W") != "":
		BlockReader.ARROW_WEIGHT = float(OS.get_environment("ARROW_W"))
	for f in CASES:
		var truth: Array = CASES[f]
		var img := Image.load_from_file("res://tests/" + f)
		var t0 := Time.get_ticks_msec()
		var r := ViewReader.read({"rgb": img})
		var ms := Time.get_ticks_msec() - t0
		var errs := 0
		for i in maxi(truth.size(), r.dirs.size()):
			if i >= truth.size() or i >= r.dirs.size() or truth[i] != r.dirs[i]:
				errs += 1
		if truth.size() > 0:
			blocks_all += truth.size()
			blocks_ok += truth.size() - errs if r.dirs.size() == truth.size() else 0
		var ok: bool = errs == 0 or (r.dirs.size() == truth.size() and errs <= int(ALLOW.get(f, 0)))
		check(f, ok, "%s (%d ms) %s" % [" ".join(r.dirs), ms, r.reason])
	print("BLOK DOGRULUGU: %d / %d" % [blocks_ok, blocks_all])
	print("FAILS: ", fails)
	quit(1 if fails else 0)
