class_name ViewReader
extends RefCounted
## Bakilan yerdeki komut bloklarini okur: elde tutulan tahtanin (MDF + bambu cubuklar) ustune dizilmis
## mavi bloklar. Kamera karesi dogrudan kullanilir:
##   1) kareyi kucuk olcekte tara: mavi bolgeler + tahta rengi (MDF / bambu / el),
##   2) sadece ETRAFI TAHTA olan mavi bolgeler blok sayilir (mat, zemin yansimalari, ekran, giysi elenir),
##   3) bloklar zincir halinde: zincirin egimi bulunur, bolge tam cozunurlukte ve DUZELTILMIS (zincir yatay)
##      olarak renkli goruntuye cevrilir,
##   4) BlockReader ile okunur (seritler yukaridan asagi, her serit soldan saga). Bloklarin cogu ters (180)
##      gorunuyorsa tahta ters tutulmustur: sira ters cevrilir.
## Kural: bloğun YAZISI (kimligi) sayilir.

const COARSE_W := 320
const MAX_CROP_W := 900         # okuma bolgesi bundan genisse kucultulur (hiz)
const BLOCK_PX := 64.0          # okuma goruntusunde blok boyu ust siniri (sablonlar 24-32 px)
const RING_WOOD_MIN := 0.42     # mavi bolgenin cevresinin en az bu kadari tahta rengi olmali
const MAX_BLUE_FRAC := 0.35     # kare alaninin bundan buyuk mavi bolgesi blok zinciri olamaz (mat, gokyuzu...)
const SIDE_WOOD_MIN := 0.25     # dort yanin (ust, alt, sol, sag) her birinde en az bu kadar tahta
const MIN_FILL := 0.45          # mavi bolge, kendi eksenine hizali kutusunun en az bu kadarini doldurmali


## planes: QuestCamera.grab_planes() -> {"y", "cbcr", "video_range"} ya da {"rgb"}.
## Donus: {dirs, confs, reason, image (okunan, duzeltilmis bolge), region (kaynak piksel), angle (derece)}
## roi: bos degilse sadece bu dikdortgende (kaynak piksel) aranir (OKU cercevesi).
static func read(planes: Dictionary, roi := Rect2()) -> Dictionary:
	var src_y: Image = planes.get("y")
	var src_c: Image = planes.get("cbcr")
	var src_rgb: Image = planes.get("rgb")
	var video: bool = planes.get("video_range", true)
	var ref: Image = src_y if src_y else src_rgb
	if ref == null:
		return {"dirs": [], "confs": [], "reason": "görüntü yok"}
	if src_rgb:
		src_rgb = src_rgb.duplicate()
		src_rgb.convert(Image.FORMAT_RGB8)
	var W := ref.get_width()
	var H := ref.get_height()
	if roi.size.x < 8 or roi.size.y < 8:
		roi = Rect2(0, 0, W, H)
	# 1) kaba tarama (roi icinde)
	var cw := COARSE_W
	var ch := maxi(8, int(roi.size.y * float(cw) / roi.size.x))
	var blue := PackedByteArray()
	blue.resize(cw * ch)
	var wood := PackedByteArray()
	wood.resize(cw * ch)
	for y in ch:
		for x in cw:
			var col := _sample(src_y, src_c, src_rgb, video, roi.position.x + (x + 0.5) * roi.size.x / cw,
				roi.position.y + (y + 0.5) * roi.size.y / ch, W, H)
			if BlockReader.is_blue(col):
				blue[y * cw + x] = 1
			elif is_wood(col):
				wood[y * cw + x] = 1
	var comps := BlockReader._components(blue, cw, ch)
	# 2) etrafi tahta olan mavi bolgeler
	var good := []
	for c in comps:
		if c.n < 4:
			break
		if c.n > cw * ch * MAX_BLUE_FRAC:
			continue
		if ring_wood(c.rect, blue, wood, cw, ch) < RING_WOOD_MIN:
			continue
		var thick := minf(mini(c.rect.size.x, c.rect.size.y), float(c.n) / maxi(c.rect.size.x, c.rect.size.y))
		var side := side_wood_min(c.rect, blue, wood, cw, ch, maxi(2, int(thick * 0.6)))
		if side < 0.0:
			side = ring_wood(c.rect, blue, wood, cw, ch)  # yanlarin cogu goruntu disinda (cok yakin)
		if side < SIDE_WOOD_MIN:
			continue  # bir yani tahta degil: tahtanin/elin yanindaki zemin yansimasi, mat, ekran
		if oriented_fill(blue, cw, c.rect) < MIN_FILL:
			continue  # duzensiz leke (yansima); blok zinciri dolu bir dikdortgen
		c["side"] = side
		c["thick"] = thick
		good.append(c)
	if good.is_empty():
		var why := "görüş alanında mavi blok yok" if comps.is_empty() or comps[0].n < 4 else "tahtanın üstünde blok bulunamadı"
		return {"dirs": [], "confs": [], "reason": why}
	# 3) aday zincirler: en iyi uc tohum (dort yani en cok tahta olan); her biri ayri okunur, en cok ve en
	# emin bloğu veren secilir (blok zincirinin yanindaki mat parcasi gibi adaylar boylece elenir)
	good.sort_custom(func(a, b): return a.side > b.side)
	var best := {}
	for seed in good.slice(0, 3):
		var r := _read_cluster(seed, good, blue, cw, ch, W, H, src_y, src_c, src_rgb, video, roi)
		if best.is_empty() or score(r) > score(best):
			best = r
	return best


