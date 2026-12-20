class_name VGTrimGenerator
extends RefCounted
## Parts hung on the sides and roof: mirrors, door handles, antenna, roof rails,
## running boards and the pickup's tailgate handle.

const HANDLE_W: float = 0.150
const HANDLE_H: float = 0.056

var x: VGExteriorGenerator
var f: VGFasciaGenerator
var ctx: VGBuildContext
var shape: VGBodyShape
var ext: VGExteriorSpec


func _init(helpers: VGExteriorGenerator, fascia: VGFasciaGenerator) -> void:
	x = helpers
	f = fascia
	ctx = x.ctx
	shape = x.shape
	ext = x.ext


## Handle centres as (station, height), front door first.
static func handle_spots(sh: VGBodyShape, def: VehicleDefinition) -> Array[Vector2]:
	var s_bc: float = (sh.s_b0 + sh.s_b1) * 0.5
	var at: Array[float] = [s_bc - 0.15]
	if def.door_count >= 4:
		var ra: Dictionary = sh.arches[1]
		if def.exterior.sliding_door and not sh.extra_pillars.is_empty() and sh.extra_pillars[0] < float(ra["s"]) - float(ra["r"]) - 0.05:
			at.append(s_bc + 0.15) # a sliding door opens from its front edge
		else:
			at.append(minf(sh.s_door_end, float(ra["s"]) - 0.02) - 0.15)
	var out: Array[Vector2] = []
	for s: float in at:
		out.append(Vector2(s, sh.belt_z(s) - 0.085))
	return out


static func handle_outline(c: Vector2) -> PackedVector2Array:
	return VGExteriorGenerator.rrect(c.x, c.y, HANDLE_W, HANDLE_H, HANDLE_H * 0.46, 5)


static func tailgate_outline(lay: VGFasciaLayout) -> PackedVector2Array:
	return VGExteriorGenerator.rrect(0.0, lay.r_top - 0.085, 0.22, 0.07, 0.016, 4)


func build(mb: VGMeshBuilder) -> void:
	f.mb = mb
	_mirrors(mb)
	if ctx.lod <= 1:
		_door_handles(mb)
		if shape.has_bed and not shape.is_chassis_cab:
			_tailgate_handle(mb)
	if ext.roof_rails and not shape.has_bed:
		_roof_rails(mb)
	if ext.running_boards:
		_running_boards(mb)
	if ext.antenna and ctx.lod == 0 and not ctx.damage.missing_antenna:
		_antenna(mb)


# ---------------------------------------------------------------- mirrors

func _mirrors(mb: VGMeshBuilder) -> void:
	var s_m: float = lerpf(shape.s_cowl, shape.s_side0, 0.55) + 0.05
	var row: float = float(VGBodyShape.ROW_BELT) + 0.6
	var truck: bool = ext.mirror_style == VGExteriorSpec.MirrorStyle.TRUCK
	var shell: String = "plastic_black" if truck or ext.cladding == 1 else "paint"
	for side: float in [1.0, -1.0]:
		if side == ctx.damage.missing_mirror:
			x._mirror_stub(mb, s_m, row, side)
			continue
		var base: Dictionary = shape.sample(s_m, row, side)
		var bp: Vector3 = base["pos"]
		var lat: Vector3 = Vector3(side, 0, 0)
		var size: Vector3 = Vector3(0.17, 0.27, 0.085) if truck else Vector3(0.205, 0.128, 0.105)
		var c: Vector3 = bp + lat * (0.085 + size.x * 0.5) + Vector3(0, size.y * 0.5 - 0.012, 0.035)
		var basis: Basis = Basis(Vector3.UP, deg_to_rad(-9.0 * side))
		_shell(mb, shell, c, size, basis, side)
		# Arms run from a flared foot on the door into the underside of the shell.
		var feet: Array[float] = [0.0]
		if truck:
			feet = [0.0, 0.045] # both on the door: higher up is glass
		for up: float in feet:
			var foot: Vector3 = shape.sample(s_m, shape.row_at_height(s_m, bp.y + up) if up > 0.0 else row, side)["pos"]
			var end: Vector3 = c + Vector3(-side * size.x * 0.28, -size.y * 0.30 + up, 0.0)
			var path: PackedVector3Array = PackedVector3Array()
			var radii: PackedFloat32Array = PackedFloat32Array()
			for k: int in range(7):
				var t: float = float(k) / 6.0
				path.append((foot - lat * 0.012).lerp(end, t) + Vector3(0, -0.006 * sin(t * PI), 0))
				radii.append(lerpf(0.020, 0.017, t) + 0.018 * pow(1.0 - t, 5.0) if not truck else 0.013 + 0.012 * pow(1.0 - t, 5.0))
			mb.add_tube(shell, path, 0.02, 12, false, true, radii)


