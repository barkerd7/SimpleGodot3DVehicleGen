class_name VGCrownedSection
extends RefCounted
## The calm body surface.
##
## The old section started from one curve and summed offsets onto it (feature
## lines, swells, flares, a bumper step). Every offset bends the panel out and
## back in, so doors and fenders rippled. Here the body side is ONE surface:
##
##   x(s, z) = plan(s) * (half_width - above(z) - below(z))
##
## above and below are zero at the widest line and only ever bend inward, faster
## and faster (they are convex), and plan(s) narrows the same way towards both
## ends. A sum of convex functions is convex, so the side cannot ripple in
## height or along the car whatever the numbers are. A character line is not a
## bump: it is a place where the surface turns a few degrees within a small
## radius and stays turned.
##
## The surface does not depend on where the panel is trimmed (belt, sill, wheel
## arch), so a low nose or a wheel opening does not bend the metal next to it.
## Wheel lips are separate rings (VGBodyGenerator._emit_arch_rings).

var half_w: float
var L: float
# Heights of the widest line, and of the door's sill and belt.
var z_wide: float
var z_wide_slope: float
var s_mid: float
var z_sill: float
var h_up: float
var h_dn: float
var up_tuck: float
var dn_tuck: float
var up_pow: float
var dn_pow: float
var up_soft: float
var dn_soft: float
# Belt reference: the door belt line, carried on past the cowl and the deck.
var z_belt0: float
var belt_slope: float
# Character lines: Vector4(height share at nose, at tail, turn in radians, radius in m).
var lines_up: Array[Vector4] = []
var lines_dn: Array[Vector4] = []
# Plan view.
var s_wide: float
var drop_f: float
var drop_r: float
var r_f: float
var r_r: float
var face_f: float
var face_r: float


func _init(sh: VGBodyShape) -> void:
	var p: VGBodyProfile = sh.prof
	var sd: VGSurfaceDesign = sh.surf
	half_w = sh.half_w
	L = sh.L
	z_sill = sh.dims.ground_clearance + 0.06
	var a: float = sh.s_cowl + 0.25
	var b: float = maxf(sh.s_side1, a + 0.4)
	z_belt0 = sh.c_belt.eval(a)
	belt_slope = (sh.c_belt.eval(b) - z_belt0) / (b - a)
	z_belt0 -= belt_slope * a
	s_mid = (a + b) * 0.5
	var zb: float = belt_ref(s_mid)
	z_wide = lerpf(z_sill, zb, sd.door_max_width_position)
	z_wide_slope = belt_slope * 0.5
	h_up = zb - z_wide
	h_dn = z_wide - z_sill
	up_pow = lerpf(2.2, 4.0, sd.door_flatness)
	dn_pow = lerpf(2.2, 4.0, sd.door_flatness)
	up_soft = lerpf(0.9, 0.45, sd.door_flatness)
	dn_soft = lerpf(0.8, 0.3, sd.door_flatness)
	up_tuck = sd.door_belt_tuck
	dn_tuck = sd.door_rocker_tuck
	for fl: VGFeatureLine in sd.feature_lines:
		if fl == null or fl.depth <= 0.0:
			continue
		var r: float = lerpf(0.05, 0.010, fl.sharpness)
		var h: float = (fl.height_start + fl.height_end) * 0.5
		if lerpf(z_sill, zb, h) > z_wide:
			lines_up.append(Vector4(fl.height_start, fl.height_end, minf(fl.depth * 26.0, 0.30), r))
		else:
			lines_dn.append(Vector4(fl.height_start, fl.height_end, minf(fl.depth * 15.0, 0.16), r))
	# The line's share of the tuck comes out of the general bow, so the belt and
	# the sill stay where the proportions put them.
	for v: Vector4 in lines_up:
		up_tuck -= v.z * maxf(zb - lerpf(z_sill, zb, (v.x + v.y) * 0.5), 0.0)
	for v: Vector4 in lines_dn:
		dn_tuck -= v.z * maxf(lerpf(z_sill, zb, (v.x + v.y) * 0.5) - z_sill, 0.0)
	up_tuck = maxf(up_tuck, sd.door_belt_tuck * 0.45)
	dn_tuck = maxf(dn_tuck, sd.door_rocker_tuck * 0.45)
	# Plan view: widest behind the middle of the cabin; the drops are what the
	# side has come in by at each axle.
	s_wide = lerpf(sh.front_axle_s(), sh.rear_axle_s(), sd.widest_station)
	var uf: float = 1.0 - sh.front_axle_s() / s_wide
	var ur: float = (sh.rear_axle_s() - s_wide) / (L - s_wide)
	drop_f = minf(sd.plan_drop_front / maxf(uf * uf, 0.05), 0.16)
	drop_r = minf(sd.plan_drop_rear / maxf(ur * ur, 0.05), 0.12)
	r_f = p.front_plan_radius * 1.35
	r_r = p.rear_plan_radius * 1.35
	face_f = p.front_face_width
	face_r = p.rear_face_width


