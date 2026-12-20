class_name VGSeatBuilder
extends RefCounted
## Seats as padded, lofted shapes: every cushion, backrest and headrest is a
## closed section swept along its length, so it has rolled edges, raised
## bolsters and a sewn seam where the insert meets the bolster, instead of
## stacked boxes.
##
## Section space: x across the seat (m), y up from the base of the piece (m).
## Sweep space: t from 0 to 1 along the piece; the ends close as a rounded nose.

var g: VGInteriorGenerator
var ctx: VGBuildContext
var spec: VGInteriorSpec

const SEAM: float = 0.007 # depth of the seam valley between insert and bolster


func _init(gen: VGInteriorGenerator) -> void:
	g = gen
	ctx = gen.ctx
	spec = gen.spec


# ================================================================ loft

## Emits a closed loft. rings: Array[PackedVector3Array], all the same size;
## tags[i][j] picks slots[tag] for the quad starting at (i, j).
static func loft(mb: VGMeshBuilder, rings: Array, tags: Array, slots: Array, uv_len: float = 1.0) -> void:
	var ni: int = rings.size()
	var nj: int = (rings[0] as PackedVector3Array).size()
	# Arc lengths around each ring and along the sweep, for fabric UVs.
	var along: PackedFloat32Array = PackedFloat32Array()
	along.resize(ni)
	for i: int in range(1, ni):
		along[i] = along[i - 1] + ((rings[i] as PackedVector3Array)[nj / 2] - (rings[i - 1] as PackedVector3Array)[nj / 2]).length()
	# Normals from the two surface tangents, one sign for the whole loft (a
	# per-point test against the centre fails in concave places such as the
	# inner wall of a bolster). The sign is the one most points agree with.
	var normals: Array = []
	var vote: float = 0.0
	for i: int in range(ni):
		var r: PackedVector3Array = rings[i]
		var ra: PackedVector3Array = rings[maxi(i - 1, 0)]
		var rb: PackedVector3Array = rings[mini(i + 1, ni - 1)]
		var c: Vector3 = Vector3.ZERO
		for p: Vector3 in r:
			c += p
		c /= float(nj)
		var rn: PackedVector3Array = PackedVector3Array()
		for j: int in range(nj):
			var tu: Vector3 = r[(j + 1) % nj] - r[(j - 1 + nj) % nj]
			var tv: Vector3 = rb[j] - ra[j]
			var n: Vector3 = tu.cross(tv)
			if n.length_squared() < 1e-14:
				n = c - (ra[j] + rb[j]) * 0.5 # collapsed end: along the sweep
			n = n.normalized()
			vote += signf(n.dot(r[j] - c))
			rn.append(n)
		normals.append(rn)
	if vote < 0.0:
		for i2: int in range(ni):
			var rn2: PackedVector3Array = normals[i2]
			for j2: int in range(nj):
				rn2[j2] = -rn2[j2]
			normals[i2] = rn2
	var cache: Dictionary = {}
	for i: int in range(ni - 1):
		for j: int in range(nj):
			var slot: String = slots[(tags[i] as PackedInt32Array)[j]]
			var ids: Array[int] = []
			for c2: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, (j + 1) % nj), Vector2i(i, (j + 1) % nj)]:
				var key: String = "%s:%d:%d" % [slot, c2.x, c2.y]
				if not cache.has(key):
					var u: float = float(c2.y) / float(nj) * 1.6
					cache[key] = mb.add_vertex(slot, (rings[c2.x] as PackedVector3Array)[c2.y], (normals[c2.x] as PackedVector3Array)[c2.y], Vector2(u, along[c2.x] * uv_len))
				ids.append(cache[key])
			var ns: PackedVector3Array = mb.surface(slot).normals
			mb.add_tri_facing(slot, ids[0], ids[1], ids[2], ns[ids[0]] + ns[ids[1]] + ns[ids[2]])
			mb.add_tri_facing(slot, ids[0], ids[2], ids[3], ns[ids[0]] + ns[ids[2]] + ns[ids[3]])


