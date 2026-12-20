class_name VGSkinCutter
extends RefCounted
## Cuts outlines out of finished skin triangles, so lamps, grilles, plates and
## shut lines are real openings instead of layers laid on top.
##
## Outlines live in a flat view of the body: END looks along the car (x, y),
## SIDE looks across it (z, y), TOP looks down on it (x, z). Triangles the outline does not touch keep their
## vertices; touched ones are clipped exactly and re-triangulated, with normals
## and UVs interpolated, so the shading around an opening does not change.

enum Axis { END, SIDE, TOP }


class Job:
	var outline: PackedVector2Array
	## Slot that receives the piece inside the outline ("" = open hole).
	var to: String = ""
	var box: Rect2
	## Groove instead of a flat strip: the inside sinks this far below the skin.
	var depth: float = 0.0
	## Radius of the rolled panel edges of a groove.
	var roll: float = 0.0
	## Groove ends as [point, outward direction, reach]: left open, without a wall.
	var ends: Array = []

	func _init(o: PackedVector2Array, slot: String = "") -> void:
		outline = o
		to = slot
		box = Rect2(o[0], Vector2.ZERO)
		for p: Vector2 in o:
			box = box.expand(p)


## facing: sign of the normal along the view axis the triangles must have.
## lo..hi: range of the view-axis coordinate (z for END, x for SIDE) to work in.
static func cut(mb: VGMeshBuilder, slot: String, axis: Axis, facing: float, lo: float, hi: float, jobs: Array[Job]) -> void:
	if jobs.is_empty():
		return
	var sf: VGMeshBuilder.Surface = mb.surface(slot)
	var all: Rect2 = jobs[0].box
	for jb: Job in jobs:
		all = all.merge(jb.box)
	var src: PackedInt32Array = sf.indices
	var vs: PackedVector3Array = sf.verts
	var keep: PackedInt32Array = PackedInt32Array()
	var hits: Array[PackedInt32Array] = []
	var x0: float = all.position.x
	var x1: float = all.end.x
	var y0: float = all.position.y
	var y1: float = all.end.y
	for t: int in range(0, src.size(), 3):
		var a: Vector3 = vs[src[t]]
		var b: Vector3 = vs[src[t + 1]]
		var c: Vector3 = vs[src[t + 2]]
		var d: float = a.x if axis == Axis.SIDE else (a.z if axis == Axis.END else a.y)
		var u0: float = a.z if axis == Axis.SIDE else a.x
		var u1: float = b.z if axis == Axis.SIDE else b.x
		var u2: float = c.z if axis == Axis.SIDE else c.x
		var v0: float = a.z if axis == Axis.TOP else a.y
		var v1: float = b.z if axis == Axis.TOP else b.y
		var v2: float = c.z if axis == Axis.TOP else c.y
		if d < lo or d > hi or (v0 > y1 and v1 > y1 and v2 > y1) or (v0 < y0 and v1 < y0 and v2 < y0) \
				or (u0 > x1 and u1 > x1 and u2 > x1) or (u0 < x0 and u1 < x0 and u2 < x0):
			keep.append(src[t]); keep.append(src[t + 1]); keep.append(src[t + 2])
			continue
		# Front faces are clockwise, so the outward normal is the negative cross.
		var g: Vector3 = (c - a).cross(b - a)
		var gv: float = g.x if axis == Axis.SIDE else (g.z if axis == Axis.END else g.y)
		if gv * facing < g.length() * 0.03:
			keep.append(src[t]); keep.append(src[t + 1]); keep.append(src[t + 2])
			continue
		hits.append(PackedInt32Array([src[t], src[t + 1], src[t + 2]]))
	sf.indices = keep
	for h: PackedInt32Array in hits:
		_clip(mb, slot, sf, h, axis, jobs)


