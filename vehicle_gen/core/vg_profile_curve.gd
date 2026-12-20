class_name VGProfileCurve
extends RefCounted
## A 1D function y = f(x) built from knots joined by straight segments whose
## corners are rounded with per-knot fillet radii (quadratic Bezier blends).
##
## This is the backbone of body profile construction: designers think of a car
## side view as straight-ish lines (hood, windshield, roof, backlight, deck)
## joined by controlled radii. Unlike a global spline it never overshoots and
## a corner can be made crisp (radius 0) or soft without moving neighbours.
##
## Knots must have strictly increasing x. Evaluation is O(log n) on a dense
## pre-sampled table.

var _xs: PackedFloat32Array = PackedFloat32Array()
var _ys: PackedFloat32Array = PackedFloat32Array()


static func build(knots: PackedVector2Array, radii: PackedFloat32Array = PackedFloat32Array(), samples_per_segment: int = 24) -> VGProfileCurve:
	var c: VGProfileCurve = VGProfileCurve.new()
	c._construct(knots, radii, samples_per_segment)
	return c


func _construct(knots: PackedVector2Array, radii: PackedFloat32Array, samples_per_segment: int) -> void:
	var n: int = knots.size()
	assert(n >= 2, "VGProfileCurve needs at least two knots")
	# Corner geometry: for each interior knot compute entry/exit points.
	var pts: Array[Vector2] = []
	pts.append(knots[0])
	for i: int in range(1, n - 1):
		var r: float = radii[i] if i < radii.size() else 0.0
		var k: Vector2 = knots[i]
		if r <= 0.0:
			pts.append(k)
			continue
		var a: Vector2 = knots[i - 1]
		var b: Vector2 = knots[i + 1]
		var din: float = k.distance_to(a)
		var dout: float = k.distance_to(b)
		var rr: float = minf(r, minf(din, dout) * 0.49)
		var p_in: Vector2 = k + (a - k).normalized() * rr
		var p_out: Vector2 = k + (b - k).normalized() * rr
		for j: int in range(samples_per_segment + 1):
			var t: float = float(j) / float(samples_per_segment)
			var u: float = 1.0 - t
			pts.append(p_in * (u * u) + k * (2.0 * u * t) + p_out * (t * t))
	pts.append(knots[n - 1])
	# Densify straight runs so lookups interpolate on a fine table.
	_xs.clear()
	_ys.clear()
	for i: int in range(pts.size()):
		var p: Vector2 = pts[i]
		if i > 0:
			var q: Vector2 = pts[i - 1]
			var steps: int = maxi(1, int(ceil(absf(p.x - q.x) / 0.01)))
			for j: int in range(1, steps):
				var t2: float = float(j) / float(steps)
				var m: Vector2 = q.lerp(p, t2)
				_push(m)
		_push(p)


func _push(p: Vector2) -> void:
	var count: int = _xs.size()
	if count > 0 and p.x <= _xs[count - 1] + 1e-6:
		# Keep the table strictly monotone in x (fillets can be locally flat).
		_ys[count - 1] = p.y
		return
	_xs.append(p.x)
	_ys.append(p.y)


func eval(x: float) -> float:
	var n: int = _xs.size()
	if x <= _xs[0]:
		return _ys[0]
	if x >= _xs[n - 1]:
		return _ys[n - 1]
	var lo: int = _xs.bsearch(x) - 1
	lo = clampi(lo, 0, n - 2)
	var x0: float = _xs[lo]
	var x1: float = _xs[lo + 1]
	var t: float = (x - x0) / maxf(x1 - x0, 1e-9)
	return lerpf(_ys[lo], _ys[lo + 1], t)


func slope(x: float, h: float = 0.01) -> float:
	return (eval(x + h) - eval(x - h)) / (2.0 * h)


func x_min() -> float:
	return _xs[0]


func x_max() -> float:
	return _xs[_xs.size() - 1]
