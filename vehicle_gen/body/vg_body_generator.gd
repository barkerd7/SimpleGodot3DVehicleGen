class_name VGBodyGenerator
extends RefCounted
## Builds the exterior body shell from a VGBodyShape:
##   * painted skin with material regions on exact grid lines
##   * recessed glass with real reveal walls (side, windshield, backlight)
##   * black window frames / B-pillar blackout / belt molding
##   * front and rear end caps, underbody pan, wheel-arch liners
##   * panel gap lines (doors, hood, trunk lid, fuel door)

enum Cell { PAINT, GLASS, FRAME, BELT, NONE }

var shape: VGBodyShape
var def: VehicleDefinition
var nc: int
var ns: int
var _cells: Array = [] # [i][j] -> Cell
var damage: VGDamagePlan = null
var gaps: Array = [] # shut lines: arrays of {pos, normal}


func _init(body_shape: VGBodyShape, definition: VehicleDefinition, damage_plan: VGDamagePlan = null) -> void:
	shape = body_shape
	damage = damage_plan
	def = definition
	nc = shape.full_columns()
	ns = shape.stations.size()


func classify(s: float, r: int) -> int:
	var sh: VGBodyShape = shape
	if sh.is_chassis_cab and s > sh.s_cab_end:
		return Cell.NONE
	# Open load bed: the crown between the bed rails is removed (the bed
	# module supplies floor, inner walls and wheel housings).
	if sh.cab_wall and s > sh.s_roof_rear and s < sh.s_deck_front and r >= VGBodyShape.ROW_BELT:
		return Cell.NONE
	if sh.has_bed and s > sh.s_bed0 and s < sh.s_bed1 and r > VGBodyShape.ROW_P3:
		return Cell.NONE
	var edge: float = VGBodyShape.SIDE_FRAME if sh.crowned != null else 0.0
	if s > sh.s_side0 - edge and s < sh.s_side1 + edge:
		var in_b: bool = s > sh.s_b0 and s < sh.s_b1
		for pc: float in sh.extra_pillars:
			if absf(s - pc) < def.body.b_pillar_width * 0.5:
				in_b = true
		for dv: Vector2 in sh.dividers:
			in_b = in_b or absf(s - dv.x) < dv.y * 0.5
		in_b = in_b or s < sh.s_side0 or s > sh.s_side1
		if r >= VGBodyShape.ROW_SIDE_GLASS_LO and r < VGBodyShape.ROW_SIDE_GLASS_HI:
			return Cell.FRAME if in_b else Cell.GLASS
		if r == VGBodyShape.ROW_SHOULDER or r == VGBodyShape.ROW_SIDE_GLASS_HI:
			return Cell.FRAME
		if r == VGBodyShape.ROW_BELT:
			return Cell.BELT
	# Foot of the windshield pillar ahead of the door glass: a black corner
	# piece, as behind a door mirror, not a wedge of paint beside the window.
	if sh.crowned != null and s > sh.s_cowl and s <= sh.s_side0 - edge and r >= VGBodyShape.ROW_SHOULDER and r < VGBodyShape.ROW_P3:
		return Cell.FRAME
	if r >= VGBodyShape.ROW_CROWN_GLASS_LO:
		if sh.is_windshield(s) or sh.is_backlight(s):
			return Cell.GLASS
	if r >= VGBodyShape.ROW_P3:
		# Rubber surround around windshield/backlight.
		var fr: float = def.body.glass_frame
		if (s > sh.s_cowl and s < sh.s_ws1 + fr) or (s > sh.s_bl0 - fr and s < sh.s_bl1_frame):
			if r == VGBodyShape.ROW_P3 or not (sh.is_windshield(s) or sh.is_backlight(s)):
				return Cell.FRAME
	return Cell.PAINT


func build(mb: VGMeshBuilder) -> void:
	_classify_all()
	_emit_skin(mb)
	_emit_glass(mb)
	_emit_dlo_corners(mb)
	_emit_caps(mb)
	_emit_underbody(mb)
	_emit_arch_liners(mb)
	if shape.crowned != null:
		_emit_arch_rings(mb)
	_emit_panel_lines(mb)
	if shape.cab_wall:
		_emit_pickup_cab_back(mb)


func _classify_all() -> void:
	_cells.clear()
	for i: int in range(ns - 1):
		var s_mid: float = (shape.stations[i] + shape.stations[i + 1]) * 0.5
		var row: Array = []
		for j: int in range(nc - 1):
			var r: int = mini(VGBodyShape.half_row(j), VGBodyShape.half_row(j + 1))
			row.append(classify(s_mid, r))
		_cells.append(row)


func cell(i: int, j: int) -> int:
	if i < 0 or i >= ns - 1 or j < 0 or j >= nc - 1:
		return Cell.NONE
	return _cells[i][j]


func _dirt_color(p: Vector3) -> Color:
	# r = dirt exposure (low on the body, behind wheels), g = edge/wear, b = 0.
	var h: float = clampf(1.0 - (p.y - shape.dims.ground_clearance) / (shape.H * 0.55), 0.0, 1.0)
	return Color(h * h, 0.0, 0.0, 1.0)


