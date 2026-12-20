class_name VGWheelGenerator
extends RefCounted
## Wheel assembly: tire (sidewall bulge, shoulders, circumferential and
## lateral tread grooves in geometry), rim (lip, dish, barrel, spokes by
## design; the lateral tread cuts are drawn by the tire shader), hub, center cap, lug nuts, brake disc and caliper.
##
## Local frame: axle along X, outer face toward +X, wheel center at origin.
## The builder mirrors it for left-side wheels. Brake parts are not mirrored
## per side here (the caliper sits at the top-rear in this frame).

var ctx: VGBuildContext
var spec: VGWheelSpec
var R: float # tire outer radius
var rr: float # rim (bead seat) radius
var tw: float # tire width
var seg: int # angular segments
var design: int # effective rim design (a missing hubcap exposes the plain steel wheel)
var no_hubcap: bool = false
var flat: bool = false
const FLAT_DROP: float = 0.05 # how far a flat tire lowers the wheel center


func _init(build_ctx: VGBuildContext) -> void:
	ctx = build_ctx
	spec = ctx.def.wheels
	R = spec.tire_radius()
	rr = spec.rim_radius()
	tw = spec.tire_width()
	seg = int(round(clampf(96.0 * ctx.detail, 24.0, 160.0) / 8.0)) * 8
	design = spec.rim_design


static var _mesh_cache: Dictionary = {}
## Guards _mesh_cache: vehicles may be built on several threads (traffic).
static var _cache_mutex: Mutex = Mutex.new()
const CACHE_LIMIT: int = 256


func cache_key() -> String:
	return "%s|%d|%.3f|%s|%s|%s" % [VehicleDefinition._resource_signature(spec), seg, ctx.detail, VehicleDefinition._resource_signature(ctx.def.appearance), no_hubcap, flat]


## Damage variants: missing_hubcap shows the bare steel wheel; is_flat
## squashes the tire bottom (the builder lowers that wheel by FLAT_DROP).
func build_mesh(missing_hubcap: bool = false, is_flat: bool = false) -> ArrayMesh:
	no_hubcap = missing_hubcap and spec.rim_design == VGWheelSpec.RimDesign.STEEL_HUBCAP
	flat = is_flat
	design = VGWheelSpec.RimDesign.STEEL_PLAIN if no_hubcap else spec.rim_design
	var key: String = cache_key()
	_cache_mutex.lock()
	var hit: ArrayMesh = _mesh_cache.get(key)
	_cache_mutex.unlock()
	if hit != null:
		return hit
	var mb: VGMeshBuilder = VGMeshBuilder.new()
	build(mb)
	var mesh: ArrayMesh = mb.commit(ctx.materials)
	# Kept on the mesh: reading surface arrays back from a worker thread waits
	# for the main thread to finish a frame (one sync per surface).
	mesh.set_meta("tris", mb.triangle_count())
	_cache_mutex.lock()
	if _mesh_cache.size() >= CACHE_LIMIT:
		_mesh_cache.clear() # unbounded otherwise: every paint colour is a new key
	_mesh_cache[key] = mesh
	_cache_mutex.unlock()
	return mesh


func build(mb: VGMeshBuilder) -> void:
	_tire(mb)
	if flat:
		_flatten(mb)
	_rim(mb)
	if ctx.lod <= 1:
		_brakes(mb)


# ------------------------------------------------------------------ tire