## Cuts shut lines of the given width along paths of {pos, normal} samples lying
## on the skin. Every stretch is cut in the view it faces most.
static func lines(mb: VGMeshBuilder, slot: String, to: String, paths: Array, width: float, depth: float = 0.0, roll: float = 0.0) -> void:
	var groups: Dictionary = {} # Vector2i(axis, facing) -> jobs
	for path: Array in paths:
		var run: PackedVector2Array = PackedVector2Array()
		var key: Vector2i = Vector2i(-1, 0)
		for k: int in range(path.size()):
			var n: Vector3 = path[k]["normal"]
			var p: Vector3 = path[k]["pos"]
			var here: Vector2i = key
			var lead: float = -1.0 if key.x < 0 else absf(n.x if key.x == Axis.SIDE else (n.z if key.x == Axis.END else n.y))
			if lead < 0.6:
				var m: Vector3 = n.abs()
				here = Vector2i(Axis.SIDE, int(signf(n.x)))
				if m.y >= m.x and m.y >= m.z:
					here = Vector2i(Axis.TOP, int(signf(n.y)))
				elif m.z >= m.x:
					here = Vector2i(Axis.END, int(signf(n.z)))
			if here != key:
				if run.size() > 0:
					run.append(_uv(p, key.x as Axis)) # meet the next view at this sample
				_close(groups, key, run, to, width, depth, roll)
				run = PackedVector2Array()
				key = here
			var q: Vector2 = _uv(p, key.x as Axis)
			if run.is_empty() or run[run.size() - 1].distance_squared_to(q) > 1e-7:
				run.append(q)
		_close(groups, key, run, to, width, depth, roll)
	for g: Vector2i in groups:
		var jobs: Array[Job] = []
		jobs.assign(groups[g])
		cut(mb, slot, g.x as Axis, float(g.y), -INF, INF, jobs)


static func _close(groups: Dictionary, key: Vector2i, run: PackedVector2Array, to: String, width: float, depth: float, roll: float) -> void:
	if key.x < 0 or run.size() < 2:
		return
	# In stretches: a path that closes on itself would otherwise enclose its inside.
	for k: int in range(0, run.size() - 1, 12):
		var part: PackedVector2Array = run.slice(k, mini(k + 13, run.size()))
		for o: PackedVector2Array in Geometry2D.offset_polyline(part, width * 0.5, Geometry2D.JOIN_MITER, Geometry2D.END_SQUARE):
			if not groups.has(key):
				groups[key] = []
			var jb: Job = Job.new(o, to)
			jb.depth = depth
			jb.roll = roll
			var e: int = part.size() - 1
			jb.ends = [[part[0], (part[0] - part[1]).normalized(), width * 0.4], [part[e], (part[e] - part[e - 1]).normalized(), width * 0.4]]
			(groups[key] as Array).append(jb)


static func _uv(p: Vector3, axis: Axis) -> Vector2:
	match axis:
		Axis.END:
			return Vector2(p.x, p.y)
		Axis.SIDE:
			return Vector2(p.z, p.y)
	return Vector2(p.x, p.z)


static func _clip(mb: VGMeshBuilder, slot: String, sf: VGMeshBuilder.Surface, h: PackedInt32Array, axis: Axis, jobs: Array[Job]) -> void:
	var tri: PackedVector2Array = PackedVector2Array([_uv(sf.verts[h[0]], axis), _uv(sf.verts[h[1]], axis), _uv(sf.verts[h[2]], axis)])
	var box: Rect2 = Rect2(tri[0], Vector2.ZERO).expand(tri[1]).expand(tri[2])
	var pieces: Array[PackedVector2Array] = [tri]
	var touched: bool = false
	for jb: Job in jobs:
		if not jb.box.intersects(box, true):
			continue
		var next: Array[PackedVector2Array] = []
		for pc: PackedVector2Array in pieces:
			var inside: Array[PackedVector2Array] = Geometry2D.intersect_polygons(pc, jb.outline)
			if inside.is_empty():
				next.append(pc)
				continue
			touched = true
			next.append_array(_minus(pc, jb))
			if jb.to != "":
				for q: PackedVector2Array in inside:
					_emit(mb, jb.to, sf, h, tri, q, false, jb.depth)
					if jb.depth > 0.0:
						_groove_walls(mb, slot, jb, jobs, sf, h, tri, q)
		pieces = next
	if not touched:
		sf.indices.append_array(h)
		return
	for pc2: PackedVector2Array in pieces:
		_emit(mb, slot, sf, h, tri, pc2, true)