func _emit_skin(mb: VGMeshBuilder) -> void:
	var slot_of: Dictionary = {Cell.PAINT: "paint", Cell.FRAME: "trim_black", Cell.BELT: "trim_black"}
	if def.exterior.chrome_window_trim:
		slot_of[Cell.BELT] = "chrome"
	var maps: Dictionary = {} # slot -> {vertex key -> index}
	for i: int in range(ns - 1):
		for j: int in range(nc - 1):
			var c: int = _cells[i][j]
			if not slot_of.has(c):
				continue
			var slot: String = slot_of[c]
			if not maps.has(slot):
				maps[slot] = {}
			var m: Dictionary = maps[slot]
			var a: int = _skin_vertex(mb, slot, m, i, j)
			var b: int = _skin_vertex(mb, slot, m, i + 1, j)
			var cc: int = _skin_vertex(mb, slot, m, i + 1, j + 1)
			var d: int = _skin_vertex(mb, slot, m, i, j + 1)
			mb.add_quad(slot, a, b, cc, d)


func _skin_vertex(mb: VGMeshBuilder, slot: String, m: Dictionary, i: int, j: int) -> int:
	var key: int = i * nc + j
	if m.has(key):
		return m[key]
	var p: Vector3 = (shape.grid[i] as PackedVector3Array)[j]
	var n: Vector3 = (shape.grid_normals[i] as PackedVector3Array)[j]
	mb.paint_color = _dirt_color(p)
	var uv: Vector2 = Vector2(shape.stations[i], p.y + absf(p.x))
	var idx: int = mb.add_vertex(slot, p, n, uv)
	mb.paint_color = Color.WHITE
	m[key] = idx
	return idx


func _glass_point(i: int, j: int) -> Vector3:
	var p: Vector3 = (shape.grid[i] as PackedVector3Array)[j]
	var n: Vector3 = (shape.grid_normals[i] as PackedVector3Array)[j]
	return p - n * def.body.glass_inset


func _emit_glass(mb: VGMeshBuilder) -> void:
	var m: Dictionary = {}
	for i: int in range(ns - 1):
		for j: int in range(nc - 1):
			if _cells[i][j] != Cell.GLASS:
				continue
			var s_mid: float = (shape.stations[i] + shape.stations[i + 1]) * 0.5
			var p00: Vector3 = (shape.grid[i] as PackedVector3Array)[j]
			var side: float = signf(p00.x + (shape.grid[i] as PackedVector3Array)[j + 1].x)
			var slot: String = "glass"
			if s_mid < shape.s_roof_front and absf(p00.x) < shape.half_w * 0.8:
				slot = "glass_ws"
			# Broken front-door window: pane gone, jagged shards left in the frame.
			if damage != null and damage.broken_side_window != 0.0 and side == damage.broken_side_window \
					and s_mid > shape.s_side0 and s_mid < shape.s_b0 and absf(p00.x) > shape.half_w * 0.6:
				_emit_shard(mb, i, j, side)
				_emit_reveals(mb, i, j)
				continue
			var ids: Array[int] = []
			for c: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
				var key: int = (c.x * nc + c.y) * 2 + (1 if slot == "glass_ws" else 0)
				if not m.has(key):
					var n: Vector3 = (shape.grid_normals[c.x] as PackedVector3Array)[c.y]
					var gp: Vector3 = _glass_point(c.x, c.y)
					m[key] = mb.add_vertex(slot, gp, n, Vector2(shape.stations[c.x], gp.y))
				ids.append(m[key])
			mb.add_quad(slot, ids[0], ids[1], ids[2], ids[3])
			_emit_reveals(mb, i, j)


## Reveal walls on edges bordering non-glass cells.
func _emit_reveals(mb: VGMeshBuilder, i: int, j: int) -> void:
	if cell(i - 1, j) != Cell.GLASS:
		_reveal(mb, i, j, i, j + 1)
	if cell(i + 1, j) != Cell.GLASS:
		_reveal(mb, i + 1, j + 1, i + 1, j)
	if cell(i, j - 1) != Cell.GLASS:
		_reveal(mb, i + 1, j, i, j)
	if cell(i, j + 1) != Cell.GLASS:
		_reveal(mb, i, j + 1, i + 1, j + 1)


## Shards of a smashed pane: a jagged triangle rising from the bottom edge of
## the opening (only the lowest glass row keeps shards; deterministic per cell).
func _emit_shard(mb: VGMeshBuilder, i: int, j: int, side: float) -> void:
	var lower: int = j - 1 if side > 0.0 else j + 1
	if cell(i, lower) == Cell.GLASS:
		return
	var jb: int = j if side > 0.0 else j + 1
	var jt: int = j + 1 if side > 0.0 else j
	var h: float = fposmod(sin(float(i) * 12.9898 + 4.1) * 43758.5453, 1.0)
	if h < 0.25:
		return
	var b0: Vector3 = _glass_point(i, jb)
	var b1: Vector3 = _glass_point(i + 1, jb)
	var t: float = fposmod(h * 7.31, 1.0)
	var top: Vector3 = _glass_point(i, jt).lerp(_glass_point(i + 1, jt), t)
	var tip: Vector3 = b0.lerp(b1, t).lerp(top, 0.25 + 0.65 * h)
	var n: Vector3 = (shape.grid_normals[i] as PackedVector3Array)[jb]
	var a: int = mb.add_vertex("glass", b0, n, Vector2.ZERO)
	var b: int = mb.add_vertex("glass", b1, n, Vector2.RIGHT)
	var c2: int = mb.add_vertex("glass", tip, n, Vector2.ONE)
	mb.add_tri_facing("glass", a, b, c2, n)