static func _total(a: Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t


## Okuma kalitesi: once blok sayisi, sonra ortalama guven.
static func score(r: Dictionary) -> float:
	var n: int = r.get("dirs", []).size()
	var c := 0.0
	for v in r.get("confs", []):
		c += v
	return n * 10.0 + (c / maxf(1.0, n))


## Tohum bloğa yakin ve ayni kalinliktaki diger mavi bolgelerle zinciri kur, egimini duzelt, oku.
static func _read_cluster(seed: Dictionary, good: Array, blue: PackedByteArray, cw: int, ch: int, W: int, H: int,
		src_y: Image, src_c: Image, src_rgb: Image, video: bool, roi: Rect2) -> Dictionary:
	var box := Rect2(seed.rect)
	var th: float = seed.thick
	var grew := true
	while grew:
		grew = false
		for c in good:
			var r := Rect2(c.rect)
			if box.encloses(r) or c.thick < th * 0.6 or c.thick > th * 1.6:
				continue
			if r.grow(maxf(th, c.thick) * 0.8).intersects(box):
				box = box.merge(r)
				grew = true
	# 3) zincirin egimi (secilen bolgedeki mavi piksellerin ana ekseni)
	var angle := chain_angle(blue, cw, Rect2i(box.position, box.size))
	var sx := roi.size.x / cw
	var sy := roi.size.y / ch
	var o := roi.position
	var center := o + Vector2((box.position.x + box.size.x / 2.0) * sx, (box.position.y + box.size.y / 2.0) * sy)
	# duzeltilmis cerceve: zincir boyunca uzunluk L, dik yonde kalinlik T (kaynak piksel)
	var ax := Vector2(cos(angle), sin(angle))
	var pe := Vector2(-ax.y, ax.x)
	var L := 0.0
	var T := 0.0
	for k in 4:
		var corner := Vector2(box.position.x + (box.size.x if k & 1 else 0.0), box.position.y + (box.size.y if k & 2 else 0.0))
		var d := o + Vector2(corner.x * sx, corner.y * sy) - center
		L = maxf(L, absf(d.dot(ax)))
		T = maxf(T, absf(d.dot(pe)))
	if absf(angle) > 0.05:  # egik kutunun icindeki zincir aslinda daha ince: kalinligi mavi piksellerden olc
		T = minf(T, chain_half_width(blue, cw, ch, box, angle, sx, sy, center - o))
	var margin := maxf(T * 0.5, 8.0)
	L += margin
	T += margin
	var scale := minf(1.0, MAX_CROP_W / (2.0 * L))
	scale = minf(scale, BLOCK_PX / maxf(1.0, 2.0 * (T - margin)))  # blok ~BLOCK_PX pikselden buyuk olmasin (hiz)
	var ow := maxi(4, int(2.0 * L * scale))
	var oh := maxi(4, int(2.0 * T * scale))
	var img := Image.create(ow, oh, false, Image.FORMAT_RGB8)
	for y in oh:
		for x in ow:
			var p := center + ax * ((x + 0.5) / scale - L) + pe * ((y + 0.5) / scale - T)
			img.set_pixel(x, y, _sample(src_y, src_c, src_rgb, video, p.x, p.y, W, H))
	# 4) oku. Tahta yatay tutuluyorsa (zincir yatay) bloklar duz kabul edilir. Zincir dikeyse ya da bloklarin
	# cogu ters gorunuyorsa ters (180) okuma da denenir; bloklar ona daha iyi uyuyorsa o alinir.
	var r := BlockReader.read(img)
	r["flipped"] = false
	var turns: Array = r.get("turns", [])
	var flips := turns.count(2)
	if absf(angle) > deg_to_rad(50.0) or (turns.size() > 0 and flips * 2 > turns.size()):
		var img2 := img.duplicate() as Image
		img2.rotate_180()
		var r2 := BlockReader.read(img2)
		if r2.dirs.size() >= r.dirs.size() and _total(r2.get("fits", [])) > _total(r.get("fits", [])):
			r = r2
			img = img2
			r["flipped"] = true
	r["image"] = img
	r["region"] = Rect2(o.x + box.position.x * sx, o.y + box.position.y * sy, box.size.x * sx, box.size.y * sy)
	r["angle"] = rad_to_deg(angle)
	return r


## Tahta rengi: MDF (acik kahve), bambu cubuklar (sari-turuncu), tutan el (ten). Gri beton/beyaz/siyah degil.
static func is_wood(c: Color) -> bool:
	return c.h > 0.015 and c.h < 0.17 and c.s > 0.2 and c.v > 0.25


## Mavi bolgenin cevresindeki (kutunun disinda, bloğun kisa kenari kadar genis halka) mavi olmayan
## piksellerin tahta rengi orani.
static func ring_wood(rect: Rect2i, blue: PackedByteArray, wood: PackedByteArray, w: int, h: int) -> float:
	var g := maxi(2, int(mini(rect.size.x, rect.size.y) * 0.6))
	var outer := rect.grow(g)
	var n := 0
	var wd := 0
	for y in range(maxi(0, outer.position.y), mini(h, outer.end.y)):
		for x in range(maxi(0, outer.position.x), mini(w, outer.end.x)):
			if rect.has_point(Vector2i(x, y)):
				continue
			var j := y * w + x
			if blue[j] == 1:
				continue
			n += 1
			wd += wood[j]
	return float(wd) / maxi(1, n)


## Kutunun karsilikli yanlarindaki (ust+alt ya da sol+sag; g kalinliginda bantlar) tahta orani: iki
## ciftten iyisinin dusuk olani. Goruntu icinde tam bir cift yoksa -1.
static func side_wood_min(rect: Rect2i, blue: PackedByteArray, wood: PackedByteArray, w: int, h: int, g: int) -> float:
	var sides := [
		Rect2i(rect.position.x, rect.position.y - g, rect.size.x, g),
		Rect2i(rect.position.x, rect.end.y, rect.size.x, g),
		Rect2i(rect.position.x - g, rect.position.y, g, rect.size.y),
		Rect2i(rect.end.x, rect.position.y, g, rect.size.y),
	]
	var f := []
	for sr in sides:
		var n := 0
		var wd := 0
		var inside := 0
		for y in range(sr.position.y, sr.end.y):
			for x in range(sr.position.x, sr.end.x):
				if x < 0 or y < 0 or x >= w or y >= h:
					continue
				inside += 1
				var j := y * w + x
				if blue[j] == 1:
					continue
				n += 1
				wd += wood[j]
		if inside < sr.size.x * sr.size.y / 2:
			f.append(-1.0)  # yan goruntunun disinda
		else:
			f.append(float(wd) / n if n > 0 else 1.0)
	# karsilikli iki yan (ust+alt ya da sol+sag) tahta olmali: zincir seridin icinde, uclari tahtanin
	# kenarina / ele kadar gidebilir. Tahtanin yanindaki leke ise sadece bir yaninda tahta gorur.
	var best := -1.0
	for pair in [[0, 1], [2, 3]]:
		var a: float = f[pair[0]]
		var b: float = f[pair[1]]
		if a < 0.0 or b < 0.0:
			continue
		best = maxf(best, minf(a, b))
	return best


## Kutudaki mavi piksellerin kendi ana eksenine hizali kutuyu doldurma orani (egik zincir de ~0.8).
static func oriented_fill(mask: PackedByteArray, w: int, r: Rect2i) -> float:
	var pts: Array[Vector2] = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if mask[y * w + x] == 1:
				pts.append(Vector2(x, y))
	if pts.size() < 6:
		return 0.0
	var m := Vector2.ZERO
	for p in pts:
		m += p
	m /= pts.size()
	var sxx := 0.0
	var syy := 0.0
	var sxy := 0.0
	for p in pts:
		var d := p - m
		sxx += d.x * d.x
		syy += d.y * d.y
		sxy += d.x * d.y
	var a := 0.5 * atan2(2.0 * sxy, sxx - syy)
	var ax := Vector2(cos(a), sin(a))
	var pe := Vector2(-ax.y, ax.x)
	var u0 := 1e9
	var u1 := -1e9
	var v0 := 1e9
	var v1 := -1e9
	for p in pts:
		var d := p - m
		u0 = minf(u0, d.dot(ax))
		u1 = maxf(u1, d.dot(ax))
		v0 = minf(v0, d.dot(pe))
		v1 = maxf(v1, d.dot(pe))
	return pts.size() / maxf(1.0, (u1 - u0 + 1.0) * (v1 - v0 + 1.0))


## Kutudaki mavi piksellerin ana ekseni (radyan, -pi/2..pi/2). Kisa zincirde (neredeyse kare) 0.
static func chain_angle(mask: PackedByteArray, w: int, r: Rect2i) -> float:
	var n := 0.0
	var mx := 0.0
	var my := 0.0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if mask[y * w + x] == 1:
				n += 1
				mx += x
				my += y
	if n < 6:
		return 0.0
	mx /= n
	my /= n
	var sxx := 0.0
	var syy := 0.0
	var sxy := 0.0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if mask[y * w + x] == 1:
				sxx += (x - mx) * (x - mx)
				syy += (y - my) * (y - my)
				sxy += (x - mx) * (y - my)
	var tr := sxx + syy
	var det := sxx * syy - sxy * sxy
	var disc := sqrt(maxf(0.0, tr * tr / 4.0 - det))
	var l1 := tr / 2.0 + disc
	var l2 := tr / 2.0 - disc
	if l1 < 2.2 * maxf(l2, 1e-6):  # tek blok: egim belirsiz, oldugu gibi oku
		return 0.0
	var a := 0.5 * atan2(2.0 * sxy, sxx - syy)
	return a


## Egik zincirin dik yondeki yari kalinligi (kaynak piksel): mavi piksellerin eksene uzakliklarinin
## %95'lik dilimi.
static func chain_half_width(mask: PackedByteArray, w: int, h: int, box: Rect2, angle: float, sx: float, sy: float, center: Vector2) -> float:
	var pe := Vector2(-sin(angle), cos(angle))
	var ds: Array[float] = []
	for y in range(int(box.position.y), mini(h, int(box.end.y))):
		for x in range(int(box.position.x), mini(w, int(box.end.x))):
			if mask[y * w + x] == 1:
				ds.append(absf((Vector2((x + 0.5) * sx, (y + 0.5) * sy) - center).dot(pe)))
	if ds.is_empty():
		return 1e9
	ds.sort()
	return ds[int(ds.size() * 0.95)] + 0.5 * maxf(sx, sy)


static func _sample(src_y: Image, src_c: Image, src_rgb: Image, video: bool, u: float, v: float, W: int, H: int) -> Color:
	var xi := clampi(int(u), 0, W - 1)
	var yi := clampi(int(v), 0, H - 1)
	if src_y:
		var yv := src_y.get_pixel(xi, yi).r
		var cb := 0.5
		var cr := 0.5
		if src_c:
			var cc := src_c.get_pixel(clampi(xi * src_c.get_width() / W, 0, src_c.get_width() - 1),
				clampi(yi * src_c.get_height() / H, 0, src_c.get_height() - 1))
			cb = cc.r
			cr = cc.g
		return ycbcr_to_rgb(yv, cb, cr, video)
	return src_rgb.get_pixel(xi, yi)


## BT.709 YCbCr -> RGB (Godot'nun Android kamera ornegindeki donusum).
static func ycbcr_to_rgb(y: float, cb: float, cr: float, video: bool) -> Color:
	if video:
		y = (y - 16.0 / 255.0) * (255.0 / 219.0)
		cb = (cb - 16.0 / 255.0) * (255.0 / 224.0) - 0.5
		cr = (cr - 16.0 / 255.0) * (255.0 / 224.0) - 0.5
	else:
		cb -= 0.5
		cr -= 0.5
	return Color(clampf(y + 1.57481 * cr, 0, 1), clampf(y - 0.18732 * cb - 0.46813 * cr, 0, 1), clampf(y + 1.8556 * cb, 0, 1))
