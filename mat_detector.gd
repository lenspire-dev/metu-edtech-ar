class_name MatDetector
extends RefCounted
## Gozluk icinde, kamera karesinden matin yerini bulur (PC gerekmez).
## 1) Kareyi kucult, parlakliga cevir. 2) Otsu esigiyle parlak (beyaz mat) pikselleri ayir,
##    izgara cizgilerini kapat (morfolojik kapama). 3) BUTUN parlak bolgeler aday: kadraj kenarina
##    degenler, dortgene benzemeyenler ve yere izdusumu 1 m kareye uymayanlar elenir (afis, duvar, masa).
## 4) Koseleri kafa pozundan yere izdusur. Kameranin goris acisi (odak) ve egimi bilinmedigi icin,
##    izdusumun "MAT_SIZE x MAT_SIZE kare" olmasini en iyi saglayan odak + egim aranir (oz-kalibrasyon).
## 5) Sonuc: Board transform'u (orijin = uzak-sol kose, +Z kullaniciya dogru).

const WORK_WIDTH := 640

## img: kamera karesi (gri ya da renkli). head: karenin alindigi andaki kafa (kamera) pozu.
## floor_y: matin bulundugu duzlemin yuksekligi. hint: onceki basarili {hfov, pitch} (aramayi daraltir).
## cam_offset: kameranin kafaya gore yeri (kafa yerel ekseninde, m). Bilinmiyorsa sifir.
## floor_candidates: bos degilse mat yuksekligi bu degerler arasindan en tutarli olani secilir.
static func detect(img: Image, head: Transform3D, floor_y := 0.0, mat_size := 1.0, hint := {}, cam_offset := Vector3.ZERO, floor_candidates: Array = []) -> Dictionary:
	var res := {"ok": false, "reason": ""}
	if img == null or img.is_empty():
		res.reason = "görüntü yok"
		return res
	var work := img.duplicate() as Image
	if work.is_compressed():
		work.decompress()
	var scale := float(WORK_WIDTH) / work.get_width()
	var W := WORK_WIDTH
	var H := maxi(8, int(work.get_height() * scale))
	work.resize(W, H, Image.INTERPOLATE_BILINEAR)  # once kucult (gozlukte hiz icin)
	if work.get_format() == Image.FORMAT_R8 or work.get_format() == Image.FORMAT_RF or work.get_format() == Image.FORMAT_RH:
		# kameranin Y (parlaklik) duzlemi: tek kanal -> gri
		var g := Image.create(W, H, false, Image.FORMAT_L8)
		for y in H:
			for x in W:
				var v := work.get_pixel(x, y).r
				g.set_pixel(x, y, Color(v, v, v))
		work = g
	work.convert(Image.FORMAT_RGB8)

	# parlaklik + histogram
	var lum := PackedByteArray()
	lum.resize(W * H)
	var hist := PackedInt32Array()
	hist.resize(256)
	for y in H:
		for x in W:
			var c := work.get_pixel(x, y)
			var l := int(clampf(0.299 * c.r + 0.587 * c.g + 0.114 * c.b, 0.0, 1.0) * 255.0)
			lum[y * W + x] = l
			hist[l] += 1
	var otsu := _otsu(hist, W * H)
	res["threshold"] = otsu
	res["image_size"] = Vector2i(W, H)
	# birden fazla esik: Otsu cogu zaman gri duvar/zemini de "parlak" sayar ve mat onlarla birlesir.
	# Mat sahnedeki en parlak yuzeylerden biri oldugu icin daha yuksek esikler de denenir.
	var thresholds := [otsu]
	for k in [0.25, 0.45, 0.6]:
		thresholds.append(int(otsu + (255 - otsu) * k))
	var cam_head := Transform3D(head.basis, head * cam_offset)
	var floors: Array = floor_candidates if not floor_candidates.is_empty() else [floor_y]
	var n_edge := 0
	var n_shape := 0
	var best := {}
	var mask := PackedByteArray()
	mask.resize(W * H)
	for thr in thresholds:
		for i in W * H:
			mask[i] = 1 if lum[i] > thr else 0
		var closed := _close(mask, W, H, 2)
		var comps := _components(closed, W, H, int(W * H * 0.003))
		for comp in comps.slice(0, 6):
			var bb: Rect2i = comp.bbox
			if bb.position.x <= 1 or bb.position.y <= 1 or bb.end.x >= W - 1 or bb.end.y >= H - 1:
				n_edge += 1
				continue
			var quad := _quad_corners(comp.edge_pts)
			if quad.size() != 4:
				n_shape += 1
				continue
			quad = _refine_corners(quad, comp.edge_pts)
			var fill := float(comp.n) / maxf(1.0, _poly_area(quad))
			if fill < 0.7 or fill > 1.3:
				n_shape += 1
				continue
			for fy in floors:
				var fit := _fit_camera(quad, W, H, cam_head, fy, mat_size, hint)
				if fit.is_empty():
					continue
				if best.is_empty() or fit.err < best.err:
					best = fit
					best["quad"] = quad
					best["floor_y"] = fy
					best["fill"] = fill
					best["used_threshold"] = thr
	# yukseklik ince arama: en iyi adayin cevresinde yarim santim adimlarla (mat zemine yapissin)
	if not best.is_empty() and floors.size() > 1:
		var fine_hint := {"hfov": best.hfov, "pitch": best.pitch}
		var center: float = best.floor_y
		var q: Array = best.quad
		var fy := center - 0.04
		while fy <= center + 0.0401:
			var fit := _fit_camera(q, W, H, cam_head, fy, mat_size, fine_hint)
			if not fit.is_empty() and fit.err < best.err:
				var keep := {"quad": q, "fill": best.fill, "used_threshold": best.get("used_threshold")}
				best = fit
				best.merge(keep, true)
				best["floor_y"] = fy
			fy += 0.005
	if best.is_empty():
		res.reason = "mat bulunamadı (kenara değen %d, şekli uymayan %d aday)" % [n_edge, n_shape]
		return res
	res.merge(best, true)
	if best.err > 0.03:
		res.reason = "mat şekli tutarsız (hata %.3f)" % best.err
		return res
	var fit: Dictionary = best
	res["transform"] = _board_transform(fit.world, head.origin, mat_size)
	res.ok = true
	return res


