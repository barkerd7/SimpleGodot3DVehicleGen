class_name VGCockpit
extends RefCounted
## Dashboard, instrument cluster, centre stack and steering wheel.
##
## The dash is one loft of a cross-section (station, height) taken across the
## car; the section changes with lateral position to form the cluster pod and
## its brow, the centre stack and, for wrap-around dashes, the sweep into the
## doors. Four designs come from VGInteriorSpec.dashboard_type:
##   TWIN_COWL   - deep pod over the gauges and a matching hump on the passenger side
##   FLAT_TOP    - low flat top, gauges in a shallow recess under a thin brow
##   WRAP_AROUND - tall pod, the dash ends sweep back into the doors
##   UTILITARIAN - upright square face with a boxy pod (trucks, vans)
## Controls are built in a frame that lies on the dash face (see face_frame).

const T = VGInteriorSpec.DashboardType

var g: VGInteriorGenerator
var ctx: VGBuildContext
var spec: VGInteriorSpec
var type: int


func _init(gen: VGInteriorGenerator) -> void:
	g = gen
	ctx = gen.ctx
	spec = gen.spec
	type = spec.dashboard_type


# ================================================================ shape

func _pod(y: float) -> float:
	# Flat across the whole instrument panel (its slot), then falling away,
	# so the cluster sits in an even recess instead of standing out of it.
	var dy: float = absf(y - ctx.driver_x)
	var ph: float = pod_half()
	match type:
		T.FLAT_TOP:
			return 1.0 - smoothstep(ph, ph + 0.055, dy)
		T.UTILITARIAN:
			return 1.0 - smoothstep(ph - 0.02, ph + 0.025, dy)
		T.WRAP_AROUND:
			return 1.0 - smoothstep(ph, ph + 0.085, dy)
	return 1.0 - smoothstep(ph, ph + 0.055, dy)


## Half width of the instrument recess: as wide as the cluster, but never
## reaching the centre stack's flat plane.
func pod_half() -> float:
	return clampf(absf(ctx.driver_x) - STACK_HALF - 0.03, 0.15, 0.205)


func _hood_height() -> float:
	return [0.075, 0.028, 0.085, 0.06][type]


func _brow_over() -> float:
	return [0.035, 0.022, 0.042, 0.03][type]


## Centre stack mask: 1 across a flat plateau (the stack's mounting plane),
## falling to 0 at its sides.
func _stack(y: float) -> float:
	return 1.0 - smoothstep(STACK_HALF, STACK_HALF + (0.11 if type == T.UTILITARIAN else 0.08), absf(y))


const STACK_HALF: float = 0.135


## Dashboard section at lateral y, as (s, z) points from under the windshield,
## over the top pad, under the brow, down the face, to the underside.
func profile(y: float) -> PackedVector2Array:
	var pod: float = _pod(y)
	var hood: float = _hood_height() * pod
	if type == T.TWIN_COWL:
		hood += 0.032 * exp(-pow((y - ctx.passenger_x) / 0.22, 4.0))
	# The brow must clear the top of the dials.
	var need: float = (g.gauge_z + (0.075 if type != T.UTILITARIAN else 0.082)) - (g.z_dash_top + hood * 0.5 - 0.032)
	if need > 0.0:
		hood += need * 2.0 * pod
	var over: float = _brow_over() * pod
	var stack: float = _stack(y)
	var core: float = 1.0 - smoothstep(STACK_HALF, STACK_HALF + 0.025, absf(y))
	var top: float = g.z_dash_top - (0.018 if type == T.FLAT_TOP else 0.0)
	var face: float = g.s_dash_face + (0.015 if type == T.UTILITARIAN else 0.0)
	var cave: float = 0.045 * pod # the gauges sit back in the pod
	var w: float = g.inner_half_width(g.s_dash_face, g.z_dash_top - 0.1)
	var wrap: float = smoothstep(0.62, 0.98, absf(y) / maxf(w, 0.3)) if type == T.WRAP_AROUND else 0.0
	var s_front: float = g.shape.s_cowl + 0.05
	var tp: Dictionary = g.shape.top_point(s_front + 0.02, y)
	var z_glass: float = (tp["pos"] as Vector3).y - 0.035
	var pts: PackedVector2Array = PackedVector2Array()
	pts.append(Vector2(s_front, minf(z_glass, maxf(g.z_dash_belt, top) + 0.02)))
	pts.append(Vector2(lerpf(s_front, face, 0.45), lerpf(minf(z_glass, g.z_dash_belt), top, 0.7) + 0.015 + hood * 0.5))
	pts.append(Vector2(face - 0.06 + wrap * 0.08, top + hood - wrap * 0.02))
	pts.append(Vector2(face + over + wrap * 0.1, top + hood * 0.92 - 0.006 - wrap * 0.025))
	# Instrument recess: the brow's underside runs forward to a near-vertical
	# back wall (points 4 to 5) that the cluster panel stands on.
	var a: Vector2 = Vector2(face - 0.02 - cave * (1.0 - core) + wrap * 0.06, top - 0.075)
	a.y -= pod * (1.0 - core) * maxf(0.0, a.y - (g.gauge_z - 0.08))
	var p4: Vector2 = Vector2(face + over * 0.85 - 0.004 + wrap * 0.1, top + hood * 0.5 - 0.032 - wrap * 0.03)
	p4.x = lerpf(p4.x, a.x + 0.012, pod)
	pts.append(p4)
	# The face from A down to B is one straight line, so across the stack's
	# plateau it is a flat plane that controls mount on (stack_frame).
	var bz: float = ctx.floor_y + 0.31
	var lean: float = minf(0.16, (a.y - bz) * tan(deg_to_rad(24.0)))
	var b: Vector2 = Vector2(face - 0.01 + stack * lean, bz)
	pts.append(a)
	pts.append(a.lerp(b, clampf((a.y - (top - 0.17)) / maxf(a.y - b.y, 0.01), 0.2, 0.8)))
	pts.append(b)
	pts.append(Vector2(face + stack * 0.22, ctx.floor_y + 0.30 - stack * 0.1))
	pts.append(Vector2(face - 0.2 + stack * 0.1, ctx.floor_y + 0.26 - stack * 0.1))
	return pts