## Piece minus outline. An outline wholly inside the piece would leave a hole in
## it, so the piece is first split through the outline's middle.
static func _minus(pc: PackedVector2Array, jb: Job) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = Geometry2D.clip_polygons(pc, jb.outline)
	var holed: bool = false
	if out.size() > 1:
		var first: bool = Geometry2D.is_polygon_clockwise(out[0])
		for q: PackedVector2Array in out:
			holed = holed or Geometry2D.is_polygon_clockwise(q) != first
	if not holed:
		return out
	out = []
	var m: float = jb.box.get_center().x
	for r: Rect2 in [Rect2(m - 20.0, -20.0, 20.0, 40.0), Rect2(m, -20.0, 20.0, 40.0)]:
		var half: PackedVector2Array = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		for part: PackedVector2Array in Geometry2D.intersect_polygons(pc, half):
			out.append_array(Geometry2D.clip_polygons(part, jb.outline))
	return out


static func _emit(mb: VGMeshBuilder, slot: String, sf: VGMeshBuilder.Surface, h: PackedInt32Array, tri: PackedVector2Array, poly: PackedVector2Array, same: bool, sink: float = 0.0) -> void:
	if poly.size() < 3:
		return
	var idx: PackedInt32Array = Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		return
	var e0: Vector2 = tri[1] - tri[0]
	var e1: Vector2 = tri[2] - tri[0]
	var den: float = e0.cross(e1)
	var dst: VGMeshBuilder.Surface = sf if same else mb.surface(slot)
	var ids: PackedInt32Array = PackedInt32Array()
	for p: Vector2 in poly:
		var hit: int = -1
		if same:
			for k: int in range(3):
				if p.distance_squared_to(tri[k]) < 4e-10:
					hit = h[k]
		if hit < 0:
			var d: Vector2 = p - tri[0]
			var b: float = d.cross(e1) / den
			var c: float = e0.cross(d) / den
			var a: float = 1.0 - b - c
			dst.verts.append(sf.verts[h[0]] * a + sf.verts[h[1]] * b + sf.verts[h[2]] * c)
			dst.normals.append((sf.normals[h[0]] * a + sf.normals[h[1]] * b + sf.normals[h[2]] * c).normalized())
			if sink > 0.0:
				dst.verts[dst.verts.size() - 1] -= dst.normals[dst.normals.size() - 1] * sink
			dst.uvs.append(sf.uvs[h[0]] * a + sf.uvs[h[1]] * b + sf.uvs[h[2]] * c)
			dst.colors.append(sf.colors[h[0]] * a + sf.colors[h[1]] * b + sf.colors[h[2]] * c)
			hit = dst.verts.size() - 1
		ids.append(hit)
	for t: int in range(0, idx.size(), 3):
		var i0: int = idx[t]
		var i1: int = idx[t + 1]
		var i2: int = idx[t + 2]
		var ar: float = (poly[i1] - poly[i0]).cross(poly[i2] - poly[i0])
		if absf(ar) < 1e-10:
			continue
		if (ar > 0.0) == (den > 0.0):
			dst.indices.append(ids[i0]); dst.indices.append(ids[i1]); dst.indices.append(ids[i2])
		else:
			dst.indices.append(ids[i0]); dst.indices.append(ids[i2]); dst.indices.append(ids[i1])