# --- adimlar ---------------------------------------------------------------

static func _otsu(hist: PackedInt32Array, total: int) -> int:
	var sum := 0.0
	for i in 256:
		sum += i * hist[i]
	var sum_b := 0.0
	var w_b := 0.0
	var best := 0.0
	var thr := 128
	for t in 256:
		w_b += hist[t]
		if w_b == 0:
			continue
		var w_f := total - w_b
		if w_f == 0:
			break
		sum_b += t * hist[t]
		var m_b := sum_b / w_b
		var m_f := (sum - sum_b) / w_f
		var between := w_b * w_f * (m_b - m_f) * (m_b - m_f)
		if between > best:
			best = between
			thr = t
	return thr


static func _dilate(mask: PackedByteArray, W: int, H: int) -> PackedByteArray:
	var out := mask.duplicate()
	for y in range(1, H - 1):
		for x in range(1, W - 1):
			var i := y * W + x
			if mask[i] == 0 and (mask[i - 1] or mask[i + 1] or mask[i - W] or mask[i + W]):
				out[i] = 1
	return out


## Morfolojik kapama: r kez genislet, r kez daralt (ince karanlik cizgileri doldurur, sinir korunur).
static func _close(mask: PackedByteArray, W: int, H: int, r: int) -> PackedByteArray:
	var m := mask
	for i in r:
		m = _dilate(m, W, H)
	for i in r:
		m = _erode(m, W, H)
	return m