## Rounded-box section with a shaped top. inserts: Array of [centre x, half
## width]; the top between and outside them rises by `bolster`. Returns
## [points (Vector2), tags (0 plain, 1 insert, 2 back panel)].
static func section(hw: float, h: float, bolster: float, inserts: Array, n: int, round_exp: float = 4.0, back_tag: bool = false) -> Array:
	var pts: PackedVector2Array = PackedVector2Array()
	var tags: PackedInt32Array = PackedInt32Array()
	for k: int in range(n):
		var a: float = TAU * float(k) / float(n) - PI * 0.5 # start at the bottom centre
		var ca: float = cos(a)
		var sa: float = sin(a)
		var x: float = hw * signf(ca) * pow(absf(ca), 2.0 / round_exp)
		var y: float = h * 0.5 + h * 0.5 * signf(sa) * pow(absf(sa), 2.0 / round_exp)
		var tag: int = 2 if back_tag and sa < -0.2 else 0
		if sa > 0.0:
			# Distance into the nearest insert: negative inside it.
			var d: float = INF
			for ins: Array in inserts:
				d = minf(d, absf(x - float(ins[0])) - float(ins[1]))
			var top: float = pow(sa, 0.6)
			y += bolster * smoothstep(0.0, 0.035 + bolster * 0.6, d) * top
			if d < 0.004 and sa > 0.3:
				tag = 1
		pts.append(Vector2(x, y))
		tags.append(tag)
	return [pts, tags]


## Close-off factor along a sweep: 1 in the middle, falling to 0 at the ends
## (only at the ends named), with a soft rounded nose of length `nose` (0-0.5).
static func closure(t: float, nose: float, at_start: bool = true, at_end: bool = true) -> float:
	var e: float = 1.0
	if at_start and t < nose:
		var u: float = 1.0 - t / nose
		e = sqrt(maxf(1.0 - u * u, 0.0))
	if at_end and t > 1.0 - nose:
		var u2: float = (t - (1.0 - nose)) / nose
		e = minf(e, sqrt(maxf(1.0 - u2 * u2, 0.0)))
	return e


## Sweeps a section along a frame. sec_fn(t) -> section() result; the ring is
## placed at origin + axis_t * t * length, with x along axis_x and y along axis_y.
## Ends close by shrinking the ring towards its base centre line.
static func sweep(mb: VGMeshBuilder, origin: Vector3, axis_x: Vector3, axis_y: Vector3, axis_t: Vector3, length: float, steps: int, sec_fn: Callable, nose: float, slots: Array, shape_fn: Callable = Callable()) -> void:
	var rings: Array = []
	var tags: Array = []
	for i: int in range(steps + 1):
		var t: float = float(i) / float(steps)
		var sec: Array = sec_fn.call(t)
		# Ends close to a small ring and are capped: a ring shrunk to a line
		# has no usable normals.
		var e: float = maxf(closure(t, nose), 0.14) if nose > 0.0 else 1.0
		var ring: PackedVector3Array = PackedVector3Array()
		for q: Vector2 in (sec[0] as PackedVector2Array):
			var qq: Vector2 = Vector2(q.x * lerpf(0.55, 1.0, e), q.y * e)
			var p: Vector3 = origin + axis_t * (t * length) + axis_x * qq.x + axis_y * qq.y
			if shape_fn.is_valid():
				p = shape_fn.call(p, t, qq)
			ring.append(p)
		rings.append(ring)
		tags.append(sec[1])
	loft(mb, rings, tags, slots, 2.0)
	if nose > 0.0:
		for end: int in [0, rings.size() - 1]:
			var r: PackedVector3Array = rings[end]
			var c: Vector3 = Vector3.ZERO
			for p: Vector3 in r:
				c += p
			c /= float(r.size())
			var n: Vector3 = -axis_t if end == 0 else axis_t
			var ci: int = mb.add_vertex(slots[0], c, n, Vector2.ZERO)
			var ids: Array[int] = []
			for p2: Vector3 in r:
				ids.append(mb.add_vertex(slots[0], p2, n, Vector2.ZERO))
			for k: int in range(ids.size()):
				mb.add_tri_facing(slots[0], ci, ids[k], ids[(k + 1) % ids.size()], n)


# ================================================================ seats