func _reveal(mb: VGMeshBuilder, i0: int, j0: int, i1: int, j1: int) -> void:
	var o0: Vector3 = (shape.grid[i0] as PackedVector3Array)[j0]
	var o1: Vector3 = (shape.grid[i1] as PackedVector3Array)[j1]
	var g0: Vector3 = _glass_point(i0, j0)
	var g1: Vector3 = _glass_point(i1, j1)
	# Facing: towards the glass cell interior (wall seen from outside).
	var mid_out: Vector3 = (o0 + o1) * 0.5
	var n_out: Vector3 = ((shape.grid_normals[i0] as PackedVector3Array)[j0])
	var edge: Vector3 = (o1 - o0).normalized()
	var wall_n: Vector3 = edge.cross(n_out).normalized()
	for f: Vector3 in [wall_n, -wall_n]: # closed from both sides
		var a: int = mb.add_vertex("rubber", o0, f, Vector2(0, 0))
		var b: int = mb.add_vertex("rubber", o1, f, Vector2(1, 0))
		var c: int = mb.add_vertex("rubber", g1, f, Vector2(1, 1))
		var d: int = mb.add_vertex("rubber", g0, f, Vector2(0, 1))
		mb.add_tri_facing("rubber", a, b, c, f)
		mb.add_tri_facing("rubber", a, c, d, f)
	var _m: Vector3 = mid_out


## End faces: a sculpted grid spanning the end section, bulged by
## VGBodyShape.face_offset (bumper band, rounded nose/tail), meeting the side
## loft exactly at its perimeter.
func _emit_caps(mb: VGMeshBuilder) -> void:
	var K: int = 12 if shape.detail > 0.7 else 8
	for end: int in [0, 1]:
		if end == 1 and shape.is_chassis_cab:
			_emit_cab_back(mb)
			continue
		var s_end: float = shape.stations[0] if end == 0 else shape.stations[ns - 1] # same float as the skin edge
		var half: PackedVector2Array = shape.section_half(s_end)
		var want: Vector3 = Vector3(0, 0, -1) if end == 0 else Vector3(0, 0, 1)
		for side: float in [1.0, -1.0]:
			var ids: Array = []
			for h: int in range(VGBodyShape.ROWS):
				var row_ids: Array[int] = []
				for k: int in range(K + 1):
					var t: float = float(k) / float(K)
					var y: float = half[h].x * (1.0 - t) * side
					var z: float = half[h].y
					# The edge column is the skin edge itself, so no hairline gap opens.
					var p: Vector3 = shape.to_vehicle(s_end, y, z) if k == 0 else shape.face_point(end, y, z)
					var n: Vector3 = shape.face_normal(end, y, z)
					mb.paint_color = _dirt_color(p)
					row_ids.append(mb.add_vertex("paint", p, n, Vector2(y, z)))
				ids.append(row_ids)
			mb.paint_color = Color.WHITE
			for h: int in range(VGBodyShape.ROWS - 1):
				for k: int in range(K):
					var a: int = ids[h][k]
					var b: int = ids[h + 1][k]
					var c: int = ids[h + 1][k + 1]
					var d: int = ids[h][k + 1]
					mb.add_tri_facing("paint", a, b, c, want)
					mb.add_tri_facing("paint", a, c, d, want)


## Inner edge of the wheel well (half-width), shared with the liner and underbody.
func well_inner_y() -> float:
	var tw: float = def.wheels.tire_width()
	var track: float = minf(def.dimensions.track_front, def.dimensions.track_rear)
	return track * 0.5 - tw * 0.5 - 0.06


func _emit_underbody(mb: VGMeshBuilder) -> void:
	var rows: Array = []
	var yin: float = well_inner_y()
	for i: int in range(ns):
		var s: float = shape.stations[i]
		if shape.is_chassis_cab and s > shape.s_cab_end + 1e-4:
			break
		var half: PackedVector2Array = shape.section_half(s)
		var z: float = shape.c_lo.eval(s) + 0.005
		var w: float = half[0].x
		if shape.arch_bottom_z(s) > -INF:
			w = yin
		w = minf(w, half[0].x)
		var r: PackedVector3Array = PackedVector3Array()
		for k: int in range(5):
			var y: float = lerpf(w, -w, float(k) / 4.0)
			r.append(shape.to_vehicle(s, y, z))
		rows.append(r)
	var nrm: Array = []
	for i: int in range(rows.size()):
		var nr: PackedVector3Array = PackedVector3Array()
		for k: int in range(5):
			nr.append(Vector3.DOWN)
		nrm.append(nr)
	mb.add_grid("underbody", rows, nrm, true)


