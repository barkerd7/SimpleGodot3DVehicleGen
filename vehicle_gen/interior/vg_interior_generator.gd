class_name VGInteriorGenerator
extends RefCounted
## Interior architecture and components.
##
## Architecture: the cabin trim (door panels, pillar trims, headliner) is an
## inward offset of the exterior skin over the cabin stations, with real
## openings and reveal walls at every window, so interior and exterior can
## never disagree. Floor, firewall and rear bulkhead are fitted to the inner
## shell's width. Components (dashboard, cluster, seats, steering, console,
## pedals, mirrors, visors, belts, parcel shelf) are placed from the shared
## cabin layout in VGBuildContext (H-points, driver side, floor height).

var ctx: VGBuildContext
var shape: VGBodyShape
var spec: VGInteriorSpec
var body_gen: VGBodyGenerator

# Derived cabin landmarks (body frame s / z in meters).
var s_dash_face: float
var z_dash_top: float
var z_dash_belt: float # beltline height at the dash (windshield base)
var wheel_s: float
var wheel_z: float
var gauge_z: float
var h_point_z: float
var lhd_sign: float
var cockpit: VGCockpit


func _init(build_ctx: VGBuildContext) -> void:
	ctx = build_ctx
	shape = ctx.shape
	spec = ctx.def.interior
	body_gen = VGBodyGenerator.new(shape, ctx.def)
	body_gen._classify_all()
	s_dash_face = ctx.front_seat_s - 0.62
	h_point_z = ctx.h_point_z
	z_dash_belt = shape.belt_z(s_dash_face) + 0.035
	# Tall cabs (vans, trucks) have a beltline far above the seat: keep the dash
	# top at a reachable height and let its top slope up to the windshield.
	z_dash_top = minf(z_dash_belt, h_point_z + 0.46)
	_place_wheel_and_gauges()
	lhd_sign = -1.0 if spec.left_hand_drive else 1.0
	cockpit = VGCockpit.new(self)


func build(mb: VGMeshBuilder) -> void:
	# LOD policy: LOD0 everything; LOD1 drops small controls/details;
	# LOD2 keeps only the silhouette-relevant masses seen through glass.
	var lod: int = ctx.lod
	_inner_shell(mb)
	_floor(mb)
	if lod <= 1:
		_bulkheads(mb)
	cockpit.build_dash(mb)
	if lod == 0:
		cockpit.build_cluster(mb)
		cockpit.build_stack(mb)
		cockpit.build_details(mb)
	cockpit.build_steering(mb)
	var trim: VGCabinTrim = VGCabinTrim.new(self)
	if spec.center_console and lod <= 1:
		trim.console(mb)
	if lod == 0:
		trim.floor_mats(mb)
	if lod == 0:
		_pedals(mb)
	_front_seats(mb)
	if spec.seat_rows >= 2:
		_rear_seat(mb)
	if lod == 0:
		trim.doors(mb)
		trim.roof(mb)
	if spec.seatbelts and lod == 0:
		_belts(mb)
	if spec.rear_parcel_shelf and lod <= 1:
		_parcel_shelf(mb)


## Steering wheel and gauge heights chosen together so the driver's sight line
## to the gauges passes through the upper opening of the wheel (between the hub
## and the top of the rim), as in a real car.
func _place_wheel_and_gauges() -> void:
	var R: float = spec.steering_wheel_diameter * 0.5
	var s_e: float = ctx.front_seat_s - 0.08
	var z_e: float = h_point_z + 0.58
	wheel_s = ctx.front_seat_s - 0.40
	wheel_z = h_point_z + 0.38
	var s_g: float = s_dash_face + 0.03
	var aim: float = 0.62 * R # sight line height above the wheel center
	var k: float = (s_g - s_e) / (wheel_s - s_e)
	var z_g: float = z_e + (wheel_z + aim - z_e) * k
	var z_g_max: float = z_dash_top - 0.045
	if z_g > z_g_max:
		# Gauges cannot go that high: lower the wheel instead (not into the knees).
		z_g = z_g_max
		wheel_z = maxf(z_e + (z_g - z_e) / k - aim, h_point_z + 0.30)
	gauge_z = clampf(z_g, z_dash_top - 0.14, z_g_max)


