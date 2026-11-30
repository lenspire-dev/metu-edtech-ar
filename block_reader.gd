class_name BlockReader
extends RefCounted
## Program seridindeki hareket bloklarini (mavi, ustunde koyu kazima ok) okur. Gozluk icinde calisir.
## Girdi: seridin tepeden goruntusu (RGB). Goruntude yukari = matin uzak kenari (YUKARI komutu),
## sag = SAG. Yontem: mavi bloklar -> bloklarin icinde kalan koyu kazimalar (disari acilmayan delikler)
## -> buyuk olanlar ok -> sablonlarla siniflandirma -> soldan saga sira.
## KURAL: bloğun YAZISI (kimligi) sayilir: "Move Down" bloğu cevrilmis olsa da AŞAĞI'dir.

const T := 24
const P := 32                   # tam blok yamasi boyutu
const TEMPLATE_PATH := "res://assets/arrow_template.png"
const BLOCK_TEMPLATE_DIR := "res://assets/block_templates/"
const DIR_NAMES := ["YUKARI", "SAĞ", "AŞAĞI", "SOL"]
## Ceyrek tur sayisina gore olasilik cezasi (NCC puanindan dusulur). Uzaktan bakinca 180 derece cevrilmis
## "Move Left" ile duz "Move Right" arasindaki tek fark kucuk yazidir; cocuk bloğu cogunlukla duz koyar.
const INSIDE_MIN := 0.85      # ok ucu blok kenarina yakin olabilir; zincir ucu girintileri daha disarida
const TURN_PENALTY := [0.0, 0.05, 0.15, 0.05]
static var ARROW_WEIGHT := 1.0         # birlesik puanda ok sablonunun agirligi  # sablonun 0, 90, 180, 270 derece saat yonu

static var _templates := {}
static var _block_templates := {}  # yon -> PackedFloat32Array (P*P, ortalamasi 0, normu 1)
## Kural: bloğun yazisi (kimligi) sayilir. Cevrilmis bloklari da tanimak icin her sablonun 4 donmus hali
## tutulur: [kimlik, ceyrek tur sayisi k, dizi]. Kimlik puani = 4 donusun en iyisi.
static var _rotated := []


static func is_blue(c: Color) -> bool:
	return c.s > 0.08 and c.h > 0.45 and c.h < 0.68 and c.v > 0.22


