class_name QrDecoder
extends RefCounted
## QR kod okuyucu (gozluk icinde, harici kutuphane yok). Surum 1-10, her hata duzeltme seviyesi.
## 1) yerel esikle siyah-beyaz, 2) uc konum deseni (1:1:3:1:1), 3) boyut tahmini + hizalama deseni ile
## perspektif, 4) modul izgarasi, 5) bicim bilgisi (seviye + maske), 6) kod sozcukleri, 7) Reed-Solomon
## hata duzeltme (ortadaki logo modulleri kapatsa da okunur), 8) veri (bayt / alfasayisal / sayisal).
## Kullanim: QrDecoder.decode(img) -> {ok, text, version, reason}

const MAX_SIDE := 760

# surum -> [hizalama merkezleri]
const ALIGN := {2: [6, 18], 3: [6, 22], 4: [6, 26], 5: [6, 30], 6: [6, 34], 7: [6, 22, 38], 8: [6, 24, 42],
	9: [6, 26, 46], 10: [6, 28, 50]}
# surum -> seviye -> [blok basina EC, [[blok sayisi, blok basina veri], ...]]
const BLOCKS := {
	1: {"L": [7, [[1, 19]]], "M": [10, [[1, 16]]], "Q": [13, [[1, 13]]], "H": [17, [[1, 9]]]},
	2: {"L": [10, [[1, 34]]], "M": [16, [[1, 28]]], "Q": [22, [[1, 22]]], "H": [28, [[1, 16]]]},
	3: {"L": [15, [[1, 55]]], "M": [26, [[1, 44]]], "Q": [18, [[2, 17]]], "H": [22, [[2, 13]]]},
	4: {"L": [20, [[1, 80]]], "M": [18, [[2, 32]]], "Q": [26, [[2, 24]]], "H": [16, [[4, 9]]]},
	5: {"L": [26, [[1, 108]]], "M": [24, [[2, 43]]], "Q": [18, [[2, 15], [2, 16]]], "H": [22, [[2, 11], [2, 12]]]},
	6: {"L": [18, [[2, 68]]], "M": [16, [[4, 27]]], "Q": [24, [[4, 19]]], "H": [28, [[4, 15]]]},
	7: {"L": [20, [[2, 78]]], "M": [18, [[4, 31]]], "Q": [18, [[2, 14], [4, 15]]], "H": [26, [[4, 13], [1, 14]]]},
	8: {"L": [24, [[2, 97]]], "M": [22, [[2, 38], [2, 39]]], "Q": [22, [[4, 18], [2, 19]]], "H": [26, [[4, 14], [2, 15]]]},
	9: {"L": [30, [[2, 116]]], "M": [22, [[3, 36], [2, 37]]], "Q": [20, [[4, 16], [4, 17]]], "H": [24, [[4, 12], [4, 13]]]},
	10: {"L": [18, [[2, 68], [2, 69]]], "M": [26, [[4, 43], [1, 44]]], "Q": [24, [[6, 19], [2, 20]]], "H": [28, [[6, 15], [2, 16]]]},
}
const EC_FROM_BITS := ["M", "L", "H", "Q"]
const ALNUM := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:"

static var _exp := PackedInt32Array()
static var _log := PackedInt32Array()


static func decode(src: Image) -> Dictionary:
	if src == null or src.is_empty():
		return {"ok": false, "reason": "görüntü yok"}
	var img := src.duplicate() as Image
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	var s := maxf(img.get_width(), img.get_height())
	if s > MAX_SIDE:
		var k := MAX_SIDE / s
		img.resize(int(img.get_width() * k), int(img.get_height() * k), Image.INTERPOLATE_BILINEAR)
	var w := img.get_width()
	var h := img.get_height()
	var lum := img.get_data()
	var last := "QR bulunamadı"
	for f in [0.88, 0.95, 0.8]:
		var bin := _binarize(lum, w, h, f)
		var r := _decode_bin(bin, w, h)
		if r.ok:
			return r
		last = r.reason
	return {"ok": false, "reason": last}


# --- siyah-beyaz ---------------------------------------------------------------