## Closed housing: a deep rim around the glass, a full body and a rounded nose.
func _shell(mb: VGMeshBuilder, slot: String, c: Vector3, size: Vector3, basis: Basis, side: float) -> void:
	var o: PackedVector2Array = PackedVector2Array()
	var n: int = 32 if ctx.lod == 0 else 16
	for k: int in range(n):
		var a: float = TAU * float(k) / float(n) - PI * 0.5
		var u: float = signf(cos(a)) * pow(absf(cos(a)), 0.48)
		var v: float = signf(sin(a)) * pow(absf(sin(a)), 0.48)
		# Lower outer corner is cut away, the top edge falls slightly outboard.
		var out: float = clampf(u, 0.0, 1.0)
		v *= 1.0 - 0.10 * out - (0.10 * out if v < 0.0 else 0.0)
		o.append(Vector2(u * size.x * 0.5 * side, v * size.y * 0.5))
	var prof: Array[Vector2] = [Vector2(0.40, 0.885), Vector2(0.485, 0.90), Vector2(0.5, 0.93), Vector2(0.485, 0.965), Vector2(0.42, 0.985), Vector2(0.25, 1.0), Vector2(0.05, 0.985), Vector2(-0.15, 0.93), Vector2(-0.30, 0.83), Vector2(-0.41, 0.67), Vector2(-0.475, 0.45), Vector2(-0.498, 0.2), Vector2(-0.5, 0.02)]
	var rows: Array = []
	var nrows: Array = []
	for j: int in range(prof.size()):
		var d: Vector2 = prof[mini(j + 1, prof.size() - 1)] - prof[maxi(j - 1, 0)]
		d = Vector2(d.x * size.z, d.y * minf(size.x, size.y) * 0.5).normalized()
		var row: PackedVector3Array = PackedVector3Array()
		var nr: PackedVector3Array = PackedVector3Array()
		for k: int in range(n + 1):
			var q: Vector2 = o[k % n] * prof[j].y
			var tan: Vector2 = o[(k + 1) % n] - o[(k + n - 1) % n]
			var e: Vector2 = Vector2(tan.y, -tan.x).normalized()
			if e.dot(o[k % n]) < 0.0:
				e = -e
			row.append(c + basis * Vector3(q.x, q.y, prof[j].x * size.z))
			nr.append((basis * (Vector3(e.x, e.y, 0.0) * -d.x + Vector3(0, 0, d.y))).normalized())
		rows.append(row)
		nrows.append(nr)
	for j: int in range(rows.size() - 1):
		var ids: Array[int] = []
		for r: int in [j, j + 1]:
			for k: int in range(n + 1):
				ids.append(mb.add_vertex(slot, (rows[r] as PackedVector3Array)[k], (nrows[r] as PackedVector3Array)[k], Vector2(k, r)))
		for k: int in range(n):
			var want: Vector3 = (nrows[j] as PackedVector3Array)[k] + (nrows[j + 1] as PackedVector3Array)[k + 1]
			mb.add_tri_facing(slot, ids[k], ids[k + 1], ids[n + 2 + k], want)
			mb.add_tri_facing(slot, ids[k], ids[n + 2 + k], ids[n + 1 + k], want)
	# Glass sits inside the rim.
	var gn: Vector3 = basis * Vector3(0, 0, 1)
	var gc: Vector3 = c + basis * Vector3(0, 0, size.z * 0.43)
	var mid: int = mb.add_vertex("mirror_glass", gc, gn, Vector2(0.5, 0.5))
	var g: Array[int] = []
	for q: Vector2 in o:
		g.append(mb.add_vertex("mirror_glass", gc + basis * Vector3(q.x * 0.9, q.y * 0.9, 0), gn, q))
	for k: int in range(n):
		mb.add_tri_facing("mirror_glass", mid, g[k], g[(k + 1) % n], gn)


