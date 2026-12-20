class_name VGExteriorGenerator
extends RefCounted
## Exterior components. Every part is positioned and shaped from body-shape
## queries (end-face projection, side samples, top-surface samples), so the
## same code adapts to any dimensions/profile instead of fixed coordinates.
##
## Parts: headlights (with turn signals), taillights (with reverse lamps),
## grille with chrome surround, lower intake, fog lights, bumper rub strips,
## side moldings, side markers, mirrors, door handles, wipers, antenna,
## exhaust tips, license plates, badges, mud flaps.

var ctx: VGBuildContext
var shape: VGBodyShape
var ext: VGExteriorSpec
var rng: RandomNumberGenerator


func _init(build_ctx: VGBuildContext) -> void:
	ctx = build_ctx
	shape = ctx.shape
	ext = ctx.def.exterior
	rng = ctx.rng.stream("exterior")


func build(mb: VGMeshBuilder) -> void:
	var lod: int = ctx.lod
	var fascia: VGFasciaGenerator = VGFasciaGenerator.new(self, ctx.fascia)
	fascia.build(mb)
	if ext.side_molding and lod <= 1:
		_side_moldings(mb)
	if ext.sliding_door and lod <= 1 and not shape.extra_pillars.is_empty():
		_sliding_door_track(mb)
	VGTrimGenerator.new(self, fascia).build(mb)
	if ext.wipers and ctx.lod <= 1:
		_wipers(mb)
	if ext.mud_flaps:
		_mud_flaps(mb)


# ======================================================== helpers

## Rounded rectangle outline in (y, z) around (cy, cz), CCW.
static func rrect(cy: float, cz: float, w: float, h: float, r: float, per_corner: int = 4) -> PackedVector2Array:
	var o: PackedVector2Array = PackedVector2Array()
	var rr: float = minf(r, minf(w, h) * 0.5)
	var corners: Array[Vector2] = [Vector2(cy + w * 0.5 - rr, cz + h * 0.5 - rr), Vector2(cy - w * 0.5 + rr, cz + h * 0.5 - rr), Vector2(cy - w * 0.5 + rr, cz - h * 0.5 + rr), Vector2(cy + w * 0.5 - rr, cz - h * 0.5 + rr)]
	for c: int in range(4):
		var a0: float = PI * 0.5 * float(c)
		for k: int in range(per_corner + 1):
			var a: float = a0 + PI * 0.5 * float(k) / float(per_corner)
			o.append(corners[c] + Vector2(cos(a), sin(a)) * rr)
	return o


## Skewed outline for lamps: a quad with independently rounded corners
## (top edge can slope, outer end can sweep) - gives lamps a designed shape.
static func lamp_outline(y_in: float, y_out: float, z_in_lo: float, z_in_hi: float, z_out_lo: float, z_out_hi: float, r: float, per_corner: int = 4) -> PackedVector2Array:
	return quad_outline([Vector2(y_out, z_out_hi), Vector2(y_in, z_in_hi), Vector2(y_in, z_in_lo), Vector2(y_out, z_out_lo)], r, per_corner)


## Outline through any number of corner points, each rounded by about r.
static func quad_outline(pts: Array[Vector2], r: float, per_corner: int = 4) -> PackedVector2Array:
	var o: PackedVector2Array = PackedVector2Array()
	var m: int = pts.size()
	for c: int in range(m):
		var p: Vector2 = pts[c]
		var prev: Vector2 = pts[(c + m - 1) % m]
		var nxt: Vector2 = pts[(c + 1) % m]
		var rr: float = minf(r, minf(p.distance_to(prev), p.distance_to(nxt)) * 0.45)
		var a: Vector2 = p + (prev - p).normalized() * rr
		var b: Vector2 = p + (nxt - p).normalized() * rr
		for k: int in range(per_corner + 1):
			var t: float = float(k) / float(per_corner)
			o.append(a.lerp(p, t).lerp(p.lerp(b, t), t))
	return o


