class_name VGFasciaGenerator
extends RefCounted
## Nose and tail: openings cut in the body, and the lamps, grilles, bumpers,
## plates and badges that fill them. Positions come only from VGFasciaLayout.

const LAMP_DEPTH: float = 0.052
const GRILLE_DEPTH: float = 0.06

var x: VGExteriorGenerator # shared helpers (surface patches, strips)
var ctx: VGBuildContext
var shape: VGBodyShape
var ext: VGExteriorSpec
var lay: VGFasciaLayout
var mb: VGMeshBuilder
var detail: bool


func _init(helpers: VGExteriorGenerator, layout: VGFasciaLayout) -> void:
	x = helpers
	ctx = x.ctx
	shape = x.shape
	ext = x.ext
	lay = layout
	detail = ctx.lod == 0


## Separate bar bumpers (trucks); the others are part of the painted body.
static func has_bar(spec: VGExteriorSpec) -> bool:
	return spec.bumper_style == VGExteriorSpec.BumperStyle.CHROME


# ================================================================ body cuts

## Opens the painted skin for everything recessed, and hands the bumper and
## cladding areas over to unpainted plastic. Call before the body is swept.
func cut_body(body: VGMeshBuilder, gaps: Array) -> void:
	var half: float = shape.L * 0.5
	for end: int in [0, 1]:
		if end == 1 and shape.is_chassis_cab:
			continue
		var jobs: Array[VGSkinCutter.Job] = []
		for o: PackedVector2Array in (lay.head if end == 0 else lay.tail):
			jobs.append(VGSkinCutter.Job.new(o))
			jobs.append(VGSkinCutter.Job.new(_flip(o)))
		if end == 0:
			for g: PackedVector2Array in lay.grilles:
				jobs.append(VGSkinCutter.Job.new(g))
			if not lay.intake.is_empty() and not has_bar(ext):
				jobs.append(VGSkinCutter.Job.new(lay.intake))
			if lay.fog.z > 0.0 and not has_bar(ext):
				for sd: float in [1.0, -1.0]:
					jobs.append(VGSkinCutter.Job.new(_circle(lay.fog.x * sd, lay.fog.y, lay.fog.z)))
		elif shape.has_bed:
			jobs.append(VGSkinCutter.Job.new(VGTrimGenerator.tailgate_outline(lay)))
		elif not lay.plate_pocket.is_empty():
			jobs.append(VGSkinCutter.Job.new(lay.plate_pocket))
		var f: float = -1.0 if end == 0 else 1.0
		var lo: float = -half - 0.3 if end == 0 else half - 0.75
		VGSkinCutter.cut(body, "paint", VGSkinCutter.Axis.END, f, lo, lo + 1.05, jobs)
	if ctx.lod <= 1:
		var holes: Array[VGSkinCutter.Job] = []
		for c: Vector2 in VGTrimGenerator.handle_spots(shape, ctx.def):
			var o: PackedVector2Array = PackedVector2Array()
			for q: Vector2 in VGTrimGenerator.handle_outline(c):
				o.append(Vector2(q.x - half, q.y))
			holes.append(VGSkinCutter.Job.new(o))
		for sd: float in [1.0, -1.0]:
			VGSkinCutter.cut(body, "paint", VGSkinCutter.Axis.SIDE, sd, 0.3 if sd > 0.0 else -3.0, 3.0 if sd > 0.0 else -0.3, holes)
		if shape.cab_wall: # cab and bed are separate bodies
			var split: Array = []
			for sd: float in [1.0, -1.0]:
				var run: Array = []
				for k: int in range(15):
					run.append(shape.sample(shape.s_roof_rear + VGBodyShape.CAB_GAP * 0.5, lerpf(0.0, float(VGBodyShape.ROW_BELT) - 0.1, float(k) / 14.0), sd))
				split.append(run)
			VGSkinCutter.lines(body, "paint", "void", split, 0.016)
		var shut: Array = gaps.duplicate()
		for end: int in [0, 1]:
			if not has_bar(ext) and not (end == 1 and shape.is_chassis_cab):
				shut.append(x._wrap_path(end, lay.f_bump if end == 0 else lay.r_bump, _stop_s(end)))
		if not shape.is_chassis_cab:
			_lid_lines(shut)
		if detail: # real grooves with rolled panel edges
			VGSkinCutter.lines(body, "paint", "gap", shut, 0.0078, 0.011, 0.0012)
		else:
			VGSkinCutter.lines(body, "paint", "gap", shut, 0.0042)
	_cladding(body)


## Unpainted areas: bumper covers, and sills and arch edges of clad vehicles.
func _cladding(body: VGMeshBuilder) -> void:
	var half: float = shape.L * 0.5
	var dark_bumper: bool = ext.bumper_style != VGExteriorSpec.BumperStyle.BODY_COLOR
	var slot: String = "plastic_black" if ext.cladding != 2 else "cladding"
	var side_jobs: Array[VGSkinCutter.Job] = []
	var fa: Dictionary = shape.arches[0]
	var ra: Dictionary = shape.arches[1]
	if dark_bumper or ext.cladding > 0:
		for end: int in [0, 1]:
			if end == 1 and shape.is_chassis_cab:
				continue
			var top: float = lay.f_bump if end == 0 else lay.r_bump
			if has_bar(ext):
				top -= 0.03
			var reach: float = float(fa["s"]) - half if end == 0 else float(ra["s"]) - half
			var z0: float = -half - 0.4 if end == 0 else reach
			var z1: float = reach if end == 0 else half + 0.4
			var face: Array[VGSkinCutter.Job] = [VGSkinCutter.Job.new(_rect(-2.0, 2.0, -0.5, top), slot)]
			VGSkinCutter.cut(body, "paint", VGSkinCutter.Axis.END, -1.0 if end == 0 else 1.0, z0, z1, face)
			side_jobs.append(VGSkinCutter.Job.new(_rect(z0, z1, -0.5, top), slot))
	if ext.cladding > 0:
		var z_clad: float = shape.crowned.z_sill + ext.cladding_height if shape.crowned != null else shape.c_lo.eval(shape.L * 0.5) + ext.cladding_height
		side_jobs.append(VGSkinCutter.Job.new(_rect(float(fa["s"]) - half, float(ra["s"]) - half, -0.5, z_clad), slot))
		for a: Dictionary in shape.arches:
			var o: PackedVector2Array = PackedVector2Array()
			for k: int in range(25):
				var q: Vector2 = shape.arch_point(a, PI * float(k) / 24.0, 0.055)
				o.append(Vector2(q.x - half, q.y))
			o.append(Vector2(o[24].x, -0.5))
			o.append(Vector2(o[0].x, -0.5))
			side_jobs.append(VGSkinCutter.Job.new(o, slot))
	for sd: float in [1.0, -1.0]:
		VGSkinCutter.cut(body, "paint", VGSkinCutter.Axis.SIDE, sd, 0.2 if sd > 0.0 else -3.0, 3.0 if sd > 0.0 else -0.2, side_jobs)