func _emit_arch_liners(mb: VGMeshBuilder) -> void:
	var yin: float = well_inner_y()
	for a: Dictionary in shape.arches:
		if shape.is_chassis_cab and float(a["s"]) > shape.s_cab_end:
			continue
		var sc: float = a["s"]
		var r: float = a["r"]
		var zc: float = a["z"]
		for side: float in [1.0, -1.0]:
			var outer: PackedVector3Array = PackedVector3Array()
			var inner: PackedVector3Array = PackedVector3Array()
			var segs: int = 20
			for k: int in range(segs + 1):
				var ap: Vector2 = shape.arch_point(a, PI * float(k) / float(segs))
				var s: float = ap.x
				var z: float = ap.y
				var half: PackedVector2Array = shape.section_half(clampf(s, 0.0, shape.L))
				var yo: float = half[0].x - 0.004
				if shape.crowned != null: # meet the skin at this height, or light leaks past the liner
					yo = shape.crowned.side_x(s, maxf(z, shape.c_lo.eval(s))) - 0.001
				outer.append(shape.to_vehicle(s, yo * side, z))
				inner.append(shape.to_vehicle(s, yin * side, z))
			# Liner tunnel (faces down/inward towards the wheel).
			var rows: Array = []
			for k: int in range(segs + 1):
				rows.append(PackedVector3Array([outer[k], inner[k]]))
			var nrows: Array = []
			for k: int in range(segs + 1):
				var ang2: float = PI * float(k) / float(segs)
				var nn: Vector3 = Vector3(0, -sin(ang2), cos(ang2))
				nrows.append(PackedVector3Array([nn, nn]))
			# Emit with explicit facing check (side-dependent winding).
			var base: Array[int] = []
			for k: int in range(segs + 1):
				base.append(mb.add_vertex("liner", outer[k], (nrows[k] as PackedVector3Array)[0], Vector2(k, 0)))
				base.append(mb.add_vertex("liner", inner[k], (nrows[k] as PackedVector3Array)[0], Vector2(k, 1)))
			for k: int in range(segs):
				var ang3: float = PI * (float(k) + 0.5) / float(segs)
				var f: Vector3 = Vector3(0, -sin(ang3), cos(ang3))
				var o0: int = base[k * 2]
				var i0: int = base[k * 2 + 1]
				var o1: int = base[k * 2 + 2]
				var i1: int = base[k * 2 + 3]
				mb.add_tri_facing("liner", o0, i0, i1, f)
				mb.add_tri_facing("liner", o0, i1, o1, f)
			# Inner wall closing the well.
			var wall_n: Vector3 = Vector3(side, 0, 0) # seen from outside, through the opening
			var cz: float = shape.c_lo.eval(sc)
			var center: int = mb.add_vertex("liner", shape.to_vehicle(sc, yin * side, cz), wall_n, Vector2.ZERO)
			var prev: int = -1
			for k: int in range(segs + 1):
				var idx: int = mb.add_vertex("liner", inner[k], wall_n, Vector2(k, 0))
				if prev >= 0:
					mb.add_tri_facing("liner", center, prev, idx, wall_n)
				prev = idx


## Wheel-arch lips of the crowned body: a narrow rolled ring laid round each
## opening. The fender beside it stays one clean surface.
func _emit_arch_rings(mb: VGMeshBuilder) -> void:
	var w: float = shape.surf.lip_width
	var h: float = shape.surf.lip_height
	# Section of the ring, from inside the well to the fender: (reach, height).
	var sec: PackedVector2Array = PackedVector2Array([Vector2(0.0, -0.02), Vector2(0.0, h * 0.6), Vector2(0.004, h), Vector2(w * 0.5, h * 0.9), Vector2(w * 0.85, h * 0.4), Vector2(w, -0.0015)])
	for a: Dictionary in shape.arches:
		if shape.is_chassis_cab and float(a["s"]) > shape.s_cab_end:
			continue
		for side: float in [1.0, -1.0]:
			var rows: Array = []
			var segs: int = int(round(36.0 * shape.detail)) + 8
			for k: int in range(-2, segs + 3):
				var ang: float = PI * clampf(float(k) / float(segs), 0.0, 1.0)
				var row: PackedVector3Array = PackedVector3Array()
				for q: Vector2 in sec:
					var sz: Vector2 = shape.arch_point(a, ang, q.x)
					if k < 0 or k > segs: # straight down from the foot to the sill
						var f: float = float(-k if k < 0 else k - segs) / 2.0
						sz.y = lerpf(float(a["z"]), shape.c_lo.eval(sz.x) + 0.002, f)
					var n: Vector3 = shape.crowned.side_normal(sz.x, sz.y)
					var x: float = shape.crowned.side_x(sz.x, sz.y)
					row.append(shape.to_vehicle(sz.x + n.z * q.y, (x + n.x * q.y) * side, sz.y + n.y * q.y))
				rows.append(row)
			mb.paint_color = _dirt_color((rows[segs / 2] as PackedVector3Array)[2])
			mb.add_grid(["paint", "plastic_black", "cladding"][def.exterior.cladding], rows, [], side < 0.0)
			mb.paint_color = Color.WHITE