func _tire_profile() -> Array:
	## Returns [points (Vector2 x, r), is_tread flags].
	var pts: PackedVector2Array = PackedVector2Array()
	var tread: Array[bool] = []
	var hw: float = tw * 0.5
	var sw: float = R - rr
	var bulge: float = tw * 0.045
	var shoulder: float = minf(0.022, sw * 0.25)
	# Inner bead -> inner sidewall (bulging) -> shoulder.
	var side_n: int = 7
	for k: int in range(side_n + 1):
		var t: float = float(k) / float(side_n)
		var r: float = lerpf(rr + 0.004, R - shoulder, t)
		var x: float = -hw + 0.012 - bulge * sin(t * PI) * 0.9 - 0.006 * t
		pts.append(Vector2(x, r)); tread.append(false)
	# Rounded shoulder.
	for k: int in range(1, 4):
		var a: float = float(k) / 4.0 * PI * 0.5
		pts.append(Vector2(-hw + 0.006 - 0.006 + shoulder * (1.0 - cos(a)), R - shoulder + shoulder * sin(a))); tread.append(k >= 2)
	# Tread face with circumferential grooves (profile notches).
	var grooves: int = 2 if tw < 0.2 else 3
	if spec.tread_pattern == VGWheelSpec.TreadPattern.BLOCK_OFFROAD:
		grooves = 2
	var x0: float = -hw + shoulder
	var x1: float = hw - shoulder
	var gw: float = 0.009
	var gd: float = 0.008
	var cols: Array[float] = []
	for g: int in range(grooves):
		cols.append(lerpf(x0, x1, float(g + 1) / float(grooves + 1)))
	pts.append(Vector2(x0, R)); tread.append(true)
	for gx: float in cols:
		pts.append(Vector2(gx - gw, R)); tread.append(true)
		pts.append(Vector2(gx - gw * 0.6, R - gd)); tread.append(false)
		pts.append(Vector2(gx + gw * 0.6, R - gd)); tread.append(false)
		pts.append(Vector2(gx + gw, R)); tread.append(true)
	pts.append(Vector2(x1, R)); tread.append(true)
	for k: int in range(1, 4):
		var a2: float = float(k) / 4.0 * PI * 0.5
		pts.append(Vector2(hw - shoulder + shoulder * sin(a2), R - shoulder + shoulder * cos(a2))); tread.append(k <= 2)
	# Outer sidewall (with a rim-protector rib) -> outer bead.
	for k: int in range(1, side_n + 1):
		var t2: float = float(k) / float(side_n)
		var r2: float = lerpf(R - shoulder, rr + 0.004, t2)
		var x2: float = hw - 0.006 + bulge * sin((1.0 - t2) * PI) * 0.9
		if k == side_n - 1:
			x2 += 0.006 # rim protector rib
		pts.append(Vector2(x2, r2)); tread.append(false)
	return [pts, tread]


func _tire(mb: VGMeshBuilder) -> void:
	var prof: Array = _tire_profile()
	var pts: PackedVector2Array = prof[0]
	var rows: Array = []
	for c: int in range(seg + 1):
		var ang: float = TAU * float(c) / float(seg)
		var cs: float = cos(ang)
		var sn: float = sin(ang)
		var row: PackedVector3Array = PackedVector3Array()
		for k: int in range(pts.size()):
			var p: Vector2 = pts[k]
			var r: float = p.y
			row.append(Vector3(p.x, r * cs, r * sn))
		rows.append(row)
	# Rows are angles (i), columns walk the profile (j): dj x di points
	# inward here, so flip to face outward.
	mb.paint_color = Color(0.6, 0, 0, 1) # tires are dirt-exposed
	mb.add_grid("tire", rows, [], true, 0, false)
	mb.paint_color = Color.WHITE


# ------------------------------------------------------------------ rim

func _rim(mb: VGMeshBuilder) -> void:
	var hw: float = tw * 0.5
	var lip_x: float = hw - 0.012
	var lip_r: float = rr + 0.014
	var barrel_r: float = rr - 0.012
	var inner_x: float = -hw + 0.02
	var face_x: float = lip_x - spec.rim_dish_depth # spoke root plane at the barrel
	var hub_r: float = maxf(0.065, rr * 0.30)
	var hub_x: float = face_x + spec.rim_dish_depth * 0.55 + 0.01
	var lseg: int = seg
	# Outer lip: rounded flange, then step down into the dish.
	var lip: PackedVector2Array = PackedVector2Array([
		Vector2(lip_x - 0.016, rr + 0.001),
		Vector2(lip_x - 0.004, lip_r - 0.002),
		Vector2(lip_x, lip_r - 0.008),
		Vector2(lip_x + 0.002, lip_r - 0.016),
		Vector2(lip_x - 0.002, barrel_r + 0.004),
		Vector2(face_x + 0.006, barrel_r),
	])
	# Lathe normals: profile walking -x at the top faces outward radially when
	# the radius is constant; here the lip curls, so emit as a strip with
	# normals from the profile and orientation fixed by facing checks.
	_lathe_facing(mb, "rim", lip, lseg, Vector3(1, 0, 0))
	# Barrel (dark), visible through the spokes.
	var barrel: PackedVector2Array = PackedVector2Array([
		Vector2(face_x + 0.006, barrel_r),
		Vector2(face_x - 0.03, barrel_r - 0.006),
		Vector2(inner_x, barrel_r - 0.006),
	])
	_lathe_inward(mb, "rim_dark", barrel, lseg)
	# Back wall of the wheel (closes the barrel; makes spokes read against a dark interior).
	mb.xform = Transform3D.IDENTITY
	mb.add_disc("rim_dark", inner_x, barrel_r - 0.006, lseg / 2, true, hub_r * 0.8)

	match design:
		VGWheelSpec.RimDesign.STEEL_PLAIN, VGWheelSpec.RimDesign.STEEL_HUBCAP:
			_steel_face(mb, face_x, barrel_r, hub_r)
		_:
			_spokes(mb, face_x, barrel_r, hub_r, hub_x)
	_hub(mb, hub_x, hub_r)


