class_name VGBedGenerator
extends RefCounted
## Load-bed module for bed architectures (spec 7.6 / archetype library).
##
## PICKUP: the body loft leaves the crown open between the bed rails; this
## module closes the bed with lined inner walls, a ribbed floor, the cab back
## and tailgate inner faces, wheel housings, tie-down hooks and a tailgate
## handle.
## BOX_TRUCK: the same chassis carries a cargo box (panelled sides, corner
## posts, roll-up rear door with slats, marker lights, rub rails and a rear
## step bumper).

var ctx: VGBuildContext
var shape: VGBodyShape
var z_floor: float
const LINER: String = "plastic_black"


func _init(build_ctx: VGBuildContext) -> void:
	ctx = build_ctx
	shape = ctx.shape
	var rt: float = ctx.def.wheels.tire_radius()
	# Bed floor sits a little above the wheel centers; housings protrude.
	z_floor = maxf(ctx.floor_y + 0.12, rt + 0.12)


func P(s: float, y: float, z: float) -> Vector3:
	return Vector3(y, z, ctx.s_to_z(s))


func build(mb: VGMeshBuilder) -> void:
	if not shape.has_bed:
		return
	if ctx.def.body.architecture == VGBodyProfile.Architecture.BOX_TRUCK:
		_chassis(mb)
		_cargo_box(mb)
	else:
		_bed(mb)


# ======================================================== pickup bed

## Rail inner edge (first removed crown row) at station s on one side.
func _rail_edge(s: float, side: float) -> Vector3:
	return shape.sample(s, float(VGBodyShape.ROW_P3 + 1), side)["pos"]


func _bed(mb: VGMeshBuilder) -> void:
	var n: int = maxi(8, int((shape.s_bed1 - shape.s_bed0) / 0.08))
	var ss: Array[float] = []
	for k: int in range(n + 1):
		ss.append(lerpf(shape.s_bed0, shape.s_bed1, float(k) / float(n)))
	# Side walls: from the rail edge straight down to the floor.
	for side: float in [1.0, -1.0]:
		var rows: Array = []
		for s: float in ss:
			var e: Vector3 = _rail_edge(s, side)
			rows.append(PackedVector3Array([e, Vector3(e.x, lerpf(e.y, z_floor, 0.5), e.z), Vector3(e.x, z_floor, e.z)]))
		_grid_facing(mb, LINER, rows, Vector3(-side, 0, 0))
	# Floor with stamped ribs along the length.
	var half_in: float = absf(_rail_edge((shape.s_bed0 + shape.s_bed1) * 0.5, 1.0).x)
	var ribs: int = 7
	var frows: Array = []
	for s2: float in [shape.s_bed0, shape.s_bed1]:
		var row: PackedVector3Array = PackedVector3Array()
		for k2: int in range(ribs * 4 + 1):
			var y: float = lerpf(-half_in, half_in, float(k2) / float(ribs * 4))
			var phase: int = k2 % 4
			var lift: float = 0.012 if (phase == 1 or phase == 2) else 0.0
			row.append(P(s2, y, z_floor + lift))
		frows.append(row)
	_grid_facing(mb, LINER, frows, Vector3.UP)
	# Cab back (front wall) and tailgate inner face: section outline above the floor.
	_end_wall(mb, shape.s_bed0, 1.0)
	_end_wall(mb, shape.s_bed1, -1.0)
	# Wheel housings.
	var rt: float = ctx.def.wheels.tire_radius()
	var s_ax: float = ctx.shape.rear_axle_s()
	var top: float = rt * 2.0 + 0.05
	if top > z_floor + 0.04:
		for side2: float in [1.0, -1.0]:
			var wtw: float = ctx.def.wheels.tire_width() + 0.08
			var c: Vector3 = P(s_ax, side2 * (half_in - wtw * 0.5 + 0.01), (z_floor + top) * 0.5)
			mb.add_rounded_box(LINER, c, Vector3(wtw, top - z_floor, rt * 2.15), 0.35, 12, 6)
	# Tie-down hooks at the four corners.
	for sc: float in [shape.s_bed0 + 0.12, shape.s_bed1 - 0.12]:
		for side3: float in [1.0, -1.0]:
			var e2: Vector3 = _rail_edge(sc, side3)
			mb.add_rounded_box("metal_dark", Vector3(e2.x - side3 * 0.012, e2.y - 0.08, e2.z), Vector3(0.02, 0.04, 0.05), 0.5, 6, 2)