## Recline and height of a backrest whose base is at org: it must stay ahead
## of the cabin's back wall and under the headliner at its outer edge.
## Returns [recline radians, height].
func fit_back(org: Vector3, y_edge: float, recline_deg: float, h: float, thick: float) -> Array:
	var rec: float = deg_to_rad(recline_deg)
	var half_l: float = g.shape.L * 0.5
	var s_lim: float = INF if g.shape.is_two_box else ctx.cabin_rear_s + 0.02
	for k: int in range(12):
		var dir: Vector3 = Vector3.UP * cos(rec) + Vector3(0, 0, 1) * sin(rec)
		var s_top: float = (org + dir * h).z + half_l
		if s_top > s_lim and rec > deg_to_rad(10.0):
			rec -= deg_to_rad(2.0)
			continue
		break
	var dir2: Vector3 = Vector3.UP * cos(rec) + Vector3(0, 0, 1) * sin(rec)
	var front: Vector3 = -(Vector3(0, 0, 1) * cos(rec) - Vector3.UP * sin(rec))
	for k2: int in range(8):
		var top: Vector3 = org + dir2 * h + front * thick
		var s2: float = top.z + half_l
		var lim: float = g._headliner_z(s2, y_edge) - 0.03
		var lim2: float = g._headliner_z((org + dir2 * h).z + half_l, y_edge) - 0.03
		var over: float = maxf(top.y - lim, (org + dir2 * h).y - lim2)
		if over <= 0.0:
			break
		h -= over / maxf(cos(rec), 0.5) + 0.005
	return [rec, maxf(h, 0.3)]


## A bucket (or captain) seat centred at lateral y, H-point station s_h.
func bucket(mb: VGMeshBuilder, y: float, s_h: float, sport: bool, captain: bool = false) -> void:
	var w: float = 0.52 if not sport else 0.5
	var cz: float = g.h_point_z
	var bol: float = 0.045 if not sport else 0.085
	var ins: Array = [[0.0, w * (0.27 if not sport else 0.24)]]
	var det: int = 28 if ctx.lod == 0 else 16
	var steps: int = 14 if ctx.lod == 0 else 7
	var fwd: Vector3 = Vector3(0, 0, -1) # toward the front of the car
	var right: Vector3 = Vector3(1, 0, 0)
	# Cushion: rear edge under the backrest, front edge raised (about 8 deg).
	var c_tilt: float = deg_to_rad(9.0)
	var c_dir: Vector3 = (fwd * cos(c_tilt) + Vector3.UP * sin(c_tilt))
	var c_up: Vector3 = c_dir.cross(right).normalized() * -1.0
	if c_up.y < 0.0:
		c_up = -c_up
	var c_org: Vector3 = g.P(s_h + 0.06, y, cz - 0.075)
	var cush: Callable = func(t: float) -> Array:
		# Thicker and rounder towards the front edge (the waterfall).
		return section(w * 0.5 * lerpf(0.94, 1.0, t), lerpf(0.10, 0.125, t), bol * lerpf(0.75, 1.0, smoothstep(0.1, 0.6, t)) * (1.0 - smoothstep(0.85, 1.0, t) * 0.5), ins, det)
	sweep(mb, c_org, right, c_up, c_dir, 0.52, steps, cush, 0.12, ["upholstery", "upholstery_insert", "upholstery"])
	# Backrest: reclined about 21 deg, lumbar and shoulders shaped.
	var b_org: Vector3 = g.P(s_h + 0.09, y, cz - 0.04)
	var fit: Array = fit_back(b_org, y + signf(y) * w * 0.45, 21.0, 0.64 if not captain else 0.68, 0.14)
	var recline: float = fit[0]
	var b_dir: Vector3 = Vector3.UP * cos(recline) + Vector3(0, 0, 1) * sin(recline) # up and back
	var b_front: Vector3 = -(Vector3(0, 0, 1) * cos(recline) - Vector3.UP * sin(recline)) # toward the front
	var b_h: float = fit[1]
	var back: Callable = func(t: float) -> Array:
		var hw: float = w * 0.5 * lerpf(1.0, 0.86, smoothstep(0.55, 1.0, t))
		var b: float = bol * (1.0 - smoothstep(0.62, 0.92, t)) * lerpf(0.7, 1.15, smoothstep(0.1, 0.45, t))
		var th: float = 0.12 + 0.025 * exp(-pow((t - 0.3) / 0.16, 2.0)) # lumbar
		return section(hw, th, b, [[0.0, hw * 0.52]], det, 4.0, true)
	# Section y runs from the back shell (0) to the front face: map y to -b_front.
	sweep(mb, b_org - b_front * 0.0, right, b_front, b_dir, b_h, steps + 4, back, 0.08, ["upholstery", "upholstery_insert", "interior_plastic" if not captain else "upholstery"])
	if spec.headrests:
		_headrest(mb, y, s_h, b_org + b_dir * b_h, b_dir, b_front, w)
	if captain:
		for sx: float in [-1.0, 1.0]:
			var a0: Vector3 = g.P(s_h + 0.02, y + sx * (w * 0.5 + 0.035), cz + 0.17)
			mb.add_rounded_box("upholstery", a0 + Vector3(0, 0, -0.16), Vector3(0.06, 0.06, 0.34), 0.8, 12, 6)
	_seat_frame(mb, y, s_h, w)


