class_name VGMeshBuilder
extends RefCounted
## Multi-surface mesh accumulator.
##
## Geometry is grouped by material slot name ("paint", "glass", "rubber"...).
## Each slot becomes one ArrayMesh surface, so a whole component is one draw
## call per material. Generators write grids, lathes and fans here; the
## builder handles indexing, optional normal generation and commit.

class Surface:
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

var _surfaces: Dictionary = {} # slot name -> Surface
var _order: Array[String] = []
## Optional transform applied to everything appended (local-space helpers).
var xform: Transform3D = Transform3D.IDENTITY
## Vertex color written with every vertex (used as a per-part mask channel
## by the surface shader: r = dirt exposure, g = wear, b = free, a = free).
var paint_color: Color = Color(1, 1, 1, 1)


func surface(slot: String) -> Surface:
	if not _surfaces.has(slot):
		_surfaces[slot] = Surface.new()
		_order.append(slot)
	return _surfaces[slot]


func slots() -> Array[String]:
	return _order.duplicate()


func vertex_count() -> int:
	var c: int = 0
	for k: String in _order:
		c += (_surfaces[k] as Surface).verts.size()
	return c


func triangle_count() -> int:
	var c: int = 0
	for k: String in _order:
		c += (_surfaces[k] as Surface).indices.size() / 3
	return c


func add_vertex(slot: String, p: Vector3, n: Vector3, uv: Vector2) -> int:
	var s: Surface = surface(slot)
	s.verts.append(xform * p)
	s.normals.append((xform.basis * n).normalized())
	s.uvs.append(uv)
	s.colors.append(paint_color)
	return s.verts.size() - 1


func add_tri(slot: String, a: int, b: int, c: int) -> void:
	var s: Surface = surface(slot)
	s.indices.append(a)
	s.indices.append(b)
	s.indices.append(c)


## Godot treats clockwise triangles (as seen by the viewer) as front faces.
## Emits a triangle whose front side faces along `facing` (builder space,
## i.e. after xform has been applied to the stored vertices).
func add_tri_facing(slot: String, a: int, b: int, c: int, facing: Vector3) -> void:
	var s: Surface = surface(slot)
	var g: Vector3 = (s.verts[b] - s.verts[a]).cross(s.verts[c] - s.verts[a])
	if g.dot(facing) > 0.0:
		add_tri(slot, a, c, b)
	else:
		add_tri(slot, a, b, c)


## Adds a quad a-b-c-d. Convention used throughout: for front-facing output
## (b - a) x (c - a) points AGAINST the intended normal (Godot: clockwise front).
func add_quad(slot: String, a: int, b: int, c: int, d: int) -> void:
	add_tri(slot, a, b, c)
	add_tri(slot, a, c, d)


## Flat-shaded polygon (convex or star-shaped around its centroid).
func add_flat_quad(slot: String, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, uv_scale: float = 1.0) -> void:
	var n: Vector3 = (p1 - p0).cross(p2 - p0)
	if n.length_squared() < 1e-14:
		n = (p2 - p0).cross(p3 - p0)
	n = -n.normalized()
	var a: int = add_vertex(slot, p0, n, Vector2(0, 0) * uv_scale)
	var b: int = add_vertex(slot, p1, n, Vector2(p0.distance_to(p1), 0) * uv_scale)
	var c: int = add_vertex(slot, p2, n, Vector2(p0.distance_to(p1), p1.distance_to(p2)) * uv_scale)
	var d: int = add_vertex(slot, p3, n, Vector2(0, p0.distance_to(p3)) * uv_scale)
	add_quad(slot, a, b, c, d)