## Okuma sonucu: {dirs: Array[String], confs: Array[float], centers: Array[Vector2] (px), size: Vector2i}
static func read(img: Image) -> Dictionary:
	var out := {"dirs": [], "confs": [], "centers": [], "boxes": [], "turns": [], "fits": [], "size": Vector2i.ZERO, "reason": ""}
	if img == null or img.is_empty():
		out.reason = "görüntü yok"
		return out
	_load_templates()
	if _templates.is_empty():
		out.reason = "şablon yok"
		return out
	var im := img.duplicate() as Image
	im.convert(Image.FORMAT_RGB8)
	var w := im.get_width()
	var h := im.get_height()
	out.size = Vector2i(w, h)
	var blue := PackedByteArray()
	blue.resize(w * h)
	var vals: Array[float] = []
	var v := PackedFloat32Array()
	v.resize(w * h)
	for y in h:
		for x in w:
			var c := im.get_pixel(x, y)
			v[y * w + x] = c.v
			if is_blue(c):
				blue[y * w + x] = 1
				vals.append(c.v)
	if vals.size() < w * h * 0.01:
		out.reason = "mavi blok bulunamadı"
		return out
	vals.sort()
	var thr: float = vals[vals.size() / 2] * 0.85
	# Bloklarin dolu alani: mavi maske kapatma (dilate + erode) ile kazimalari ve bloklar arasi
	# eklem bosluklarini doldurur. Kazima = dolu alanin icinde kalan, mavi olmayan koyu pikseller.
	# (Eski yontem: kenardan ulasilamayan delikler. Ok ucu eklem boşluğuna degince ok kayboluyordu.)
	var bcomps := _components(blue, w, h)
	# blok boyu: zincirin kalinligi (alan / uzunluk); egik zincirde kutunun kisa kenari fazla buyuk olur
	var br: Rect2i = bcomps[0].rect
	var bh := int(minf(mini(br.size.x, br.size.y), 1.15 * bcomps[0].n / maxf(1.0, maxi(br.size.x, br.size.y))))
	var closed := close_mask(blue, w, h, maxi(2, int(bh * 0.22)))
	var hole := PackedByteArray()
	hole.resize(w * h)
	for i in w * h:
		if closed[i] == 1 and blue[i] == 0 and v[i] < thr:
			hole[i] = 1
	var comps := _components(hole, w, h)
	if comps.is_empty():
		out.reason = "ok bulunamadı"
		return out
	# ok adaylari: cok uzun-ince olanlar (eklem bosluklari, cizgiler) degil
	comps = comps.filter(func(c): return maxi(c.rect.size.x, c.rect.size.y) < 3.5 * mini(c.rect.size.x, c.rect.size.y))
	if comps.is_empty():
		out.reason = "ok bulunamadı"
		return out
	# bloğun icinde kalanlar (zincir ucundaki girinti/cikinti bosluklari dolu alanin kenarina deger)
	comps = comps.filter(func(c): return _inside_frac(closed, w, h, c.rect) >= INSIDE_MIN)
	if comps.is_empty():
		out.reason = "ok bulunamadı"
		return out
	var big: int = comps[0].n
	# her blokta tek ok: buyukten kucuge, oncekilere bloğun ~yarisindan yakin olanlar (cizgiler, 3x yazisi) elenir
	var arrows := []
	for c in comps:
		if c.n < big * 0.35 or c.n < 12:
			continue
		var near := false
		for a in arrows:
			var dd: Vector2 = (a.centroid as Vector2) - c.centroid
			if absf(dd.x) < bh * 0.5 and absf(dd.y) < bh * 1.0:
				near = true
				break
		if not near:
			arrows.append(c)
	arrows = row_order(arrows, bh)
	_load_block_templates()
	for a in arrows:
		var r := _classify(hole, w, a.rect)
		var turn := 0
		# tam blok yamasi (ok + cizgiler + yazi): eksen (yatay/dikey) icin guclu; ok sablonu yon (isaret)
		# icin guclu. Iki puan birlestirilir; biri kararsizken digeri karar verir.
		if not _block_templates.is_empty():
			var patch := block_patch(v, blue, w, h, a.centroid, a.rect)
			if not patch.is_empty():
				var r2 := _classify_patch(patch)
				out["patch_dirs"] = out.get("patch_dirs", []) + [r2.dir]
				# ok sablonu FIZIKSEL yon puani verir; kimlik d, k ceyrek tur donukse oku fiziksel olarak
				# (d + k) yonunu gosterir. Boylece cevrilmis bloklarda da kimlik puanina katki dogru olur.
				var combined := []
				for i in DIR_NAMES.size():
					var d: String = DIR_NAMES[i]
					var phys: String = DIR_NAMES[(i + int(r2.turns.get(d, 0))) % 4]
					combined.append([r2.scores[d] + ARROW_WEIGHT * r.scores[phys], d])
				combined.sort()
				combined.reverse()
				r = {"dir": combined[0][1], "conf": combined[0][0] - combined[1][0], "fit": combined[0][0]}
				turn = int(r2.turns.get(r.dir, 0))
		out.dirs.append(r.dir)
		out.confs.append(r.conf)
		out.centers.append(a.centroid)
		out.boxes.append(a.rect)
		out.turns.append(turn)
		out.fits.append(r.get("fit", 0.0))  # blok goruntude kac ceyrek tur (saat yonu) donuk gorunuyor
	return out


## Okuma sirasi: satirlar (tahtadaki seritler) yukaridan asagi, her satir soldan saga.
static func row_order(items: Array, bh: float) -> Array:
	var by_y := items.duplicate()
	by_y.sort_custom(func(a, b): return a.centroid.y < b.centroid.y)
	var rows := []
	for it in by_y:
		if rows.is_empty() or it.centroid.y - rows[-1][-1].centroid.y > bh * 0.7:
			rows.append([it])
		else:
			rows[-1].append(it)
	var out := []
	for r in rows:
		r.sort_custom(func(a, b): return a.centroid.x < b.centroid.x)
		out.append_array(r)
	return out


## Kutunun 2 px disindaki halkanin dolu alan (closed) icinde kalan orani.
static func _inside_frac(closed: PackedByteArray, w: int, h: int, r: Rect2i) -> float:
	var o := r.grow(2)
	var n := 0
	var k := 0
	for y in range(o.position.y, o.end.y):
		for x in range(o.position.x, o.end.x):
			if r.has_point(Vector2i(x, y)):
				continue
			n += 1
			if x >= 0 and y >= 0 and x < w and y < h and closed[y * w + x] == 1:
				k += 1
	return float(k) / maxi(1, n)