# ---------------------------------------------------------------- panel lines

func _emit_panel_lines(mb: VGMeshBuilder) -> void:
	var sh: VGBodyShape = shape
	var fr_arch: Dictionary = sh.arches[0]
	var rr_arch: Dictionary = sh.arches[1]
	var top_row: float = float(VGBodyShape.ROW_SHOULDER)
	var s_fd0: float = maxf(float(fr_arch["s"]) + float(fr_arch["r"]) + 0.07, sh.s_cowl - 0.10)
	var s_bc: float = (sh.s_b0 + sh.s_b1) * 0.5
	for side: float in [1.0, -1.0]:
		# Front door leading edge.
		# Doors stop above the sill; one line runs along their lower edge.
		_line_rows(mb, s_fd0, _door_row(s_fd0), s_fd0 + 0.02, top_row, side)
		var s_last: float = s_bc + 0.02
		if def.door_count >= 4:
			s_last = float(rr_arch["s"]) - float(rr_arch["r"]) - 0.035
			if def.exterior.sliding_door and not sh.extra_pillars.is_empty() and sh.extra_pillars[0] < s_last - 0.015:
				s_last = sh.extra_pillars[0]
		var foot: Array[Vector2] = []
		for k: int in range(9):
			var sf: float = lerpf(s_fd0, s_last, float(k) / 8.0)
			foot.append(Vector2(sf, _door_foot(sf)))
		_line_sz(mb, foot, side)
		if def.door_count >= 4:
			_line_rows(mb, s_bc, _door_row(s_bc), s_bc, top_row, side)
			# Rear door trailing edge: down from the belt, then around the arch.
			var path: Array[Vector2] = []
			var s_rd: float = minf(sh.s_door_end, float(rr_arch["s"]) - 0.02)
			path.append(Vector2(s_rd, sh.belt_z(s_rd)))
			var slide_edge: bool = def.exterior.sliding_door and not sh.extra_pillars.is_empty() and sh.extra_pillars[0] < float(rr_arch["s"]) - float(rr_arch["r"]) - 0.05
			if slide_edge:
				# Sliding door: rectangular, ending at the extra pillar ahead of the arch.
				s_rd = sh.extra_pillars[0]
				path[0] = Vector2(s_rd, sh.belt_z(s_rd))
				path.append(Vector2(s_rd, _door_foot(s_rd)))
			else:
				var rr: float = float(rr_arch["r"]) + 0.035
				var sc: float = rr_arch["s"]
				for k: int in range(0, 9):
					# Front half of the arch, top (PI/2) down to the front foot (0).
					var ap: Vector2 = sh.arch_point(rr_arch, lerpf(PI * 0.5, 0.0, float(k) / 8.0), 0.035)
					if ap.x <= s_rd and ap.y > _door_foot(ap.x):
						path.append(ap)
				path.append(Vector2(sc - rr, _door_foot(sc - rr)))
			_line_sz(mb, path, side)
		else:
			_line_rows(mb, s_bc + 0.02, _door_row(s_bc + 0.02), s_bc + 0.02, top_row, side)
		# Hood side edges along the shoulder (P3) from nose to cowl.
		var hood_row: float = float(VGBodyShape.ROW_P3) - 0.4
		var hp: Array[Vector3] = []
		var s0: float = sh.s_hood * 0.6
		var s1: float = sh.s_cowl - 0.04
		for k: int in range(13):
			hp.append(Vector3(lerpf(s0, s1, float(k) / 12.0), hood_row, side))
		_line_param(mb, hp)
		# Fuel door (right rear quarter).
		if side < 0.0:
			var fs: float = float(rr_arch["s"]) + 0.10
			if sh.has_bed:
				fs = maxf(sh.s_roof_rear + 0.2, float(rr_arch["s"]) - float(rr_arch["r"]) - 0.12)
			var fd: Array[Vector2] = []
			for q: Vector2 in VGExteriorGenerator.rrect(fs, sh.belt_z(fs) - 0.14, 0.15, 0.135, 0.025, 3):
				fd.append(q)
			fd.append(fd[0])
			_line_sz(mb, fd, side)
	# Hood rear edge across the cowl and trunk lid front edge across the deck.
	_line_across(mb, sh.s_cowl - 0.035)
	if sh.is_two_box:
		# Rear hatch: hinge line across the roof end, edges down the hatch sides.
		_line_across(mb, sh.s_roof_rear - 0.03)
		for side3: float in [1.0, -1.0]:
			var hp2: Array[Vector3] = []
			for k: int in range(41):
				hp2.append(Vector3(lerpf(sh.s_roof_rear - 0.03, minf(sh.s_deck_end + 0.02, sh.L - 0.045), float(k) / 40.0), float(VGBodyShape.ROW_P3) - 0.5, side3))
			_line_param(mb, hp2)
	elif sh.s_bl1 < sh.L and not sh.has_bed:
		_line_across(mb, sh.s_deck_front + 0.04)
		# Trunk lid sides.
		for side2: float in [1.0, -1.0]:
			var tp: Array[Vector3] = []
			for k: int in range(9):
				tp.append(Vector3(lerpf(sh.s_deck_front + 0.04, sh.s_deck_end + 0.03, float(k) / 8.0), float(VGBodyShape.ROW_P3) - 0.4, side2))
			_line_param(mb, tp)