## Yerel ortalama esik (integral goruntu): piksel, cevresinin ortalamasinin f katindan koyuysa 1.
static func _binarize(lum: PackedByteArray, w: int, h: int, f: float) -> PackedByteArray:
	var W1 := w + 1
	var integ := PackedInt64Array()
	integ.resize(W1 * (h + 1))
	for y in h:
		var row := 0
		for x in w:
			row += lum[y * w + x]
			integ[(y + 1) * W1 + x + 1] = integ[y * W1 + x + 1] + row
	var r := maxi(8, mini(w, h) / 10)
	var out := PackedByteArray()
	out.resize(w * h)
	for y in h:
		var y0 := maxi(0, y - r)
		var y1 := mini(h, y + r + 1)
		for x in w:
			var x0 := maxi(0, x - r)
			var x1 := mini(w, x + r + 1)
			var sum := integ[y1 * W1 + x1] - integ[y0 * W1 + x1] - integ[y1 * W1 + x0] + integ[y0 * W1 + x0]
			var mean := float(sum) / ((x1 - x0) * (y1 - y0))
			out[y * w + x] = 1 if lum[y * w + x] < mean * f else 0
	return out


# --- konum desenleri ------------------------------------------------------------

static func _decode_bin(bin: PackedByteArray, w: int, h: int) -> Dictionary:
	var cands := _find_finders(bin, w, h)
	if cands.size() < 3:
		return {"ok": false, "reason": "QR bulunamadı (konum deseni %d)" % cands.size()}
	var tri := _pick_three(cands)
	if tri.is_empty():
		return {"ok": false, "reason": "QR'ın üç köşesi bulunamadı"}
	var tl: Vector2 = tri[0].p
	var tr: Vector2 = tri[1].p
	var bl: Vector2 = tri[2].p
	var ms: float = (float(tri[0].ms) + tri[1].ms + tri[2].ms) / 3.0
	var dim_est: float = ((tl.distance_to(tr) + tl.distance_to(bl)) / 2.0) / ms + 7.0
	var v0 := clampi(roundi((dim_est - 17.0) / 4.0), 1, 10)
	var last := "QR çözülemedi"
	for dv in [0, 1, -1, 2, -2]:
		var v: int = v0 + dv
		if v < 1 or v > 10:
			continue
		var r := _decode_version(bin, w, h, tl, tr, bl, v, tri[1].ms, tri[2].ms)
		if r.ok:
			return r
		last = r.reason
	return {"ok": false, "reason": last}


static func _find_finders(bin: PackedByteArray, w: int, h: int) -> Array:
	var cands := []
	var step := maxi(1, h / 300)
	for y in range(0, h, step):
		var c := [0, 0, 0, 0, 0]
		var st := 0
		for x in w:
			if bin[y * w + x] == 1:
				if st & 1 == 1:
					st += 1
				c[st] += 1
			else:
				if st & 1 == 0:
					if st == 4:
						if _cross_ok(c):
							_handle_center(bin, w, h, c, y, x, cands)
						c = [c[2], c[3], c[4], 1, 0]
						st = 3
					else:
						st += 1
						c[st] += 1
				else:
					c[st] += 1
		if st == 4 and _cross_ok(c):
			_handle_center(bin, w, h, c, y, w, cands)
	return cands


static func _cross_ok(c: Array) -> bool:
	var total := 0
	for v in c:
		if v == 0:
			return false
		total += v
	if total < 7:
		return false
	var m := total / 7.0
	var mv := m / 1.6
	return absf(m - c[0]) < mv and absf(m - c[1]) < mv and absf(3.0 * m - c[2]) < 3.0 * mv \
		and absf(m - c[3]) < mv and absf(m - c[4]) < mv


static func _center_from_end(c: Array, end: int) -> float:
	return end - c[4] - c[3] - c[2] / 2.0


static func _handle_center(bin: PackedByteArray, w: int, h: int, c: Array, y: int, x_end: int, cands: Array) -> void:
	var total: int = c[0] + c[1] + c[2] + c[3] + c[4]
	var cx := _center_from_end(c, x_end)
	var cy := _cross_check(bin, w, h, int(cx), y, c[2], total, true)
	if is_nan(cy):
		return
	cx = _cross_check(bin, w, h, int(cx), int(cy), c[2], total, false)
	if is_nan(cx):
		return
	var ms := total / 7.0
	for e in cands:
		if absf(e.p.y - cy) <= ms and absf(e.p.x - cx) <= ms and absf(e.ms - ms) <= maxf(1.0, e.ms):
			var n: int = e.n
			e.p = (e.p * n + Vector2(cx, cy)) / (n + 1)
			e.ms = (e.ms * n + ms) / (n + 1)
			e.n = n + 1
			return
	cands.append({"p": Vector2(cx, cy), "ms": ms, "n": 1})