## Kare yapi elemaniyla kapatma (r yaricap): genisletme sonra asindirma, integral goruntuyle O(N).
static func close_mask(m: PackedByteArray, w: int, h: int, r: int) -> PackedByteArray:
	var d := _box_threshold(m, w, h, r, false)
	return _box_threshold(d, w, h, r, true)


## all_ones=false: penceredeki herhangi biri 1 ise 1 (genisletme). true: hepsi 1 ise 1 (asindirma;
## goruntu disi 1 sayilir).
static func _box_threshold(m: PackedByteArray, w: int, h: int, r: int, all_ones: bool) -> PackedByteArray:
	var W1 := w + 1
	var integ := PackedInt32Array()
	integ.resize(W1 * (h + 1))
	for y in h:
		var row := 0
		for x in w:
			row += m[y * w + x]
			integ[(y + 1) * W1 + x + 1] = integ[y * W1 + x + 1] + row
	var out := PackedByteArray()
	out.resize(w * h)
	for y in h:
		var y0 := maxi(0, y - r)
		var y1 := mini(h, y + r + 1)
		for x in w:
			var x0 := maxi(0, x - r)
			var x1 := mini(w, x + r + 1)
			var s := integ[y1 * W1 + x1] - integ[y0 * W1 + x1] - integ[y1 * W1 + x0] + integ[y0 * W1 + x0]
			if all_ones:
				out[y * w + x] = 1 if s == (x1 - x0) * (y1 - y0) else 0
			else:
				out[y * w + x] = 1 if s > 0 else 0
	return out


## Okun merkezi etrafinda blok boyutunda (mavi bolgenin o sutundaki yuksekligi) kare yama; parlaklik,
## P x P, ortalamasi 0, normu 1. Sablonlar da ayni yontemle uretilir, boylece kaymalar tutarli olur.
static func block_patch(v: PackedFloat32Array, blue: PackedByteArray, w: int, h: int, c: Vector2, arrow: Rect2i) -> PackedFloat32Array:
	var cx := int(c.x)
	var y0 := arrow.position.y
	var y1 := arrow.end.y - 1
	var gap := maxi(3, arrow.size.y / 2)  # kazima/yazi bosluklarini atlamak icin izin verilen kesinti
	# okun ustunden yukari, altindan asagi mavi devam ettigi surece blok kenarini ara
	var miss := 0
	for y in range(arrow.position.y - 1, -1, -1):
		var b := false
		for dx in range(-2, 3):
			var x := clampi(cx + dx, 0, w - 1)
			if blue[y * w + x] == 1:
				b = true
		if b:
			y0 = y
			miss = 0
		else:
			miss += 1
			if miss > gap:
				break
	miss = 0
	for y in range(arrow.end.y, h):
		var b := false
		for dx in range(-2, 3):
			var x := clampi(cx + dx, 0, w - 1)
			if blue[y * w + x] == 1:
				b = true
		if b:
			y1 = y
			miss = 0
		else:
			miss += 1
			if miss > gap:
				break
	var size := y1 - y0 + 1
	if size < 10:
		return PackedFloat32Array()
	var mid_y := (y0 + y1) / 2.0
	var out := PackedFloat32Array()
	out.resize(P * P)
	var mean := 0.0
	for j in P:
		for i in P:
			var sx := c.x + (i + 0.5 - P / 2.0) * size / P
			var sy := mid_y + (j + 0.5 - P / 2.0) * size / P
			var xi := clampi(int(sx), 0, w - 1)
			var yi := clampi(int(sy), 0, h - 1)
			var val := v[yi * w + xi]
			out[j * P + i] = val
			mean += val
	mean /= P * P
	var norm := 0.0
	for k in P * P:
		out[k] -= mean
		norm += out[k] * out[k]
	norm = sqrt(norm)
	if norm < 1e-5:
		return PackedFloat32Array()
	for k in P * P:
		out[k] /= norm
	return out