## A frame lying on the dash face at (y, z): x across the car, y up along the
## face, z out of the face toward the cabin. offset lifts it off the surface.
func face_frame(y: float, z: float, offset: float = 0.0) -> Transform3D:
	var s0: float = g._dash_face_s(y, z - 0.015)
	var s1: float = g._dash_face_s(y, z + 0.015)
	var a: Vector3 = g.P(s0, y, z - 0.015)
	var b: Vector3 = g.P(s1, y, z + 0.015)
	var up: Vector3 = (b - a).normalized()
	var n: Vector3 = Vector3.RIGHT.cross(up).normalized()
	if n.z < 0.0:
		n = -n
	var basis: Basis = Basis(Vector3.RIGHT, up, n)
	return Transform3D(basis, (a + b) * 0.5 + n * offset)


## Moves a face frame out along its normal until a flat part of half size
## hw x hh clears the curved dash face everywhere (plus margin). Returns
## [frame, depth]: depth is how far back a housing must reach to meet the
## dash at its deepest point, so the part never floats or sinks in.
func seat(f: Transform3D, hw: float, hh: float, margin: float = 0.002) -> Array:
	# Controls never lie back further than 25 degrees: where the stack curls
	# into the console the part stands upright in a moulded surround.
	var lim: float = sin(deg_to_rad(25.0))
	if f.basis.z.y > lim:
		var n: Vector3 = Vector3(0, lim, sqrt(1.0 - lim * lim) * signf(f.basis.z.z))
		var up: Vector3 = n.cross(Vector3.RIGHT) * (1.0 if n.z > 0.0 else -1.0)
		if up.y < 0.0:
			up = -up
		f = Transform3D(Basis(Vector3.RIGHT, up, n), f.origin)
	var worst: float = -INF
	var best: float = INF
	for i: int in range(7):
		for j: int in range(5):
			var p: Vector3 = f * Vector3(lerpf(-hw, hw, float(i) / 6.0), lerpf(-hh, hh, float(j) / 4.0), 0.0)
			var surf: Vector3 = g.P(g._dash_face_s(p.x, p.y), p.x, p.y)
			var d: float = (surf - p).dot(f.basis.z)
			worst = maxf(worst, d)
			best = minf(best, d)
	var out: Transform3D = Transform3D(f.basis, f.origin + f.basis.z * (worst + margin))
	return [out, worst - best + margin + 0.012]


## Box behind a part, reaching back into the dash: the part's surround.
## Moulded surround: a skin from a part's outline (a rounded rectangle at
## local depth zb) back onto the dash surface behind it, so a part that has
## to stand proud of a curved face blends into it instead of floating.
func _skirt(mb: VGMeshBuilder, slot: String, f: Transform3D, hw: float, hh: float, zb: float = -0.002) -> void:
	var n_pts: int = 32
	var ps: Array[Vector3] = []
	var qs: Array[Vector3] = []
	var os: Array[Vector3] = []
	for k: int in range(n_pts):
		var t: float = TAU * float(k) / float(n_pts)
		var c: float = cos(t)
		var s: float = sin(t)
		var x: float = hw * signf(c) * pow(absf(c), 0.33)
		var y: float = hh * signf(s) * pow(absf(s), 0.33)
		var p: Vector3 = f * Vector3(x, y, zb)
		var q: Vector3 = g.P(g._dash_face_s(p.x, p.y), p.x, p.y) - f.basis.z * 0.004
		ps.append(p)
		qs.append(q)
		os.append((f.basis.x * x / hw + f.basis.y * y / hh).normalized())
	for k2: int in range(n_pts):
		var k3: int = (k2 + 1) % n_pts
		var o: Vector3 = (os[k2] + os[k3]).normalized()
		var ids: Array[int] = [mb.add_vertex(slot, ps[k2], os[k2], Vector2.ZERO), mb.add_vertex(slot, ps[k3], os[k3], Vector2.ZERO), mb.add_vertex(slot, qs[k3], os[k3], Vector2.ZERO), mb.add_vertex(slot, qs[k2], os[k2], Vector2.ZERO)]
		mb.add_tri_facing(slot, ids[0], ids[1], ids[2], o)
		mb.add_tri_facing(slot, ids[0], ids[2], ids[3], o)