func _lathe_facing(mb: VGMeshBuilder, slot: String, prof: PackedVector2Array, segs: int, _hint: Vector3) -> void:
	## Lathe whose faces point away from the axle/outward-front. Orientation
	## is resolved per triangle against the profile normal.
	var np: int = prof.size()
	var base: int = mb.surface(slot).verts.size()
	# Per-segment normals, oriented outward/frontward (+x or +r). Vertex
	# normals average the adjacent segments so a tight curl (the lip's inner
	# wall) keeps every triangle facing the same side as its shading normal.
	var sn2: PackedVector2Array = PackedVector2Array()
	for k: int in range(np - 1):
		var d: Vector2 = prof[k + 1] - prof[k]
		var n2: Vector2 = Vector2(-d.y, d.x).normalized()
		if n2.x + n2.y < 0.0:
			n2 = -n2
		sn2.append(n2)
	var pn: PackedVector2Array = PackedVector2Array()
	for k: int in range(np):
		var acc: Vector2 = Vector2.ZERO
		if k > 0:
			acc += sn2[k - 1]
		if k < np - 1:
			acc += sn2[k]
		pn.append(acc.normalized())
	for k: int in range(np):
		for c: int in range(segs):
			var ang: float = TAU * float(c) / float(segs)
			var cs: float = cos(ang)
			var sn: float = sin(ang)
			mb.add_vertex(slot, Vector3(prof[k].x, prof[k].y * cs, prof[k].y * sn), Vector3(pn[k].x, pn[k].y * cs, pn[k].y * sn), Vector2(float(c) / segs, float(k)))
	var s: VGMeshBuilder.Surface = mb.surface(slot)
	for k: int in range(np - 1):
		for c: int in range(segs):
			var c1: int = (c + 1) % segs
			var a: int = base + k * segs + c
			var b: int = base + (k + 1) * segs + c
			var cc: int = base + (k + 1) * segs + c1
			var d2: int = base + k * segs + c1
			var ang2: float = TAU * (float(c) + 0.5) / float(segs)
			var f: Vector3 = Vector3(sn2[k].x, sn2[k].y * cos(ang2), sn2[k].y * sin(ang2))
			mb.add_tri_facing(slot, a, b, cc, f)
			mb.add_tri_facing(slot, a, cc, d2, f)


func _lathe_inward(mb: VGMeshBuilder, slot: String, prof: PackedVector2Array, segs: int) -> void:
	var np: int = prof.size()
	var base: int = mb.surface(slot).verts.size()
	for k: int in range(np):
		for c: int in range(segs):
			var ang: float = TAU * float(c) / float(segs)
			var cs: float = cos(ang)
			var sn: float = sin(ang)
			mb.add_vertex(slot, Vector3(prof[k].x, prof[k].y * cs, prof[k].y * sn), Vector3(0, -cs, -sn), Vector2(float(c) / segs, float(k)))
	var s: VGMeshBuilder.Surface = mb.surface(slot)
	for k: int in range(np - 1):
		for c: int in range(segs):
			var c1: int = (c + 1) % segs
			var a: int = base + k * segs + c
			var b: int = base + (k + 1) * segs + c
			var cc: int = base + (k + 1) * segs + c1
			var d2: int = base + k * segs + c1
			mb.add_tri_facing(slot, a, b, cc, s.normals[a])
			mb.add_tri_facing(slot, a, cc, d2, s.normals[a])