func _door_foot(s: float) -> float:
	return shape.c_lo.eval(s) + 0.075


func _door_row(s: float) -> float:
	return shape.row_at_height(s, _door_foot(s))


func _line_rows(mb: VGMeshBuilder, s0: float, r0: float, s1: float, r1: float, side: float) -> void:
	var pts: Array[Vector3] = []
	for k: int in range(16):
		var t: float = float(k) / 15.0
		pts.append(Vector3(lerpf(s0, s1, t), lerpf(r0, r1, t), side))
	_line_param(mb, pts)


func _line_sz(mb: VGMeshBuilder, path: Array[Vector2], side: float) -> void:
	var pts: Array[Vector3] = []
	for k: int in range(path.size() - 1):
		var a: Vector2 = path[k]
		var b: Vector2 = path[k + 1]
		var steps: int = maxi(1, int(ceil(a.distance_to(b) / 0.03)))
		for m: int in range(steps):
			var q: Vector2 = a.lerp(b, float(m) / float(steps))
			pts.append(Vector3(q.x, shape.row_at_height(q.x, q.y), side))
	var last: Vector2 = path[path.size() - 1]
	pts.append(Vector3(last.x, shape.row_at_height(last.x, last.y), side))
	_line_param(mb, pts)


func _line_across(mb: VGMeshBuilder, s: float) -> void:
	var pts: Array[Vector3] = []
	var r0: float = float(VGBodyShape.ROW_P3) - 0.4
	for k: int in range(10):
		pts.append(Vector3(s, lerpf(r0, float(VGBodyShape.ROWS - 1), float(k) / 9.0), 1.0))
	for k: int in range(8, -1, -1):
		pts.append(Vector3(s, lerpf(r0, float(VGBodyShape.ROWS - 1), float(k) / 9.0), -1.0))
	_line_param(mb, pts)


## pts: (s, row_f, side). Collects a shut line; VGFasciaGenerator.cut_body cuts them.
func _line_param(mb: VGMeshBuilder, pts: Array[Vector3]) -> void:
	if shape.is_chassis_cab:
		for q0: Vector3 in pts:
			if q0.x > shape.s_cab_end - 0.01:
				return # line would run off the cab onto empty chassis
	var samples: Array = []
	for q: Vector3 in pts:
		samples.append(shape.sample(q.x, q.y, q.z if q.z != 0.0 else 1.0))
	gaps.append(samples)


## Upright back of a pickup cab: the roof and pillars turn down through a small
## radius into a flat wall with a real window in it.
func _emit_pickup_cab_back(mb: VGMeshBuilder) -> void:
	var s: float = shape.s_roof_rear
	var si: int = 0
	for i: int in range(ns):
		if absf(shape.stations[i] - s) < absf(shape.stations[si] - s):
			si = i
	var edge: PackedVector3Array = shape.grid[si]
	var en: PackedVector3Array = shape.grid_normals[si]
	var zb: float = shape.top_z(shape.s_bed0) - 0.25 # runs down behind the bed's front wall
	# Outline of the wall: belt to belt over the roof, then four rounding rings.
	# Starts below the bed rail, so the corner stays closed behind the gap.
	var j0: int = VGBodyShape.ROW_BELT - 5
	var j1: int = nc - 1 - j0
	var r: float = 0.024
	var rings: Array = []
	var flat: PackedVector2Array = PackedVector2Array()
	for k: int in range(5):
		var a: float = PI * 0.5 * float(k) / 4.0
		var ring: Array[int] = []
		for j: int in range(j0, j1 + 1):
			var t: Vector3 = edge[mini(j + 1, j1)] - edge[maxi(j - 1, j0)]
			var inw: Vector3 = Vector3(-t.y, t.x, 0.0).normalized()
			if inw.y > 0.0 and j > j0 + 11 and j < j1 - 11:
				inw = -inw
			if inw.x * edge[j].x > 0.0 and (j <= j0 + 11 or j >= j1 - 11):
				inw = -inw
			var p: Vector3 = edge[j] + inw * r * (1.0 - cos(a)) + Vector3(0, 0, r * sin(a))
			var flat_n: Vector3 = Vector3(en[j].x, en[j].y, 0.0).normalized()
			mb.paint_color = _dirt_color(p)
			ring.append(mb.add_vertex("paint", p, flat_n * cos(a) + Vector3(0, 0, sin(a)), Vector2(p.x, p.y)))
			if k == 4:
				flat.append(Vector2(p.x, p.y))
		rings.append(ring)
	for k: int in range(4):
		for j: int in range(j1 - j0):
			var want: Vector3 = mb.surface("paint").normals[rings[k][j]]
			mb.add_tri_facing("paint", rings[k][j], rings[k][j + 1], rings[k + 1][j + 1], want)
			mb.add_tri_facing("paint", rings[k][j], rings[k + 1][j + 1], rings[k + 1][j], want)
	var z: float = edge[j0].z + r
	flat.append(Vector2(flat[flat.size() - 1].x, zb))
	flat.append(Vector2(flat[0].x, zb))
	# Window: follows the cab's own taper, large, with even margins.
	var top: float = flat[flat.size() / 2 - 1].y - 0.085
	var low: float = shape.belt_z(s) + 0.065
	var hw_t: float = shape.half_width_at(s - 0.01, top) - 0.115
	var hw_b: float = shape.half_width_at(s - 0.01, low) - 0.12
	var win: PackedVector2Array = VGExteriorGenerator.quad_outline([Vector2(hw_b, low), Vector2(hw_t, top), Vector2(-hw_t, top), Vector2(-hw_b, low)], 0.06, 6)
	var rim: PackedVector2Array = VGExteriorGenerator.offset_outline(win, 0.022)
	_flat_face(mb, "paint", flat, rim, z)
	_flat_face(mb, "rubber", rim, win, z + 0.002)
	var m: int = win.size()
	for i: int in range(m):
		var a0: Vector2 = win[i]
		var a1: Vector2 = win[(i + 1) % m]
		mb.add_flat_quad("rubber", Vector3(a0.x, a0.y, z + 0.002), Vector3(a1.x, a1.y, z + 0.002), Vector3(a1.x, a1.y, z - 0.006), Vector3(a0.x, a0.y, z - 0.006))
		mb.add_flat_quad("rubber", Vector3(a0.x, a0.y, z - 0.006), Vector3(a1.x, a1.y, z - 0.006), Vector3(a1.x, a1.y, z + 0.002), Vector3(a0.x, a0.y, z + 0.002))
	_flat_face(mb, "glass", win, PackedVector2Array(), z - 0.004)
	# Inside face of the wall, and the two bars of a sliding centre pane.
	_flat_face(mb, "headliner", flat, win, z - 0.012, -1.0)
	for sx: float in [-1.0, 1.0]:
		var x: float = sx * hw_b * 0.36
		var bar: PackedVector2Array = PackedVector2Array([Vector2(x - 0.008, low), Vector2(x + 0.008, low), Vector2(x + 0.008, top), Vector2(x - 0.008, top)])
		_flat_face(mb, "rubber", bar, PackedVector2Array(), z - 0.001)
	mb.paint_color = Color.WHITE