## Grid of points rows[i][j]. Faces are emitted so that the normal points
## along cross(d/dj, d/di) unless flip is set. Normals are either supplied or
## computed from the grid by central differences (smooth shading).
## mask (optional) is a 2D array of bools per cell (i, j) => emit cell.
func add_grid(slot: String, rows: Array, normals: Array = [], flip: bool = false, uv_mode: int = 0, closed_j: bool = false, mask: Array = []) -> void:
	var ni: int = rows.size()
	if ni < 2:
		return
	var nj: int = (rows[0] as PackedVector3Array).size()
	var base: PackedInt32Array = PackedInt32Array()
	# UVs: arc-length along both directions (meters), good for tiling materials.
	var u_acc: PackedFloat32Array = PackedFloat32Array()
	u_acc.resize(nj)
	var v_len: Array[PackedFloat32Array] = []
	for i: int in range(ni):
		var row: PackedVector3Array = rows[i]
		var acc: PackedFloat32Array = PackedFloat32Array()
		acc.resize(nj)
		var t: float = 0.0
		for j: int in range(nj):
			if j > 0:
				t += row[j].distance_to(row[j - 1])
			acc[j] = t
		v_len.append(acc)
	var i_acc: Array[float] = []
	var run: float = 0.0
	for i: int in range(ni):
		if i > 0:
			var r0: PackedVector3Array = rows[i - 1]
			var r1: PackedVector3Array = rows[i]
			run += r0[nj / 2].distance_to(r1[nj / 2])
		i_acc.append(run)
	for i: int in range(ni):
		var row2: PackedVector3Array = rows[i]
		for j: int in range(nj):
			var n: Vector3
			if normals.size() > 0:
				n = (normals[i] as PackedVector3Array)[j]
			else:
				n = _grid_normal(rows, i, j, closed_j)
				if flip:
					n = -n
			var uv: Vector2 = Vector2(i_acc[i], v_len[i][j]) if uv_mode == 0 else Vector2(float(i) / float(ni - 1), float(j) / float(maxi(nj - 1, 1)))
			base.append(add_vertex(slot, row2[j], n, uv))
	var jmax: int = nj if closed_j else nj - 1
	for i: int in range(ni - 1):
		for j: int in range(jmax):
			if mask.size() > 0 and not bool((mask[i] as Array)[j]):
				continue
			var j1: int = (j + 1) % nj
			var a: int = base[i * nj + j]
			var b: int = base[(i + 1) * nj + j]
			var c: int = base[(i + 1) * nj + j1]
			var d: int = base[i * nj + j1]
			if flip:
				add_quad(slot, a, d, c, b)
			else:
				add_quad(slot, a, b, c, d)


static func _grid_normal(rows: Array, i: int, j: int, closed_j: bool) -> Vector3:
	var ni: int = rows.size()
	var row: PackedVector3Array = rows[i]
	var nj: int = row.size()
	var ia: int = maxi(i - 1, 0)
	var ib: int = mini(i + 1, ni - 1)
	var ja: int = j - 1
	var jb: int = j + 1
	if closed_j:
		ja = (ja + nj) % nj
		jb = jb % nj
	else:
		ja = maxi(ja, 0)
		jb = mini(jb, nj - 1)
	var di: Vector3 = (rows[ib] as PackedVector3Array)[j] - (rows[ia] as PackedVector3Array)[j]
	var dj: Vector3 = row[jb] - row[ja]
	var n: Vector3 = dj.cross(di)
	if n.length_squared() < 1e-16:
		return Vector3.UP
	return n.normalized()


## Surface of revolution around the local X axis. profile: Vector2(x_axial, radius).
## Normals are computed from the profile (smooth along it unless hard is set,
## in which case each profile segment gets its own ring of vertices).
func add_lathe(slot: String, profile: PackedVector2Array, segments: int, hard: bool = false, angle_from: float = 0.0, angle_to: float = TAU, uv_scale: float = 1.0) -> void:
	var full: bool = is_equal_approx(angle_to - angle_from, TAU)
	var cols: int = segments if full else segments + 1
	if hard:
		for k: int in range(profile.size() - 1):
			var seg: PackedVector2Array = PackedVector2Array([profile[k], profile[k + 1]])
			_lathe_strip(slot, seg, segments, cols, full, angle_from, angle_to, uv_scale)
	else:
		_lathe_strip(slot, profile, segments, cols, full, angle_from, angle_to, uv_scale)


func _lathe_strip(slot: String, profile: PackedVector2Array, segments: int, cols: int, full: bool, a0: float, a1: float, uv_scale: float) -> void:
	var np: int = profile.size()
	var pn: PackedVector2Array = PackedVector2Array()
	pn.resize(np)
	for k: int in range(np):
		var ka: int = maxi(k - 1, 0)
		var kb: int = mini(k + 1, np - 1)
		var d: Vector2 = profile[kb] - profile[ka]
		# Outward normal in (axial, radial) space for a profile walking +x.
		pn[k] = Vector2(-d.y, d.x).normalized()
	var base: int = surface(slot).verts.size()
	var vacc: float = 0.0
	for k: int in range(np):
		if k > 0:
			vacc += profile[k].distance_to(profile[k - 1])
		for c: int in range(cols):
			var ang: float = lerpf(a0, a1, float(c) / float(segments))
			var cs: float = cos(ang)
			var sn: float = sin(ang)
			var pr: Vector2 = profile[k]
			var p: Vector3 = Vector3(pr.x, pr.y * cs, pr.y * sn)
			var n2: Vector2 = pn[k]
			var n: Vector3 = Vector3(n2.x, n2.y * cs, n2.y * sn)
			add_vertex(slot, p, n, Vector2(float(c) / float(segments), vacc * uv_scale))
	for k: int in range(np - 1):
		for c: int in range(segments):
			var c1: int = (c + 1) % cols if full else c + 1
			var a: int = base + k * cols + c
			var b: int = base + (k + 1) * cols + c
			var cc: int = base + (k + 1) * cols + c1
			var d2: int = base + k * cols + c1
			add_quad(slot, a, b, cc, d2)