static func _erode(mask: PackedByteArray, W: int, H: int) -> PackedByteArray:
	var out := mask.duplicate()
	for y in range(1, H - 1):
		for x in range(1, W - 1):
			var i := y * W + x
			if mask[i] == 1 and not (mask[i - 1] and mask[i + 1] and mask[i - W] and mask[i + W]):
				out[i] = 0
	return out


## 4-komsulu bilesenler (min_n pikselden buyukler), buyukten kucuge. Her biri:
## {n, bbox, edge_pts}; sinir noktalari = her satirin en sol/sag ve her sutunun en ust/alt pikseli.
static func _components(mask: PackedByteArray, W: int, H: int, min_n: int) -> Array:
	var label := PackedInt32Array()
	label.resize(W * H)
	var out := []
	var next := 1
	for start in W * H:
		if mask[start] == 0 or label[start] != 0:
			continue
		var stack := PackedInt32Array([start])
		label[start] = next
		var n := 0
		var row_min := {}
		var row_max := {}
		var col_min := {}
		var col_max := {}
		while stack.size() > 0:
			var j := stack[stack.size() - 1]
			stack.remove_at(stack.size() - 1)
			n += 1
			var x := j % W
			var y := j / W
			if not row_min.has(y) or x < row_min[y]:
				row_min[y] = x
			if not row_max.has(y) or x > row_max[y]:
				row_max[y] = x
			if not col_min.has(x) or y < col_min[x]:
				col_min[x] = y
			if not col_max.has(x) or y > col_max[x]:
				col_max[x] = y
			if x > 0 and mask[j - 1] == 1 and label[j - 1] == 0:
				label[j - 1] = next
				stack.append(j - 1)
			if x < W - 1 and mask[j + 1] == 1 and label[j + 1] == 0:
				label[j + 1] = next
				stack.append(j + 1)
			if y > 0 and mask[j - W] == 1 and label[j - W] == 0:
				label[j - W] = next
				stack.append(j - W)
			if y < H - 1 and mask[j + W] == 1 and label[j + W] == 0:
				label[j + W] = next
				stack.append(j + W)
		if n >= min_n:
			var pts := []
			for yy in row_min:
				pts.append(Vector2(row_min[yy], yy))
				pts.append(Vector2(row_max[yy], yy))
			for xx in col_min:
				pts.append(Vector2(xx, col_min[xx]))
				pts.append(Vector2(xx, col_max[xx]))
			var rows: Array = row_min.keys()
			var cols: Array = col_min.keys()
			var bbox := Rect2i(cols.min(), rows.min(), cols.max() - cols.min() + 1, rows.max() - rows.min() + 1)
			out.append({"n": n, "bbox": bbox, "edge_pts": pts})
		next += 1
	out.sort_custom(func(a, b): return a.n > b.n)
	return out


## Disbukey dortgenin 4 kosesi: sinir noktalarinin disbukey zarfi; en keskin donen zarf koseleri
## arasindan en buyuk alanli dortgen (perspektifte genis yamuklarda da dogru). Cevre sirasiyla.
static func _quad_corners(pts: Array) -> Array:
	if pts.size() < 8:
		return []
	var hull := _convex_hull(pts)
	var n := hull.size()
	if n < 4:
		return []
	# her zarf kosesinde donus acisi (merdiven etkisine karsi birkac kose ilerideki komsularla)
	var k := maxi(1, mini(4, n / 8))
	var turns := []
	for i in n:
		var a: Vector2 = hull[(i - k + n) % n]
		var v: Vector2 = hull[i]
		var c: Vector2 = hull[(i + k) % n]
		var d1 := (v - a).normalized()
		var d2 := (c - v).normalized()
		turns.append([absf(d1.angle_to(d2)), i])
	turns.sort_custom(func(x, y): return x[0] > y[0])
	var cand := []
	for t in turns.slice(0, mini(12, n)):
		cand.append(t[1])
	cand.sort()
	var best_area := 0.0
	var best := []
	var m := cand.size()
	for i in m:
		for j in range(i + 1, m):
			for l in range(j + 1, m):
				for q in range(l + 1, m):
					var quad := [hull[cand[i]], hull[cand[j]], hull[cand[l]], hull[cand[q]]]
					var ar := _poly_area(quad)
					if ar > best_area:
						best_area = ar
						best = quad
	if best.is_empty() or best_area < 50.0:
		return []
	return best