func z_of(s: float) -> float:
	return ctx.s_to_z(s)


func P(s: float, y: float, z: float) -> Vector3:
	return Vector3(y, z, ctx.s_to_z(s))


## Inner half-width of the cabin trim at (s, z).
func inner_half_width(s: float, z: float) -> float:
	return shape.half_width_at(s, z) - _thickness_at_row(shape.row_at_height(s, z))


## Height of the headliner surface (inner roof) above a body-frame point.
func _headliner_z(s: float, y: float) -> float:
	return (shape.top_point(s, y)["pos"] as Vector3).y - _thickness_at_row(float(VGBodyShape.ROW_TOP))


func _thickness_at_row(r: float) -> float:
	var belt: float = float(VGBodyShape.ROW_BELT)
	var p3: float = float(VGBodyShape.ROW_P3)
	if r <= belt:
		return 0.075
	if r <= p3:
		return lerpf(0.075, 0.035, (r - belt) / (p3 - belt))
	return 0.032


# ======================================================== architecture

func _inner_shell(mb: VGMeshBuilder) -> void:
	var st: PackedFloat32Array = shape.stations
	var nc: int = shape.full_columns()
	var i0: int = 0
	var i1: int = st.size() - 1
	# The trim must cover everything visible through the glass, or the
	# single-sided body skin shows the sky from inside (pale wedges behind the
	# rear seat). Hatch bodies: the whole cargo area to the tailgate. Others:
	# the C-pillars and the backlight surround, above the beltline.
	var s_end: float = shape.L
	if not shape.is_two_box:
		s_end = maxf(ctx.cabin_rear_s, minf(shape.s_bl1_frame + 0.06, shape.s_cab_end - 0.01))
	for i: int in range(st.size()):
		if st[i] <= ctx.cabin_front_s:
			i0 = i
		if st[i] >= s_end:
			i1 = i
			break
	var maps: Dictionary = {}
	for i: int in range(i0, i1):
		for j: int in range(nc - 1):
			var c: int = body_gen.cell(i, j)
			var r: int = mini(VGBodyShape.half_row(j), VGBodyShape.half_row(j + 1))
			var pa: Vector3 = (shape.grid[i] as PackedVector3Array)[j]
			var pb: Vector3 = (shape.grid[i] as PackedVector3Array)[j + 1]
			if minf(pa.y, pb.y) < ctx.floor_y - 0.12:
				continue
			if shape.stations[i] >= ctx.cabin_rear_s and not shape.is_two_box and r < VGBodyShape.ROW_BELT:
				continue
			if c == VGBodyGenerator.Cell.NONE:
				continue
			if c == VGBodyGenerator.Cell.GLASS:
				_inner_reveals(mb, i, j)
				continue
			var slot: String = "interior_plastic"
			if r >= VGBodyShape.ROW_P3:
				slot = "headliner"
			elif r >= VGBodyShape.ROW_BELT:
				slot = "interior_plastic_light"
			elif r >= VGBodyShape.ROW_BELT - 5:
				slot = "upholstery_insert" if r < VGBodyShape.ROW_BELT - 1 else "interior_plastic"
			if not maps.has(slot):
				maps[slot] = {}
			var m: Dictionary = maps[slot]
			var a: int = _inner_vertex(mb, slot, m, i, j)
			var b: int = _inner_vertex(mb, slot, m, i + 1, j)
			var cc: int = _inner_vertex(mb, slot, m, i + 1, j + 1)
			var d: int = _inner_vertex(mb, slot, m, i, j + 1)
			var s: VGMeshBuilder.Surface = mb.surface(slot)
			mb.add_tri_facing(slot, a, b, cc, s.normals[a])
			mb.add_tri_facing(slot, a, cc, d, s.normals[a])


func _inner_point(i: int, j: int) -> Vector3:
	var p: Vector3 = (shape.grid[i] as PackedVector3Array)[j]
	var n: Vector3 = (shape.grid_normals[i] as PackedVector3Array)[j]
	return p - n * _thickness_at_row(float(VGBodyShape.half_row(j)))