## Flat disc/fan closing a ring at axial x (normal along +x or -x).
func add_disc(slot: String, x: float, radius: float, segments: int, facing_pos_x: bool, inner_radius: float = 0.0) -> void:
	var n: Vector3 = Vector3.RIGHT if facing_pos_x else Vector3.LEFT
	if inner_radius <= 0.0:
		var center: int = add_vertex(slot, Vector3(x, 0, 0), n, Vector2(0.5, 0.5))
		var first: int = -1
		var prev: int = -1
		for c: int in range(segments + 1):
			var ang: float = TAU * float(c) / float(segments)
			var p: Vector3 = Vector3(x, radius * cos(ang), radius * sin(ang))
			var idx: int = add_vertex(slot, p, n, Vector2(0.5 + 0.5 * cos(ang), 0.5 + 0.5 * sin(ang)))
			if prev >= 0:
				if facing_pos_x:
					add_tri(slot, center, idx, prev)
				else:
					add_tri(slot, center, prev, idx)
			prev = idx
			if first < 0:
				first = idx
	else:
		for c: int in range(segments):
			var a0: float = TAU * float(c) / float(segments)
			var a1: float = TAU * float(c + 1) / float(segments)
			var p0: Vector3 = Vector3(x, inner_radius * cos(a0), inner_radius * sin(a0))
			var p1: Vector3 = Vector3(x, radius * cos(a0), radius * sin(a0))
			var p2: Vector3 = Vector3(x, radius * cos(a1), radius * sin(a1))
			var p3: Vector3 = Vector3(x, inner_radius * cos(a1), inner_radius * sin(a1))
			var i0: int = add_vertex(slot, p0, n, Vector2(0, 0))
			var i1: int = add_vertex(slot, p1, n, Vector2(1, 0))
			var i2: int = add_vertex(slot, p2, n, Vector2(1, 1))
			var i3: int = add_vertex(slot, p3, n, Vector2(0, 1))
			if facing_pos_x:
				add_quad(slot, i0, i3, i2, i1)
			else:
				add_quad(slot, i0, i1, i2, i3)


## Tube swept along a polyline path with circular cross-section.
func add_tube(slot: String, path: PackedVector3Array, radius: float, sides: int, closed_path: bool = false, cap: bool = true, radii: PackedFloat32Array = PackedFloat32Array()) -> void:
	var np: int = path.size()
	if np < 2:
		return
	var rows: Array = []
	var up_hint: Vector3 = Vector3.UP
	var prev_n: Vector3 = Vector3.ZERO
	for k: int in range(np):
		var ka: int = k - 1
		var kb: int = k + 1
		if closed_path:
			ka = (ka + np) % np
			kb = kb % np
		else:
			ka = maxi(ka, 0)
			kb = mini(kb, np - 1)
		var t: Vector3 = (path[kb] - path[ka]).normalized()
		var nrm: Vector3
		if prev_n == Vector3.ZERO:
			var hint: Vector3 = up_hint if absf(t.dot(up_hint)) < 0.95 else Vector3.RIGHT
			nrm = t.cross(hint).normalized()
		else:
			# Parallel transport: remove tangent component from previous normal.
			nrm = (prev_n - t * prev_n.dot(t)).normalized()
		prev_n = nrm
		var bin: Vector3 = t.cross(nrm).normalized()
		var r: float = radii[k] if k < radii.size() else radius
		var ring: PackedVector3Array = PackedVector3Array()
		for s: int in range(sides):
			var ang: float = TAU * float(s) / float(sides)
			ring.append(path[k] + (nrm * cos(ang) + bin * sin(ang)) * r)
		rows.append(ring)
	if closed_path:
		rows.append(rows[0])
	add_grid(slot, rows, [], false, 0, true)
	if cap and not closed_path:
		_cap_ring(slot, rows[0], path[0], true)
		_cap_ring(slot, rows[rows.size() - 1], path[np - 1], false)