## The centre stack's mounting plane, d metres down it from its top edge;
## lift moves the frame out of the plane toward the cabin.
func stack_frame(d: float, x: float = 0.0, lift: float = 0.0) -> Transform3D:
	var pr: PackedVector2Array = profile(0.0)
	var a: Vector2 = pr[5]
	var dir: Vector2 = (pr[7] - a).normalized()
	var p: Vector2 = a + dir * d
	var up: Vector3 = Vector3(0, -dir.y, -dir.x).normalized()
	var n: Vector3 = Vector3.RIGHT.cross(up).normalized()
	if n.z < 0.0:
		n = -n
	return Transform3D(Basis(Vector3.RIGHT, up, n), g.P(p.x, x, p.y) + n * lift)


func stack_length() -> float:
	var pr: PackedVector2Array = profile(0.0)
	return (pr[7] - pr[5]).length()


## Dark recess round a part set into a flat panel: the slot it sits in.
func _pocket(mb: VGMeshBuilder, f: Transform3D, w: float, h: float) -> void:
	_box(mb, "plastic_black", f, Vector3(0, 0, -0.004), Vector3(w + 0.006, h + 0.006, 0.013), 0.25, 8, 2)


func _box(mb: VGMeshBuilder, slot: String, f: Transform3D, local: Vector3, size: Vector3, round: float = 0.5, su: int = 8, sv: int = 4) -> void:
	mb.add_rounded_box(slot, f * local, size, round, su, sv, f.basis)


func _knob(mb: VGMeshBuilder, f: Transform3D, local: Vector3, r: float, depth: float, slot: String = "plastic_black", pointer: bool = true) -> void:
	var c: Vector3 = f * local
	var n: Vector3 = f.basis.z
	mb.add_tube(slot, PackedVector3Array([c, c + n * depth]), r, 16)
	mb.add_tube("chrome", PackedVector3Array([c, c + n * 0.002]), r + 0.002, 16, false, false)
	if pointer:
		var up: Vector3 = f.basis.y
		mb.add_tube("interior_plastic_light", PackedVector3Array([c + n * (depth + 0.0005) + up * r * 0.2, c + n * (depth + 0.0005) + up * r * 0.85]), 0.0016, 4)


# ================================================================ dash

func build_dash(mb: VGMeshBuilder) -> void:
	var ny: int = int(round(36.0 * ctx.interior_detail))
	var rows: Array = []
	var w: float = g.inner_half_width(g.s_dash_face, g.z_dash_top - 0.1) - 0.004
	for k: int in range(ny + 1):
		# Denser where the shape changes: over the pod and the stack.
		var t: float = float(k) / float(ny)
		var y: float = lerpf(-w, w, t)
		var prof: PackedVector2Array = profile(y)
		var row: PackedVector3Array = PackedVector3Array()
		for q: Vector2 in prof:
			var yy: float = clampf(y, -g.inner_half_width(q.x, q.y) + 0.004, g.inner_half_width(q.x, q.y) - 0.004)
			row.append(g.P(q.x, yy, q.y))
		rows.append(row)
	var top_rows: Array = []
	var low_rows: Array = []
	for row: PackedVector3Array in rows:
		top_rows.append(row.slice(0, 5))
		low_rows.append(row.slice(4))
	g._emit_oriented_grid(mb, "vinyl", top_rows, Vector3(0, 1, 1))
	g._emit_oriented_grid(mb, "interior_plastic", low_rows, Vector3(0, 0, 1))
	for k2: int in [0, ny]:
		var row2: PackedVector3Array = rows[k2]
		var face_n: Vector3 = Vector3(signf(row2[0].x), 0, 0)
		var poly: PackedVector2Array = PackedVector2Array()
		for p: Vector3 in row2:
			poly.append(Vector2(p.z, p.y))
		var tri: PackedInt32Array = Geometry2D.triangulate_polygon(poly)
		var ids: Array[int] = []
		for p2: Vector3 in row2:
			ids.append(mb.add_vertex("interior_plastic", p2, face_n, Vector2(p2.z, p2.y)))
		for t2: int in range(0, tri.size(), 3):
			mb.add_tri_facing("interior_plastic", ids[tri[t2]], ids[tri[t2 + 1]], ids[tri[t2 + 2]], face_n)
	if ctx.lod <= 1:
		_defrost(mb, w)