## Dikey (vertical=true; x sabit, y'den basla) ya da yatay capraz kontrol. Merkez ya da NAN.
static func _cross_check(bin: PackedByteArray, w: int, h: int, x: int, y: int, max_count: int, orig_total: int, vertical: bool) -> float:
	var c := [0, 0, 0, 0, 0]
	var n := h if vertical else w
	var i := y if vertical else x
	var fixed := x if vertical else y
	var dark := func(k: int) -> bool:
		return bin[(k * w + fixed) if vertical else (fixed * w + k)] == 1
	var k := i
	while k >= 0 and dark.call(k):
		c[2] += 1
		k -= 1
	if k < 0:
		return NAN
	while k >= 0 and not dark.call(k) and c[1] <= max_count:
		c[1] += 1
		k -= 1
	if k < 0 or c[1] > max_count:
		return NAN
	while k >= 0 and dark.call(k) and c[0] <= max_count:
		c[0] += 1
		k -= 1
	if c[0] > max_count:
		return NAN
	k = i + 1
	while k < n and dark.call(k):
		c[2] += 1
		k += 1
	if k == n:
		return NAN
	while k < n and not dark.call(k) and c[3] < max_count:
		c[3] += 1
		k += 1
	if k == n or c[3] >= max_count:
		return NAN
	while k < n and dark.call(k) and c[4] < max_count:
		c[4] += 1
		k += 1
	if c[4] >= max_count:
		return NAN
	var total: int = c[0] + c[1] + c[2] + c[3] + c[4]
	if 5 * absi(total - orig_total) >= 2 * orig_total:
		return NAN
	return _center_from_end(c, k) if _cross_ok(c) else NAN


## En iyi uclu: modul boyutlari yakin, dik ucgen (iki kisa kenar esit). [sol ust, sag ust, sol alt]
static func _pick_three(cands: Array) -> Array:
	var cs := cands.duplicate()
	cs.sort_custom(func(a, b): return a.n > b.n)
	cs = cs.slice(0, 10)
	var best := []
	var best_s := INF
	for i in cs.size():
		for j in range(i + 1, cs.size()):
			for k in range(j + 1, cs.size()):
				var t := [cs[i], cs[j], cs[k]]
				var mss := [t[0].ms, t[1].ms, t[2].ms]
				if mss.max() > 1.5 * mss.min():
					continue
				# dik acinin kosesi: karsi kenari en uzun olan
				for corner in 3:
					var a: Dictionary = t[corner]
					var b: Dictionary = t[(corner + 1) % 3]
					var c: Dictionary = t[(corner + 2) % 3]
					var ab: float = a.p.distance_to(b.p)
					var ac: float = a.p.distance_to(c.p)
					var bc: float = b.p.distance_to(c.p)
					if bc < ab or bc < ac:
						continue
					var ms: float = (mss[0] + mss[1] + mss[2]) / 3.0
					if minf(ab, ac) < 8.0 * ms:
						continue
					var eq := absf(ab - ac) / maxf(ab, ac)
					var hyp := absf(bc - sqrt(ab * ab + ac * ac)) / bc
					if eq > 0.3 or hyp > 0.15:
						continue
					var sc: float = eq + hyp * 2.0 - 0.02 * (a.n + b.n + c.n)
					if sc < best_s:
						best_s = sc
						# sirala: (b-a) x (c-a) > 0 -> b sag ust (y asagi koordinatta)
						var cr: float = (b.p.x - a.p.x) * (c.p.y - a.p.y) - (b.p.y - a.p.y) * (c.p.x - a.p.x)
						best = [a, b, c] if cr > 0 else [a, c, b]
	return best


# --- izgara ----------------------------------------------------------------------