## Wall across the bed at station s, from the floor up to the body's section
## (between the rail edges). facing: +1 faces toward +s (rear), -1 toward front.
func _end_wall(mb: VGMeshBuilder, s: float, facing: float) -> void:
	var sec: PackedVector2Array = shape.section_half(s)
	var top_pts: Array[Vector2] = []
	# From the beltline up, not just between the rail edges: the wall also
	# closes the hollow between the bed side wall and the outer skin, where the
	# corner tail lamps would otherwise show through.
	for r: int in range(VGBodyShape.ROW_BELT, VGBodyShape.ROWS):
		top_pts.append(sec[r] - Vector2(0.006, 0.0))
	var rows: Array = []
	var line_top: PackedVector3Array = PackedVector3Array()
	var line_bot: PackedVector3Array = PackedVector3Array()
	# Left half (reversed) then right half, so the wall spans rail to rail.
	for k: int in range(top_pts.size() - 1, -1, -1):
		line_top.append(P(s, -top_pts[k].x, top_pts[k].y))
		line_bot.append(P(s, -top_pts[k].x, z_floor))
	for k2: int in range(1, top_pts.size()):
		line_top.append(P(s, top_pts[k2].x, top_pts[k2].y))
		line_bot.append(P(s, top_pts[k2].x, z_floor))
	rows.append(line_bot)
	rows.append(line_top)
	_grid_facing(mb, LINER, rows, Vector3(0, 0, facing)) # vehicle +Z is toward the rear (+s)


# ======================================================== box truck

## Chassis cab + cargo body. The body shell ends behind the cab
## (VGBodyShape.s_cab_end); everything behind it is built here: frame rails,
## crossmembers, fuel tank, battery box, rear fenders over the (dual) rear
## wheels, the cargo box with an over-cab "attic", the roll-up rear door,
## lamps, plate and step bumper.
func _box_floor_z() -> float:
	var rt: float = ctx.def.wheels.tire_radius()
	return maxf(rt * 2.0 + 0.2, shape.c_lo.eval(shape.s_cab_end) + 0.55)


func _chassis(mb: VGMeshBuilder) -> void:
	var rt: float = ctx.def.wheels.tire_radius()
	var z_floor_box: float = _box_floor_z()
	var s_a: float = shape.s_cab_end - 0.4
	var s_b: float = shape.L - 0.12
	# Frame rails (C-channel look: dark rail with a lighter top flange).
	var z_rail: float = z_floor_box - 0.1 - 0.11
	for side: float in [1.0, -1.0]:
		mb.add_rounded_box("metal_dark", P((s_a + s_b) * 0.5, side * 0.44, z_rail), Vector3(0.07, 0.22, s_b - s_a), 0.15, 6, 2)
	# Crossmembers / box floor sills across the full box width.
	var hw: float = ctx.def.dimensions.width * 0.5
	var s0: float = shape.s_cab_end + 0.06
	var n: int = maxi(4, int((shape.L - 0.05 - s0) / 0.42))
	for k: int in range(n + 1):
		var s: float = lerpf(s0 + 0.04, shape.L - 0.08, float(k) / float(n))
		mb.add_rounded_box("metal_dark", P(s, 0, z_floor_box - 0.05), Vector3(hw * 2.0 - 0.04, 0.1, 0.06), 0.2, 6, 2)
	# Fuel tank (left) and battery / step box (right) between cab and rear wheels.
	var s_ax: float = shape.rear_axle_s()
	var free0: float = shape.s_cab_end + 0.15
	var free1: float = s_ax - rt - 0.3
	if free1 - free0 > 0.5:
		var tl: float = minf(0.9, free1 - free0)
		var sc: float = (free0 + free1) * 0.5
		var tank: PackedVector3Array = PackedVector3Array([P(sc - tl * 0.5, -0.66, 0.52), P(sc + tl * 0.5, -0.66, 0.52)])
		mb.add_tube("metal_bare", tank, 0.2, 16, false, true)
		for st: float in [sc - tl * 0.3, sc + tl * 0.3]:
			mb.add_tube("metal_dark", PackedVector3Array([P(st, -0.66, 0.73), P(st, -0.48, 0.73)]), 0.012, 6)
		mb.add_rounded_box("metal_dark", P(sc, 0.66, 0.55), Vector3(0.36, 0.34, 0.5), 0.2, 8, 4)
		mb.add_rounded_box("metal_bare", P(sc, 0.84, 0.52), Vector3(0.02, 0.06, 0.46), 0.4, 4, 2) # step tread
		# Exhaust exiting ahead of the right rear wheel.
		var ex: PackedVector3Array = PackedVector3Array([P(free0, 0.3, 0.42), P(free1 - 0.05, 0.3, 0.42), P(free1 + 0.08, 0.55, 0.36)])
		mb.add_tube("metal_dark", ex, 0.035, 10)
	# Rear fenders over the rear wheels (spanning both duals), with mud flaps.
	var tw: float = ctx.def.wheels.tire_width()
	var tr: float = ctx.def.dimensions.track_rear * 0.5
	var dual: float = tw * 0.5 + 0.012 if ctx.def.wheels.dual_rear else 0.0
	var y_in: float = tr - dual - tw * 0.5 - 0.03
	var y_out: float = minf(tr + dual + tw * 0.5 + 0.04, hw - 0.01)
	var rf: float = rt + 0.07
	for side2: float in [1.0, -1.0]:
		var rows: Array = []
		var segs: int = 14
		for k2: int in range(segs + 1):
			var ang: float = lerpf(deg_to_rad(15.0), deg_to_rad(165.0), float(k2) / float(segs))
			var s3: float = s_ax - rf * cos(ang)
			var z3: float = rt + minf(rf * sin(ang), z_floor_box - 0.1 - rt)
			rows.append(PackedVector3Array([P(s3, side2 * y_in, z3), P(s3, side2 * y_out, z3)]))
		_grid_facing(mb, "plastic_black", rows, Vector3.UP)
		# Outer lip.
		var lip: PackedVector3Array = PackedVector3Array()
		for r: PackedVector3Array in rows:
			lip.append(r[1])
		mb.add_tube("plastic_black", lip, 0.012, 6)
		mb.add_rounded_box("rubber", P(s_ax + rt + 0.12, side2 * (y_in + y_out) * 0.5, z_floor_box * 0.5 - 0.02), Vector3(y_out - y_in, z_floor_box - 0.32, 0.012), 0.1, 6, 2)