func _defrost(mb: VGMeshBuilder, w: float) -> void:
	for yv: float in [-0.34, 0.0, 0.34, -w + 0.12, w - 0.12]:
		var pr: PackedVector2Array = profile(yv)
		var q: Vector2 = pr[0].lerp(pr[1], 0.35)
		var ang: float = atan2(pr[0].y - pr[1].y, pr[1].x - pr[0].x)
		var len: float = 0.26 if absf(yv) < 0.4 else 0.09
		mb.add_rounded_box("plastic_black", g.P(q.x, yv, q.y + 0.003), Vector3(len, 0.006, 0.03), 0.6, 8, 2, Basis(Vector3.RIGHT, ang))
		if absf(yv) < 0.4:
			for k: int in range(8):
				var x: float = yv - len * 0.42 + len * 0.84 * float(k) / 7.0
				mb.add_rounded_box("interior_plastic", g.P(q.x, x, q.y + 0.0055), Vector3(0.004, 0.003, 0.028), 0.5, 4, 2, Basis(Vector3.RIGHT, ang))


# ================================================================ cluster

func build_cluster(mb: VGMeshBuilder) -> void:
	var drv: float = ctx.driver_x
	var z_g: float = g.gauge_z
	var f: Transform3D = face_frame(drv, z_g, 0.004)
	# The panel lies in the pod's recess: the flat face from under the brow
	# down to the recess floor (profile points 4 and 5), level across the pod.
	var pr: PackedVector2Array = profile(drv)
	var pa: Vector2 = pr[4]
	var pb: Vector2 = pr[5]
	var t_mid: float = clampf((pa.y - z_g) / maxf(pa.y - pb.y, 0.01), 0.0, 1.0)
	var pc: Vector2 = pa.lerp(pb, t_mid)
	var up: Vector3 = Vector3(0, pa.y - pb.y, pa.x - pb.x).normalized()
	var n: Vector3 = Vector3.RIGHT.cross(up).normalized()
	if n.z < 0.0:
		n = -n
	f = Transform3D(Basis(Vector3.RIGHT, up, n), g.P(pc.x, drv, pc.y))
	var wide: bool = type != T.UTILITARIAN
	var hw: float = 0.19 if wide else 0.17
	var hh: float = 0.062 if wide else 0.07
	# Narrow cabins: scale the whole panel to fit its recess.
	var k_fit: float = minf(1.0, (pod_half() - 0.012) / hw)
	hw *= k_fit
	hh *= k_fit
	var st: Array = seat(f, hw, hh, 0.002)
	f = st[0]
	n = f.basis.z
	up = f.basis.y
	# Dark backing plate set into the pod, with a housing back to the dash.
	var pids: Array[int] = []
	for cc: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		pids.append(mb.add_vertex("plastic_black", f * Vector3(cc.x * hw, cc.y * hh, 0.0), n, Vector2.ZERO))
	mb.add_tri_facing("plastic_black", pids[0], pids[1], pids[2], n)
	mb.add_tri_facing("plastic_black", pids[0], pids[2], pids[3], n)
	_skirt(mb, "plastic_black", f, hw, hh, 0.0)
	var gauges: Array = []
	match type:
		T.FLAT_TOP: # three in a row, the speedometer in the middle
			gauges = [[0.0, 0.0, 0.056, 215.0, true], [-0.12, -0.005, 0.04, 150.0, false], [0.12, -0.005, 0.04, 200.0, false]]
		T.UTILITARIAN: # big speedometer, four small dials around it
			gauges = [[-0.04, 0.0, 0.058, 205.0, true], [0.075, 0.03, 0.026, 120.0, false], [0.075, -0.028, 0.026, 40.0, false], [0.13, 0.03, 0.022, 150.0, false], [0.13, -0.028, 0.022, 20.0, false]]
		_: # speedometer and tachometer, fuel and temperature outboard
			gauges = [[-0.068, 0.0, 0.052, 215.0, true], [0.068, 0.0, 0.052, 160.0, true], [-0.152, -0.006, 0.03, 120.0, false], [0.152, -0.006, 0.03, 60.0, false]]
	for gi: int in range(gauges.size()):
		var gg: Array = gauges[gi]
		var c: Vector3 = f * Vector3(float(gg[0]) * k_fit, float(gg[1]) * k_fit, 0.0)
		var r: float = float(gg[2]) * k_fit
		var segs: int = 28
		# Shallow cup: the dial face sits 5 mm behind its bezel.
		g._disc(mb, "gauge_face", c + n * 0.001, n, Vector3.RIGHT, up, r, r, segs, true)
		var ring: PackedVector3Array = PackedVector3Array()
		var inner: PackedVector3Array = PackedVector3Array()
		for k: int in range(segs + 1):
			var a: float = TAU * float(k) / float(segs)
			var d: Vector3 = Vector3.RIGHT * cos(a) + up * sin(a)
			ring.append(c + d * (r + 0.002) + n * 0.007)
			inner.append(c + d * r + n * 0.001)
		mb.add_tube("chrome" if bool(gg[4]) and type != T.UTILITARIAN else "interior_trim_dark", ring, 0.003, 6, false, false)
		mb.add_grid("plastic_black", [ring, inner], [], false)
		# Printed scale: a 270 degree sweep of ticks, longer majors, and a red
		# zone on the tachometer.
		var big: bool = r > 0.04
		var nt: int = 25 if big else 9
		var red_from: int = 20 if (big and gi == 1 and type != T.FLAT_TOP) else nt
		for k2: int in range(nt):
			var ta: float = deg_to_rad(lerpf(225.0, -45.0, float(k2) / float(nt - 1)))
			var dir: Vector3 = Vector3.RIGHT * cos(ta) + up * sin(ta)
			var major: bool = k2 % (4 if big else 4) == 0
			var r0: float = r * (0.7 if major else 0.8)
			_tick(mb, "gauge_mark_red" if k2 >= red_from else "gauge_mark", c + n * 0.003 + dir * r0, c + n * 0.003 + dir * r * 0.9, n, r * (0.05 if major else 0.026))
		if big:
			for k3: int in range(41):
				var ta2: float = deg_to_rad(lerpf(225.0, -45.0, float(k3) / 40.0))
				var d2: Vector3 = Vector3.RIGHT * cos(ta2) + up * sin(ta2)
				var d3: Vector3 = Vector3.RIGHT * cos(ta2 - deg_to_rad(6.75)) + up * sin(ta2 - deg_to_rad(6.75))
				if k3 < 40:
					_tick(mb, "gauge_mark", c + n * 0.003 + d2 * r * 0.905, c + n * 0.003 + d3 * r * 0.905, n, r * 0.018)
		var na: float = deg_to_rad(float(gg[3]))
		var tip: Vector3 = c + (Vector3.RIGHT * cos(na) + up * sin(na)) * r * 0.82 + n * 0.0045
		mb.add_tube("gauge_needle", PackedVector3Array([c - (tip - c - n * 0.0045) * 0.18 + n * 0.0045, tip]), 0.0016 if r > 0.04 else 0.0012, 4)
		mb.add_tube("plastic_black", PackedVector3Array([c + n * 0.001, c + n * 0.006]), r * 0.13, 10)
	# Warning lamp strip under the dials.
	for k2: int in range(7):
		var lp: Vector3 = f * Vector3(lerpf(-0.07, 0.07, float(k2) / 6.0), -hh + 0.012, 0.001)
		mb.add_rounded_box(["display", "lamp_red_inner", "display", "lamp_amber", "display", "lamp_red_inner", "display"][k2], lp, Vector3(0.009, 0.006, 0.002), 0.5, 4, 2, f.basis)