## Flat upright face (constant z) over an outline, optionally with a window in it.
func _flat_face(mb: VGMeshBuilder, slot: String, outline: PackedVector2Array, hole: PackedVector2Array, z: float, facing: float = 1.0) -> void:
	var parts: Array[PackedVector2Array] = [outline]
	if hole.size() > 2:
		parts = []
		for x: float in [-10.0, 0.0]:
			var halfplane: PackedVector2Array = PackedVector2Array([Vector2(x, -10), Vector2(x + 10.0, -10), Vector2(x + 10.0, 10), Vector2(x, 10)])
			for q: PackedVector2Array in Geometry2D.intersect_polygons(outline, halfplane):
				parts.append_array(Geometry2D.clip_polygons(q, hole))
	var n: Vector3 = Vector3(0, 0, facing)
	for part: PackedVector2Array in parts:
		var tri: PackedInt32Array = Geometry2D.triangulate_polygon(part)
		var ids: Array[int] = []
		for q2: Vector2 in part:
			var p: Vector3 = Vector3(q2.x, q2.y, z)
			mb.paint_color = _dirt_color(p) if slot == "paint" else Color.WHITE
			ids.append(mb.add_vertex(slot, p, n, q2))
		for k: int in range(0, tri.size(), 3):
			mb.add_tri_facing(slot, ids[tri[k]], ids[tri[k + 1]], ids[tri[k + 2]], n)


## Flat back wall of a chassis cab at s_cab_end (full section, both sides).
func _emit_cab_back(mb: VGMeshBuilder) -> void:
	var s: float = shape.s_cab_end
	var half: PackedVector2Array = shape.section_half(s)
	var want: Vector3 = Vector3(0, 0, 1)
	var K: int = 6
	for side: float in [1.0, -1.0]:
		var ids: Array = []
		for h: int in range(VGBodyShape.ROWS):
			var row_ids: Array[int] = []
			for k: int in range(K + 1):
				var y: float = half[h].x * (1.0 - float(k) / float(K)) * side
				var p: Vector3 = shape.to_vehicle(s, y, half[h].y)
				mb.paint_color = _dirt_color(p)
				row_ids.append(mb.add_vertex("paint", p, want, Vector2(y, half[h].y)))
			ids.append(row_ids)
		mb.paint_color = Color.WHITE
		for h: int in range(VGBodyShape.ROWS - 1):
			for k: int in range(K):
				mb.add_tri_facing("paint", ids[h][k], ids[h + 1][k], ids[h + 1][k + 1], want)
				mb.add_tri_facing("paint", ids[h][k], ids[h + 1][k + 1], ids[h][k + 1], want)
	# Rear cab window (small, high, centered) as a dark glass inset.
	var zb: float = shape.belt_z(s) + 0.1
	var zt: float = half[VGBodyShape.ROWS - 1].y - 0.12
	if zt - zb > 0.15:
		var hwz: float = minf(shape.half_width_at(s, (zb + zt) * 0.5) * 0.55, 0.55)
		var g: Array[int] = []
		for c: Vector2 in [Vector2(-hwz, zb), Vector2(hwz, zb), Vector2(hwz, zt), Vector2(-hwz, zt)]:
			g.append(mb.add_vertex("glass_dark", shape.to_vehicle(s + 0.004, c.x, c.y), want, c))
		mb.add_tri_facing("glass_dark", g[0], g[1], g[2], want)
		mb.add_tri_facing("glass_dark", g[0], g[2], g[3], want)