func belt_ref(s: float) -> float:
	return z_belt0 + belt_slope * s


## Plan-view factor: a shallow barrel times the rounded corners.
func plan(s: float) -> float:
	var u: float = (s_wide - s) / s_wide if s < s_wide else (s - s_wide) / (L - s_wide)
	var f: float = 1.0 - (drop_f if s < s_wide else drop_r) * u * u / half_w
	if s < r_f:
		f *= lerpf(face_f, 1.0, _corner(1.0 - maxf(s, 0.0) / r_f))
	if s > L - r_r:
		f *= lerpf(face_r, 1.0, _corner(1.0 - maxf(L - s, 0.0) / r_r))
	return f


## Corner outline: leaves the side without a jump in curvature (power above 2).
static func _corner(t: float) -> float:
	return sqrt(maxf(0.0, 1.0 - pow(t, 2.6)))


## Distance the side has turned in at height z, before the plan factor.
func tuck(s: float, z: float) -> float:
	var v: float = z - (z_wide + z_wide_slope * (s - s_mid))
	var out: float = 0.0
	if v > 0.0:
		out = up_tuck * _bow(v / h_up, up_soft, up_pow)
	else:
		out = dn_tuck * _bow(-v / h_dn, dn_soft, dn_pow)
	var zb: float = 0.0
	if not lines_up.is_empty() or not lines_dn.is_empty():
		zb = belt_ref(s)
	for l: Vector4 in lines_up:
		out += l.z * _ramp(z - lerpf(z_sill, zb, lerpf(l.x, l.y, s / L)), l.w)
	for l: Vector4 in lines_dn:
		out += l.z * _ramp(lerpf(z_sill, zb, lerpf(l.x, l.y, s / L)) - z, l.w)
	return out


## Convex, 0 and level at t = 0, 1 at t = 1, straight beyond that.
static func _bow(t: float, soft: float, pw: float) -> float:
	if t > 1.0:
		return 1.0 + (2.0 * soft + pw * (1.0 - soft)) * (t - 1.0)
	return soft * t * t + (1.0 - soft) * pow(t, pw)


## 0 below, v above, turning within radius r (always convex).
static func _ramp(v: float, r: float) -> float:
	return 0.5 * (v + sqrt(v * v + r * r))


func side_x(s: float, z: float) -> float:
	return plan(s) * (half_w - tuck(s, z))


## Outward normal of the side surface, in (lateral, height, station).
func side_normal(s: float, z: float) -> Vector3:
	var e: float = 0.004
	var dz: float = (side_x(s, z + e) - side_x(s, z - e)) / (2.0 * e)
	var s0: float = maxf(s - e, 0.0)
	var s1: float = minf(s + e, L)
	var ds: float = (side_x(s1, z) - side_x(s0, z)) / (s1 - s0)
	return Vector3(1.0, -dz, -ds).normalized()


## Heights of the lower rows (0 = panel bottom or arch edge .. n = belt). Rows
## sit on the character lines so a crisp turn lies on mesh edges.
func row_heights(s: float, z0: float, zb: float, n: int) -> PackedFloat64Array:
	var zr: float = belt_ref(s)
	var span: float = zb - z0
	var lo: float = z0 + span * 0.36
	var hi: float = z0 + span * 0.8
	var r: float = 0.012
	if not lines_dn.is_empty():
		lo = lerpf(z_sill, zr, lerpf(lines_dn[0].x, lines_dn[0].y, s / L))
	if not lines_up.is_empty():
		hi = lerpf(z_sill, zr, lerpf(lines_up[0].x, lines_up[0].y, s / L))
		r = lines_up[0].w
	hi = clampf(hi, z0 + span * 0.45, zb - span * 0.1)
	lo = clampf(lo, z0 + (hi - z0) * 0.3, z0 + (hi - z0) * 0.6)
	var gap: float = minf(r, (zb - hi) * 0.4)
	var o: PackedFloat64Array = PackedFloat64Array()
	o.resize(n + 1)
	# 0..5 sill to lower line, 5..10 to the upper line, 10-11-12 across it, 12..n belt.
	for k: int in range(n + 1):
		if k <= 5:
			var t: float = float(k) / 5.0
			o[k] = lerpf(z0, lo, t * (0.55 + 0.45 * t)) # closer together at the turn-under
		elif k <= 10:
			o[k] = lerpf(lo, hi - gap, float(k - 5) / 5.0)
		elif k == 11:
			o[k] = hi
		else:
			o[k] = lerpf(hi + gap, zb, float(k - 12) / float(n - 12))
	return o