## Flat printed mark from a to b on a face with normal n.
func _tick(mb: VGMeshBuilder, slot: String, a: Vector3, b: Vector3, n: Vector3, w: float) -> void:
	var d: Vector3 = (b - a).cross(n).normalized() * w * 0.5
	var ids: Array[int] = []
	for p: Vector3 in [a - d, a + d, b + d, b - d]:
		ids.append(mb.add_vertex(slot, p, n, Vector2.ZERO))
	mb.add_tri_facing(slot, ids[0], ids[1], ids[2], n)
	mb.add_tri_facing(slot, ids[0], ids[2], ids[3], n)


# ================================================================ centre stack

func build_stack(mb: VGMeshBuilder) -> void:
	# Every control sits in its own slot in one flat fascia panel laid on the
	# stack's plane: a dark pocket with the part set into it, front just proud.
	var length: float = stack_length()
	var vw: float = 0.085 if type != T.UTILITARIAN else 0.1
	var slots: Array = [] # [name, height]
	slots.append(["vents", 0.069])
	if spec.radio:
		slots.append(["radio", 0.06])
	slots.append(["climate", 0.065])
	slots.append(["cubby", 0.05])
	var d: float = 0.01
	var placed: Array = []
	for sl: Array in slots:
		var h: float = sl[1]
		if d + h + 0.012 > length:
			break
		placed.append([sl[0], d + h * 0.5, h])
		d += h + 0.014
	if placed.is_empty():
		return
	# Fascia: a trim panel the size of the slots, flush on the plane.
	var f_len: float = d
	var fascia_w: float = maxf(0.2, vw * 2.0 + 0.07)
	_box(mb, "interior_trim_dark", stack_frame(f_len * 0.5 - 0.004), Vector3.ZERO, Vector3(fascia_w + 0.02, f_len + 0.006, 0.004), 0.3, 10, 4)
	for pl: Array in placed:
		var c: float = pl[1]
		var h2: float = pl[2]
		match String(pl[0]):
			"vents":
				for sx: float in [-1.0, 1.0]:
					var vf: Transform3D = stack_frame(c, sx * (vw * 0.5 + 0.02), 0.006)
					_pocket(mb, stack_frame(c, sx * (vw * 0.5 + 0.02)), vw + 0.014, h2)
					_vent(mb, vf, vw, h2 - 0.014, 5)
				var hz: Transform3D = stack_frame(c, 0.0, 0.004)
				_pocket(mb, stack_frame(c), 0.026, 0.026)
				_box(mb, "plastic_black", hz, Vector3.ZERO, Vector3(0.024, 0.024, 0.008), 0.4, 6, 2)
				_box(mb, "lamp_red_inner", hz, Vector3(0, 0, 0.004), Vector3(0.015, 0.015, 0.003), 0.4, 6, 2)
			"radio":
				var rf: Transform3D = stack_frame(c)
				_pocket(mb, rf, 0.19, h2)
				_radio(mb, rf)
			"climate":
				var cf: Transform3D = stack_frame(c)
				_pocket(mb, cf, 0.19, h2)
				_climate(mb, cf)
			"cubby":
				var bf: Transform3D = stack_frame(c)
				_pocket(mb, bf, 0.17, h2)
				_box(mb, "interior_trim_dark", bf, Vector3.ZERO, Vector3(0.17, h2, 0.008), 0.5, 10, 2)
				_box(mb, "plastic_black", bf, Vector3(0, h2 * 0.25, 0.004), Vector3(0.05, 0.008, 0.004), 0.5, 6, 2)