static func _classify_patch(patch: PackedFloat32Array) -> Dictionary:
	var best := {}
	var turns := {}  # kimlik -> en iyi donus (ceyrek tur, saat yonu)
	for e in _rotated:
		var t: PackedFloat32Array = e[2]
		var s := 0.0
		for i in P * P:
			s += patch[i] * t[i]
		s -= TURN_PENALTY[e[1]]  # ters/yan konmus blok, duz konmustan daha az olasi
		if not best.has(e[0]) or s > best[e[0]]:
			best[e[0]] = s
			turns[e[0]] = e[1]
	var res := []
	for k in best:
		res.append([best[k], k])
	var scores := {}
	for e in res:
		scores[e[1]] = e[0]
	res.sort()
	res.reverse()
	return {"dir": res[0][1], "conf": res[0][0] - res[1][0], "scores": scores, "turns": turns}


static func _load_block_templates() -> void:
	if not _block_templates.is_empty():
		return
	for d in DIR_NAMES:
		var path := BLOCK_TEMPLATE_DIR + _file_name(d) + ".png"
		var img: Image = null
		if FileAccess.file_exists(path):
			img = Image.load_from_file(path)
		elif ResourceLoader.exists(path):
			img = (load(path) as Texture2D).get_image()
		if img == null:
			_block_templates.clear()
			return
		img.convert(Image.FORMAT_L8)
		var arr := PackedFloat32Array()
		arr.resize(P * P)
		var mean := 0.0
		for j in P:
			for i in P:
				arr[j * P + i] = img.get_pixel(i, j).r
				mean += arr[j * P + i]
		mean /= P * P
		var norm := 0.0
		for k in P * P:
			arr[k] -= mean
			norm += arr[k] * arr[k]
		norm = sqrt(norm)
		for k in P * P:
			arr[k] /= norm
		_block_templates[d] = arr
	# her sablonun 4 donmus hali: saat yonunde k ceyrek tur -> fiziksel yon indeksi (i + k) % 4
	_rotated.clear()
	for i in DIR_NAMES.size():
		var a: PackedFloat32Array = _block_templates[DIR_NAMES[i]]
		for k in 4:
			_rotated.append([DIR_NAMES[i], k, a])
			a = _rot90(a)