func _headrest(mb: VGMeshBuilder, y: float, s_h: float, top: Vector3, up: Vector3, front: Vector3, w: float) -> void:
	var lift: float = 0.06
	var hr_h: float = 0.19
	var base: Vector3 = top + up * lift
	# Keep it under the headliner: outboard seats sit where the roof curves down.
	var limit: float = g._headliner_z(s_h + 0.12, y + signf(y) * 0.13) - 0.04
	var excess: float = (base + up * hr_h + front * 0.07).y - limit
	if excess > 0.0:
		base.y -= excess
		lift -= excess
	var hw: float = 0.135
	var hr: Callable = func(t: float) -> Array:
		return section(hw * lerpf(1.0, 0.92, t), 0.095, 0.0, [[0.0, hw * 0.7]], 20 if ctx.lod == 0 else 12, 3.0)
	sweep(mb, base - front * 0.03, Vector3(1, 0, 0), front, up, hr_h, 8, hr, 0.32, ["upholstery", "upholstery", "upholstery"])
	# Two posts into guide sleeves on the backrest.
	for sx: float in [-0.07, 0.07]:
		var p0: Vector3 = top + Vector3(sx, 0, 0) - up * 0.02 + front * 0.02
		mb.add_tube("chrome", PackedVector3Array([p0, base + Vector3(sx, 0, 0) + up * 0.03 + front * 0.02]), 0.0055, 8)
		mb.add_tube("plastic_black", PackedVector3Array([p0, p0 + up * 0.03]), 0.011, 10)