## Air vent: bezel frame, dark duct and horizontal louvres with a thumb wheel.
func _vent(mb: VGMeshBuilder, f: Transform3D, w: float, h: float, slats: int) -> void:
	var b: float = 0.007
	_box(mb, "interior_trim_dark", f, Vector3(0, (h + b) * 0.5, 0), Vector3(w + b * 2.0, b, 0.012), 0.6, 8, 2)
	_box(mb, "interior_trim_dark", f, Vector3(0, -(h + b) * 0.5, 0), Vector3(w + b * 2.0, b, 0.012), 0.6, 8, 2)
	for sx: float in [-1.0, 1.0]:
		_box(mb, "interior_trim_dark", f, Vector3(sx * (w + b) * 0.5, 0, 0), Vector3(b, h, 0.012), 0.6, 4, 2)
	_box(mb, "plastic_black", f, Vector3(0, 0, -0.004), Vector3(w, h, 0.003), 0.2, 4, 2)
	for k: int in range(slats):
		var y: float = lerpf(-h * 0.5 + h / float(slats) * 0.5, h * 0.5 - h / float(slats) * 0.5, float(k) / float(slats - 1))
		_box(mb, "interior_plastic", f, Vector3(0, y, -0.001), Vector3(w - 0.002, 0.0025, 0.012), 0.5, 4, 2)
	_box(mb, "interior_plastic_light", f, Vector3(0, 0, 0.004), Vector3(0.008, 0.014, 0.01), 0.7, 6, 2)


## Head unit: faceplate, display, cassette slot, two knobs and preset keys.
func _radio(mb: VGMeshBuilder, f: Transform3D) -> void:
	_box(mb, "plastic_black", f, Vector3.ZERO, Vector3(0.19, 0.06, 0.012), 0.35, 10, 4)
	_box(mb, "display", f, Vector3(0, 0.011, 0.006), Vector3(0.075, 0.019, 0.002), 0.3, 6, 2)
	_box(mb, "interior_trim_dark", f, Vector3(0, -0.008, 0.0065), Vector3(0.1, 0.004, 0.002), 0.5, 6, 2)
	for sx: float in [-1.0, 1.0]:
		_knob(mb, f, Vector3(sx * 0.07, 0.006, 0.006), 0.011, 0.012, "plastic_black", false)
	for k: int in range(6):
		_box(mb, "interior_trim_dark", f, Vector3(-0.0475 + 0.019 * float(k), -0.021, 0.007), Vector3(0.015, 0.008, 0.004), 0.6, 6, 2)


## Climate panel: three dials (fan, temperature, vents) and two switches.
func _climate(mb: VGMeshBuilder, f: Transform3D) -> void:
	_box(mb, "interior_trim_dark", f, Vector3.ZERO, Vector3(0.19, 0.065, 0.01), 0.4, 10, 4)
	for k: int in range(3):
		_knob(mb, f, Vector3(-0.062 + 0.062 * float(k), 0.006, 0.005), 0.016, 0.014)
	for sx: float in [-1.0, 1.0]:
		_box(mb, "plastic_black", f, Vector3(sx * 0.031, -0.022, 0.006), Vector3(0.022, 0.009, 0.004), 0.6, 6, 2)
	_box(mb, "lamp_amber", f, Vector3(-0.031, -0.0185, 0.0085), Vector3(0.004, 0.002, 0.001), 0.5, 4, 2)


# ================================================================ dash details