static func _decode_version(bin: PackedByteArray, w: int, h: int, tl: Vector2, tr: Vector2, bl: Vector2, v: int, ms_tr := 0.0, ms_bl := 0.0) -> Dictionary:
	var dim := 17 + 4 * v
	var ux := (tr - tl) / (dim - 7.0)
	var uy := (bl - tl) / (dim - 7.0)
	var src := [Vector2(3.5, 3.5), Vector2(dim - 3.5, 3.5), Vector2(3.5, dim - 3.5)]
	var dst := [tl, tr, bl]
	var br := tr + bl - tl  # paralelkenar tahmini (hizalama deseni yoksa)
	var br_mod := Vector2(dim - 3.5, dim - 3.5)
	if v >= 2:
		var exp_ap := tl + ux * (dim - 10.0) + uy * (dim - 10.0)
		var ap := _find_alignment(bin, w, h, exp_ap, ux, uy, (ms_tr + ms_bl) / 2.0)
		if ap != Vector2.INF:
			br = ap
			br_mod = Vector2(dim - 6.5, dim - 6.5)
	src.append(br_mod)
	dst.append(br)
	var H := _homography(src, dst)
	if H.is_empty():
		return {"ok": false, "reason": "perspektif hesaplanamadı"}
	var grid := PackedByteArray()
	grid.resize(dim * dim)
	for r in dim:
		for c in dim:
			var p := _apply_h(H, Vector2(c + 0.5, r + 0.5))
			var xi := int(p.x)
			var yi := int(p.y)
			if xi < 0 or yi < 0 or xi >= w or yi >= h:
				grid[r * dim + c] = 0
			else:
				grid[r * dim + c] = bin[yi * w + xi]
	return _decode_grid(grid, dim, v)