## P x P diziyi saat yonunde 90 derece dondur.
static func _rot90(a: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(P * P)
	for y in P:
		for x in P:
			out[y * P + x] = a[(P - 1 - x) * P + y]
	return out


static func _file_name(d: String) -> String:
	return {"YUKARI": "yukari", "AŞAĞI": "asagi", "SAĞ": "sag", "SOL": "sol"}[d]


## Tam blok sablonu uretimi: tek blok fotografinda ayni yama (P x P parlaklik, 0..1 olcekli).
static func build_block_template(photo: Image) -> Image:
	var im := photo.duplicate() as Image
	im.convert(Image.FORMAT_RGB8)
	var w := im.get_width()
	var h := im.get_height()
	var blue := PackedByteArray()
	blue.resize(w * h)
	var v := PackedFloat32Array()
	v.resize(w * h)
	var vals: Array[float] = []
	for y in h:
		for x in w:
			var c := im.get_pixel(x, y)
			v[y * w + x] = c.v
			if is_blue(c):
				blue[y * w + x] = 1
				vals.append(c.v)
	vals.sort()
	var thr: float = vals[vals.size() / 2] * 0.62
	var bb: Rect2i = _components(blue, w, h)[0].rect
	var dark := PackedByteArray()
	dark.resize(w * h)
	for y in range(bb.position.y, bb.end.y):
		for x in range(bb.position.x, bb.end.x):
			dark[y * w + x] = 1 if v[y * w + x] < thr else 0
	var arrow: Dictionary = _components(dark, w, h)[0]
	var patch := block_patch(v, blue, w, h, arrow.centroid, arrow.rect)
	if patch.is_empty():
		return null
	var lo := 1e9
	var hi := -1e9
	for k in patch.size():
		lo = minf(lo, patch[k])
		hi = maxf(hi, patch[k])
	var img := Image.create(P, P, false, Image.FORMAT_L8)
	for j in P:
		for i in P:
			var g := (patch[j * P + i] - lo) / maxf(1e-6, hi - lo)
			img.set_pixel(i, j, Color(g, g, g))
	return img


static func _load_templates() -> void:
	if not _templates.is_empty():
		return
	if not ResourceLoader.exists(TEMPLATE_PATH) and not FileAccess.file_exists(TEMPLATE_PATH):
		return
	var t := Image.load_from_file(TEMPLATE_PATH) if FileAccess.file_exists(TEMPLATE_PATH) else (load(TEMPLATE_PATH) as Texture2D).get_image()
	if t == null:
		return
	t.convert(Image.FORMAT_L8)
	t.resize(T, T, Image.INTERPOLATE_BILINEAR)
	for k in 4:
		_templates[DIR_NAMES[k]] = t.duplicate()
		t.rotate_90(CLOCKWISE)


static func _crop_mask(mask: PackedByteArray, w: int, r: Rect2i) -> Image:
	var s := maxi(r.size.x, r.size.y)
	var c := Vector2i(r.get_center())
	var img := Image.create(s, s, false, Image.FORMAT_L8)
	for y in s:
		for x in s:
			var px := c.x - s / 2 + x
			var py := c.y - s / 2 + y
			var val := 0
			if px >= r.position.x and py >= r.position.y and px < r.end.x and py < r.end.y and mask[py * w + px] == 1:
				val = 255
			img.set_pixel(x, y, Color8(val, val, val))
	img.resize(T, T, Image.INTERPOLATE_BILINEAR)
	return img


static func _classify(mask: PackedByteArray, w: int, r: Rect2i) -> Dictionary:
	var m := _crop_mask(mask, w, r)
	var res := []
	for k in _templates:
		var t: Image = _templates[k]
		var s := 0.0
		for y in T:
			for x in T:
				s += absf(m.get_pixel(x, y).r - t.get_pixel(x, y).r)
		res.append([1.0 - s / (T * T), k])
	var scores := {}
	for e in res:
		scores[e[1]] = e[0]
	res.sort()
	res.reverse()
	return {"dir": res[0][1], "conf": res[0][0] - res[1][0], "scores": scores}


static func _components(mask: PackedByteArray, w: int, h: int) -> Array:
	var seen := PackedByteArray()
	seen.resize(w * h)
	var out := []
	for i in w * h:
		if mask[i] == 0 or seen[i] == 1:
			continue
		var st := PackedInt32Array([i])
		seen[i] = 1
		var n := 0
		var sx := 0.0
		var sy := 0.0
		var x0 := w
		var y0 := h
		var x1 := 0
		var y1 := 0
		while st.size() > 0:
			var j := st[st.size() - 1]
			st.remove_at(st.size() - 1)
			var x := j % w
			var y := j / w
			n += 1
			sx += x + 0.5
			sy += y + 0.5
			x0 = mini(x0, x)
			y0 = mini(y0, y)
			x1 = maxi(x1, x)
			y1 = maxi(y1, y)
			if x > 0 and mask[j - 1] == 1 and seen[j - 1] == 0:
				seen[j - 1] = 1
				st.append(j - 1)
			if x < w - 1 and mask[j + 1] == 1 and seen[j + 1] == 0:
				seen[j + 1] = 1
				st.append(j + 1)
			if y > 0 and mask[j - w] == 1 and seen[j - w] == 0:
				seen[j - w] = 1
				st.append(j - w)
			if y < h - 1 and mask[j + w] == 1 and seen[j + w] == 0:
				seen[j + w] = 1
				st.append(j + w)
		out.append({"n": n, "centroid": Vector2(sx / n, sy / n), "rect": Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)})
	out.sort_custom(func(a, b): return a.n > b.n)
	return out


## Sablon uretimi (bir kez, tools/make_arrow_template.gd): tek YUKARI bloğunun fotografindaki ok.
static func build_template(photo: Image) -> Image:
	var im := photo.duplicate() as Image
	im.convert(Image.FORMAT_RGB8)
	var w := im.get_width()
	var h := im.get_height()
	var blue := PackedByteArray()
	blue.resize(w * h)
	var vals: Array[float] = []
	for y in h:
		for x in w:
			var c := im.get_pixel(x, y)
			if is_blue(c):
				blue[y * w + x] = 1
				vals.append(c.v)
	vals.sort()
	var thr: float = vals[vals.size() / 2] * 0.62
	var bb: Rect2i = _components(blue, w, h)[0].rect
	var dark := PackedByteArray()
	dark.resize(w * h)
	for y in range(bb.position.y, bb.end.y):
		for x in range(bb.position.x, bb.end.x):
			dark[y * w + x] = 1 if im.get_pixel(x, y).v < thr else 0
	return _crop_mask(dark, w, _components(dark, w, h)[0].rect)
