class_name VGCrownCurve
extends VGProfileCurve
## y = f(x) from gently arched spans joined by smooth corners.
##
## VGProfileCurve joins dead-straight runs with parabolic fillets, so curvature
## jumps from zero to a peak and back: the side view reads as ruler lines with
## rounded corners, and every highlight breaks at a fillet. Here
##   * each span is a shallow arc: crown = height of the arc over its chord (m),
##     positive = bulging up;
##   * each corner is a quintic Bezier on the two span tangents whose curvature
##     starts and ends at zero. Its control polygon is convex, so a corner bends
##     one way only and can never ripple.
## Values are kept in a uniform table with cubic interpolation (O(1) lookups and
## smooth slopes).

const STEP: float = 0.004

var _tab: PackedFloat32Array = PackedFloat32Array()
var _x0: float = 0.0
var _x1: float = 1.0
var _inv: float = 1.0


## radii: reach of each corner along its two spans (m); crowns: one per span.
static func make(knots: PackedVector2Array, radii: PackedFloat32Array, crowns: PackedFloat32Array) -> VGCrownCurve:
	var c: VGCrownCurve = VGCrownCurve.new()
	c._make(knots, radii, crowns)
	return c


func _make(knots: PackedVector2Array, radii: PackedFloat32Array, crowns: PackedFloat32Array) -> void:
	var n: int = knots.size()
	# Parameter range of each span left over once the corners are taken out.
	var t0: PackedFloat64Array = PackedFloat64Array()
	var t1: PackedFloat64Array = PackedFloat64Array()
	for i: int in range(n - 1):
		var len: float = knots[i].distance_to(knots[i + 1])
		t0.append(minf(radii[i] / len, 0.48) if i > 0 else 0.0)
		t1.append(1.0 - (minf(radii[i + 1] / len, 0.48) if i < n - 2 else 0.0))
	for i: int in range(n - 1):
		var a: Vector2 = knots[i]
		var b: Vector2 = knots[i + 1]
		var cr: float = crowns[i]
		var steps: int = maxi(8, int(ceil((b.x - a.x) / 0.01)))
		for k: int in range(steps + 1):
			_push(_arc(a, b, cr, lerpf(t0[i], t1[i], float(k) / float(steps))))
		if i < n - 2 and radii[i + 1] > 0.0:
			var c: Vector2 = knots[i + 2]
			var p: Vector2 = _arc(a, b, cr, t1[i])
			var q: Vector2 = _arc(b, c, crowns[i + 1], t0[i + 1])
			var corner: Vector2 = _meet(p, _arc_dir(a, b, cr, t1[i]), q, _arc_dir(b, c, crowns[i + 1], t0[i + 1]), b)
			for k: int in range(1, 32):
				_push(corner_point(p, corner, q, float(k) / 32.0, 0.8))
	_to_table()


static func _arc(a: Vector2, b: Vector2, crown: float, t: float) -> Vector2:
	var d: Vector2 = b - a
	var nrm: Vector2 = Vector2(-d.y, d.x).normalized()
	return a + d * t + nrm * (crown * 4.0 * t * (1.0 - t))


static func _arc_dir(a: Vector2, b: Vector2, crown: float, t: float) -> Vector2:
	var d: Vector2 = b - a
	return (d + Vector2(-d.y, d.x).normalized() * (crown * 4.0 * (1.0 - 2.0 * t))).normalized()


## Where the tangent at p (along u) meets the tangent at q (along v). Falls back
## to the knot when they are nearly parallel or meet outside the corner.
static func _meet(p: Vector2, u: Vector2, q: Vector2, v: Vector2, knot: Vector2) -> Vector2:
	var den: float = u.x * v.y - u.y * v.x
	if absf(den) < 0.01:
		return (p + q) * 0.5
	var t: float = ((q.x - p.x) * v.y - (q.y - p.y) * v.x) / den
	var m: Vector2 = p + u * t
	if t <= 0.0 or (q - m).dot(v) <= 0.0:
		return knot
	return m


## Quintic corner from p to q bending around c. full: 0.5 soft .. 1 tight.
static func corner_point(p: Vector2, c: Vector2, q: Vector2, t: float, full: float) -> Vector2:
	var u: float = 1.0 - t
	var a: Vector2 = c - p
	var b: Vector2 = c - q
	var h: float = full * 0.5
	var u2: float = u * u
	var t2: float = t * t
	return p * (u2 * u2 * u) + (p + a * h) * (5.0 * u2 * u2 * t) + (p + a * full) * (10.0 * u2 * u * t2) \
			+ (q + b * full) * (10.0 * u2 * t2 * t) + (q + b * h) * (5.0 * u * t2 * t2) + q * (t2 * t2 * t)


func _to_table() -> void:
	var xs: PackedFloat32Array = _xs.duplicate()
	var ys: PackedFloat32Array = _ys.duplicate()
	_x0 = xs[0]
	_x1 = xs[xs.size() - 1]
	var m: int = maxi(4, int(ceil((_x1 - _x0) / STEP)))
	_inv = float(m) / (_x1 - _x0)
	var seg: int = 0
	for k: int in range(m + 1):
		var x: float = _x0 + float(k) / _inv
		while seg < xs.size() - 2 and xs[seg + 1] < x:
			seg += 1
		_tab.append(lerpf(ys[seg], ys[seg + 1], clampf((x - xs[seg]) / maxf(xs[seg + 1] - xs[seg], 1e-9), 0.0, 1.0)))


func eval(x: float) -> float:
	var last: int = _tab.size() - 1
	var f: float = (x - _x0) * _inv
	if f <= 0.0:
		return _tab[0]
	if f >= float(last):
		return _tab[last]
	var i: int = int(f)
	return cubic_interpolate(_tab[i], _tab[i + 1], _tab[maxi(i - 1, 0)], _tab[mini(i + 2, last)], f - float(i))