## Sides of a groove along the edges of one cut piece: the panel edge rolls
## over in the skin's own material, then drops to the dark floor. Edges shared
## with the next triangle or the next stretch of the groove get no wall.
static func _groove_walls(mb: VGMeshBuilder, slot: String, jb: Job, jobs: Array[Job], sf: VGMeshBuilder.Surface, h: PackedInt32Array, tri: PackedVector2Array, poly: PackedVector2Array) -> void:
	var e0: Vector2 = tri[1] - tri[0]
	var e1: Vector2 = tri[2] - tri[0]
	var den: float = e0.cross(e1)
	var c2: Vector2 = Vector2.ZERO
	for p: Vector2 in poly:
		c2 += p / float(poly.size())
	for i: int in range(poly.size()):
		var p0: Vector2 = poly[i]
		var p1: Vector2 = poly[(i + 1) % poly.size()]
		if p0.distance_squared_to(p1) < 1e-8:
			continue
		var mid: Vector2 = (p0 + p1) * 0.5
		var skip: bool = false
		for k: int in range(3):
			skip = skip or mid.distance_squared_to(Geometry2D.get_closest_point_to_segment(mid, tri[k], tri[(k + 1) % 3])) < 1e-10
		for e: Array in jb.ends:
			skip = skip or (mid - (e[0] as Vector2)).dot(e[1]) > float(e[2])
		if skip:
			continue
		var out2: Vector2 = (p1 - p0).orthogonal().normalized() * 0.0004
		if out2.dot(mid - c2) < 0.0:
			out2 = -out2
		for other: Job in jobs:
			if other != jb and other.box.has_point(mid + out2) and Geometry2D.is_point_in_polygon(mid + out2, other.outline):
				skip = true
				break
		if skip:
			continue
		var pos: Array[Vector3] = []
		var nor: Array[Vector3] = []
		var uvs: Array[Vector2] = []
		var col: Array[Color] = []
		for p: Vector2 in [p0, p1, c2]:
			var d: Vector2 = p - tri[0]
			var b: float = d.cross(e1) / den
			var c: float = e0.cross(d) / den
			var a: float = 1.0 - b - c
			pos.append(sf.verts[h[0]] * a + sf.verts[h[1]] * b + sf.verts[h[2]] * c)
			nor.append((sf.normals[h[0]] * a + sf.normals[h[1]] * b + sf.normals[h[2]] * c).normalized())
			uvs.append(sf.uvs[h[0]] * a + sf.uvs[h[1]] * b + sf.uvs[h[2]] * c)
			col.append(sf.colors[h[0]] * a + sf.colors[h[1]] * b + sf.colors[h[2]] * c)
		var inward: Vector3 = (pos[1] - pos[0]).cross(nor[0] + nor[1]).normalized()
		if inward.dot(pos[2] - (pos[0] + pos[1]) * 0.5) < 0.0:
			inward = -inward
		var lip: Array[Vector3] = [pos[0] + (inward - nor[0]) * jb.roll, pos[1] + (inward - nor[1]) * jb.roll]
		var ids: Array[int] = []
		for k: int in range(4):
			var j: int = k % 2
			sf.verts.append(pos[j] if k < 2 else lip[j])
			sf.normals.append(nor[j] if k < 2 else (nor[j] * 0.35 + inward).normalized())
			sf.uvs.append(uvs[j])
			sf.colors.append(col[j])
			ids.append(sf.verts.size() - 1)
		var f: Vector3 = nor[0] + inward
		mb.add_tri_facing(slot, ids[0], ids[1], ids[3], f)
		mb.add_tri_facing(slot, ids[0], ids[3], ids[2], f)
		var w0: int = mb.add_vertex(jb.to, lip[0], inward, uvs[0])
		var w1: int = mb.add_vertex(jb.to, lip[1], inward, uvs[1])
		var w2: int = mb.add_vertex(jb.to, lip[1] - nor[1] * (jb.depth - jb.roll), inward, uvs[1])
		var w3: int = mb.add_vertex(jb.to, lip[0] - nor[0] * (jb.depth - jb.roll), inward, uvs[0])
		mb.add_tri_facing(jb.to, w0, w1, w2, inward)
		mb.add_tri_facing(jb.to, w0, w2, w3, inward)