func _cap_ring(slot: String, ring: PackedVector3Array, center: Vector3, start: bool) -> void:
	# Cap normal points away from the tube body (along -tangent at the start).
	var n: Vector3 = (ring[1] - ring[0]).cross(ring[2] - ring[0]).normalized()
	if start:
		n = -n
	var ci: int = add_vertex(slot, center, n, Vector2(0.5, 0.5))
	var idx: PackedInt32Array = PackedInt32Array()
	for p: Vector3 in ring:
		idx.append(add_vertex(slot, p, n, Vector2(0.5, 0.5) + Vector2((p - center).x, (p - center).y)))
	var cnt: int = idx.size()
	var _s: bool = start
	for s: int in range(cnt):
		add_tri_facing(slot, ci, idx[s], idx[(s + 1) % cnt], n)


## Closed planar polygon (in a local 2D frame) extruded along a direction
## with optional bevel. outline is CCW in the (u, v) plane.
## origin + u_axis*x + v_axis*y + n_axis*depth.
func add_extrusion(slot: String, outline: PackedVector2Array, origin: Vector3, u_axis: Vector3, v_axis: Vector3, n_axis: Vector3, depth: float, cap_front: bool = true, cap_back: bool = false, side_slot: String = "") -> void:
	var ss: String = slot if side_slot == "" else side_slot
	var cnt: int = outline.size()
	var front: PackedVector3Array = PackedVector3Array()
	var back: PackedVector3Array = PackedVector3Array()
	for p: Vector2 in outline:
		var b: Vector3 = origin + u_axis * p.x + v_axis * p.y
		back.append(b)
		front.append(b + n_axis * depth)
	# Sides (hard edges per segment)
	for k: int in range(cnt):
		var k1: int = (k + 1) % cnt
		var e: Vector3 = front[k1] - front[k]
		var sn: Vector3 = e.cross(n_axis).normalized()
		var i0: int = add_vertex(ss, back[k], sn, Vector2(0, 0))
		var i1: int = add_vertex(ss, back[k1], sn, Vector2(e.length(), 0))
		var i2: int = add_vertex(ss, front[k1], sn, Vector2(e.length(), depth))
		var i3: int = add_vertex(ss, front[k], sn, Vector2(0, depth))
		add_quad(ss, i0, i3, i2, i1)
	var tri: PackedInt32Array = Geometry2D.triangulate_polygon(outline)
	if cap_front:
		var base: int = surface(slot).verts.size()
		for k: int in range(cnt):
			add_vertex(slot, front[k], n_axis, outline[k])
		for t: int in range(0, tri.size(), 3):
			add_tri_facing(slot, base + tri[t], base + tri[t + 1], base + tri[t + 2], xform.basis * n_axis)
	if cap_back:
		var base2: int = surface(slot).verts.size()
		for k: int in range(cnt):
			add_vertex(slot, back[k], -n_axis, outline[k])
		for t: int in range(0, tri.size(), 3):
			add_tri_facing(slot, base2 + tri[t], base2 + tri[t + 1], base2 + tri[t + 2], xform.basis * -n_axis)