func _spoke_angles() -> Array[float]:
	var n: int = spec.spoke_count
	var out: Array[float] = []
	match spec.rim_design:
		VGWheelSpec.RimDesign.MULTI_SPOKE:
			n = maxi(n, 9)
		VGWheelSpec.RimDesign.MESH:
			n = maxi(n, 8)
		VGWheelSpec.RimDesign.TURBINE:
			n = maxi(n, 12)
	for k: int in range(n):
		out.append(TAU * float(k) / float(n) + PI * 0.5)
	return out


func _spokes(mb: VGMeshBuilder, face_x: float, barrel_r: float, hub_r: float, hub_x: float) -> void:
	var angles: Array[float] = _spoke_angles()
	var n: int = angles.size()
	var pitch: float = TAU / float(n)
	for a: float in angles:
		match spec.rim_design:
			VGWheelSpec.RimDesign.FIVE_SPOKE:
				_spoke(mb, a, a, face_x, barrel_r, hub_r, hub_x, 0.055 * (5.0 / n) + 0.02, 0.032, 0.0)
			VGWheelSpec.RimDesign.SPLIT_SPOKE:
				var spread: float = pitch * 0.16
				_spoke(mb, a, a - spread, face_x, barrel_r, hub_r, hub_x, 0.024, 0.028, 0.0)
				_spoke(mb, a, a + spread, face_x, barrel_r, hub_r, hub_x, 0.024, 0.028, 0.0)
			VGWheelSpec.RimDesign.MULTI_SPOKE:
				_spoke(mb, a, a, face_x, barrel_r, hub_r, hub_x, 0.022, 0.026, 0.0)
			VGWheelSpec.RimDesign.MESH:
				_spoke(mb, a, a - pitch * 0.5, face_x, barrel_r, hub_r, hub_x, 0.014, 0.02, 0.0)
				_spoke(mb, a, a + pitch * 0.5, face_x, barrel_r, hub_r, hub_x, 0.014, 0.02, 0.0)
			VGWheelSpec.RimDesign.TURBINE:
				_spoke(mb, a, a + pitch * 0.9, face_x, barrel_r, hub_r, hub_x, 0.03, 0.02, 0.4)


## One spoke from the hub (angle a_root) to the barrel (angle a_tip).
## Cross-section: flat back, chamfered front with a crowned face.
func _spoke(mb: VGMeshBuilder, a_root: float, a_tip: float, face_x: float, barrel_r: float, hub_r: float, hub_x: float, width: float, thick: float, twist: float) -> void:
	var steps: int = 7 if ctx.lod == 0 else 4
	var rows: Array = []
	for k: int in range(steps + 1):
		var t: float = float(k) / float(steps)
		var ang: float = lerpf(a_root, a_tip, t)
		var r: float = lerpf(hub_r * 0.92, barrel_r + 0.004, t)
		# Spoke face is convex toward the outside near the hub.
		var x: float = lerpf(hub_x, face_x + 0.004, smoothstep(0.0, 1.0, t))
		var radial: Vector3 = Vector3(0, cos(ang), sin(ang))
		var tang: Vector3 = Vector3(0, -sin(ang), cos(ang))
		var axial: Vector3 = Vector3(1, 0, 0)
		if twist != 0.0:
			tang = (tang + axial * twist).normalized()
		var w: float = lerpf(width * 1.25, width * 0.85, t) * 0.5
		var th: float = thick
		var c: Vector3 = axial * x + radial * r
		var ring: PackedVector3Array = PackedVector3Array([
			c - tang * w - axial * th,
			c - tang * w,
			c - tang * w * 0.62 + axial * 0.006,
			c + tang * w * 0.62 + axial * 0.006,
			c + tang * w,
			c + tang * w - axial * th,
		])
		rows.append(ring)
	# Emit with per-quad facing (outward from spoke center line).
	var np: int = (rows[0] as PackedVector3Array).size()
	for k: int in range(steps):
		var r0: PackedVector3Array = rows[k]
		var r1: PackedVector3Array = rows[k + 1]
		var center: Vector3 = Vector3.ZERO
		for p: Vector3 in r0:
			center += p
		center /= float(np)
		for j: int in range(np):
			var j1: int = (j + 1) % np
			var p0: Vector3 = r0[j]
			var p1: Vector3 = r1[j]
			var p2: Vector3 = r1[j1]
			var p3: Vector3 = r0[j1]
			var f: Vector3 = ((p0 + p3) * 0.5 - center).normalized()
			var nrm: Vector3 = (p1 - p0).cross(p3 - p0).normalized()
			if nrm.dot(f) < 0.0:
				nrm = -nrm
			var a: int = mb.add_vertex("rim", p0, nrm, Vector2(0, k))
			var b: int = mb.add_vertex("rim", p1, nrm, Vector2(0, k + 1))
			var cc: int = mb.add_vertex("rim", p2, nrm, Vector2(1, k + 1))
			var d: int = mb.add_vertex("rim", p3, nrm, Vector2(1, k))
			mb.add_tri_facing("rim", a, b, cc, nrm)
			mb.add_tri_facing("rim", a, cc, d, nrm)