func _inner_vertex(mb: VGMeshBuilder, slot: String, m: Dictionary, i: int, j: int) -> int:
	var key: int = i * 1000 + j
	if m.has(key):
		return m[key]
	var n: Vector3 = (shape.grid_normals[i] as PackedVector3Array)[j]
	var p: Vector3 = _inner_point(i, j)
	var idx: int = mb.add_vertex(slot, p, -n, Vector2(shape.stations[i] * 2.0, p.y * 2.0))
	m[key] = idx
	return idx


## Walls from the glass (inset from the skin) to the inner trim, on every
## glass-cell edge bordering a non-glass cell: window reveals seen from inside.
func _inner_reveals(mb: VGMeshBuilder, i: int, j: int) -> void:
	var edges: Array = []
	if body_gen.cell(i - 1, j) != VGBodyGenerator.Cell.GLASS:
		edges.append([Vector2i(i, j), Vector2i(i, j + 1)])
	if body_gen.cell(i + 1, j) != VGBodyGenerator.Cell.GLASS:
		edges.append([Vector2i(i + 1, j), Vector2i(i + 1, j + 1)])
	if body_gen.cell(i, j - 1) != VGBodyGenerator.Cell.GLASS:
		edges.append([Vector2i(i, j), Vector2i(i + 1, j)])
	if body_gen.cell(i, j + 1) != VGBodyGenerator.Cell.GLASS:
		edges.append([Vector2i(i, j + 1), Vector2i(i + 1, j + 1)])
	var cell_center: Vector3 = Vector3.ZERO
	for c: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
		cell_center += _inner_point(c.x, c.y)
	cell_center /= 4.0
	for e: Array in edges:
		var c0: Vector2i = e[0]
		var c1: Vector2i = e[1]
		var g0: Vector3 = body_gen._glass_point(c0.x, c0.y)
		var g1: Vector3 = body_gen._glass_point(c1.x, c1.y)
		var n0: Vector3 = _inner_point(c0.x, c0.y)
		var n1: Vector3 = _inner_point(c1.x, c1.y)
		var f: Vector3 = (g1 - g0).cross(n0 - g0).normalized()
		if f.dot(cell_center - (n0 + n1) * 0.5) < 0.0:
			f = -f
		var a: int = mb.add_vertex("interior_trim_dark", g0, f, Vector2.ZERO)
		var b: int = mb.add_vertex("interior_trim_dark", g1, f, Vector2(1, 0))
		var c: int = mb.add_vertex("interior_trim_dark", n1, f, Vector2(1, 1))
		var d: int = mb.add_vertex("interior_trim_dark", n0, f, Vector2(0, 1))
		mb.add_tri_facing("interior_trim_dark", a, b, c, f)
		mb.add_tri_facing("interior_trim_dark", a, c, d, f)


func _floor(mb: VGMeshBuilder) -> void:
	# Carpeted floor with a transmission tunnel and footwell slope to the toe board.
	var s0: float = s_dash_face - 0.25
	# Hatch bodies: the floor runs on as the cargo floor to the tailgate.
	var s1: float = shape.L - 0.12 if shape.is_two_box else ctx.cabin_rear_s
	var ns: int = 22 if shape.is_two_box else 16
	var ny: int = 15
	var rows: Array = []
	for i: int in range(ns + 1):
		var s: float = lerpf(s0, s1, float(i) / float(ns))
		var w: float = inner_half_width(s, ctx.floor_y + 0.04) - 0.005
		var toe: float = smoothstep(s0 + 0.35, s0, s) * 0.18
		var row: PackedVector3Array = PackedVector3Array()
		for k: int in range(ny + 1):
			var y: float = lerpf(-w, w, float(k) / float(ny))
			var tunnel: float = 0.13 * exp(-pow(y / 0.13, 4.0)) * (1.0 - smoothstep(s1 - 0.5, s1, s) * 0.6)
			row.append(P(s, y, ctx.floor_y + tunnel + toe))
		rows.append(row)
	mb.add_grid("carpet", rows, [], true)