func build_details(mb: VGMeshBuilder) -> void:
	var top: float = g.z_dash_top - (0.018 if type == T.FLAT_TOP else 0.0)
	# Outboard vents: round eyeballs on the softer dashes, square on the others.
	var vz: float = top - 0.075
	var w_end: float = g.inner_half_width(g.s_dash_face, vz) - 0.085
	for sx: float in [-1.0, 1.0]:
		var fs: Array = seat(face_frame(sx * w_end, vz), 0.052, 0.042, 0.004)
		var f: Transform3D = fs[0]
		_skirt(mb, "interior_plastic", f, 0.05, 0.042 if type in [T.TWIN_COWL, T.WRAP_AROUND] else 0.032, -0.004)
		if type in [T.TWIN_COWL, T.WRAP_AROUND]:
			var c: Vector3 = f.origin
			var n: Vector3 = f.basis.z
			var ring: PackedVector3Array = PackedVector3Array()
			for k: int in range(25):
				var a: float = TAU * float(k) / 24.0
				ring.append(c + (f.basis.x * cos(a) + f.basis.y * sin(a)) * 0.036)
			mb.add_tube("interior_trim_dark", ring, 0.006, 8, true, false)
			g._disc(mb, "plastic_black", c - n * 0.004, n, f.basis.x, f.basis.y, 0.032, 0.032, 20)
			mb.add_rounded_box("interior_plastic", c + n * 0.002, Vector3(0.05, 0.03, 0.03), 0.95, 12, 6, f.basis)
			for k2: int in range(3):
				_box(mb, "plastic_black", f, Vector3(0, -0.009 + 0.009 * float(k2), 0.014), Vector3(0.046, 0.002, 0.006), 0.5, 4, 2)
		else:
			_vent(mb, f, 0.1, 0.05, 4)
	if spec.glovebox:
		_glovebox(mb, top)
	# Light switch left of the column, ignition right of it.
	var drv: float = ctx.driver_x
	var lf: Transform3D = seat(face_frame(drv - g.lhd_sign * 0.27, top - 0.12), 0.02, 0.02, 0.002)[0]
	_skirt(mb, "interior_plastic", lf, 0.024, 0.024, 0.0)
	_knob(mb, lf, Vector3.ZERO, 0.017, 0.012)
	# Speaker grilles in the dash top corners.
	for sx2: float in [-1.0, 1.0]:
		var yy: float = sx2 * (w_end - 0.03)
		var pr: PackedVector2Array = profile(yy)
		var q: Vector2 = pr[1].lerp(pr[2], 0.5)
		var ang: float = atan2(pr[1].y - pr[2].y, pr[2].x - pr[1].x)
		mb.add_rounded_box("plastic_black", g.P(q.x, yy, q.y + 0.002), Vector3(0.11, 0.004, 0.07), 0.5, 8, 2, Basis(Vector3.RIGHT, -ang))


## Point on the dash face at (y, z) and its outward normal.
func _on_face(y: float, z: float) -> Array:
	var s0: float = g._dash_face_s(y, z)
	var p: Vector3 = g.P(s0, y, z)
	var q: Vector3 = g.P(g._dash_face_s(y, z + 0.01), y, z + 0.01)
	var n: Vector3 = Vector3.RIGHT.cross(q - p).normalized()
	if n.z < 0.0:
		n = -n
	return [p, n]


