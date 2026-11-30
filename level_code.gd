class_name LevelCode
extends RefCounted
## QR'daki level metni: KAYIPBALIK|AD|KIMLIK|satir|satir|...
## Satirlar: 3x3, 5x5 ya da 7x7. Semboller: . bos, # kaya, * girdap, F aile, B batik gemi (anahtar),
## K kapi, > < ^ v baslangic (yon). KIMLIK ayni levelin tekrar eklenmesini engeller.

const MAGIC := "KAYIPBALIK"
const SIZES := [3, 5, 7]
const SYMBOLS := ".#*XFGBK><^v"


## {ok, name, id, rows, size, reason}
static func parse(text: String) -> Dictionary:
	var parts := text.strip_edges().split("|")
	if parts.size() < 4 or parts[0] != MAGIC:
		return {"ok": false, "reason": "bu QR Kayıp Balık leveli değil"}
	var name := parts[1].strip_edges()
	var id := parts[2].strip_edges()
	var rows: Array[String] = []
	for i in range(3, parts.size()):
		rows.append(parts[i].strip_edges())
	var n := rows.size()
	if not n in SIZES:
		return {"ok": false, "reason": "level 3x3, 5x5 ya da 7x7 olmalı (%d satır var)" % n}
	var starts := 0
	var goals := 0
	for r in rows:
		if r.length() != n:
			return {"ok": false, "reason": "satırlar %d karakter olmalı" % n}
		for ch in r:
			if not SYMBOLS.contains(ch):
				return {"ok": false, "reason": "bilinmeyen sembol '%s'" % ch}
			if ch in [">", "<", "^", "v"]:
				starts += 1
			if ch in ["F", "G"]:
				goals += 1
	if starts != 1:
		return {"ok": false, "reason": "tek bir başlangıç (> < ^ v) olmalı"}
	if goals < 1:
		return {"ok": false, "reason": "aile (F) yok"}
	return {"ok": true, "name": name if name != "" else "LEVEL-%dX%d" % [n, n], "id": id, "rows": rows, "size": n, "reason": ""}