func _steel_face(mb: VGMeshBuilder, face_x: float, barrel_r: float, hub_r: float) -> void:
	# Stamped steel disc: shallow dish with a raised ring and ventilation holes
	# (holes represented as recessed dark ovals: geometry depth, dark slot).
	var prof: PackedVector2Array = PackedVector2Array([
		Vector2(face_x + 0.004, barrel_r),
		Vector2(face_x + 0.012, barrel_r * 0.86),
		Vector2(face_x + 0.006, barrel_r * 0.72),
		Vector2(face_x + 0.016, barrel_r * 0.58),
		Vector2(face_x + 0.03, hub_r * 1.05),
		Vector2(face_x + 0.03, hub_r * 0.9),
	])
	var slot: String = "rim" if design == VGWheelSpec.RimDesign.STEEL_PLAIN else "plastic_grey"
	_lathe_facing(mb, slot, prof, seg, Vector3.RIGHT)
	if design == VGWheelSpec.RimDesign.STEEL_HUBCAP:
		# Hubcap ribs.
		for k: int in range(12):
			var ang: float = TAU * float(k) / 12.0
			var radial: Vector3 = Vector3(0, cos(ang), sin(ang))
			var tang: Vector3 = Vector3(0, -sin(ang), cos(ang))
			var p0: Vector3 = Vector3(face_x + 0.022, 0, 0) + radial * hub_r * 1.2
			var p1: Vector3 = Vector3(face_x + 0.012, 0, 0) + radial * barrel_r * 0.85
			mb.add_tube("plastic_grey", PackedVector3Array([p0, p1]), 0.006, 4)
			var _t: Vector3 = tang
	else:
		var holes: int = 6
		for k: int in range(holes):
			var ang2: float = TAU * (float(k) + 0.5) / float(holes)
			var c: Vector3 = Vector3(face_x + 0.009, 0, 0) + Vector3(0, cos(ang2), sin(ang2)) * barrel_r * 0.72
			var basis: Basis = Basis(Vector3(0, -sin(ang2), cos(ang2)), Vector3(0, cos(ang2), sin(ang2)), Vector3(-1, 0, 0)) # right-handed
			mb.add_rounded_box("rim_dark", c, Vector3(0.045, 0.03, 0.006), 0.9, 10, 4, basis)


func _hub(mb: VGMeshBuilder, hub_x: float, hub_r: float) -> void:
	# Hub boss + center cap dome.
	var boss: PackedVector2Array = PackedVector2Array([
		Vector2(hub_x - 0.03, hub_r),
		Vector2(hub_x, hub_r),
		Vector2(hub_x + 0.004, hub_r * 0.92),
		Vector2(hub_x + 0.004, hub_r * 0.55),
	])
	_lathe_facing(mb, "rim", boss, seg / 2, Vector3.RIGHT)
	var cap: PackedVector2Array = PackedVector2Array([
		Vector2(hub_x + 0.004, hub_r * 0.55),
		Vector2(hub_x + 0.012, hub_r * 0.5),
		Vector2(hub_x + 0.018, hub_r * 0.35),
		Vector2(hub_x + 0.021, hub_r * 0.15),
		Vector2(hub_x + 0.022, 0.001),
	])
	_lathe_facing(mb, "chrome" if design != VGWheelSpec.RimDesign.STEEL_PLAIN else "metal_dark", cap, seg / 2, Vector3.RIGHT)
	# Lug nuts on the pitch circle (hex prisms with a domed tip).
	if ctx.lod == 0:
		var pcd: float = hub_r * 0.72
		for k: int in range(spec.lug_count):
			var ang: float = TAU * float(k) / float(spec.lug_count) + PI / float(spec.lug_count)
			var c: Vector3 = Vector3(0, cos(ang), sin(ang)) * pcd
			mb.xform = Transform3D(Basis.IDENTITY, c)
			var hexp: PackedVector2Array = PackedVector2Array([
				Vector2(hub_x - 0.002, 0.0095), Vector2(hub_x + 0.014, 0.0095), Vector2(hub_x + 0.019, 0.006), Vector2(hub_x + 0.02, 0.001)])
			_lathe_facing(mb, "chrome", hexp, 6, Vector3.RIGHT)
			mb.xform = Transform3D.IDENTITY