func _bulkheads(mb: VGMeshBuilder) -> void:
	# Firewall below the dash, from the toe board up to the dash underside.
	var s_fw: float = s_dash_face - 0.26
	var z0: float = ctx.floor_y + 0.17
	var z1: float = z_dash_top - 0.05
	var rows: Array = []
	for k: int in range(5):
		var z: float = lerpf(z0, z1, float(k) / 4.0)
		var w: float = inner_half_width(s_fw, z) - 0.005
		rows.append(PackedVector3Array([P(s_fw, -w, z), P(s_fw, 0, z), P(s_fw, w, z)]))
	_emit_facing_grid(mb, "carpet", rows, Vector3(0, 0, 1))
	# Rear bulkhead behind the rear seat back (trunk partition).
	var s_rb: float = ctx.cabin_rear_s
	var rows2: Array = []
	var zt: float = shape.belt_z(s_rb) + 0.02
	for k: int in range(5):
		var z2: float = lerpf(ctx.floor_y, zt, float(k) / 4.0)
		var w2: float = inner_half_width(s_rb, z2) - 0.005
		rows2.append(PackedVector3Array([P(s_rb, -w2, z2), P(s_rb, 0, z2), P(s_rb, w2, z2)]))
	_emit_facing_grid(mb, "interior_trim_dark", rows2, Vector3(0, 0, -1))


func _emit_facing_grid(mb: VGMeshBuilder, slot: String, rows: Array, facing: Vector3) -> void:
	var ids: Array = []
	for row: PackedVector3Array in rows:
		var r: Array[int] = []
		for p: Vector3 in row:
			r.append(mb.add_vertex(slot, p, facing, Vector2(p.x, p.y)))
		ids.append(r)
	for i: int in range(rows.size() - 1):
		for j: int in range((rows[i] as PackedVector3Array).size() - 1):
			mb.add_tri_facing(slot, ids[i][j], ids[i + 1][j], ids[i + 1][j + 1], facing)
			mb.add_tri_facing(slot, ids[i][j], ids[i + 1][j + 1], ids[i][j + 1], facing)


# ======================================================== dashboard

## Dashboard cross-section at lateral y (see VGCockpit.profile).
func _dash_profile(y: float) -> PackedVector2Array:
	return cockpit.profile(y)


## Station of the dashboard's rear-facing surface at lateral y and height z
## (face and lower stack only), so controls sit on the surface, not inside it.
func _dash_face_s(y: float, z: float) -> float:
	var prof: PackedVector2Array = _dash_profile(y)
	var best: float = prof[5].x
	for k: int in range(4, prof.size() - 2):
		var a: Vector2 = prof[k]
		var b: Vector2 = prof[k + 1]
		if (z <= a.y and z >= b.y) or (z >= a.y and z <= b.y):
			var t: float = (z - a.y) / maxf(b.y - a.y, 1e-6) if absf(b.y - a.y) > 1e-6 else 0.0
			return lerpf(a.x, b.x, clampf(t, 0.0, 1.0))
	return best


## Grid whose faces are oriented toward the side the hint vector points to
## (per quad, using the local geometric normal), smooth normals.
func _emit_oriented_grid(mb: VGMeshBuilder, slot: String, rows: Array, hint: Vector3) -> void:
	var ni: int = rows.size()
	var nj: int = (rows[0] as PackedVector3Array).size()
	var ids: Array = []
	for i: int in range(ni):
		var r: Array[int] = []
		for j: int in range(nj):
			var n: Vector3 = VGMeshBuilder._grid_normal(rows, i, j, false)
			if n.dot(hint) < 0.0:
				n = -n
			r.append(mb.add_vertex(slot, (rows[i] as PackedVector3Array)[j], n, Vector2(float(i) * 0.05, float(j) * 0.05)))
		ids.append(r)
	var s: VGMeshBuilder.Surface = mb.surface(slot)
	for i: int in range(ni - 1):
		for j: int in range(nj - 1):
			var f: Vector3 = s.normals[ids[i][j]]
			mb.add_tri_facing(slot, ids[i][j], ids[i + 1][j], ids[i + 1][j + 1], f)
			mb.add_tri_facing(slot, ids[i][j], ids[i + 1][j + 1], ids[i][j + 1], f)