## Hizalama deseni (koyu merkez, acik halka, koyu halka) beklenen yerin cevresinde; bulunamazsa arama
## alani buyutulur (guclu perspektifte beklenen yerden uzak dusebilir). ms_local: o bolgedeki modul boyu.
static func _find_alignment(bin: PackedByteArray, w: int, h: int, exp_p: Vector2, ux: Vector2, uy: Vector2, ms_local := 0.0) -> Vector2:
	var ms := ms_local if ms_local > 0.0 else (ux.length() + uy.length()) / 2.0
	var k := ms / maxf(0.001, (ux.length() + uy.length()) / 2.0)
	var ax := ux * k
	var ay := uy * k
	var dirs := [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for rad_mod in [5.0, 9.0, 14.0]:
		var rad := int(ms * rad_mod)
		var step := maxi(1, int(ms / 3.0))
		var best := Vector2.INF
		var best_s := 0
		for dy in range(-rad, rad + 1, step):
			for dx in range(-rad, rad + 1, step):
				var p := exp_p + Vector2(dx, dy)
				var s := 0
				if _dark_at(bin, w, h, p):
					s += 1
				for d in dirs:
					var o: Vector2 = ax * d.x + ay * d.y
					if not _dark_at(bin, w, h, p + o):
						s += 1
					if _dark_at(bin, w, h, p + o * 2.0):
						s += 1
				if s > best_s or (s == best_s and best != Vector2.INF and p.distance_to(exp_p) < best.distance_to(exp_p)):
					best_s = s
					best = p
		if best_s >= 16:
			return best
	return Vector2.INF


static func _dark_at(bin: PackedByteArray, w: int, h: int, p: Vector2) -> bool:
	var x := int(p.x)
	var y := int(p.y)
	return x >= 0 and y >= 0 and x < w and y < h and bin[y * w + x] == 1


## 4 nokta esleme -> 3x3 homografi (8 bilinmeyen, Gauss eleme). Bos dizi: tekil.
static func _homography(src: Array, dst: Array) -> PackedFloat64Array:
	var A := []
	for i in 4:
		var x: float = src[i].x
		var y: float = src[i].y
		var X: float = dst[i].x
		var Y: float = dst[i].y
		A.append([x, y, 1.0, 0.0, 0.0, 0.0, -x * X, -y * X, X])
		A.append([0.0, 0.0, 0.0, x, y, 1.0, -x * Y, -y * Y, Y])
	for col in 8:
		var piv := col
		for r in range(col + 1, 8):
			if absf(A[r][col]) > absf(A[piv][col]):
				piv = r
		if absf(A[piv][col]) < 1e-9:
			return PackedFloat64Array()
		var tmp = A[col]
		A[col] = A[piv]
		A[piv] = tmp
		for r in 8:
			if r == col:
				continue
			var f: float = A[r][col] / A[col][col]
			for k in range(col, 9):
				A[r][k] -= f * A[col][k]
	var hm := PackedFloat64Array()
	for i in 8:
		hm.append(A[i][8] / A[i][i])
	hm.append(1.0)
	return hm


static func _apply_h(H: PackedFloat64Array, p: Vector2) -> Vector2:
	var d := H[6] * p.x + H[7] * p.y + H[8]
	return Vector2((H[0] * p.x + H[1] * p.y + H[2]) / d, (H[3] * p.x + H[4] * p.y + H[5]) / d)


# --- bicim, maske, kod sozcukleri ---------------------------------------------------

static func _decode_grid(g: PackedByteArray, dim: int, v: int) -> Dictionary:
	var gv := func(x: int, y: int) -> int:
		return g[y * dim + x]
	# bicim bilgisi: iki kopya
	var f1 := 0
	for i in 6:
		f1 = (f1 << 1) | gv.call(i, 8)
	f1 = (f1 << 1) | gv.call(7, 8)
	f1 = (f1 << 1) | gv.call(8, 8)
	f1 = (f1 << 1) | gv.call(8, 7)
	for j in range(5, -1, -1):
		f1 = (f1 << 1) | gv.call(8, j)
	var f2 := 0
	for j in range(dim - 1, dim - 8, -1):
		f2 = (f2 << 1) | gv.call(8, j)
	for i in range(dim - 8, dim):
		f2 = (f2 << 1) | gv.call(i, 8)
	var fmt := _decode_format(f1, f2)
	if fmt < 0:
		return {"ok": false, "reason": "QR biçim bilgisi okunamadı"}
	var ec: String = EC_FROM_BITS[(fmt >> 3) & 3]
	var mask := fmt & 7
	if v >= 7:
		var vb := 0
		for j in range(5, -1, -1):
			for i in range(dim - 9, dim - 12, -1):
				vb = (vb << 1) | gv.call(i, j)
		var vv := _decode_version_bits(vb)
		if vv > 0 and vv != v:
			return {"ok": false, "reason": "sürüm uyuşmuyor"}
	var fn := _function_mask(dim, v)
	# maskeyi kaldir + zikzak oku
	var bytes := PackedByteArray()
	var cur := 0
	var nbits := 0
	var up := true
	var j := dim - 1
	while j > 0:
		if j == 6:
			j -= 1
		for cnt in dim:
			var i := dim - 1 - cnt if up else cnt
			for col in 2:
				var x := j - col
				if fn[i * dim + x] == 1:
					continue
				var bit := g[i * dim + x]
				if _masked(mask, i, x):
					bit ^= 1
				cur = (cur << 1) | bit
				nbits += 1
				if nbits == 8:
					bytes.append(cur)
					cur = 0
					nbits = 0
		up = not up
		j -= 2
	var spec: Array = BLOCKS[v][ec]
	var data := _deinterleave_and_correct(bytes, spec)
	if data.is_empty():
		return {"ok": false, "reason": "QR hata düzeltme başarısız (sürüm %d %s)" % [v, ec]}
	var text = _parse_data(data, v)
	if text == null:
		return {"ok": false, "reason": "QR verisi çözülemedi"}
	return {"ok": true, "text": text, "version": v, "ec": ec}


static func _bch(value: int, poly: int, poly_deg: int) -> int:
	var r := value << poly_deg
	while _bitlen(r) > poly_deg:
		r ^= poly << (_bitlen(r) - _bitlen(poly))
	return r


static func _bitlen(x: int) -> int:
	var n := 0
	while x > 0:
		n += 1
		x >>= 1
	return n


static func _popcount(x: int) -> int:
	var n := 0
	while x > 0:
		n += x & 1
		x >>= 1
	return n


static func _decode_format(f1: int, f2: int) -> int:
	var best := -1
	var best_d := 4
	for d in 32:
		var code := ((d << 10) | _bch(d, 0x537, 10)) ^ 0x5412
		var dd := mini(_popcount(code ^ f1), _popcount(code ^ f2))
		if dd < best_d:
			best_d = dd
			best = d
	return best


static func _decode_version_bits(vb: int) -> int:
	for v in range(7, 11):
		var code := (v << 12) | _bch(v, 0x1F25, 12)
		if _popcount(code ^ vb) <= 3:
			return v
	return -1


static func _masked(m: int, i: int, j: int) -> bool:
	match m:
		0: return (i + j) % 2 == 0
		1: return i % 2 == 0
		2: return j % 3 == 0
		3: return (i + j) % 3 == 0
		4: return (i / 2 + j / 3) % 2 == 0
		5: return (i * j) % 2 + (i * j) % 3 == 0
		6: return ((i * j) % 2 + (i * j) % 3) % 2 == 0
		_: return ((i + j) % 2 + (i * j) % 3) % 2 == 0


static func _function_mask(dim: int, v: int) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(dim * dim)
	var rects := [[0, 0, 9, 9], [dim - 8, 0, 8, 9], [0, dim - 8, 9, 8], [6, 9, 1, dim - 17], [9, 6, dim - 17, 1]]
	if ALIGN.has(v):
		var pos: Array = ALIGN[v]
		var mx := pos.size() - 1
		for a in pos.size():
			for b in pos.size():
				if (a == 0 and b == 0) or (a == 0 and b == mx) or (a == mx and b == 0):
					continue
				rects.append([pos[b] - 2, pos[a] - 2, 5, 5])
	if v >= 7:
		rects.append([dim - 11, 0, 3, 6])
		rects.append([0, dim - 11, 6, 3])
	for rc in rects:
		for y in range(rc[1], rc[1] + rc[3]):
			for x in range(rc[0], rc[0] + rc[2]):
				m[y * dim + x] = 1
	return m


static func _deinterleave_and_correct(raw: PackedByteArray, spec: Array) -> PackedByteArray:
	var ecn: int = spec[0]
	var blocks := []  # [veri sayisi, kod sozcukleri]
	for grp in spec[1]:
		for k in grp[0]:
			var cw := PackedByteArray()
			cw.resize(grp[1] + ecn)
			blocks.append([grp[1], cw])
	var total := 0
	for b in blocks:
		total += b[1].size()
	if raw.size() < total:
		return PackedByteArray()
	var nb := blocks.size()
	var short_total: int = blocks[0][1].size()
	var longer_at := nb
	for k in nb:
		if blocks[k][1].size() > short_total:
			longer_at = k
			break
	var short_data := short_total - ecn
	var off := 0
	for i in short_data:
		for jb in nb:
			blocks[jb][1][i] = raw[off]
			off += 1
	for jb in range(longer_at, nb):
		blocks[jb][1][short_data] = raw[off]
		off += 1
	var mx: int = blocks[0][1].size()
	for i in range(short_data, mx):
		for jb in nb:
			var io := i if jb < longer_at else i + 1
			blocks[jb][1][io] = raw[off]
			off += 1
	var out := PackedByteArray()
	for b in blocks:
		var fixed := rs_correct(b[1], ecn)
		if fixed.is_empty():
			return PackedByteArray()
		out.append_array(fixed.slice(0, b[0]))
	return out


# --- veri ------------------------------------------------------------------------

static func _parse_data(data: PackedByteArray, v: int):
	var pos := [0]  # bit konumu
	var nbits := data.size() * 8
	var read := func(n: int) -> int:
		var r := 0
		for k in n:
			var p: int = pos[0]
			if p >= nbits:
				return -1
			r = (r << 1) | ((data[p >> 3] >> (7 - (p & 7))) & 1)
			pos[0] = p + 1
		return r
	var out := PackedByteArray()
	var text := ""
	while nbits - pos[0] >= 4:
		var mode: int = read.call(4)
		if mode == 0:
			break
		if mode == 4:  # bayt
			var n: int = read.call(8 if v <= 9 else 16)
			for k in n:
				var b: int = read.call(8)
				if b < 0:
					return null
				out.append(b)
		elif mode == 2:  # alfasayisal
			text += out.get_string_from_utf8()
			out.clear()
			var n: int = read.call(9 if v <= 9 else 11)
			while n >= 2:
				var x: int = read.call(11)
				text += ALNUM[x / 45] + ALNUM[x % 45]
				n -= 2
			if n == 1:
				text += ALNUM[read.call(6)]
		elif mode == 1:  # sayisal
			text += out.get_string_from_utf8()
			out.clear()
			var n: int = read.call(10 if v <= 9 else 12)
			while n >= 3:
				text += "%03d" % read.call(10)
				n -= 3
			if n == 2:
				text += "%02d" % read.call(7)
			elif n == 1:
				text += str(read.call(4))
		elif mode == 7:  # ECI (utf-8 kabul)
			read.call(8)
		else:
			break
	text += out.get_string_from_utf8()
	return text


# --- Reed-Solomon (GF(256), polinom 0x11D, kokler alfa^0..alfa^(n-1)) ---------------------

static func _gf_init() -> void:
	if not _exp.is_empty():
		return
	_exp.resize(512)
	_log.resize(256)
	var x := 1
	for i in 255:
		_exp[i] = x
		_log[x] = i
		x <<= 1
		if x & 0x100:
			x ^= 0x11D
	for i in range(255, 512):
		_exp[i] = _exp[i - 255]


static func _mul(a: int, b: int) -> int:
	if a == 0 or b == 0:
		return 0
	return _exp[_log[a] + _log[b]]


static func _div(a: int, b: int) -> int:
	if a == 0:
		return 0
	return _exp[(_log[a] + 255 - _log[b]) % 255]


static func _pow2(e: int) -> int:
	return _exp[posmod(e, 255)]


static func _inv(a: int) -> int:
	return _exp[255 - _log[a]]


static func _peval(p: Array, x: int) -> int:
	var y: int = p[0]
	for i in range(1, p.size()):
		y = _mul(y, x) ^ p[i]
	return y


static func _pscale(p: Array, s: int) -> Array:
	var o := []
	for c in p:
		o.append(_mul(c, s))
	return o


static func _padd(p: Array, q: Array) -> Array:
	var n := maxi(p.size(), q.size())
	var r := []
	r.resize(n)
	r.fill(0)
	for i in p.size():
		r[i + n - p.size()] = p[i]
	for i in q.size():
		r[i + n - q.size()] ^= q[i]
	return r


static func _pmul(p: Array, q: Array) -> Array:
	var r := []
	r.resize(p.size() + q.size() - 1)
	r.fill(0)
	for j in q.size():
		for i in p.size():
			r[i + j] ^= _mul(p[i], q[j])
	return r


## Kod sozcuklerini duzeltir (veri + ecn EC). Basarisizsa bos.
static func rs_correct(cw: PackedByteArray, ecn: int) -> PackedByteArray:
	_gf_init()
	var msg := Array(cw)
	var synd := [0]
	var any := false
	for i in ecn:
		var s := _peval(msg, _pow2(i))
		synd.append(s)
		if s != 0:
			any = true
	if not any:
		return cw
	# Berlekamp-Massey
	var err_loc := [1]
	var old_loc := [1]
	for i in ecn:
		var K := i + 1
		var delta: int = synd[K]
		for j in range(1, err_loc.size()):
			delta ^= _mul(err_loc[err_loc.size() - 1 - j], synd[K - j])
		old_loc.append(0)
		if delta != 0:
			if old_loc.size() > err_loc.size():
				var new_loc := _pscale(old_loc, delta)
				old_loc = _pscale(err_loc, _inv(delta))
				err_loc = new_loc
			err_loc = _padd(err_loc, _pscale(old_loc, delta))
	while err_loc.size() > 0 and err_loc[0] == 0:
		err_loc.pop_front()
	var errs := err_loc.size() - 1
	if errs * 2 > ecn:
		return PackedByteArray()
	# Chien: hata yerleri
	var rev := err_loc.duplicate()
	rev.reverse()
	var n := msg.size()
	var err_pos := []
	for i in n:
		if _peval(rev, _pow2(i)) == 0:
			err_pos.append(n - 1 - i)
	if err_pos.size() != errs:
		return PackedByteArray()
	# Forney
	var coef_pos := []
	for p in err_pos:
		coef_pos.append(n - 1 - p)
	var e_loc := [1]
	for cp in coef_pos:
		e_loc = _pmul(e_loc, _padd([1], [_pow2(cp), 0]))
	var sr := synd.duplicate()
	sr.reverse()
	var prod := _pmul(sr, e_loc)
	var nsym := e_loc.size() - 1
	var rem := prod.slice(prod.size() - (nsym + 1))  # mod x^(nsym+1)
	var err_eval := rem
	err_eval.reverse()
	var X := []
	for cp in coef_pos:
		X.append(_pow2(-(255 - cp)))
	var E := []
	E.resize(n)
	E.fill(0)
	for i in X.size():
		var xi_inv := _inv(X[i])
		var prime := 1
		for j in X.size():
			if j != i:
				prime = _mul(prime, 1 ^ _mul(xi_inv, X[j]))
		var ee := err_eval.duplicate()
		ee.reverse()
		var y := _peval(ee, xi_inv)
		y = _mul(X[i], y)
		if prime == 0:
			return PackedByteArray()
		E[err_pos[i]] = _div(y, prime)
	for i in n:
		msg[i] ^= E[i]
	for i in ecn:
		if _peval(msg, _pow2(i)) != 0:
			return PackedByteArray()
	return PackedByteArray(msg)