func _cargo_box(mb: VGMeshBuilder) -> void:
	var s0: float = shape.s_cab_end + 0.06
	var s1: float = shape.L - 0.02
	var z0: float = _box_floor_z()
	var z1: float = ctx.def.dimensions.height
	var hw: float = ctx.def.dimensions.width * 0.5
	var c: Vector3 = P((s0 + s1) * 0.5, 0, (z0 + z1) * 0.5)
	var size: Vector3 = Vector3(hw * 2.0, z1 - z0, s1 - s0)
	mb.add_rounded_box("box_panel", c, size, 0.035 / minf(size.x, size.y) * 2.0, 24, 4)
	# Over-cab "attic" nose with a rounded leading edge.
	var cab_top: float = shape.c_top.eval(shape.s_roof_rear)
	var za0: float = cab_top + 0.05
	if z1 - za0 > 0.35:
		var sa0: float = maxf(shape.s_roof_front + 0.2, s0 - 1.0)
		var asz: Vector3 = Vector3(hw * 2.0, z1 - za0, s0 - sa0 + 0.1)
		mb.add_rounded_box("box_panel", P(sa0 + asz.z * 0.5, 0, (za0 + z1) * 0.5), asz, 0.05 / minf(asz.y, asz.z) * 2.0, 24, 6)
		# Clearance lights across the attic front.
		for k4: int in range(5):
			var y: float = lerpf(-hw * 0.6, hw * 0.6, float(k4) / 4.0)
			mb.add_rounded_box("lamp_amber", P(sa0 + 0.02, y, z1 - 0.1), Vector3(0.06, 0.03, 0.015), 0.6, 6, 2)
	else:
		for k4b: int in range(5):
			var y2: float = lerpf(-hw * 0.7, hw * 0.7, float(k4b) / 4.0)
			mb.add_rounded_box("lamp_amber", P(s0 - 0.004, y2, z1 - 0.06), Vector3(0.06, 0.03, 0.015), 0.6, 6, 2)
	# Side posts, rub rails and marker lights.
	var posts: int = maxi(3, int((s1 - s0) / 0.6))
	for side: float in [1.0, -1.0]:
		for k: int in range(posts + 1):
			var s: float = lerpf(s0 + 0.04, s1 - 0.04, float(k) / float(posts))
			mb.add_rounded_box("metal_bare", P(s, side * (hw + 0.004), (z0 + z1) * 0.5), Vector3(0.012, z1 - z0 - 0.06, 0.035), 0.4, 4, 2)
		for zr: float in [z0 + 0.05, z1 - 0.04]:
			mb.add_rounded_box("metal_bare", P((s0 + s1) * 0.5, side * (hw + 0.006), zr), Vector3(0.016, 0.06 if zr < z1 - 0.1 else 0.05, s1 - s0 - 0.02), 0.4, 4, 2)
		for k3: int in range(3):
			var sm: float = lerpf(s0 + 0.15, s1 - 0.15, float(k3) * 0.5)
			mb.add_rounded_box("lamp_amber" if k3 < 2 else "lamp_red", P(sm, side * (hw + 0.01), z0 + 0.14), Vector3(0.012, 0.035, 0.07), 0.6, 6, 2)
		mb.add_rounded_box("lamp_red", P(s1 - 0.08, side * (hw + 0.01), z1 - 0.12), Vector3(0.012, 0.035, 0.07), 0.6, 6, 2)
	# Rear: frame, roll-up door with slats, latch, lamps, plate, step bumper.
	var face_z: float = ctx.s_to_z(s1)
	for side2: float in [1.0, -1.0]:
		mb.add_rounded_box("metal_bare", P(s1 + 0.004, side2 * (hw - 0.05), (z0 + z1) * 0.5), Vector3(0.1, z1 - z0, 0.012), 0.3, 6, 2)
	mb.add_rounded_box("metal_bare", P(s1 + 0.004, 0, z1 - 0.08), Vector3(hw * 2.0, 0.16, 0.012), 0.3, 6, 2)
	mb.add_rounded_box("metal_bare", P(s1 + 0.004, 0, z0 + 0.04), Vector3(hw * 2.0, 0.08, 0.014), 0.3, 6, 2)
	var slats: int = int((z1 - z0 - 0.26) / 0.09)
	for k5: int in range(slats):
		var zs: float = z0 + 0.09 + float(k5) * 0.09
		mb.add_rounded_box("box_door", Vector3(0, zs + 0.045, face_z + 0.008), Vector3(hw * 2.0 - 0.2, 0.084, 0.012), 0.5, 10, 2)
	mb.add_rounded_box("metal_dark", Vector3(0, z0 + 0.22, face_z + 0.02), Vector3(0.18, 0.04, 0.03), 0.5, 8, 2)
	# Rear sill below the box: lamp clusters, plate, step bumper.
	mb.add_rounded_box("metal_dark", P(s1 - 0.04, 0, z0 - 0.12), Vector3(hw * 2.0 - 0.06, 0.2, 0.08), 0.2, 8, 2)
	for side3: float in [1.0, -1.0]:
		mb.add_rounded_box("lamp_red", Vector3(side3 * (hw - 0.2), z0 - 0.09, face_z + 0.005), Vector3(0.2, 0.09, 0.03), 0.5, 8, 2)
		mb.add_rounded_box("lamp_amber", Vector3(side3 * (hw - 0.2), z0 - 0.17, face_z + 0.005), Vector3(0.2, 0.05, 0.03), 0.5, 8, 2)
		mb.add_rounded_box("lamp_clear", Vector3(side3 * (hw - 0.42), z0 - 0.12, face_z + 0.005), Vector3(0.08, 0.06, 0.03), 0.5, 8, 2)
	mb.add_rounded_box("plastic_black", Vector3(0, z0 - 0.12, face_z + 0.002), Vector3(0.325, 0.17, 0.006), 0.15, 6, 2)
	VGExteriorGenerator.plate_face(mb, ctx, Vector3(0, z0 - 0.12, face_z + 0.008), Vector3(0, 0, 1), 0.305, 0.152)
	mb.add_rounded_box("metal_dark", Vector3(0, z0 - 0.38, face_z - 0.08), Vector3(hw * 1.7, 0.1, 0.22), 0.3, 10, 4)
	for side4: float in [1.0, -1.0]:
		mb.add_rounded_box("metal_dark", Vector3(side4 * hw * 0.55, z0 - 0.27, face_z - 0.12), Vector3(0.06, 0.2, 0.06), 0.3, 4, 2)


# ======================================================== helpers

## Grid of rows (each a PackedVector3Array across the surface), oriented so
## triangles face `want` (flat-ish panels; per-triangle facing resolved).
func _grid_facing(mb: VGMeshBuilder, slot: String, rows: Array, want: Vector3) -> void:
	var ids: Array = []
	for row: PackedVector3Array in rows:
		var r_ids: Array[int] = []
		for p: Vector3 in row:
			r_ids.append(mb.add_vertex(slot, p, want.normalized(), Vector2(p.x, p.y + p.z)))
		ids.append(r_ids)
	for i: int in range(rows.size() - 1):
		var a_row: Array = ids[i]
		var b_row: Array = ids[i + 1]
		for j: int in range(mini(a_row.size(), b_row.size()) - 1):
			mb.add_tri_facing(slot, a_row[j], b_row[j], b_row[j + 1], want)
			mb.add_tri_facing(slot, a_row[j], b_row[j + 1], a_row[j + 1], want)