## Resamples an outline so no edge is longer than max_step (keeps patches
## conforming on strongly curved areas such as wrap-around lamp corners).
static func densify(o: PackedVector2Array, max_step: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var m: int = o.size()
	for i: int in range(m):
		var a: Vector2 = o[i]
		var b: Vector2 = o[(i + 1) % m]
		var n: int = maxi(1, int(ceil(a.distance_to(b) / max_step)))
		for k: int in range(n):
			out.append(a.lerp(b, float(k) / float(n)))
	return out


## Outline grown (d > 0) or shrunk (d < 0) along its 2D normals.
static func offset_outline(o: PackedVector2Array, d: float) -> PackedVector2Array:
	var c: Vector2 = Vector2.ZERO
	for p: Vector2 in o:
		c += p
	c /= float(o.size())
	var out: PackedVector2Array = PackedVector2Array()
	var m: int = o.size()
	for i: int in range(m):
		var t: Vector2 = (o[(i + 1) % m] - o[(i - 1 + m) % m]).normalized()
		var n: Vector2 = Vector2(t.y, -t.x)
		if n.dot(o[i] - c) < 0.0:
			n = -n
		out.append(o[i] + n * d)
	return out


## Surface patch over an outline. surf: Callable(Vector2) -> {pos, normal}.
## Concentric rings from the outline to its centroid keep the patch smooth
## and conforming. A bezel wall drops from the lens edge down to the body.
func patch(mb: VGMeshBuilder, surf: Callable, outline: PackedVector2Array, lift: float, slot: String, bezel_slot: String = "", rings: int = 4, dome: float = 0.0) -> void:
	outline = densify(outline, 0.018)
	var sid: float = float(surf.hash() % 1000003)
	var center: Vector2 = Vector2.ZERO
	for p: Vector2 in outline:
		center += p
	center /= float(outline.size())
	var m: int = outline.size()
	# Wide patches need enough rings to follow a wrapped corner; long chords
	# would cut through the body.
	var reach: float = 0.0
	for p2: Vector2 in outline:
		reach = maxf(reach, p2.distance_to(center))
	if ctx.lod == 0:
		rings = maxi(rings, mini(int(ceil(reach / 0.025)), 12))
	var ids: Array = []
	var edge_pos: Array[Vector3] = []
	var edge_n: Array[Vector3] = []
	for k: int in range(rings + 1):
		var t: float = float(k) / float(rings)
		var ring: Array[int] = []
		for i: int in range(m):
			var q: Vector2 = center + (outline[i] - center) * (1.0 - t)
			var sp: Dictionary = _surf_at(surf, sid, q)
			var n: Vector3 = sp["normal"]
			var h: float = lift + dome * sin(t * PI * 0.5)
			var pos: Vector3 = (sp["pos"] as Vector3) + n * h
			if k == 0:
				edge_pos.append(sp["pos"])
				edge_n.append(n)
			ring.append(mb.add_vertex(slot, pos, n, Vector2(q.x * 4.0, q.y * 4.0)))
		ids.append(ring)
	var s: VGMeshBuilder.Surface = mb.surface(slot)
	for k: int in range(rings):
		for i: int in range(m):
			var i1: int = (i + 1) % m
			var a: int = ids[k][i]
			var b: int = ids[k + 1][i]
			var c: int = ids[k + 1][i1]
			var d: int = ids[k][i1]
			var f: Vector3 = s.normals[a]
			if k == rings - 1:
				mb.add_tri_facing(slot, a, b, d, f + s.normals[b] + s.normals[d])
			else:
				mb.add_tri_facing(slot, a, b, c, f + s.normals[b] + s.normals[c])
				mb.add_tri_facing(slot, a, c, d, f + s.normals[c] + s.normals[d])
	if bezel_slot != "":
		var cp: Dictionary = _surf_at(surf, sid, center)
		for i: int in range(m):
			var i1: int = (i + 1) % m
			var p0: Vector3 = edge_pos[i] - edge_n[i] * 0.002
			var p1: Vector3 = edge_pos[i1] - edge_n[i1] * 0.002
			var q0: Vector3 = s.verts[ids[0][i]]
			var q1: Vector3 = s.verts[ids[0][i1]]
			var outward: Vector3 = ((p0 + p1) * 0.5 - (q0 + q1) * 0.5)
			var wall_n: Vector3 = (q1 - q0).cross(edge_n[i]).normalized()
			# Face away from the patch center.
			if wall_n.dot((q0 - (cp["pos"] as Vector3))) < 0.0:
				wall_n = -wall_n
			var a2: int = mb.add_vertex(bezel_slot, p0, wall_n, Vector2(0, 0))
			var b2: int = mb.add_vertex(bezel_slot, p1, wall_n, Vector2(1, 0))
			var c2: int = mb.add_vertex(bezel_slot, q1, wall_n, Vector2(1, 1))
			var d2: int = mb.add_vertex(bezel_slot, q0, wall_n, Vector2(0, 1))
			mb.add_tri_facing(bezel_slot, a2, b2, c2, wall_n)
			mb.add_tri_facing(bezel_slot, a2, c2, d2, wall_n)
			var _o: Vector3 = outward


## Swept strip along surface samples [{pos, normal}] with a crowned
## rectangular section (width across the surface, thickness off it).
func strip(mb: VGMeshBuilder, samples: Array, width: float, thick: float, slot: String, caps: bool = true) -> void:
	var n_s: int = samples.size()
	if n_s < 2:
		return
	var rows: Array = []
	var centers: Array[Vector3] = []
	for k: int in range(n_s):
		var ka: int = maxi(k - 1, 0)
		var kb: int = mini(k + 1, n_s - 1)
		var p: Vector3 = samples[k]["pos"]
		var n: Vector3 = samples[k]["normal"]
		var t: Vector3 = ((samples[kb]["pos"] as Vector3) - (samples[ka]["pos"] as Vector3)).normalized()
		var b: Vector3 = t.cross(n).normalized()
		var hw: float = width * 0.5
		var ring: PackedVector3Array = PackedVector3Array([
			p + b * hw - n * 0.001,
			p + b * hw + n * thick * 0.65,
			p + b * hw * 0.55 + n * thick,
			p - b * hw * 0.55 + n * thick,
			p - b * hw + n * thick * 0.65,
			p - b * hw - n * 0.001,
		])
		rows.append(ring)
		centers.append(p + n * thick * 0.4)
	var np: int = 6
	for k: int in range(n_s - 1):
		var r0: PackedVector3Array = rows[k]
		var r1: PackedVector3Array = rows[k + 1]
		for j: int in range(np - 1):
			var f: Vector3 = ((r0[j] + r0[j + 1]) * 0.5 - centers[k]).normalized()
			var a: int = mb.add_vertex(slot, r0[j], f, Vector2(0, k))
			var b2: int = mb.add_vertex(slot, r1[j], f, Vector2(0, k + 1))
			var c: int = mb.add_vertex(slot, r1[j + 1], f, Vector2(1, k + 1))
			var d: int = mb.add_vertex(slot, r0[j + 1], f, Vector2(1, k))
			mb.add_tri_facing(slot, a, b2, c, f)
			mb.add_tri_facing(slot, a, c, d, f)
	if caps:
		for e: int in [0, n_s - 1]:
			var ring2: PackedVector3Array = rows[e]
			var other: int = 1 if e == 0 else n_s - 2
			var f2: Vector3 = (centers[e] - centers[other]).normalized()
			var ids: Array[int] = []
			for p2: Vector3 in ring2:
				ids.append(mb.add_vertex(slot, p2, f2, Vector2.ZERO))
			for j2: int in range(1, np - 1):
				mb.add_tri_facing(slot, ids[0], ids[j2], ids[j2 + 1], f2)


## Body surface by code: 0 nose, 1 tail (lateral, height); 2 right side, 3 left
## side (station, height). Made once, so every part shares its sample cache.
var _surfs: Array[Callable] = []

func surf(code: int) -> Callable:
	if _surfs.is_empty():
		_surfs = [_end_surf(0), _end_surf(1), _side_surf(1.0), _side_surf(-1.0)]
	return _surfs[code]


func _end_surf(end: int) -> Callable:
	return func(q: Vector2) -> Dictionary: return shape.project_end(end, q.x, q.y)


func _side_surf(side: float) -> Callable:
	# q = (s, z) on the side of the body.
	return func(q: Vector2) -> Dictionary: return shape.sample(q.x, shape.row_at_height(q.x, q.y), side)


## Top of the lamp / grille zone. Front: the fender top at the hood leading
## edge (the upper face rises from the bumper to there). Rear: the deck edge.
func _face_top_z(end: int) -> float:
	if end == 0:
		return maxf(shape.section_half(shape.s_hood)[VGBodyShape.ROW_BELT].y, shape.section_half(0.0)[VGBodyShape.ROW_BELT].y)
	return shape.section_half(shape.L)[VGBodyShape.ROW_BELT].y


## Half-width of the front fascia at height z: the face itself below the
## nose, the raked upper face (measured at the hood edge) above it.
func _front_half_width(z: float) -> float:
	var w0: float = shape.half_width_at(0.0, z)
	if w0 > 0.05:
		return w0
	return shape.half_width_at(shape.s_hood, z) * shape.plan_factor(0.0) / maxf(shape.plan_factor(shape.s_hood), 0.01)


func _bumper_top(end: int) -> float:
	var s_end: float = 0.0 if end == 0 else shape.L
	return shape.c_lo.eval(s_end) + ctx.def.body.bumper_height


# ======================================================== lamps

## Lamp unit built as layers, each lifted a little further off the body so
## none can poke through another (PS2-era "fake depth"):
##   housing  black surround slightly larger than the lens      lift 3.0 mm
##   inner    reflector / coloured back panel                   lift 4.5 mm
##   details  bowls, bulbs, amber/reverse sections, dividers    lift 6.0 mm
##   lens     clear (transparent) or tinted outer lens + bezel  lift 8.0 mm (+dome)
const LIFT_HOUSING: float = 0.003
const LIFT_INNER: float = 0.0045
const LIFT_DETAIL: float = 0.006
const LIFT_LENS: float = 0.008


## How far back along the flank a wraparound lamp may reach (m).
const WRAP_DEPTH: float = 0.16


## Thin dark panel-gap strip lying on the surface through the samples.
func _gap_line(mb: VGMeshBuilder, samples: Array) -> void:
	var prev_a: int = -1
	var prev_b: int = -1
	for k: int in range(samples.size()):
		var p: Vector3 = samples[k]["pos"]
		var n: Vector3 = samples[k]["normal"]
		var ka: int = maxi(k - 1, 0)
		var kb: int = mini(k + 1, samples.size() - 1)
		var t: Vector3 = ((samples[kb]["pos"] as Vector3) - (samples[ka]["pos"] as Vector3))
		if t.length_squared() < 1e-12:
			continue
		var sv: Vector3 = t.normalized().cross(n).normalized() * 0.00175
		var base: Vector3 = p + n * 0.0012
		var a: int = mb.add_vertex("gap", base - sv, n, Vector2(0, k))
		var b: int = mb.add_vertex("gap", base + sv, n, Vector2(1, k))
		if prev_a >= 0:
			mb.add_tri_facing("gap", prev_a, prev_b, b, n)
			mb.add_tri_facing("gap", prev_a, b, a, n)
		prev_a = a
		prev_b = b


static func _mirror_side(o: PackedVector2Array, side: float) -> void:
	if side > 0.0:
		return
	for i: int in range(o.size()):
		o[i] = Vector2(-o[i].x, o[i].y)
	o.reverse()


# ======================================================== grille & bumpers

## Path at height z across an end face, around both corners and back along
## the sides to station s_stop. Returns [{pos, normal}].
func _wrap_path(end: int, z: float, s_stop: float) -> Array:
	# One continuous path: along the left side toward the end, across the end
	# face, back along the right side. The side runs only while the body is
	# wider than the end face at this height; the face covers the rest, so
	# the two never overlap or double back at the corners.
	var s_end: float = 0.0 if end == 0 else shape.L
	var hw_face: float = shape.half_width_at(s_end, z)
	var side_s: Array[float] = []
	var n: int = 18
	for k: int in range(n + 1):
		var t: float = float(k) / float(n)
		var s: float = lerpf(s_stop, s_end, 1.0 - (1.0 - t) * (1.0 - t)) # denser toward the corner
		if shape.half_width_at(s, z) > hw_face + 0.004:
			side_s.append(s)
	var out: Array = []
	for s: float in side_s:
		out.append(shape.sample(s, shape.row_at_height(s, z), -1.0))
	var fw: float = maxf(hw_face - 0.003, 0.01)
	for i: int in range(25):
		out.append(shape.project_end(end, lerpf(-fw, fw, float(i) / 24.0), z))
	for k: int in range(side_s.size() - 1, -1, -1):
		var s2: float = side_s[k]
		out.append(shape.sample(s2, shape.row_at_height(s2, z), 1.0))
	return out


# ======================================================== sides

func _side_moldings(mb: VGMeshBuilder) -> void:
	var fa: Dictionary = shape.arches[0]
	var ra: Dictionary = shape.arches[1]
	var s0: float = float(fa["s"]) + float(fa["r"]) + 0.06
	var s1: float = float(ra["s"]) - float(ra["r"]) - 0.06
	if shape.is_chassis_cab:
		s1 = shape.s_cab_end - 0.04
	var spans: Array[Vector2] = [Vector2(s0, s1)]
	if shape.cab_wall: # stops either side of the gap between cab and bed
		spans = [Vector2(s0, shape.s_roof_rear - 0.01), Vector2(shape.s_roof_rear + VGBodyShape.CAB_GAP + 0.01, s1)]
	for i: int in range(spans.size() * 2):
		var side: float = 1.0 if i % 2 == 0 else -1.0
		var sp: Vector2 = spans[i / 2]
		var path: Array = []
		for k: int in range(24):
			var s: float = lerpf(sp.x, sp.y, float(k) / 23.0)
			var z: float = lerpf(shape.crowned.z_sill, shape.crowned.belt_ref(s), 0.36) if shape.crowned != null else lerpf(shape.c_lo.eval(s), shape.belt_z(s), 0.36)
			path.append(shape.sample(s, shape.row_at_height(s, z), side))
		strip(mb, path, 0.03, 0.008, "trim_black" if not ext.chrome_window_trim else "chrome")


func _wipers(mb: VGMeshBuilder) -> void:
	var s_p: float = shape.s_cowl + 0.035
	var lhd: bool = ctx.def.interior.left_hand_drive
	var dir: float = 1.0 if lhd else -1.0
	var pivots: Array[float] = [-0.42 * dir, 0.08 * dir]
	var lengths: Array[float] = [0.55, 0.50]
	for k: int in range(2):
		if (k == 1 and ctx.damage.missing_wipers >= 1) or (k == 0 and ctx.damage.missing_wipers >= 2):
			continue
		var y0: float = pivots[k] * shape.half_w / 0.92
		var path: Array = []
		var blade: Array = []
		for i: int in range(8):
			var t: float = float(i) / 7.0
			var y: float = y0 + dir * lengths[k] * t
			var s: float = s_p + 0.05 * t
			var tp: Dictionary = shape.top_point(s, y)
			var p: Vector3 = tp["pos"]
			var n: Vector3 = tp["normal"]
			path.append({"pos": p + n * 0.012, "normal": n})
			blade.append({"pos": p + n * 0.004, "normal": n})
		strip(mb, path, 0.012, 0.008, "plastic_black")
		strip(mb, blade.slice(1), 0.008, 0.008, "rubber")
		# Pivot cap.
		var pv: Dictionary = shape.top_point(s_p, y0)
		mb.add_tube("plastic_black", PackedVector3Array([(pv["pos"] as Vector3), (pv["pos"] as Vector3) + (pv["normal"] as Vector3) * 0.025]), 0.014, 10)


## The flat face of a license plate. Its number comes from its own random
## stream and is carried in the whole part of the UVs (see plate_ink in
## vg_surface.gdshader).
static func plate_face(mb: VGMeshBuilder, build_ctx: VGBuildContext, p: Vector3, n: Vector3, w: float, h: float) -> void:
	var r: RandomNumberGenerator = build_ctx.rng.keyed("plate", "number")
	var code: Vector2 = Vector2(r.randi_range(1000, 9999), r.randi_range(0, 528))
	var right: Vector3 = Vector3.UP.cross(n).normalized()
	var up: Vector3 = n.cross(right).normalized()
	var ids: Array[int] = []
	for c: Vector2 in [Vector2(0.002, 0.998), Vector2(0.998, 0.998), Vector2(0.998, 0.002), Vector2(0.002, 0.002)]:
		ids.append(mb.add_vertex("license_plate", p + right * (w * (c.x - 0.5)) + up * (h * (0.5 - c.y)), n, code + c))
	mb.add_tri_facing("license_plate", ids[0], ids[1], ids[2], n)
	mb.add_tri_facing("license_plate", ids[0], ids[2], ids[3], n)


func _mud_flaps(mb: VGMeshBuilder) -> void:
	for a: Dictionary in shape.arches:
		if shape.is_chassis_cab and float(a["s"]) > shape.s_cab_end:
			continue
		var s: float = float(a["s"]) + float(a["r"]) * 0.85
		for side: float in [1.0, -1.0]:
			var y: float = side * (shape.half_w - 0.08)
			var z0: float = shape.c_lo.eval(s) - 0.02
			var c: Vector3 = shape.to_vehicle(s, y, z0 - 0.09)
			mb.add_rounded_box("rubber", c, Vector3(0.16, 0.2, 0.01), 0.2, 6, 4)


## Jagged band of lens fragments between an outline and an inset rim (what
## a smashed lamp leaves in its housing). Fragment depth varies per vertex.
func patch_ring(mb: VGMeshBuilder, surf: Callable, outer: PackedVector2Array, inner: PackedVector2Array, lift: float, slot: String) -> void:
	outer = densify(outer, 0.012)
	inner = densify(inner, 0.012)
	var m: int = mini(outer.size(), inner.size())
	var ids_o: Array[int] = []
	var ids_i: Array[int] = []
	for k: int in range(m):
		var so: Dictionary = surf.call(outer[k])
		var jag: float = fposmod(sin(float(k) * 78.233 + outer[k].x * 31.0) * 43758.5453, 1.0)
		var q: Vector2 = outer[k].lerp(inner[k * inner.size() / m], 0.2 + 1.6 * jag)
		var si: Dictionary = surf.call(q)
		var n: Vector3 = so["normal"]
		ids_o.append(mb.add_vertex(slot, (so["pos"] as Vector3) + n * lift, n, outer[k]))
		ids_i.append(mb.add_vertex(slot, (si["pos"] as Vector3) + (si["normal"] as Vector3) * lift, n, q))
	for k: int in range(m):
		var k1: int = (k + 1) % m
		var f: Vector3 = mb.surface(slot).normals[ids_o[k]]
		mb.add_tri_facing(slot, ids_o[k], ids_i[k], ids_o[k1], f)
		mb.add_tri_facing(slot, ids_o[k1], ids_i[k], ids_i[k1], f)


## Band between two outlines with the same point count (e.g. one outline and
## its offset), each at its own lift off the surface: a flat ring when the
## lifts match, a sloped wall when they differ (fake recess depth).
func wall_ring(mb: VGMeshBuilder, surf: Callable, outer: PackedVector2Array, inner: PackedVector2Array, lift_o: float, lift_i: float, slot: String) -> void:
	var m: int = mini(outer.size(), inner.size())
	var ids_o: Array[int] = []
	var ids_i: Array[int] = []
	for k: int in range(m):
		var so: Dictionary = _surf_at(surf, 0.0, outer[k])
		var si: Dictionary = _surf_at(surf, 0.0, inner[k])
		var n: Vector3 = so["normal"]
		ids_o.append(mb.add_vertex(slot, (so["pos"] as Vector3) + n * lift_o, n, outer[k]))
		ids_i.append(mb.add_vertex(slot, (si["pos"] as Vector3) + (si["normal"] as Vector3) * lift_i, n, inner[k]))
	for k: int in range(m):
		var k1: int = (k + 1) % m
		var f: Vector3 = mb.surface(slot).normals[ids_o[k]]
		mb.add_tri_facing(slot, ids_o[k], ids_i[k], ids_o[k1], f)
		mb.add_tri_facing(slot, ids_o[k1], ids_i[k], ids_i[k1], f)


## Snapped-off mirror: only the stalk root and a torn base remain.
func _mirror_stub(mb: VGMeshBuilder, s_m: float, row: float, side: float) -> void:
	var bp: Vector3 = shape.sample(s_m, row, side)["pos"]
	var lat: Vector3 = Vector3(side, 0, 0)
	mb.add_tube("plastic_black", PackedVector3Array([bp - lat * 0.01, bp + lat * 0.035 + Vector3(0, 0.012, 0.004)]), 0.02, 8)
	mb.add_tube("metal_dark", PackedVector3Array([bp + lat * 0.03, bp + lat * 0.05 + Vector3(0, 0.02, 0.0)]), 0.005, 5)


## Memoized surface query: lamp units lay several patches (housing, inner,
## details, lens) over the same outline, so each body point is evaluated once.
var _surf_cache: Dictionary = {}

## Breaks the reference cycle the sample cache forms (its Callable keys capture
## this generator). Call when done with the generator, or it is never freed.
func release() -> void:
	_surfs.clear()
	_surf_cache.clear()


## Keyed by the Callable itself (held by the cache, so it stays alive and
## distinct). It used to key on surf.hash(), which is an address: a freed
## left-side lambda and a new right-side one could share it, and patches then
## landed on the wrong side of the car now and then.
func _surf_at(surf: Callable, _sid: float, q: Vector2) -> Dictionary:
	var per: Dictionary = _surf_cache.get(surf, {})
	if per.is_empty():
		_surf_cache[surf] = per
	var key: Vector2 = Vector2(snappedf(q.x, 1e-6), snappedf(q.y, 1e-6))
	var hit: Variant = per.get(key)
	if hit != null:
		return hit
	var sp: Dictionary = surf.call(q)
	per[key] = sp
	return sp


## Minivan sliding-door track: a dark groove along the rear quarter just
## under the quarter glass, from the sliding door's rear edge toward the
## D-pillar (the door's upper roller runs in it).
func _sliding_door_track(mb: VGMeshBuilder) -> void:
	var s0: float = shape.extra_pillars[0] - 0.03
	var s1: float = shape.s_side1 - 0.12
	if s1 - s0 < 0.25:
		return
	for side: float in [1.0, -1.0]:
		var path: Array = []
		for k: int in range(14):
			var s: float = lerpf(s0, s1, float(k) / 13.0)
			var z: float = shape.belt_z(s) - 0.035
			path.append(shape.sample(s, shape.row_at_height(s, z), side))
		strip(mb, path, 0.022, 0.004, "trim_black")