# ---------------------------------------------------------------- handles

func _door_handles(mb: VGMeshBuilder) -> void:
	var spots: Array[Vector2] = handle_spots(shape, ctx.def)
	var flap: bool = ext.handle_style != VGExteriorSpec.HandleStyle.PULL_BAR
	var slot: String = "paint"
	if ext.handle_style == VGExteriorSpec.HandleStyle.FLAP or ext.cladding == 1:
		slot = "plastic_black"
	elif ext.chrome_window_trim:
		slot = "chrome"
	for si: int in range(2):
		var side: float = 1.0 if si == 0 else -1.0
		for i: int in range(spots.size()):
			var c: Vector2 = spots[i]
			f._opening(2 + si, handle_outline(c), 0.016, "paint" if slot == "paint" else slot, "paint" if slot == "paint" else slot)
			if flap:
				x.patch(mb, x.surf(2 + si), VGExteriorGenerator.rrect(c.x, c.y + 0.006, HANDLE_W * 0.9, HANDLE_H * 0.62, HANDLE_H * 0.28, 5), -0.003, slot, "", 3, 0.003)
			else:
				# Grab bar bridging the recess.
				var path: Array = []
				for k: int in range(13):
					var t: float = float(k) / 12.0 * 2.0 - 1.0
					var s: Dictionary = x._surf_at(x.surf(2 + si), side, Vector2(c.x + t * HANDLE_W * 0.60, c.y + 0.004))
					var lift: float = -0.004 + 0.016 * sqrt(maxf(0.0, 1.0 - pow(absf(t), 4.0)))
					path.append({"pos": (s["pos"] as Vector3) + (s["normal"] as Vector3) * lift, "normal": s["normal"]})
				x.strip(mb, path, 0.027, 0.010, slot)
			if i == 0:
				var k2: Dictionary = x._surf_at(x.surf(2 + si), side, Vector2(c.x + HANDLE_W * 0.5 + 0.022, c.y))
				var kp: Vector3 = k2["pos"]
				var kn: Vector3 = k2["normal"]
				mb.add_tube("metal_bare", PackedVector3Array([kp - kn * 0.003, kp + kn * 0.0025]), 0.009, 12)


func _tailgate_handle(mb: VGMeshBuilder) -> void:
	var o: PackedVector2Array = tailgate_outline(f.lay)
	f._opening(1, o, 0.02, "plastic_black", "plastic_black")
	f._surround(1, o, 0.010, 0.003, "plastic_black")
	var c: Vector2 = Vector2(0.0, f.lay.r_top - 0.078)
	x.patch(mb, x.surf(1), VGExteriorGenerator.rrect(c.x, c.y, 0.19, 0.036, 0.010, 3), -0.003, "plastic_black", "", 3, 0.003)


# ---------------------------------------------------------------- roof and sills

func _roof_rails(mb: VGMeshBuilder) -> void:
	var s0: float = shape.s_roof_front + 0.22
	var s1: float = shape.s_roof_rear - 0.14
	if s1 - s0 < 0.6:
		return
	var slot: String = "metal_bare" if ext.cladding != 1 else "plastic_black"
	for side: float in [1.0, -1.0]:
		var path: PackedVector3Array = PackedVector3Array()
		var n: int = 26
		for k: int in range(n + 1):
			var t: float = float(k) / float(n)
			var s: float = lerpf(s0, s1, t)
			var p: Vector3 = _roof_at(s, side)
			var e: float = clampf(minf(t, 1.0 - t) * (s1 - s0) / 0.11, 0.0, 1.0)
			path.append(p + Vector3(0, 0.046 * sqrt(1.0 - (1.0 - e) * (1.0 - e)) - 0.004, 0))
		mb.add_tube(slot, path, 0.0135, 10)
		for t2: float in [0.0, 0.5, 1.0]:
			var sf: float = lerpf(s0 + 0.03, s1 - 0.03, t2)
			mb.add_rounded_box("plastic_black", _roof_at(sf, side) + Vector3(0, 0.016, 0), Vector3(0.026, 0.044, 0.09 if t2 != 0.5 else 0.06), 0.7, 8, 4)