## Plastic side shields, recliner lever, front valance and the rails.
func _seat_frame(mb: VGMeshBuilder, y: float, s_h: float, w: float) -> void:
	var cz: float = g.h_point_z
	var fl: float = ctx.floor_y
	for sx: float in [-1.0, 1.0]:
		var x: float = y + sx * (w * 0.5 + 0.008)
		# Side shield: a tapered plate under the cushion edge.
		var o: Array[Vector2] = [Vector2(-0.44, 0.0), Vector2(0.06, 0.0), Vector2(0.08, 0.075), Vector2(-0.4, 0.04)]
		var org: Vector3 = g.P(s_h, x, cz - 0.17)
		mb.add_extrusion("interior_plastic", VGExteriorGenerator.quad_outline(o, 0.02, 3), org, Vector3(0, 0, -1), Vector3.UP, Vector3(sx, 0, 0), 0.012, true, false)
	# Recliner lever on the outboard side.
	var out: float = signf(y) if absf(y) > 0.05 else 1.0
	var lv: Vector3 = g.P(s_h + 0.03, y + out * (w * 0.5 + 0.028), cz - 0.07)
	mb.add_rounded_box("plastic_black", lv, Vector3(0.02, 0.028, 0.15), 0.8, 8, 4, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
	mb.add_tube("plastic_black", PackedVector3Array([lv + Vector3(-out * 0.01, 0, 0.06), lv + Vector3(-out * 0.01, 0, 0.06) + Vector3(out * 0.012, 0, 0)]), 0.032, 14)
	# Under-seat valance and rails on the floor.
	mb.add_rounded_box("plastic_black", g.P(s_h - 0.2, y, (fl + cz - 0.16) * 0.5), Vector3(w * 0.78, cz - 0.16 - fl, 0.36), 0.3, 8, 4)
	for sx2: float in [-0.19, 0.19]:
		mb.add_rounded_box("metal_dark", g.P(s_h - 0.15, y + sx2, fl + 0.022), Vector3(0.032, 0.026, 0.62), 0.3, 6, 2)
		mb.add_rounded_box("plastic_black", g.P(s_h - 0.47, y + sx2, fl + 0.022), Vector3(0.04, 0.03, 0.05), 0.6, 6, 2)


## Bench: one cushion and one backrest with an insert per place.
func bench(mb: VGMeshBuilder, s_h: float, half: float, front: bool) -> void:
	var cz: float = g.h_point_z - (0.0 if front else 0.03)
	var w: float = half * 2.0
	var places: int = 3 if w > 1.1 else 2
	var det: int = 44 if ctx.lod == 0 else 22
	var steps: int = 12 if ctx.lod == 0 else 6
	var ins: Array = []
	for k: int in range(places):
		ins.append([lerpf(-half * 0.64, half * 0.64, float(k) / float(places - 1)) if places > 1 else 0.0, w / float(places) * 0.34])
	var right: Vector3 = Vector3(1, 0, 0)
	var c_tilt: float = deg_to_rad(9.0)
	var c_dir: Vector3 = Vector3(0, 0, -1) * cos(c_tilt) + Vector3.UP * sin(c_tilt)
	var c_up: Vector3 = Vector3(0, cos(c_tilt), sin(c_tilt))
	var cush: Callable = func(t: float) -> Array:
		return section(half * lerpf(0.97, 1.0, t), lerpf(0.11, 0.135, t), 0.02 * (1.0 - smoothstep(0.85, 1.0, t)), ins, det, 5.0)
	sweep(mb, g.P(s_h + 0.08, 0.0, cz - 0.08), right, c_up, c_dir, 0.54, steps, cush, 0.1, ["upholstery", "upholstery_insert", "upholstery"])
	var b_org: Vector3 = g.P(s_h + 0.11, 0.0, cz - 0.04)
	# The backrest top is narrower: the cabin tumbles home above the beltline.
	var top_half: float = minf(half, g.inner_half_width(s_h + 0.14, cz + 0.62) - 0.035)
	var fit: Array = fit_back(b_org, top_half * 0.95, 24.0, 0.6, 0.15)
	var recline: float = fit[0]
	var b_dir: Vector3 = Vector3.UP * cos(recline) + Vector3(0, 0, 1) * sin(recline)
	var b_front: Vector3 = -(Vector3(0, 0, 1) * cos(recline) - Vector3.UP * sin(recline))
	var b_h: float = fit[1]
	var back: Callable = func(t: float) -> Array:
		var hw: float = lerpf(half, top_half, smoothstep(0.3, 1.0, t))
		var bi: Array = []
		for k2: int in range(places):
			bi.append([lerpf(-hw * 0.64, hw * 0.64, float(k2) / float(places - 1)) if places > 1 else 0.0, hw * 2.0 / float(places) * 0.33])
		return section(hw, 0.13 + 0.02 * exp(-pow((t - 0.3) / 0.16, 2.0)), 0.018 * (1.0 - smoothstep(0.7, 0.95, t)), bi, det, 5.0, true)
	sweep(mb, b_org, right, b_front, b_dir, b_h, steps + 4, back, 0.07, ["upholstery", "upholstery_insert", "upholstery" if not front else "interior_plastic"])
	if spec.headrests and not front:
		for k3: int in range(places):
			if places == 3 and k3 == 1:
				continue # centre place: none, as on most cars of the period
			var yy: float = lerpf(-top_half * 0.62, top_half * 0.62, float(k3) / float(places - 1))
			var top: Vector3 = b_org + b_dir * b_h + Vector3(yy, 0, 0)
			_headrest(mb, yy, s_h, top - b_dir * 0.03, b_dir, b_front, 0.26)
	# Base skirt.
	mb.add_rounded_box("interior_trim_dark", g.P(s_h - 0.2, 0, (ctx.floor_y + cz) * 0.5 - 0.06), Vector3(w * 0.96, cz - ctx.floor_y - 0.1, 0.42), 0.2, 12, 4)