static func _poly_area(p: Array) -> float:
	var s := 0.0
	for i in p.size():
		var u: Vector2 = p[i]
		var w: Vector2 = p[(i + 1) % p.size()]
		s += u.x * w.y - w.x * u.y
	return absf(s) * 0.5


## Monotone zincir disbukey zarf.
static func _convex_hull(pts: Array) -> Array:
	var ps := pts.duplicate()
	ps.sort_custom(func(a, b): return a.x < b.x or (a.x == b.x and a.y < b.y))
	var lower := []
	for p in ps:
		while lower.size() >= 2 and _cross(lower[-2], lower[-1], p) <= 0:
			lower.pop_back()
		lower.append(p)
	var upper := []
	for i in range(ps.size() - 1, -1, -1):
		var p = ps[i]
		while upper.size() >= 2 and _cross(upper[-2], upper[-1], p) <= 0:
			upper.pop_back()
		upper.append(p)
	lower.pop_back()
	upper.pop_back()
	return lower + upper


static func _cross(o: Vector2, a: Vector2, b: Vector2) -> float:
	return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)


## Kaba koselerden kenarlara dogru uydurup (en kucuk kareler) kenar kesisimlerinden hassas koseler.
## Kose yakinindaki noktalar (kenarin %15'i) disarida birakilir. Genisletme payi (0.5 px) iceri cekilir.
static func _refine_corners(quad: Array, pts: Array) -> Array:
	var lines := []
	for i in 4:
		var a: Vector2 = quad[i]
		var b: Vector2 = quad[(i + 1) % 4]
		var d := b - a
		var L := d.length()
		if L < 4.0:
			return quad
		var u := d / L
		var nrm := Vector2(-u.y, u.x)
		var sel := []
		for p in pts:
			var v: Vector2 = p - a
			var along := v.dot(u)
			if along < L * 0.15 or along > L * 0.85:
				continue
			if absf(v.dot(nrm)) > maxf(3.0, L * 0.04):
				continue
			sel.append(p)
		if sel.size() < 4:
			return quad
		# PCA dogru uydurma
		var c := Vector2.ZERO
		for p in sel:
			c += p
		c /= sel.size()
		var sxx := 0.0
		var sxy := 0.0
		var syy := 0.0
		for p in sel:
			var q: Vector2 = p - c
			sxx += q.x * q.x
			sxy += q.x * q.y
			syy += q.y * q.y
		var ang := 0.5 * atan2(2.0 * sxy, sxx - syy)
		var dir := Vector2(cos(ang), sin(ang))
		lines.append([c, dir])
	var out := []
	for i in 4:
		var l1: Array = lines[(i + 3) % 4]  # kose i: onceki kenar ile sonraki kenarin kesisimi
		var l2: Array = lines[i]
		var p := _intersect(l1[0], l1[1], l2[0], l2[1])
		if p == Vector2.INF or p.distance_to(quad[i]) > 8.0:
			return quad
		out.append(p)
	return out


static func _intersect(p1: Vector2, d1: Vector2, p2: Vector2, d2: Vector2) -> Vector2:
	var den := d1.x * d2.y - d1.y * d2.x
	if absf(den) < 1e-6:
		return Vector2.INF
	var t := ((p2.x - p1.x) * d2.y - (p2.y - p1.y) * d2.x) / den
	return p1 + d1 * t


## Piksel -> yerdeki nokta (kamera = kafa pozu * egim). Bulunamazsa Vector3.INF.
static func _ground_point(px: Vector2, W: int, H: int, f: float, cam: Basis, origin: Vector3, floor_y: float) -> Vector3:
	var d := cam * Vector3((px.x - W / 2.0) / f, -(px.y - H / 2.0) / f, -1.0)
	if d.y > -1e-4:
		return Vector3.INF
	var t := (floor_y - origin.y) / d.y
	if t <= 0:
		return Vector3.INF
	return origin + d * t