func _disc(mb: VGMeshBuilder, slot: String, c: Vector3, n: Vector3, right: Vector3, up: Vector3, rx: float, ry: float, segs: int, uv_unit: bool = false) -> void:
	var ci: int = mb.add_vertex(slot, c, n, Vector2(0.5, 0.5))
	var ids: Array[int] = []
	for k: int in range(segs):
		var a: float = TAU * float(k) / float(segs)
		var p: Vector3 = c + right * cos(a) * rx + up * sin(a) * ry
		var uv: Vector2 = Vector2(0.5 + 0.5 * cos(a), 0.5 - 0.5 * sin(a)) if uv_unit else Vector2(p.x, p.y)
		ids.append(mb.add_vertex(slot, p, n, uv))
	for k: int in range(segs):
		mb.add_tri_facing(slot, ci, ids[k], ids[(k + 1) % segs], n)


func _pedals(mb: VGMeshBuilder) -> void:
	var drv: float = ctx.driver_x
	var s_p: float = s_dash_face - 0.12
	var offs: Array = [0.09, -0.02] if spec.transmission != VGInteriorSpec.Transmission.MANUAL else [0.13, 0.03, -0.08]
	for k: int in range(offs.size()):
		var y: float = drv - lhd_sign * offs[k]
		var z: float = ctx.floor_y + 0.13
		var w: float = 0.11 if (k == 1 and offs.size() == 2) else 0.06
		mb.add_rounded_box("rubber", P(s_p, y, z), Vector3(w, 0.07, 0.015), 0.6, 8, 4, Basis(Vector3.RIGHT, deg_to_rad(-30.0)))
		mb.add_tube("metal_dark", PackedVector3Array([P(s_p, y, z + 0.03), P(s_p - 0.08, y, z + 0.22)]), 0.006, 6)


# ======================================================== seats

func _front_seats(mb: VGMeshBuilder) -> void:
	var sb: VGSeatBuilder = VGSeatBuilder.new(self)
	var sport: bool = spec.front_seat_style == VGInteriorSpec.SeatStyle.SPORT_BUCKET
	var cap: bool = spec.front_seat_style == VGInteriorSpec.SeatStyle.CAPTAIN
	if spec.front_seat_style == VGInteriorSpec.SeatStyle.BENCH:
		sb.bench(mb, ctx.front_seat_s, inner_half_width(ctx.front_seat_s, h_point_z) - 0.03, true)
		return
	sb.bucket(mb, ctx.driver_x, ctx.front_seat_s, sport, cap)
	if ctx.damage.torn_seat:
		_torn_cushion(mb, ctx.driver_x, ctx.front_seat_s)
	sb.bucket(mb, ctx.passenger_x, ctx.front_seat_s, sport, cap)


func _rear_seat(mb: VGMeshBuilder) -> void:
	var half: float = inner_half_width(ctx.rear_seat_s, h_point_z) - 0.025
	# A bench that reaches back between the wheel wells has to fit between them.
	var ra: Dictionary = ctx.shape.arches[1]
	if ctx.rear_seat_s + 0.35 > float(ra["s"]) - float(ra["r"]):
		var w: VGWheelSpec = ctx.def.wheels
		half = minf(half, minf(ctx.def.dimensions.track_front, ctx.def.dimensions.track_rear) * 0.5 - w.tire_width() * 0.5 - 0.075)
	var sb: VGSeatBuilder = VGSeatBuilder.new(self)
	if spec.rear_seat_style == VGInteriorSpec.SeatStyle.BENCH:
		sb.bench(mb, ctx.rear_seat_s, half, false)
	else:
		sb.bucket(mb, ctx.driver_x, ctx.rear_seat_s, false, spec.rear_seat_style == VGInteriorSpec.SeatStyle.CAPTAIN)
		sb.bucket(mb, ctx.passenger_x, ctx.rear_seat_s, false, spec.rear_seat_style == VGInteriorSpec.SeatStyle.CAPTAIN)


# ======================================================== door trim & roof

var _ext_cache: VGExteriorGenerator = null

## See VGExteriorGenerator.release().
func release() -> void:
	if _ext_cache != null:
		_ext_cache.release()
		_ext_cache = null