## Glovebox: a lid that follows the dash face exactly, outlined by a dark
## shut line, with a recessed handle at its top edge.
func _glovebox(mb: VGMeshBuilder, top: float) -> void:
	var gy: float = ctx.passenger_x
	var gz: float = top - 0.215
	var w: float = 0.36
	var h: float = 0.15
	var nu: int = 14
	var nv: int = 6
	var rows: Array = []
	for j: int in range(nv + 1):
		var z: float = gz + h * 0.5 - h * float(j) / float(nv)
		var row: PackedVector3Array = PackedVector3Array()
		for i: int in range(nu + 1):
			var o: Array = _on_face(gy - w * 0.5 + w * float(i) / float(nu), z)
			row.append((o[0] as Vector3) + (o[1] as Vector3) * 0.0015)
		rows.append(row)
	g._emit_oriented_grid(mb, "interior_plastic", rows, Vector3(0, 0, 1))
	var edge: PackedVector3Array = PackedVector3Array()
	var corners: Array = [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for k: int in range(4):
		var c0: Vector2 = corners[k]
		var c1: Vector2 = corners[(k + 1) % 4]
		for m: int in range(8):
			var c: Vector2 = c0.lerp(c1, float(m) / 8.0)
			var o2: Array = _on_face(gy + c.x * (w * 0.5 + 0.002), gz + c.y * (h * 0.5 + 0.002))
			edge.append((o2[0] as Vector3) + (o2[1] as Vector3) * 0.0008)
	mb.add_tube("plastic_black", edge, 0.0022, 4, true, false)
	var hf: Array = _on_face(gy, gz + h * 0.5 - 0.03)
	var hn: Vector3 = hf[1]
	var hup: Vector3 = hn.cross(Vector3.RIGHT).normalized() * -1.0
	if hup.y < 0.0:
		hup = -hup
	var f: Transform3D = Transform3D(Basis(Vector3.RIGHT, hup, hn), hf[0])
	_box(mb, "plastic_black", f, Vector3(0, 0, 0.0), Vector3(0.09, 0.024, 0.005), 0.6, 8, 2)
	_box(mb, "chrome" if type != T.UTILITARIAN else "interior_trim_dark", f, Vector3(0, 0.002, 0.003), Vector3(0.06, 0.012, 0.004), 0.6, 8, 2)


# ================================================================ steering

func build_steering(mb: VGMeshBuilder) -> void:
	var drv: float = ctx.driver_x
	var tilt: float = deg_to_rad(26.0 if type != T.UTILITARIAN else 34.0)
	var center: Vector3 = g.P(g.wheel_s, drv, g.wheel_z)
	var n: Vector3 = Vector3(0, sin(tilt), cos(tilt)) # toward the driver
	var right: Vector3 = Vector3.RIGHT
	var up: Vector3 = n.cross(right).normalized()
	if up.y < 0.0:
		up = -up
	var R: float = spec.steering_wheel_diameter * 0.5
	var lod0: bool = ctx.lod == 0
	# Rim: thicker at the hand positions, thumb grips beside the upper spokes.
	var segs: int = 56 if lod0 else 28
	var ring: PackedVector3Array = PackedVector3Array()
	var radii: PackedFloat32Array = PackedFloat32Array()
	for k: int in range(segs):
		var a: float = TAU * float(k) / float(segs)
		ring.append(center + (right * cos(a) + up * sin(a)) * R)
		var grip: float = exp(-pow((absf(cos(a)) - 0.97) / 0.05, 2.0)) * 0.003
		var thumb: float = exp(-pow(fposmod(absf(a - PI * 0.5) - 0.62, TAU) / 0.08, 2.0)) * 0.0
		radii.append(0.0148 + 0.0018 * absf(cos(a)) + grip + thumb)
	mb.add_tube("vinyl", ring, 0.016, 14 if lod0 else 8, true, false, radii)
	# Spokes: tapered, lofted from the hub to the rim.
	var spoke_angles: Array = [0.0, PI, -PI * 0.5] if spec.steering_spokes == 3 else ([0.0, PI] if spec.steering_spokes == 2 else [PI * 0.2, PI * 0.8, -PI * 0.25, -PI * 0.75])
	for a2: float in spoke_angles:
		var dir: Vector3 = right * cos(a2) + up * sin(a2)
		var side: Vector3 = n.cross(dir).normalized()
		var p0: Vector3 = center + dir * 0.06 - n * 0.03
		var p1: Vector3 = center + dir * (R - 0.004) - n * 0.003
		var wide: float = 0.05 if a2 < -1.0 else 0.04
		var sp: Callable = func(t: float) -> Array:
			return VGSeatBuilder.section(lerpf(wide * 0.5, 0.012, t), lerpf(0.02, 0.012, t), 0.0, [], 12, 3.0)
		var axis: Vector3 = (p1 - p0)
		VGSeatBuilder.sweep(mb, p0 - n * 0.008, side, n, axis.normalized(), axis.length(), 6, sp, 0.0, ["interior_plastic", "interior_plastic", "interior_plastic"])
	# Airbag pad: a soft superellipse pillow on the hub.
	var hub_w: float = 0.075 if spec.steering_spokes != 2 else 0.065
	var hub: Callable = func(t: float) -> Array:
		return VGSeatBuilder.section(hub_w * lerpf(0.86, 1.0, sin(t * PI)), 0.05, 0.0, [], 24 if lod0 else 12, 3.5)
	VGSeatBuilder.sweep(mb, center - n * 0.045 - up * 0.055, right, n, up, 0.115, 10 if lod0 else 5, hub, 0.22, ["interior_plastic", "interior_plastic", "interior_plastic"])
	mb.add_rounded_box("badge", center + n * 0.007 + up * 0.002, Vector3(0.026, 0.016, 0.004), 0.8, 8, 2, Basis(right, up, n))
	# Column with a shroud that narrows into the dash.
	var col_end: Vector3 = g.P(g.s_dash_face - 0.05, drv, g.z_dash_top - 0.13)
	var cdir: Vector3 = (col_end - (center - n * 0.07)).normalized()
	var cside: Vector3 = Vector3.RIGHT
	var cup: Vector3 = cdir.cross(cside).normalized()
	if cup.y < 0.0:
		cup = -cup
	var shroud: Callable = func(t: float) -> Array:
		return VGSeatBuilder.section(lerpf(0.05, 0.064, t), lerpf(0.085, 0.11, t), 0.0, [], 18 if lod0 else 10, 3.0)
	var c0: Vector3 = center - n * 0.075
	var slen: float = minf(c0.distance_to(col_end) + 0.06, 0.3)
	VGSeatBuilder.sweep(mb, c0 - cup * 0.045, cside, cup, cdir, slen, 6, shroud, 0.06, ["interior_trim_dark", "interior_trim_dark", "interior_trim_dark"])
	mb.add_tube("interior_trim_dark", PackedVector3Array([center - n * 0.03, c0 + cdir * 0.02]), 0.024, 12)
	# Stalks with thicker ends, ignition barrel on the right of the shroud.
	for sx: float in [-1.0, 1.0]:
		var sp0: Vector3 = c0 + cdir * 0.035 + cside * sx * 0.045 + cup * 0.02
		var sp1: Vector3 = sp0 + cside * sx * 0.09 - cup * 0.01 + n * 0.015
		mb.add_tube("plastic_black", PackedVector3Array([sp0, sp1]), 0.0055, 8)
		mb.add_tube("plastic_black", PackedVector3Array([sp1, sp1 + (sp1 - sp0).normalized() * 0.035]), 0.0075, 10)
	var ig: Vector3 = c0 + cdir * 0.1 + cside * 0.066 + cup * 0.025
	mb.add_tube("chrome", PackedVector3Array([ig, ig + Vector3.RIGHT * 0.006]), 0.013, 14)
	mb.add_rounded_box("metal_dark", ig + Vector3.RIGHT * 0.012, Vector3(0.006, 0.02, 0.006), 0.5, 4, 2)