## Rounded box (superellipsoid-ish) built as a deformed UV sphere grid.
## size: full extents, roundness 0..1 of the smallest half extent.
func add_rounded_box(slot: String, center: Vector3, size: Vector3, roundness: float, seg_u: int = 16, seg_v: int = 8, basis: Basis = Basis.IDENTITY) -> void:
	var half: Vector3 = size * 0.5
	var r: float = clampf(roundness, 0.0, 1.0) * minf(half.x, minf(half.y, half.z))
	var inner: Vector3 = half - Vector3(r, r, r)
	# Each octant is a sphere patch of radius r around an inner-box corner.
	# Sampling every quadrant (and hemisphere) including both of its boundary
	# angles duplicates the boundary rings with opposite corner signs, so the
	# quads between them form the box's flat faces (no pinching at the poles).
	var qn: int = maxi(1, seg_u / 4)
	var hn: int = maxi(1, seg_v / 2)
	var lons: Array[Vector2] = [] # (angle, quadrant index)
	for q: int in range(4):
		for k: int in range(qn + 1):
			lons.append(Vector2(PI * 0.5 * (float(q) + float(k) / float(qn)), float(q)))
	lons.append(lons[0])
	var lats: Array[Vector2] = [] # (angle, hemisphere sign)
	for h: int in range(2):
		for k: int in range(hn + 1):
			var a: float = PI * 0.5 * (float(h) - 1.0 + float(k) / float(hn))
			lats.append(Vector2(a, -1.0 if h == 0 else 1.0))
	var qsx: Array[float] = [1.0, -1.0, -1.0, 1.0]
	var qsz: Array[float] = [1.0, 1.0, -1.0, -1.0]
	var rows: Array = []
	var nrows: Array = []
	for la: Vector2 in lats:
		var ring: PackedVector3Array = PackedVector3Array()
		var nring: PackedVector3Array = PackedVector3Array()
		for lo: Vector2 in lons:
			var q2: int = int(lo.y)
			var d: Vector3 = Vector3(cos(la.x) * cos(lo.x), sin(la.x), cos(la.x) * sin(lo.x))
			var sgn: Vector3 = Vector3(qsx[q2], la.y, qsz[q2])
			var p: Vector3 = sgn * inner + d * r
			ring.append(center + basis * p)
			nring.append((basis * d).normalized())
		rows.append(ring)
		nrows.append(nring)
	add_grid(slot, rows, nrows, true)
	# The grid's pole rows collapse onto the four inner-box corners, so the
	# flat top and bottom faces (2*inner.x by 2*inner.z) need their own caps.
	if inner.x > 1e-5 and inner.z > 1e-5:
		for ys: float in [1.0, -1.0]:
			var nrm: Vector3 = (basis * Vector3(0, ys, 0)).normalized()
			var ids: Array[int] = []
			for q: int in range(4):
				var p: Vector3 = Vector3(qsx[q] * inner.x, ys * (inner.y + r), qsz[q] * inner.z)
				ids.append(add_vertex(slot, center + basis * p, nrm, Vector2(p.x, p.z)))
			add_tri_facing(slot, ids[0], ids[1], ids[2], nrm)
			add_tri_facing(slot, ids[0], ids[2], ids[3], nrm)


## Append another builder's geometry (with this builder's transform applied).
func append(other: VGMeshBuilder, t: Transform3D = Transform3D.IDENTITY) -> void:
	var full: Transform3D = xform * t
	for k: String in other.slots():
		var src: Surface = other.surface(k)
		var dst: Surface = surface(k)
		var off: int = dst.verts.size()
		for v: int in range(src.verts.size()):
			dst.verts.append(full * src.verts[v])
			dst.normals.append((full.basis * src.normals[v]).normalized())
			dst.uvs.append(src.uvs[v])
			dst.colors.append(src.colors[v])
		var flip: bool = full.basis.determinant() < 0.0
		for q: int in range(0, src.indices.size(), 3):
			if flip:
				dst.indices.append(src.indices[q] + off)
				dst.indices.append(src.indices[q + 2] + off)
				dst.indices.append(src.indices[q + 1] + off)
			else:
				dst.indices.append(src.indices[q] + off)
				dst.indices.append(src.indices[q + 1] + off)
				dst.indices.append(src.indices[q + 2] + off)


## Mirror all geometry across the plane x = 0 and append it (for symmetric parts).
func mirror_x() -> void:
	var m: Transform3D = Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)), Vector3.ZERO)
	var copy: VGMeshBuilder = VGMeshBuilder.new()
	for k: String in _order:
		var s: Surface = _surfaces[k]
		var d: Surface = copy.surface(k)
		d.verts = s.verts.duplicate()
		d.normals = s.normals.duplicate()
		d.uvs = s.uvs.duplicate()
		d.colors = s.colors.duplicate()
		d.indices = s.indices.duplicate()
	var saved: Transform3D = xform
	xform = Transform3D.IDENTITY
	append(copy, m)
	xform = saved


func commit(materials: Dictionary = {}, tangents_for: Array[String] = []) -> ArrayMesh:
	var mesh: ArrayMesh = ArrayMesh.new()
	for k: String in _order:
		var s: Surface = _surfaces[k]
		if s.indices.is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s.verts
		arrays[Mesh.ARRAY_NORMAL] = s.normals
		arrays[Mesh.ARRAY_TEX_UV] = s.uvs
		arrays[Mesh.ARRAY_COLOR] = s.colors
		arrays[Mesh.ARRAY_INDEX] = s.indices
		if tangents_for.has(k):
			var st: SurfaceTool = SurfaceTool.new()
			st.create_from_arrays(arrays)
			st.generate_tangents()
			arrays = st.commit_to_arrays()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var idx: int = mesh.get_surface_count() - 1
		mesh.surface_set_name(idx, k)
		if materials.has(k):
			mesh.surface_set_material(idx, materials[k])
	return mesh