# ---------------------------------------------------------------- window corners

## Radius (m) of the rounded top corners of the side window openings.
const DLO_CORNER_R: float = 0.055


## Side glass openings follow the body grid, so their corners are square.
## Real window openings have rounded top corners: fill each top corner of
## every side glass run with a small black fillet (the frame colour), lying
## just under the skin so it also hides the square reveal corner behind it.
func _emit_dlo_corners(mb: VGMeshBuilder) -> void:
	for i: int in range(ns - 1):
		for j: int in range(nc - 1):
			if _cells[i][j] != Cell.GLASS:
				continue
			var hr0: int = VGBodyShape.half_row(j)
			var hr1: int = VGBodyShape.half_row(j + 1)
			if maxi(hr0, hr1) != VGBodyShape.ROW_SIDE_GLASS_HI:
				continue
			var jt: int = j if hr0 > hr1 else j + 1
			var dj: int = (j + 1) - jt if jt == j else j - jt
			for di: int in [-1, 1]:
				if cell(i + di, j) == Cell.GLASS:
					continue
				var ic: int = i if di < 0 else i + 1
				var dir: int = -di
				# Length of this glass run along the top edge, and glass height.
				var run: float = 0.0
				var k: int = i
				while cell(k, j) == Cell.GLASS:
					run += _glass_point(k, jt).distance_to(_glass_point(k + 1, jt))
					k += dir
				var ht: float = 0.0
				var jj: int = jt
				while VGBodyShape.half_row(jj) > VGBodyShape.ROW_SIDE_GLASS_LO and jj + dj >= 0 and jj + dj < nc:
					ht += _glass_point(ic, jj).distance_to(_glass_point(ic, jj + dj))
					jj += dj
				var r: float = minf(DLO_CORNER_R, minf(run, ht) * 0.4)
				if r < 0.01:
					continue
				_dlo_fillet(mb, ic, dir, jt, dj, r)


func _dlo_fillet(mb: VGMeshBuilder, ic: int, dir: int, jt: int, dj: int, r: float) -> void:
	var n: Vector3 = (shape.grid_normals[ic] as PackedVector3Array)[jt]
	var lift: float = def.body.glass_inset * 0.8
	var c: int = mb.add_vertex("trim_black", _glass_frac(ic, jt, 0.0, 0.0, dir, dj) + n * lift, n, Vector2.ZERO)
	var prev: int = -1
	var segs: int = 6
	for k: int in range(segs + 1):
		var th: float = PI * 0.5 * float(k) / float(segs)
		var a: float = r - r * sin(th) # along the top edge
		var b: float = r - r * cos(th) # down the side edge
		var p: Vector3 = _glass_frac(ic, jt, a, b, dir, dj) + n * lift
		var idx: int = mb.add_vertex("trim_black", p, n, Vector2(a, b))
		if prev >= 0:
			mb.add_tri_facing("trim_black", c, prev, idx, n)
		prev = idx


## Glass-plane point a metres along the top edge (station direction dir) and
## b metres down the side edge (column direction dj) from corner (ic, jt).
func _glass_frac(ic: int, jt: int, a: float, b: float, dir: int, dj: int) -> Vector3:
	var fi: float = _walk(ic, dir, a, true, jt)
	var fj: float = _walk(jt, dj, b, false, ic)
	var i0: int = clampi(int(floor(fi)), 0, ns - 2)
	var j0: int = clampi(int(floor(fj)), 0, nc - 2)
	var u: float = clampf(fi - float(i0), 0.0, 1.0)
	var v: float = clampf(fj - float(j0), 0.0, 1.0)
	var top: Vector3 = _glass_point(i0, j0).lerp(_glass_point(i0 + 1, j0), u)
	var bot: Vector3 = _glass_point(i0, j0 + 1).lerp(_glass_point(i0 + 1, j0 + 1), u)
	return top.lerp(bot, v)


## Fractional grid index reached by walking dist metres from index start in
## direction step, along stations (along_s) or along columns.
func _walk(start: int, step: int, dist: float, along_s: bool, fixed: int) -> float:
	var idx: int = start
	var left: float = dist
	var limit: int = ns if along_s else nc
	while left > 0.0:
		var nxt: int = idx + step
		if nxt < 0 or nxt >= limit:
			break
		var seg: float = _glass_point(idx, fixed).distance_to(_glass_point(nxt, fixed)) if along_s else _glass_point(fixed, idx).distance_to(_glass_point(fixed, nxt))
		if seg >= left:
			return float(idx) + float(step) * left / maxf(seg, 1e-6)
		left -= seg
		idx = nxt
	return float(idx)