static func _rect(x0: float, x1: float, y0: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


static func _flip(o: PackedVector2Array) -> PackedVector2Array:
	var c: PackedVector2Array = PackedVector2Array()
	for k: int in range(o.size() - 1, -1, -1):
		c.append(Vector2(-o[k].x, o[k].y))
	return c


static func _circle(cy: float, cz: float, r: float) -> PackedVector2Array:
	return VGExteriorGenerator.rrect(cy, cz, r * 2.0, r * 2.0, r, 6)


# ================================================================ parts

func build(out: VGMeshBuilder) -> void:
	mb = out
	_headlamps()
	for g: PackedVector2Array in lay.grilles:
		_grille(g)
	if has_bar(ext):
		_bar_bumper(0)
	else:
		if not lay.intake.is_empty():
			_opening(0, lay.intake, 0.075)
			_infill(lay.intake, VGExteriorSpec.GrilleStyle.MESH if ext.grille_style != VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS else ext.grille_style, 0.022, "plastic_black")
		if lay.fog.z > 0.0:
			_fogs()
		_cover_bumper(0)
	if not shape.is_chassis_cab:
		_tail_lamps()
		if has_bar(ext):
			_bar_bumper(1)
		else:
			_cover_bumper(1)
		if ext.exhaust_tips > 0:
			_exhaust()
		if ext.spare_wheel and not shape.has_bed:
			_spare_wheel()
	if ext.license_plates:
		_plates()
	if ext.badges and detail:
		_badges()


## Ring between two outlines of equal size, each at its own height off the body.
## inward: walls face the middle of the opening.
func band(end: int, outer: PackedVector2Array, inner: PackedVector2Array, lift_o: float, lift_i: float, slot: String, inward: bool = true) -> void:
	var surf: Callable = x.surf(end)
	var m: int = outer.size()
	var c: Vector2 = Vector2.ZERO
	for q: Vector2 in inner:
		c += q / float(m)
	var mid: Vector3 = x._surf_at(surf, 0.0, c)["pos"]
	var po: PackedVector3Array = PackedVector3Array()
	var pi: PackedVector3Array = PackedVector3Array()
	var ns: PackedVector3Array = PackedVector3Array()
	for k: int in range(m):
		var so: Dictionary = x._surf_at(surf, 0.0, outer[k])
		var si: Dictionary = so if outer[k] == inner[k] else x._surf_at(surf, 0.0, inner[k])
		po.append((so["pos"] as Vector3) + (so["normal"] as Vector3) * lift_o)
		pi.append((si["pos"] as Vector3) + (si["normal"] as Vector3) * lift_i)
		ns.append(so["normal"])
	for k: int in range(m):
		var k1: int = (k + 1) % m
		var g: Vector3 = (po[k1] - po[k]).cross(pi[k] - po[k])
		if g.length_squared() < 1e-16:
			continue
		g = g.normalized()
		var ref: float = g.dot(ns[k])
		if absf(ref) < 0.35:
			ref = g.dot(mid - po[k]) * (1.0 if inward else -1.0)
		if ref < 0.0:
			g = -g
		var a: int = mb.add_vertex(slot, po[k], g, outer[k])
		var b: int = mb.add_vertex(slot, po[k1], g, outer[k1])
		var d: int = mb.add_vertex(slot, pi[k], g, inner[k])
		var e: int = mb.add_vertex(slot, pi[k1], g, inner[k1])
		mb.add_tri_facing(slot, a, b, e, g)
		mb.add_tri_facing(slot, a, e, d, g)


## Walls and dark floor of an opening.
func _opening(end: int, o: PackedVector2Array, depth: float, wall: String = "plastic_black", floor_slot: String = "void") -> void:
	var d: PackedVector2Array = VGExteriorGenerator.densify(o, 0.03)
	band(end, d, d, 0.001, -depth, wall)
	_floor(end, d, depth, floor_slot)


func _floor(end: int, o: PackedVector2Array, depth: float, slot: String) -> void:
	var surf: Callable = x.surf(end)
	var c: Vector2 = Vector2.ZERO
	for q: Vector2 in o:
		c += q / float(o.size())
	var sc: Dictionary = x._surf_at(surf, 0.0, c)
	var n: Vector3 = sc["normal"]
	var ci: int = mb.add_vertex(slot, (sc["pos"] as Vector3) - n * depth, n, c)
	var ids: Array[int] = []
	for q: Vector2 in o:
		var s: Dictionary = x._surf_at(surf, 0.0, q)
		ids.append(mb.add_vertex(slot, (s["pos"] as Vector3) - (s["normal"] as Vector3) * depth, s["normal"], q))
	for k: int in range(ids.size()):
		var j: int = ids[(k + 1) % ids.size()]
		var ns: PackedVector3Array = mb.surface(slot).normals
		mb.add_tri_facing(slot, ci, ids[k], j, n + ns[ids[k]] + ns[j])


## Raised trim around an opening.
func _surround(end: int, o: PackedVector2Array, w: float, h: float, slot: String) -> void:
	var d: PackedVector2Array = VGExteriorGenerator.densify(o, 0.025)
	var a: PackedVector2Array = VGExteriorGenerator.offset_outline(d, w)
	var b: PackedVector2Array = VGExteriorGenerator.offset_outline(d, w * 0.72)
	var c: PackedVector2Array = VGExteriorGenerator.offset_outline(d, w * 0.2)
	band(end, a, b, -0.001, h * 0.8, slot, false)
	band(end, b, c, h * 0.8, h, slot)
	band(end, c, d, h, h * 0.4, slot)
	band(end, d, d, h * 0.4, -0.012, slot)


## Round reflector with a bulb, facing straight out of the body.
func _bowl(end: int, at: Vector2, r: float, front: float, depth: float, slot: String = "lamp_bowl", projector: bool = false) -> void:
	var s: Dictionary = x._surf_at(x.surf(end), 0.0, at)
	var fwd: Vector3 = Vector3(0, 0, -1.0 if end == 0 else 1.0)
	var n: Vector3 = ((s["normal"] as Vector3) * 0.35 + fwd * 0.65).normalized()
	var right: Vector3 = Vector3.UP.cross(n).normalized()
	var up: Vector3 = n.cross(right)
	var c: Vector3 = (s["pos"] as Vector3) - n * front
	var seg: int = 18
	var prev: Array[int] = []
	for k: int in range(5):
		var t: float = 1.0 - float(k) * 0.22
		var ring: Array[int] = []
		for i: int in range(seg + 1):
			var a: float = TAU * float(i) / float(seg)
			var rad: Vector3 = right * cos(a) + up * sin(a)
			ring.append(mb.add_vertex(slot, c + rad * r * t - n * depth * (1.0 - t * t), (n * r - rad * 2.0 * depth * t).normalized(), Vector2(a, t)))
		if k > 0:
			for i: int in range(seg):
				mb.add_tri_facing(slot, prev[i], prev[i + 1], ring[i + 1], n)
				mb.add_tri_facing(slot, prev[i], ring[i + 1], ring[i], n)
		prev = ring
	_disc_ring(c + n * 0.001, n, right, up, r * 1.07, r * 0.985, "chrome")
	if projector:
		_dome(c - n * depth * 0.35, n, right, up, r * 0.62, r * 0.3, "lamp_projector")
	else:
		_dome(c - n * depth * 0.62, n, right, up, r * 0.2, r * 0.34, "lamp_clear")


func _disc_ring(c: Vector3, n: Vector3, right: Vector3, up: Vector3, ro: float, ri: float, slot: String) -> void:
	var seg: int = 18
	for i: int in range(seg):
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var r0: Vector3 = right * cos(a0) + up * sin(a0)
		var r1: Vector3 = right * cos(a1) + up * sin(a1)
		var a: int = mb.add_vertex(slot, c + r0 * ro, (n + r0 * 0.5).normalized(), Vector2.ZERO)
		var b: int = mb.add_vertex(slot, c + r1 * ro, (n + r1 * 0.5).normalized(), Vector2.ZERO)
		var d: int = mb.add_vertex(slot, c + r1 * ri, (n - r1 * 0.5).normalized(), Vector2.ZERO)
		var e: int = mb.add_vertex(slot, c + r0 * ri, (n - r0 * 0.5).normalized(), Vector2.ZERO)
		mb.add_tri_facing(slot, a, b, d, n)
		mb.add_tri_facing(slot, a, d, e, n)


func _dome(c: Vector3, n: Vector3, right: Vector3, up: Vector3, r: float, h: float, slot: String) -> void:
	var seg: int = 12
	var top: int = mb.add_vertex(slot, c + n * h, n, Vector2(0.5, 0.5))
	var prev: Array[int] = []
	for k: int in range(1, 4):
		var t: float = float(k) / 3.0
		var ring: Array[int] = []
		for i: int in range(seg + 1):
			var a: float = TAU * float(i) / float(seg)
			var rad: Vector3 = right * cos(a) + up * sin(a)
			var z: float = sqrt(maxf(0.0, 1.0 - t * t))
			ring.append(mb.add_vertex(slot, c + rad * r * t + n * h * z, (rad * t + n * maxf(z, 0.05)).normalized(), Vector2(cos(a), sin(a)) * t))
		for i: int in range(seg):
			if k == 1:
				mb.add_tri_facing(slot, top, ring[i], ring[i + 1], n)
			else:
				mb.add_tri_facing(slot, prev[i], prev[i + 1], ring[i + 1], n)
				mb.add_tri_facing(slot, prev[i], ring[i + 1], ring[i], n)
		prev = ring


# ---------------------------------------------------------------- lamps

func _broken(end: int, o: PackedVector2Array) -> void:
	_opening(end, o, LAMP_DEPTH, "plastic_black", "metal_dark")
	x.patch_ring(mb, x.surf(end), o, VGExteriorGenerator.offset_outline(o, -0.012), 0.0, "lamp_lens" if end == 0 else "lamp_lens_red")


func _headlamps() -> void:
	var round_lamps: bool = ext.headlight_style == VGExteriorSpec.HeadlightStyle.ROUND_TWIN
	for side: float in [1.0, -1.0]:
		for k: int in range(lay.head.size()):
			var o: PackedVector2Array = lay.head[k] if side > 0.0 else _flip(lay.head[k])
			if side == ctx.damage.broken_headlight:
				_broken(0, o)
				continue
			var box: Rect2 = VGFasciaLayout._bounds(lay.head[k])
			if round_lamps:
				_opening(0, o, LAMP_DEPTH, "lamp_housing", "lamp_housing")
				if detail or k == 0:
					_bowl(0, Vector2(box.get_center().x * side, box.get_center().y), box.size.x * 0.43, 0.012, 0.034, "lamp_bowl", k == 1)
			else:
				_chambers(0, lay.head[k], side, 0.012, _head_split(box))
			x.patch(mb, x.surf(0), o, 0.0012, "lamp_lens", "", 4, 0.0025)
			if ext.headlight_surround or round_lamps:
				_surround(0, o, 0.009, 0.004, "chrome" if ext.grille_chrome_surround else "plastic_black")


## A lamp is split into chambers: [area as shares of the lamp's box, slot, kind],
## x from the inboard end, y from the bottom. Kinds: 0 reflector, 1 reflector
## with a bulb, 2 projector in a dark mask.
func _head_split(box: Rect2) -> Array:
	var amber: float = 1.0 - clampf(box.size.x * 0.17, 0.035, 0.075) / box.size.x
	var low: int = 2 if ext.projector_lamps else 1
	if box.size.x * amber < box.size.y * 1.45: # room for one large reflector
		return [[Rect2(-0.2, -0.2, amber + 0.2, 1.4), "lamp_bowl", low], [Rect2(amber, -0.2, 0.5, 1.4), "lamp_amber", 0]]
	var mid: float = amber * 0.46
	return [[Rect2(-0.2, -0.2, mid + 0.2, 1.4), "lamp_bowl", 1], [Rect2(mid, -0.2, amber - mid, 1.4), "lamp_bowl", low], [Rect2(amber, -0.2, 0.5, 1.4), "lamp_amber", 0]]


## Red, amber and clear areas of the tail lamps, in the same form.
func _tail_split() -> Array:
	match ext.taillight_style:
		VGExteriorSpec.TaillightStyle.VERTICAL:
			return [[Rect2(-0.2, -0.2, 1.4, 0.4), "lamp_clear", 1], [Rect2(-0.2, 0.2, 1.4, 0.2), "lamp_amber", 0], [Rect2(-0.2, 0.4, 1.4, 0.3), "lamp_red", 0], [Rect2(-0.2, 0.7, 1.4, 0.5), "lamp_red", 1]]
		VGExteriorSpec.TaillightStyle.HORIZONTAL_BAR:
			return [[Rect2(-0.2, -0.2, 0.47, 1.4), "lamp_clear", 1], [Rect2(0.27, -0.2, 0.36, 1.4), "lamp_red", 1], [Rect2(0.63, 0.4, 0.6, 0.8), "lamp_red", 0], [Rect2(0.63, -0.2, 0.6, 0.6), "lamp_amber", 0]]
		VGExteriorSpec.TaillightStyle.TRIANGLE:
			return [[Rect2(-0.2, 0.52, 0.86, 0.7), "lamp_red", 1], [Rect2(0.66, 0.52, 0.6, 0.7), "lamp_amber", 0], [Rect2(-0.2, -0.2, 0.92, 0.72), "lamp_clear", 0], [Rect2(0.72, -0.2, 0.5, 0.72), "lamp_red", 0]]
	return [[Rect2(-0.2, 0.5, 0.5, 0.7), "lamp_clear", 1], [Rect2(-0.2, -0.2, 0.5, 0.7), "lamp_red", 0], [Rect2(0.3, 0.42, 0.9, 0.8), "lamp_red", 1], [Rect2(0.3, -0.2, 0.34, 0.62), "lamp_red", 0], [Rect2(0.64, -0.2, 0.6, 0.62), "lamp_amber", 0]]


## Fills a lamp opening: sloped bezel, one reflector per chamber and the ribs
## between them. front: depth of the bezel's inner edge. o is the right lamp.
func _chambers(end: int, o: PackedVector2Array, side: float, front: float, split: Array) -> void:
	var rim: PackedVector2Array = VGExteriorGenerator.densify(o, 0.02)
	var inner: PackedVector2Array = VGExteriorGenerator.offset_outline(rim, -0.005)
	var bezel: String = "lamp_housing" if end == 0 else "plastic_black"
	band(end, rim if side > 0.0 else _flip(rim), inner if side > 0.0 else _flip(inner), 0.0005, -front, bezel)
	var box: Rect2 = VGFasciaLayout._bounds(o)
	var rest: Array[PackedVector2Array] = [inner]
	for c: Array in split:
		var r: Rect2 = c[0]
		var area: PackedVector2Array = _rect(box.position.x + r.position.x * box.size.x, box.position.x + r.end.x * box.size.x, box.position.y + r.position.y * box.size.y, box.position.y + r.end.y * box.size.y)
		var rib: float = 0.0022
		area = PackedVector2Array([area[0] + Vector2(rib, rib), area[1] + Vector2(-rib, rib), area[2] + Vector2(-rib, -rib), area[3] + Vector2(rib, -rib)])
		for part: PackedVector2Array in Geometry2D.intersect_polygons(inner, area):
			var b: Rect2 = VGFasciaLayout._bounds(part)
			if minf(b.size.x, b.size.y) < 0.008:
				continue
			_reflector(end, part if side > 0.0 else _flip(part), front, c[1], c[2])
			var left: Array[PackedVector2Array] = []
			for q: PackedVector2Array in rest:
				left.append_array(Geometry2D.clip_polygons(q, part))
			rest = left
	for q: PackedVector2Array in rest:
		_plate(end, q if side > 0.0 else _flip(q), -front, bezel)


## Flat piece following the body at a given lift.
func _plate(end: int, o: PackedVector2Array, lift: float, slot: String) -> void:
	var d: PackedVector2Array = VGExteriorGenerator.densify(o, 0.025)
	var tri: PackedInt32Array = Geometry2D.triangulate_polygon(d)
	var at: Array[Dictionary] = []
	for q: Vector2 in d:
		at.append(x._surf_at(x.surf(end), 0.0, q))
	# Flat shaded: these are narrow ribs, often bent around a corner.
	for k: int in range(0, tri.size(), 3):
		var p: Array[Vector3] = []
		var out: Vector3 = Vector3.ZERO
		for c: int in range(3):
			var s: Dictionary = at[tri[k + c]]
			p.append((s["pos"] as Vector3) + (s["normal"] as Vector3) * lift)
			out += s["normal"]
		var g: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
		if g.length_squared() < 1e-16:
			continue
		g = g.normalized() * (1.0 if g.dot(out) >= 0.0 else -1.0)
		var ids: Array[int] = []
		for c: int in range(3):
			ids.append(mb.add_vertex(slot, p[c], g, d[tri[k + c]]))
		mb.add_tri_facing(slot, ids[0], ids[1], ids[2], g)


## One lamp chamber: a faceted bowl in the chamber's own outline, with its bulb.
func _reflector(end: int, o: PackedVector2Array, front: float, slot: String, kind: int) -> void:
	var b: Rect2 = VGFasciaLayout._bounds(o)
	var small: float = minf(b.size.x, b.size.y)
	if not detail:
		_plate(end, o, -front, slot)
		return
	var depth: float = clampf(small * 0.42, 0.008, 0.036 if end == 0 else 0.02)
	var base: String = slot
	if kind == 2: # dark mask around the projector
		depth = 0.006
		base = "plastic_black"
	var d: PackedVector2Array = VGExteriorGenerator.densify(o, 0.016)
	var mid: Vector2 = b.get_center()
	var sm: Dictionary = x._surf_at(x.surf(end), 0.0, mid)
	var cp: Vector3 = sm["pos"]
	var n: Vector3 = sm["normal"]
	var rim_p: PackedVector3Array = PackedVector3Array()
	for q: Vector2 in d:
		var s: Dictionary = x._surf_at(x.surf(end), 0.0, q)
		rim_p.append((s["pos"] as Vector3) - (s["normal"] as Vector3) * front)
	var floor_c: Vector3 = cp - n * (front + depth)
	var share: Array[float] = [1.0, 0.82, 0.58, 0.32, 0.0]
	var dish: bool = slot == "lamp_bowl" # a round dish inside the chamber
	if dish:
		share = [1.0, 0.9, 0.78, 0.62, 0.42, 0.22, 0.0]
	var last: int = share.size() - 2
	var m: int = rim_p.size()
	for k: int in range(last + 1):
		var t0: float = share[k]
		var t1: float = share[k + 1]
		for i: int in range(m):
			var quad: Array[Vector3] = []
			for e: Array in [[i, t0], [(i + 1) % m, t0], [(i + 1) % m, t1], [i, t1]]:
				var t: float = e[1]
				# Out along the rim's own plane, back along the bowl.
				var flat: Vector3 = rim_p[e[0]] - (cp - n * front)
				if dish:
					flat = flat.lerp(flat.normalized() * small * 0.52, smoothstep(1.0, 0.75, t))
				quad.append(floor_c + flat * t - n * depth * (t - t * t) * 0.9 + n * depth * t)
			var g: Vector3 = (quad[2] - quad[0]).cross(quad[3] - quad[1]) if k < last else (quad[1] - quad[0]).cross(quad[2] - quad[0])
			if g.length_squared() < 1e-16:
				continue
			g = g.normalized()
			if g.dot(n) < 0.0:
				g = -g
			var ids: Array[int] = []
			for v: Vector3 in quad:
				ids.append(mb.add_vertex(base, v, g, Vector2(v.x, v.y)))
			mb.add_tri_facing(base, ids[0], ids[1], ids[2], g)
			if k < last:
				mb.add_tri_facing(base, ids[0], ids[2], ids[3], g)
	var right: Vector3 = Vector3.UP.cross(n).normalized()
	var up: Vector3 = n.cross(right)
	if kind == 2:
		_bowl(end, mid, small * 0.4, front + 0.002, 0.026, "lamp_bowl", true)
	elif kind == 1 and end == 0:
		_dome(floor_c, n, right, up, small * 0.11, depth * 0.8, "lamp_clear")
		_dome(floor_c + n * depth * 0.55, n, right, up, small * 0.13, depth * 0.35, "chrome")
	elif kind == 1:
		_dome(floor_c, n, right, up, small * 0.14, depth * 0.7, slot)


func _fogs() -> void:
	for side: float in [1.0, -1.0]:
		var o: PackedVector2Array = _circle(lay.fog.x * side, lay.fog.y, lay.fog.z)
		_opening(0, o, 0.035)
		_bowl(0, Vector2(lay.fog.x * side, lay.fog.y), lay.fog.z * 0.86, 0.008, 0.02)
		x.patch(mb, x.surf(0), VGExteriorGenerator.offset_outline(o, -0.003), 0.0, "lamp_lens", "", 2, 0.003)


func _tail_lamps() -> void:
	for side: float in [1.0, -1.0]:
		for k: int in range(lay.tail.size()):
			var o: PackedVector2Array = lay.tail[k] if side > 0.0 else _flip(lay.tail[k])
			if side == ctx.damage.broken_taillight:
				_broken(1, o)
				continue
			if ext.taillight_style == VGExteriorSpec.TaillightStyle.ROUND:
				_chambers(1, lay.tail[k], side, 0.004, [[Rect2(-0.2, -0.2, 1.4, 1.4), "lamp_red" if k == 0 else "lamp_clear", 1]])
			else:
				_chambers(1, lay.tail[k], side, 0.004, _tail_split())
			# Coloured lens over the red chambers, clear over the others.
			for c: Array in ([[Rect2(-0.2, -0.2, 1.4, 1.4), "lamp_red", 0]] if ext.taillight_style == VGExteriorSpec.TaillightStyle.ROUND else _tail_split()):
				var b: Rect2 = VGFasciaLayout._bounds(lay.tail[k])
				var r: Rect2 = c[0]
				var area: PackedVector2Array = _rect(b.position.x + r.position.x * b.size.x, b.position.x + r.end.x * b.size.x, b.position.y + r.position.y * b.size.y, b.position.y + r.end.y * b.size.y)
				for part: PackedVector2Array in Geometry2D.intersect_polygons(lay.tail[k], area):
					x.patch(mb, x.surf(1), part if side > 0.0 else _flip(part), 0.0012, "lamp_lens_red" if c[1] == "lamp_red" else "lamp_lens", "", 2, 0.0015)
	# Reflector panel that carries the lamps across the lid.
	if ext.rear_garnish and lay.tail_box.position.x > 0.3 and not shape.has_bed:
		var zc: float = lay.tail_box.end.y - lay.tail_box.size.y * 0.3
		var gh: float = lay.tail_box.size.y * 0.42
		if lay.plate_pocket.is_empty() or VGFasciaLayout._bounds(lay.plate_pocket).end.y < zc - gh * 0.5 - 0.008:
			x.patch(mb, x.surf(1), VGExteriorGenerator.rrect(0.0, zc, (lay.tail_box.position.x - 0.012) * 2.0, gh, 0.006, 3), 0.003, "lamp_red_inner", "trim_black", 3, 0.001)


# ---------------------------------------------------------------- grille

func _grille(o: PackedVector2Array) -> void:
	var bright: bool = ext.grille_chrome_surround
	_opening(0, o, GRILLE_DEPTH)
	_surround(0, o, 0.017 if bright else 0.009, 0.008, "chrome" if bright else "plastic_black")
	if ctx.lod <= 1:
		var bars: bool = ext.grille_style in [VGExteriorSpec.GrilleStyle.SLOT, VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS]
		_infill(o, ext.grille_style, 0.014, "chrome" if bright and bars else "plastic_black")


## Bars or mesh set back inside an opening of any outline.
func _infill(o: PackedVector2Array, style: int, back: float, slot: String) -> void:
	var b: Rect2 = VGFasciaLayout._bounds(o)
	var inner: PackedVector2Array = VGExteriorGenerator.offset_outline(o, 0.002)
	match style:
		VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS, VGExteriorSpec.GrilleStyle.SLOT:
			var fine: bool = style == VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS
			var n: int = maxi(2, int(round(b.size.y / (0.030 if fine else 0.045))))
			for k: int in range(n):
				var z: float = b.position.y + b.size.y * (float(k) + 0.5) / float(n)
				_bars(PackedVector2Array([Vector2(b.position.x, z), Vector2(b.end.x, z)]), inner, 0.011 if fine else 0.016, back, slot)
			_bars(PackedVector2Array([Vector2(b.get_center().x, b.position.y), Vector2(b.get_center().x, b.end.y)]), inner, 0.012, back + 0.012, "plastic_black")
		VGExteriorSpec.GrilleStyle.VERTICAL_BARS:
			var m: int = maxi(5, int(b.size.x / 0.034))
			for k: int in range(m):
				var y: float = b.position.x + b.size.x * (float(k) + 0.5) / float(m)
				_bars(PackedVector2Array([Vector2(y, b.position.y), Vector2(y, b.end.y)]), inner, 0.010, back, slot)
		_:
			var cell: float = 0.034 if style == VGExteriorSpec.GrilleStyle.MESH else 0.05
			if not detail:
				cell *= 1.8
			var nz: int = maxi(2, int(round(b.size.y / cell)))
			var ny: int = maxi(3, int(round(b.size.x / cell)))
			for k: int in range(nz):
				var z2: float = b.position.y + b.size.y * (float(k) + 0.5) / float(nz)
				_bars(PackedVector2Array([Vector2(b.position.x, z2), Vector2(b.end.x, z2)]), inner, 0.006, back, slot)
			for k: int in range(ny):
				var y2: float = b.position.x + b.size.x * (float(k) + 0.5) / float(ny)
				_bars(PackedVector2Array([Vector2(y2, b.position.y), Vector2(y2, b.end.y)]), inner, 0.006, back + 0.003, slot)


func _bars(line: PackedVector2Array, o: PackedVector2Array, w: float, back: float, slot: String) -> void:
	var surf: Callable = x.surf(0)
	for seg: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(line, o):
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[seg.size() - 1]
		var n: int = clampi(int(ceil(a.distance_to(b) / 0.09)), 1, 12)
		var path: Array = []
		for k: int in range(n + 1):
			var s: Dictionary = x._surf_at(surf, 0.0, a.lerp(b, float(k) / float(n)))
			path.append({"pos": (s["pos"] as Vector3) - (s["normal"] as Vector3) * (back + 0.008), "normal": s["normal"]})
		x.strip(mb, path, w, 0.008, slot, false)


# ---------------------------------------------------------------- bumpers

func _stop_s(end: int) -> float:
	var a: Dictionary = shape.arches[end]
	return float(a["s"]) + (-1.0 if end == 0 else 1.0) * (float(a["r"]) + 0.012)


## Bumper that is part of the body: shut line on its top edge, optional rub strip.
func _cover_bumper(end: int) -> void:
	if ext.rub_strips:
		var z: float = lay.strip_f if end == 0 else lay.strip_r
		x.strip(mb, x._wrap_path(end, z, _stop_s(end) + (-0.04 if end == 0 else 0.04)), 0.034, 0.010, "plastic_black")
	if ext.bumper_style == VGExteriorSpec.BumperStyle.BODY_COLOR and ctx.lod <= 1:
		var low: float = lay.f_low if end == 0 else lay.r_low
		x.strip(mb, x._wrap_path(end, low + 0.014, _stop_s(end)), 0.026, 0.005, "plastic_black")


## Separate truck bumper: one formed bar standing clear of the body, with its
## ends turned in, and a step pad on the rear one.
func _bar_bumper(end: int) -> void:
	var top: float = (lay.f_bump if end == 0 else lay.r_bump) - 0.012
	var low: float = maxf((lay.f_low if end == 0 else lay.r_low) + 0.015, top - 0.235)
	var h: float = top - low
	var path: Array = x._wrap_path(end, (top + low) * 0.5, _stop_s(end) + (-0.02 if end == 0 else 0.02))
	var prof: Array[Vector2] = [Vector2(-0.02, 0.0), Vector2(0.035, 0.0), Vector2(0.052, h * 0.06), Vector2(0.062, h * 0.22), Vector2(0.066, h * 0.45), Vector2(0.066, h * 0.62), Vector2(0.060, h * 0.86), Vector2(0.048, h * 0.97), Vector2(0.030, h), Vector2(-0.02, h)]
	var rows: Array = []
	var nrm: Array = []
	var n: int = path.size()
	for k: int in range(n):
		var p: Vector3 = path[k]["pos"]
		var t: Vector3 = (path[mini(k + 1, n - 1)]["pos"] as Vector3) - (path[maxi(k - 1, 0)]["pos"] as Vector3)
		t = Vector3(t.x, 0, t.z).normalized()
		var out: Vector3 = Vector3(t.z, 0, -t.x)
		if out.dot(path[k]["normal"]) < 0.0:
			out = -out
		var row: PackedVector3Array = PackedVector3Array()
		var rn: PackedVector3Array = PackedVector3Array()
		for j: int in range(prof.size()):
			var q: Vector2 = prof[j]
			row.append(Vector3(p.x, low + q.y, p.z) + out * (q.x + 0.012))
			var d: Vector2 = (prof[mini(j + 1, prof.size() - 1)] - prof[maxi(j - 1, 0)]).normalized()
			rn.append((out * d.y + Vector3(0, -d.x, 0)).normalized())
		rows.append(row)
		nrm.append(rn)
	var slot: String = "chrome"
	for k: int in range(n - 1):
		for j: int in range(prof.size() - 1):
			var ids: Array[int] = []
			for c: Vector2i in [Vector2i(k, j), Vector2i(k + 1, j), Vector2i(k + 1, j + 1), Vector2i(k, j + 1)]:
				ids.append(mb.add_vertex(slot, (rows[c.x] as PackedVector3Array)[c.y], (nrm[c.x] as PackedVector3Array)[c.y], Vector2(c.x, c.y)))
			var f: Vector3 = (nrm[k] as PackedVector3Array)[j] + (nrm[k] as PackedVector3Array)[j + 1]
			mb.add_tri_facing(slot, ids[0], ids[1], ids[2], f)
			mb.add_tri_facing(slot, ids[0], ids[2], ids[3], f)
	for e: int in [0, n - 1]:
		var f2: Vector3 = ((path[e]["pos"] as Vector3) - (path[1 if e == 0 else n - 2]["pos"] as Vector3)).normalized()
		var cap: Array[int] = []
		for q3: Vector3 in (rows[e] as PackedVector3Array):
			cap.append(mb.add_vertex(slot, q3, f2, Vector2.ZERO))
		for j: int in range(1, cap.size() - 1):
			mb.add_tri_facing(slot, cap[0], cap[j], cap[j + 1], f2)
	# Rubber pad: along the face in front, on top as a step at the back.
	var pad: Array = []
	for k: int in range(n):
		var r0: PackedVector3Array = rows[k]
		if end == 0:
			pad.append({"pos": r0[6].lerp(r0[5], 0.3), "normal": (nrm[k] as PackedVector3Array)[5]})
		else:
			pad.append({"pos": r0[8] - ((nrm[k] as PackedVector3Array)[5]) * 0.004, "normal": Vector3.UP})
	x.strip(mb, pad, 0.03 if end == 0 else 0.052, 0.005, "plastic_black")


# ---------------------------------------------------------------- lid, plate, badge, exhaust

## Shut line of the boot lid, hatch or tailgate on the rear face.
func _lid_lines(shut: Array) -> void:
	var y_cut: float = clampf(lay.tail_box.position.x - 0.022, 0.3, shape.half_w - 0.12)
	if ext.taillight_style == VGExteriorSpec.TaillightStyle.ROUND or shape.has_bed:
		y_cut = minf(y_cut, shape.half_width_at(shape.L, lay.r_top - 0.05) - 0.05)
	var z_top: float = lay.r_top - 0.006
	var z_bot: float = lay.r_bump + 0.012
	if z_top - z_bot < 0.08:
		return
	var run: Array = []
	var r: float = minf(0.05, (z_top - z_bot) * 0.3)
	var pts: Array[Vector2] = [Vector2(y_cut, z_top)]
	for k: int in range(5):
		var a: float = PI * 0.5 * float(k) / 4.0
		pts.append(Vector2(y_cut - r + r * cos(a), z_bot + r - r * sin(a)))
	for k: int in range(pts.size() - 1, -1, -1):
		pts.append(Vector2(-pts[k].x, pts[k].y))
	for k: int in range(pts.size() - 1):
		var steps: int = maxi(1, int(ceil(pts[k].distance_to(pts[k + 1]) / 0.035)))
		for m: int in range(steps):
			var q: Vector2 = pts[k].lerp(pts[k + 1], float(m) / float(steps))
			run.append(shape.project_end(1, q.x, q.y))
	run.append(shape.project_end(1, pts[pts.size() - 1].x, pts[pts.size() - 1].y))
	shut.append(run)


func _plates() -> void:
	for end: int in [0, 1]:
		if end == 1 and shape.is_chassis_cab:
			continue
		if end == 0 and ctx.damage.missing_front_plate:
			continue
		var z: float = lay.plate_f if end == 0 else lay.plate_r
		var w: float = 0.305
		var h: float = 0.152
		var lift: float = 0.006
		if end == 0 and has_bar(ext):
			z = lay.f_bump - 0.125
			lift = 0.088
		elif end == 0 and ext.rub_strips and absf(z - lay.strip_f) < h * 0.5 + 0.02:
			lift = 0.018
		elif end == 1 and not lay.plate_pocket.is_empty():
			_pocket()
			lift = -0.008
		elif end == 1 and has_bar(ext) and not shape.has_bed:
			z = lay.r_bump - 0.125
			lift = 0.088
		elif end == 1 and ext.rub_strips and absf(z - lay.strip_r) < h * 0.5 + 0.02:
			lift = 0.018
		var n: Vector3 = shape.project_end(end, 0.0, z)["normal"]
		n = Vector3(0, n.y * 0.5, n.z).normalized()
		if has_bar(ext) and end == 0:
			n = Vector3(0, 0, -1)
		elif has_bar(ext) and not shape.has_bed and lay.plate_pocket.is_empty():
			n = Vector3(0, 0, 1)
		var up: Vector3 = (Vector3.UP - n * n.y).normalized()
		# A flat plate on a curved panel: rest it on the furthest point it covers.
		var p0: Vector3 = shape.project_end(end, 0.0, z)["pos"]
		var far: float = 0.0
		for c: Vector2 in [Vector2(0.15, 0.076), Vector2(0.15, -0.076), Vector2(0, 0.076), Vector2(0, -0.076)]:
			far = maxf(far, ((shape.project_end(end, c.x, z + c.y)["pos"] as Vector3) - p0 - Vector3(c.x, 0, 0) - up * c.y).dot(n))
		var p: Vector3 = p0 + n * (far + lift)
		VGExteriorGenerator.plate_face(mb, ctx, p + n * 0.004, n, w, h)
		var right: Vector3 = Vector3.UP.cross(n).normalized()
		mb.add_rounded_box("plastic_black" if end == 0 else "metal_dark", p - n * 0.002, Vector3(w + 0.02, h + 0.02, 0.010), 0.25, 8, 2, Basis(right, n.cross(right).normalized(), n))


## Recess in the lid that holds the plate, with a lamp bar over it.
func _pocket() -> void:
	var o: PackedVector2Array = VGExteriorGenerator.densify(lay.plate_pocket, 0.03)
	var inner: PackedVector2Array = VGExteriorGenerator.offset_outline(o, -0.012)
	band(1, o, inner, 0.0, -0.016, "paint")
	x.patch(mb, x.surf(1), inner, -0.016, "paint", "", 3, 0.0)
	var b: Rect2 = VGFasciaLayout._bounds(lay.plate_pocket)
	var bar: Array = []
	for k: int in range(9):
		bar.append(shape.project_end(1, lerpf(b.position.x, b.end.x, float(k) / 8.0), b.end.y + 0.004))
	x.strip(mb, bar, 0.024, 0.014, "chrome" if ext.chrome_window_trim else "paint")


func _badges() -> void:
	# Front: in the grille, else on the panel above it.
	var zf: float = lay.f_top - 0.012
	var lift: float = 0.004
	if not lay.grilles.is_empty() and ext.grille_shape != VGExteriorSpec.GrilleShape.SPLIT:
		zf = lay.grille_box.get_center().y
		lift = -0.002
	if ext.grille_shape != VGExteriorSpec.GrilleShape.SPLIT or lay.grilles.is_empty():
		_emblem(0, zf, lift, 0.042)
	else: # no room on the nose: a small badge on the hood
		_emblem_at(shape.top_point(shape.s_hood + 0.035, 0.0), 0.002, 0.026)
	if shape.is_chassis_cab:
		return
	var zr: float = lay.r_top - 0.045
	if not lay.plate_pocket.is_empty():
		zr = (VGFasciaLayout._bounds(lay.plate_pocket).end.y + 0.02 + lay.r_top) * 0.5
	if not shape.has_bed and not ext.spare_wheel: # the tailgate handle sits there
		_emblem(1, zr, 0.004, 0.034)
	# Model name: on the lid beside the lamp, clear of both.
	var ym: float = lay.tail_box.position.x - 0.14
	if ym < 0.28:
		return
	var zm: float = maxf(lay.r_bump + 0.06, lay.tail_box.position.y + 0.01)
	if shape.has_bed:
		zm = lay.r_top - 0.10
	for k: int in range(6):
		var s: Dictionary = shape.project_end(1, -ym - 0.045 + float(k) * 0.018, zm)
		var n: Vector3 = s["normal"]
		mb.add_rounded_box("badge", (s["pos"] as Vector3) + n * 0.002, Vector3(0.012, 0.018 if k % 3 == 0 else 0.013, 0.004), 0.5, 6, 2, Basis.looking_at(-n, Vector3.UP))


## Oval ring with a cross in it, standing a few millimetres proud.
func _emblem(end: int, z: float, lift: float, r: float) -> void:
	_emblem_at(shape.project_end(end, 0.0, z), lift, r)


func _emblem_at(s: Dictionary, lift: float, r: float) -> void:
	var n: Vector3 = s["normal"]
	var right: Vector3 = Vector3.UP.cross(n).normalized()
	var up: Vector3 = n.cross(right)
	var c: Vector3 = (s["pos"] as Vector3) + n * (lift + 0.004)
	var ring: PackedVector3Array = PackedVector3Array()
	for k: int in range(21):
		var a: float = TAU * float(k) / 20.0
		ring.append(c + right * cos(a) * r + up * sin(a) * r * 0.66)
	mb.add_tube("badge", ring, 0.0045, 6)
	mb.add_tube("badge", PackedVector3Array([c - right * r * 0.86, c + right * r * 0.86]), 0.0045, 6)
	mb.add_tube("badge", PackedVector3Array([c - up * r * 0.6, c + up * r * 0.6]), 0.0038, 6)


## Spare wheel in a hard cover, carried upright on the tailgate.
func _spare_wheel() -> void:
	var r: float = minf(ctx.def.wheels.tire_radius() * 0.94, lay.tail_box.position.x - 0.03)
	var zc: float = lay.r_bump + 0.05 + r
	var back: float = 0.0
	for q: Vector2 in [Vector2(0.0, zc), Vector2(0.0, zc - r * 0.8), Vector2(r * 0.8, zc)]:
		back = maxf(back, (shape.project_end(1, q.x, minf(q.y, lay.r_top - 0.02))["pos"] as Vector3).z)
	var body: bool = ext.cladding == 0
	var seg: int = 40 if detail else 16
	# Profile: (radius, depth behind the body).
	var prof: Array[Vector2] = [Vector2(r * 0.7, -0.06), Vector2(r * 0.96, 0.02), Vector2(r, 0.045), Vector2(r, 0.165), Vector2(r * 0.985, 0.185), Vector2(r * 0.94, 0.2), Vector2(r * 0.8, 0.206), Vector2(r * 0.76, 0.2), Vector2(r * 0.3, 0.206), Vector2(0.0, 0.208)]
	for k: int in range(prof.size() - 1):
		var slot: String = "plastic_black" if k < 4 or not body else "paint"
		var d: Vector2 = prof[k + 1] - prof[k]
		for i: int in range(seg):
			var ids: Array[int] = []
			var f: Vector3 = Vector3.ZERO
			for e: Array in [[k, i], [k, i + 1], [k + 1, i + 1], [k + 1, i]]:
				var a: float = TAU * float(e[1]) / float(seg)
				var out: Vector3 = Vector3(cos(a), sin(a), 0.0)
				var n: Vector3 = (out * d.y + Vector3(0, 0, -d.x)).normalized()
				f += n
				ids.append(mb.add_vertex(slot, Vector3(0, zc, back) + out * prof[e[0]].x + Vector3(0, 0, prof[e[0]].y), n, Vector2(cos(a), sin(a)) * prof[e[0]].x))
			mb.add_tri_facing(slot, ids[0], ids[1], ids[2], f)
			if k < prof.size() - 2:
				mb.add_tri_facing(slot, ids[0], ids[2], ids[3], f)


func _exhaust() -> void:
	var z: float = lay.r_low - 0.018
	var count: int = mini(ext.exhaust_tips, 4)
	for k: int in range(count):
		var sd: float = -1.0 if (count < 2 or k % 2 == 0) else 1.0
		var y: float = sd * (shape.half_w * 0.56 - 0.085 * float(k / 2))
		var tip: Vector3 = shape.project_end(1, y, lay.r_low + 0.03)["pos"]
		var p1: Vector3 = Vector3(y, z, tip.z - 0.005)
		mb.add_tube("chrome", PackedVector3Array([p1 - Vector3(0, -0.01, 0.28), p1 - Vector3(0, 0, 0.12), p1]), 0.030, 16, false, false)
		mb.add_tube("metal_dark", PackedVector3Array([p1 + Vector3(0, 0, 0.001), p1 - Vector3(0, 0, 0.055)]), 0.0265, 16, false, true)