func _ext() -> VGExteriorGenerator:
	if _ext_cache == null:
		_ext_cache = VGExteriorGenerator.new(ctx)
	return _ext_cache


func _belts(mb: VGMeshBuilder) -> void:
	# Shoulder belts hanging from the B-pillar anchor down beside each front seat.
	for side: float in [1.0, -1.0]:
		var s_a: float = (shape.s_b0 + shape.s_b1) * 0.5
		var anchor_z: float = shape.belt_z(s_a) + 0.33
		var ay: float = inner_half_width(s_a, anchor_z) * side - side * 0.02
		var path: Array = []
		var pts: Array[Vector3] = [P(s_a, ay, anchor_z), P(s_a + 0.02, ay - side * 0.02, anchor_z - 0.25), P(s_a + 0.01, ay - side * 0.03, h_point_z + 0.1), P(s_a - 0.12, ay - side * 0.03, h_point_z - 0.02)]
		for p: Vector3 in pts:
			path.append({"pos": p, "normal": Vector3(-side, 0, 0)})
		_ext().strip(mb, path, 0.045, 0.003, "seatbelt")
		mb.add_rounded_box("interior_plastic", P(s_a, ay, anchor_z + 0.02), Vector3(0.03, 0.06, 0.06), 0.5, 6, 4)
		# Buckle on the console side of the front seat.
		var by: float = ctx.driver_x if side * ctx.driver_x > 0.0 else ctx.passenger_x
		mb.add_rounded_box("plastic_black", P(ctx.front_seat_s - 0.02, by - side * 0.27, h_point_z + 0.03), Vector3(0.03, 0.07, 0.03), 0.5, 6, 4)


func _parcel_shelf(mb: VGMeshBuilder) -> void:
	var s0: float = ctx.rear_seat_s + 0.17
	var s1: float = ctx.cabin_rear_s + 0.25
	var z: float = shape.belt_z(s0) + 0.025
	var rows: Array = []
	for k: int in range(5):
		var s: float = lerpf(s0, s1, float(k) / 4.0)
		var w: float = inner_half_width(s, z) - 0.005
		rows.append(PackedVector3Array([P(s, -w, z), P(s, 0, z), P(s, w, z)]))
	_emit_facing_grid(mb, "interior_trim_dark", rows, Vector3.UP)
	# Rear speakers.
	for side: float in [1.0, -1.0]:
		_disc(mb, "plastic_black", P((s0 + s1) * 0.5, side * 0.45, z + 0.003), Vector3.UP, Vector3.RIGHT, Vector3(0, 0, 1), 0.08, 0.06, 16)


## Split driver cushion: exposed yellowed foam and a curled flap of cover.
func _torn_cushion(mb: VGMeshBuilder, y: float, s_h: float) -> void:
	var tilt: Basis = Basis(Vector3.RIGHT, deg_to_rad(8.0))
	var c: Vector3 = P(s_h - 0.22, y + 0.03, h_point_z + 0.045)
	mb.add_rounded_box("foam", c, Vector3(0.15, 0.03, 0.12), 0.9, 10, 4, tilt)
	mb.add_rounded_box("foam", c + Vector3(-0.05, 0.004, 0.06), Vector3(0.07, 0.025, 0.06), 0.9, 8, 4, tilt)
	var flap: Basis = tilt * Basis(Vector3.FORWARD, deg_to_rad(25.0)) * Basis(Vector3.RIGHT, deg_to_rad(-30.0))
	mb.add_rounded_box("upholstery_insert", c + Vector3(0.09, 0.03, -0.02), Vector3(0.1, 0.006, 0.09), 0.5, 6, 2, flap)


# ======================================================== inspection accessors
# Used by tools/interior_inspection_bot.gd; they mirror the placement rules above.

func steering_center() -> Vector3:
	return P(wheel_s, ctx.driver_x, wheel_z)


func pedal_station() -> float:
	return s_dash_face - 0.12


## Highest point of the dash top in front of the driver (cluster hood included).
func dash_top_z() -> float:
	var best: float = -INF
	for p: Vector2 in _dash_profile(ctx.driver_x):
		if p.x > shape.s_cowl + 0.1:
			best = maxf(best, p.y)
	return best