# ------------------------------------------------------------------ brakes

func _brakes(mb: VGMeshBuilder) -> void:
	if not spec.brake_disc:
		return
	var disc_r: float = rr - 0.035
	var dx: float = -0.025
	var th: float = 0.024
	# Disc faces (outer and inner) and edge; hat in the middle.
	mb.add_disc("brake_disc", dx + th * 0.5, disc_r, seg / 2, true, disc_r * 0.48)
	mb.add_disc("brake_disc", dx - th * 0.5, disc_r, seg / 2, false, disc_r * 0.48)
	var edge: PackedVector2Array = PackedVector2Array([Vector2(dx - th * 0.5, disc_r), Vector2(dx + th * 0.5, disc_r)])
	mb.add_lathe("brake_disc", edge, seg / 2)
	var hat: PackedVector2Array = PackedVector2Array([Vector2(dx + th * 0.5, disc_r * 0.48), Vector2(dx + th * 0.5 + 0.03, disc_r * 0.46), Vector2(dx + th * 0.5 + 0.035, disc_r * 0.2)])
	_lathe_facing(mb, "metal_dark", hat, seg / 4, Vector3.RIGHT)
	if spec.caliper:
		# Caliper: arc-shaped body straddling the disc at the rear-top.
		var arc_n: int = 6
		var ang0: float = deg_to_rad(20.0)
		var ang1: float = deg_to_rad(75.0)
		var cr: float = disc_r - 0.025
		var path: PackedVector3Array = PackedVector3Array()
		for k: int in range(arc_n + 1):
			var a: float = lerpf(ang0, ang1, float(k) / float(arc_n))
			path.append(Vector3(dx, cr * cos(a), cr * sin(a)))
		var radii: PackedFloat32Array = PackedFloat32Array()
		for k: int in range(arc_n + 1):
			radii.append(0.028)
		mb.add_tube("caliper", path, 0.028, 8, false, true, radii)
		# Caliper bridge over the disc edge.
		var mid_a: float = (ang0 + ang1) * 0.5
		var bc: Vector3 = Vector3(dx, (disc_r + 0.005) * cos(mid_a), (disc_r + 0.005) * sin(mid_a))
		var basis: Basis = Basis(Vector3(1, 0, 0), Vector3(0, cos(mid_a), sin(mid_a)), Vector3(0, -sin(mid_a), cos(mid_a)))
		mb.add_rounded_box("caliper", bc, Vector3(0.07, 0.03, 0.09), 0.6, 10, 4, basis)


## Squash the contact patch of a deflated tire: vertices below the new
## ground line are pressed up to it and pushed outward into a sidewall bulge.
func _flatten(mb: VGMeshBuilder) -> void:
	var s: VGMeshBuilder.Surface = mb.surface("tire")
	var ground: float = -(R - FLAT_DROP)
	var verts: PackedVector3Array = s.verts
	for i: int in range(verts.size()):
		var v: Vector3 = verts[i]
		# Smooth falloff so the bulge rises a little above the contact patch.
		var depth: float = (ground + 0.03) - v.y
		if depth <= 0.0:
			continue
		var k: float = clampf(depth / (FLAT_DROP + 0.03), 0.0, 1.0)
		v.x *= 1.0 + 0.22 * k
		v.y = maxf(v.y, ground) + 0.012 * k
		verts[i] = v
	s.verts = verts