func _roof_at(s: float, side: float) -> Vector3:
	var edge: Vector3 = shape.sample(s, float(VGBodyShape.ROW_P3), side)["pos"]
	return shape.top_point(s, side * (absf(edge.x) - 0.045))["pos"]


func _running_boards(mb: VGMeshBuilder) -> void:
	var fa: Dictionary = shape.arches[0]
	var ra: Dictionary = shape.arches[1]
	var s0: float = float(fa["s"]) + float(fa["r"]) + 0.07
	var s1: float = (float(ra["s"]) - float(ra["r"]) if not shape.cab_wall else shape.s_roof_rear) - 0.07
	var sm: float = (s0 + s1) * 0.5
	var z: float = shape.c_lo.eval(sm) + 0.005
	var w: float = 0.15
	for side: float in [1.0, -1.0]:
		var c: Vector3 = shape.to_vehicle(sm, side * (shape.half_w - 0.015), z)
		mb.add_rounded_box("plastic_black", c, Vector3(w, 0.045, s1 - s0), 0.7, 12, 6)
		for k: int in range(5):
			mb.add_rounded_box("rubber", c + Vector3(side * (0.012 + float(k) * 0.011), 0.0225, 0), Vector3(0.005, 0.004, s1 - s0 - 0.10), 0.4, 4, 2)


func _antenna(mb: VGMeshBuilder) -> void:
	match ext.antenna_style:
		0: # mast on the right front fender
			var b: Dictionary = shape.sample(lerpf(shape.s_hood, shape.s_cowl, 0.86), float(VGBodyShape.ROW_P3) - 1.6, 1.0)
			_mast(mb, b, 0.50, 0.10)
		1: # short whip at the rear of the roof
			_mast(mb, shape.top_point((shape.s_roof_rear if shape.has_bed else shape.s_roof_rear - 0.12), 0.0), 0.20, 0.85)
		2:
			var tp: Dictionary = shape.top_point(shape.s_roof_rear - 0.14, 0.0)
			var basis: Basis = Basis(Quaternion(Vector3.UP, tp["normal"]))
			var rows: Array = []
			for k: int in range(9):
				var t: float = float(k) / 8.0
				var h: float = 0.050 * sin(t * PI * 0.62) * (1.0 if t < 0.9 else 0.7)
				var w: float = 0.017 * sqrt(maxf(0.0, 1.0 - pow(absf(t * 2.0 - 1.0), 3.0))) + 0.0005
				var row: PackedVector3Array = PackedVector3Array()
				for j: int in range(9):
					var a: float = PI * float(j) / 8.0
					row.append((tp["pos"] as Vector3) + basis * Vector3(cos(a) * w, pow(sin(a), 1.4) * h - 0.002, (t - 0.5) * 0.13))
				rows.append(row)
			mb.add_grid("paint", rows, [], true)


func _mast(mb: VGMeshBuilder, at: Dictionary, length: float, lean: float) -> void:
	var p: Vector3 = at["pos"]
	var dir: Vector3 = Vector3(0, 1, lean).normalized()
	mb.add_tube("plastic_black", PackedVector3Array([p - dir * 0.006, p + dir * 0.012, p + dir * 0.026]), 0.011, 10, false, true, PackedFloat32Array([0.014, 0.012, 0.006]))
	mb.add_tube("metal_dark", PackedVector3Array([p + dir * 0.02, p + dir * length]), 0.0024, 6)