static func _square_error(world: Array, mat_size: float) -> float:
	var e := 0.0
	for i in 4:
		var l: float = world[i].distance_to(world[(i + 1) % 4])
		e += (l - mat_size) * (l - mat_size)
	var d1: float = world[0].distance_to(world[2])
	var d2: float = world[1].distance_to(world[3])
	var dg := mat_size * sqrt(2.0)
	e += (d1 - dg) * (d1 - dg) + (d2 - dg) * (d2 - dg)
	return e / 6.0


## Yatay gorus acisi (hfov) ve kameranin kafaya gore egimi (pitch) icin kaba izgara + ince arama.
static func _fit_camera(quad: Array, W: int, H: int, head: Transform3D, floor_y: float, mat_size: float, hint: Dictionary) -> Dictionary:
	var best := {}
	var best_e := INF
	var hf_lo := 50.0
	var hf_hi := 130.0
	var pt_lo := -35.0
	var pt_hi := 15.0
	if hint.has("hfov"):
		hf_lo = hint.hfov - 8.0
		hf_hi = hint.hfov + 8.0
		pt_lo = hint.pitch - 8.0
		pt_hi = hint.pitch + 8.0
	var steps := [[2.0, 1.0], [0.25, 0.125]]
	for stage in steps:
		var hstep: float = stage[0]
		var pstep: float = stage[1]
		var hf := hf_lo
		while hf <= hf_hi:
			var f := (W / 2.0) / tan(deg_to_rad(hf) / 2.0)
			var pt := pt_lo
			while pt <= pt_hi:
				var cam := head.basis * Basis(Vector3.RIGHT, deg_to_rad(pt))
				var world := []
				var okp := true
				for q in quad:
					var g := _ground_point(q, W, H, f, cam, head.origin, floor_y)
					if g == Vector3.INF:
						okp = false
						break
					world.append(g)
				if okp:
					var e := _square_error(world, mat_size)
					if e < best_e:
						best_e = e
						best = {"hfov": hf, "pitch": pt, "world": world, "err": sqrt(e)}
				pt += pstep
			hf += hstep
		if best.is_empty():
			return {}
		hf_lo = best.hfov - hstep
		hf_hi = best.hfov + hstep
		pt_lo = best.pitch - pstep
		pt_hi = best.pitch + pstep
	return best


## 4 yer noktasindan Board transform'u: en uygun kare, kullaniciya en yakin kenar = on kenar (row 6).
static func _board_transform(world: Array, head_pos: Vector3, mat_size: float) -> Transform3D:
	var c := Vector3.ZERO
	for p in world:
		c += p
	c /= 4.0
	# kenar yonlerinin ortalamasi (90 derece katlarina indirgenerek)
	var acc := Vector2.ZERO
	for i in 4:
		var e: Vector3 = world[(i + 1) % 4] - world[i]
		var a := atan2(e.z, e.x) * 4.0
		acc += Vector2(cos(a), sin(a))
	var ang := atan2(acc.y, acc.x) / 4.0
	var x := Vector3(cos(ang), 0, sin(ang))
	var z := x.cross(Vector3.UP)
	# +Z kullaniciya baksin; dort secenekten kafaya en uygun olani
	var to_head := head_pos - c
	to_head.y = 0
	var best_x := x
	var best_d := -INF
	for k in 4:
		var xr := x.rotated(Vector3.UP, k * PI / 2.0)
		var zr := xr.cross(Vector3.UP)
		var d := zr.dot(to_head)
		if d > best_d:
			best_d = d
			best_x = xr
	x = best_x
	z = x.cross(Vector3.UP)
	var corner := c - x * (mat_size / 2.0) - z * (mat_size / 2.0)
	corner.y = c.y
	return Transform3D(Basis(x, Vector3.UP, z), corner)
