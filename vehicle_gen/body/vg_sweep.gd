class_name VGSweep
extends RefCounted
## Curvature across the car.
##
## Every body station is a flat slice, so the hood edge, windshield base, header
## and tail used to run straight across. A real car wraps: its outer edges sit
## further back at the front and further forward at the rear. This is one smooth
## lengthwise shift of finished vertices, growing with the square of the distance
## from the centreline:
##
##   nose and tail   at every height, gone before the wheel openings
##   glass and roof  only above the belt, zero at the B-pillar
##
## Body, lamps, lines, wipers and interior all pass through the same shift, so
## everything stays attached, and body queries keep their simple flat stations.
## A point only slides along a nearly flat side panel, so doors keep their shape.

const STEP: float = 0.01

var _ends: PackedFloat32Array = PackedFloat32Array()
var _top: PackedFloat32Array = PackedFloat32Array()
var _belt: PackedFloat32Array = PackedFloat32Array()
var _half_w: float
var _half_l: float
var _y_max: float


func _init(sh: VGBodyShape) -> void:
	var sd: VGSurfaceDesign = sh.surf
	_half_w = sh.half_w
	_half_l = sh.L * 0.5
	_y_max = sh.H + 0.12
	var fa: Dictionary = sh.arches[0]
	var ra: Dictionary = sh.arches[1]
	var reach_f: float = maxf(float(fa["s"]) - float(fa["r"]) - 0.04, 0.2)
	var reach_r: float = maxf(sh.L - float(ra["s"]) - float(ra["r"]) - 0.04, 0.2)
	# The shift may not squeeze a panel to less than half its length.
	var nose: float = minf(sd.nose_sweep, reach_f * 0.28)
	var tail: float = 0.0 if sh.is_chassis_cab else minf(sd.tail_sweep, reach_r * 0.28)
	var s_mid: float = (sh.s_b0 + sh.s_b1) * 0.5
	var ks: PackedFloat32Array = PackedFloat32Array([0.0, sh.s_hood + 0.25, sh.s_cowl, sh.s_roof_front, maxf(s_mid, sh.s_roof_front + 0.2)])
	var kv: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, sd.windshield_sweep, sd.windshield_sweep * 0.5, 0.0])
	if not sh.has_bed:
		if sh.is_two_box:
			ks.append_array([maxf(sh.s_roof_rear, ks[4] + 0.2), sh.L + 0.2])
			kv.append_array([-sd.backlight_sweep * 0.6, -sd.backlight_sweep * 0.6])
		else:
			ks.append_array([maxf(sh.s_roof_rear, ks[4] + 0.1), sh.s_deck_front, sh.s_deck_end])
			kv.append_array([-sd.backlight_sweep * 0.5, -sd.backlight_sweep, 0.0])
	var n: int = int(ceil(sh.L / STEP)) + 2
	for i: int in range(n):
		var s: float = float(i) * STEP
		_ends.append(nose * _fall(s / reach_f) - tail * _fall((sh.L - s) / reach_r))
		var k: int = 0
		while k < ks.size() - 2 and s > ks[k + 1]:
			k += 1
		_top.append(lerpf(kv[k], kv[k + 1], smoothstep(ks[k], ks[k + 1], s)))
		_belt.append(sh.c_belt.eval(s))


static func _fall(t: float) -> float:
	var u: float = clampf(t, 0.0, 1.0)
	return pow(1.0 - u, 3.0) * (1.0 + 3.0 * u)


## Lengthwise shift of a vehicle-frame point.
func shift(p: Vector3) -> float:
	if p.y > _y_max:
		return 0.0
	var f: float = clampf((p.z + _half_l) / STEP, 0.0, float(_ends.size() - 2))
	var i: int = int(f)
	var t: float = f - float(i)
	var u: float = minf(absf(p.x) / _half_w, 1.0)
	var h: float = clampf((p.y - lerpf(_belt[i], _belt[i + 1], t)) / 0.24 + 1.0, 0.0, 1.0)
	return u * u * (lerpf(_ends[i], _ends[i + 1], t) + lerpf(_top[i], _top[i + 1], t) * h * h * (3.0 - 2.0 * h))


func point(p: Vector3) -> Vector3:
	return Vector3(p.x, p.y, p.z + shift(p))


## Shifts all vertices of a mesh in place and turns their normals to match.
func apply(mb: VGMeshBuilder) -> void:
	for slot: String in mb.slots():
		if slot.begins_with("box_"):
			continue
		var sf: VGMeshBuilder.Surface = mb.surface(slot)
		var vs: PackedVector3Array = sf.verts
		var ns: PackedVector3Array = sf.normals
		var last: float = float(_ends.size() - 2)
		for k: int in range(vs.size()):
			var p: Vector3 = vs[k]
			if p.y > _y_max:
				continue
			var f: float = clampf((p.z + _half_l) / STEP, 0.0, last)
			var i: int = int(f)
			var e0: float = _ends[i]
			var c0: float = _top[i]
			var de: float = _ends[i + 1] - e0
			var dc: float = _top[i + 1] - c0
			if e0 == 0.0 and c0 == 0.0 and de == 0.0 and dc == 0.0:
				continue
			var t: float = f - float(i)
			var u: float = minf(absf(p.x) / _half_w, 1.0)
			var h: float = clampf((p.y - _belt[i]) / 0.24 + 1.0, 0.0, 1.0)
			var hs: float = h * h * (3.0 - 2.0 * h)
			var c: float = c0 + dc * t
			var amt: float = e0 + de * t + c * hs
			vs[k] = Vector3(p.x, p.y, p.z + u * u * amt)
			var n: Vector3 = ns[k]
			var nz: float = n.z / (1.0 + u * u * (de + dc * hs) / STEP)
			ns[k] = Vector3(n.x - nz * (2.0 * u * amt * signf(p.x) / _half_w if u < 1.0 else 0.0), n.y - nz * u * u * c * 6.0 * h * (1.0 - h) / 0.24, nz).normalized()
		sf.verts = vs
		sf.normals = ns
