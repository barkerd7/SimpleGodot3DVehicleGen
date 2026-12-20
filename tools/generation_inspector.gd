extends SceneTree
## Generation inspector: measures generated vehicles for visible defects and
## renders them for review.
##
## Scan (headless, no images): builds class x seed and measures each one.
##   Godot --headless --path . -s res://tools/generation_inspector.gd -- [only=van,suv] [seeds=1-16] [out=run1]
## Render (needs a window): one 6-view sheet per vehicle, or single views.
##   Godot --path . -s res://tools/generation_inspector.gd -- render=van:37,suv:4 [out=run1] [views=rear,custom@x|y|z@tx|ty|tz@fov]
##
## A vehicle is VGShowcaseQC.candidate(class, seed): the seed also fixes the
## design family and variation amount, so "van:37" always means the same car
## (and matches the seeds in definitions/showcase/picks.json).
## Output: test_output/inspection/<out>/report.json and PNGs. Read-only
## otherwise: it never writes to definitions/ or tests/reference/.

const SHEET_VIEWS: PackedStringArray = ["front_34", "rear_34", "side", "front", "rear", "elevated_34"]
## Limits are judgement calls; the report keeps every raw measurement so they
## can be re-read with other limits.
const MIN_REAR_GLASS_H: float = 0.12 # m, seen from behind
const MAX_REAR_FRAME: float = 0.25 # black share of the rear window opening
const MIN_WINDSHIELD_H: float = 0.25
const MIN_PANE: float = 0.12 # m, length of one side window
const MAX_SEAM_GAP: float = 0.004
const MAX_POKE: float = 0.015
const MAX_SUNK: float = 0.11
const MIN_TIRE_GAP: float = 0.012
const MAX_LAMP_EDGE: float = 0.1
const MAX_LAMP_REACH: float = 0.25
const MIN_LAMP_OUTBOARD: float = 0.65 # headlight outer edge over body half width
const MAX_INTERIOR_OUT: float = 0.012

## check id -> where to start reading when it fires.
const SUSPECT: Dictionary = {
	"definition": "VehicleDefinition.validate / VGVariation.resolve",
	"proportions": "VGAesthetics.RANGES, archetype rules, VGDesignResolver.apply_shape",
	"fender_clearance": "VGShowcaseQC.fender_clearance; hood/belt heights vs VGBodyShape._build_arches",
	"mesh": "VehicleBuilder / VGShowcaseQC.mesh_issues",
	"rear_glass": "VGBodyShape._build_curves (s_bl0, s_bl1), VGBodyGenerator.classify",
	"windshield": "VGBodyShape._build_curves (s_ws0, s_ws1)",
	"side_glass_sliver": "VGBodyShape._build_curves (s_side0/1, s_b0/1, extra_pillars)",
	"end_seam_front": "VGBodyGenerator._emit_caps, VGBodyShape.face_point / face_offset",
	"end_seam_rear": "VGBodyShape._build_stations (last station vs L), VGBodyGenerator._emit_caps",
	"skin_fold": "VGBodyShape._compute_section / _build_grid (row_shear)",
	"tire_poke": "VGBuildContext._layout (tracks) vs body width at the arch",
	"tire_sunk": "VGBuildContext._layout (tracks) vs body width at the arch",
	"tire_gap": "VGBodyShape._build_arches",
	"lamp_stretch": "VGExteriorGenerator._headlights / _taillights / patch, VGBodyShape.project_end",
	"lamp_reach": "VGExteriorGenerator._wrap_limit",
	"lamp_inboard": "VGExteriorGenerator._headlights (y_out), _wrap_limit",
	"rear_frame": "VGBodyShape._build_stations (coarse stations on a steep tail), VGBodyGenerator.classify",
	"plate_overlap": "VGExteriorGenerator._plates vs _taillights",
	"badge_overlap": "VGExteriorGenerator._badges (fixed lateral position) vs _tail_lamp_inner_y",
	"interior_outside": "VGInteriorGenerator vs VGBodyShape skin",
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var out: String = VGShotRenderer.out_dir("res://test_output/inspection/" + String(args.get("out", "latest")))
	if args.has("render"):
		await _render(args, out)
	else:
		_scan(args, out)
	quit()


# ------------------------------------------------------------------ scan

func _scan(args: Dictionary, out: String) -> void:
	var archs: PackedStringArray = String(args["only"]).split(",") if args.has("only") else VGArchetypes.ids()
	var seeds: Array[int] = _seeds(String(args.get("seeds", "1-16")))
	var vehicles: Array = []
	var variety: Dictionary = {}
	for arch: String in archs:
		var resolved: Array[VehicleDefinition] = []
		for s: int in seeds:
			var v: Dictionary = _inspect(arch, s)
			resolved.append(v["resolved"])
			v.erase("resolved")
			vehicles.append(v)
		variety[arch] = _variety(resolved, seeds)
		print("[inspect] %s done" % arch)
	var summary: Dictionary = _summarise(vehicles, seeds.size())
	var f: FileAccess = FileAccess.open(out.path_join("report.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"generator_version": VehicleBuilder.GENERATOR_VERSION, "time": Time.get_datetime_string_from_system(), "classes": archs, "seeds": seeds, "summary": summary, "variety": variety, "vehicles": vehicles}, "  "))
	f.close()
	print("[inspect] %d vehicles, %d with findings -> %s" % [vehicles.size(), vehicles.filter(func(x: Dictionary) -> bool: return not (x["findings"] as Dictionary).is_empty()).size(), out.path_join("report.json")])
	for id: String in summary:
		print("  %s (%s)" % [id, SUSPECT.get(id, "?")])
		for a: String in summary[id]:
			var r: Dictionary = summary[id][a]
			print("    %-15s %2d/%d  families %s  seeds %s  first: %s" % [a, r["count"], seeds.size(), JSON.stringify(r["families"]), JSON.stringify(r["seeds"]), r["example"]])
	for a2: String in variety:
		print("  variety %-15s closest pair %s (distance %.2f), median nearest %.2f" % [a2, variety[a2]["closest"], variety[a2]["closest_distance"], variety[a2]["median_nearest"]])


static func _seeds(spec: String) -> Array[int]:
	var out: Array[int] = []
	for part: String in spec.split(","):
		var r: PackedStringArray = part.split("-")
		for s: int in range(int(r[0]), int(r[r.size() - 1]) + 1):
			out.append(s)
	return out


func _inspect(arch: String, s: int) -> Dictionary:
	var def: VehicleDefinition = VGShowcaseQC.candidate(arch, s)
	var res: Dictionary = VehicleBuilder.build_with_report(def, s)
	var ctx: VGBuildContext = res["context"]
	var d: VehicleDefinition = ctx.def
	var sh: VGBodyShape = ctx.shape
	var f: Dictionary = {}
	var m: Dictionary = {}

	var bad: PackedStringArray = d.validate()
	if not bad.is_empty():
		f["definition"] = "; ".join(bad)
	var aes: Dictionary = VGAesthetics.evaluate(d)
	m["proportions"] = aes["metrics"]
	if not (aes["issues"] as PackedStringArray).is_empty():
		f["proportions"] = "; ".join(aes["issues"] as PackedStringArray)
	m["fender_clearance"] = VGShowcaseQC.fender_clearance(d)
	if m["fender_clearance"] < VGShowcaseQC.MIN_FENDER_CLEARANCE:
		f["fender_clearance"] = "%.0f mm of fender above the front arch" % (m["fender_clearance"] * 1000.0)
	var mi: PackedStringArray = VGShowcaseQC.mesh_issues(res)
	if not mi.is_empty():
		f["mesh"] = "; ".join(mi)
	_glass(sh, d, m, f)
	_seams(sh, m, f)
	_folds(sh, d, m, f)
	_stance(ctx, m, f)
	_lamps(res["node"], ctx, m, f)
	_interior(res["node"], ctx, m, f)
	m["tris"] = res["report"]["total_tris"]
	(res["node"] as Node).free()
	return {"id": "%s:%d" % [arch, s], "class": arch, "seed": s, "family": VGShowcaseQC.family_of(def), "variation": def.generation.variation_intensity, "findings": f, "metrics": m, "resolved": d}


## Window openings, from the same cell classification the body mesh uses.
func _glass(sh: VGBodyShape, d: VehicleDefinition, m: Dictionary, f: Dictionary) -> void:
	var bg: VGBodyGenerator = VGBodyGenerator.new(sh, d)
	bg._classify_all()
	var lo: Array[float] = [INF, INF]
	var hi: Array[float] = [-INF, -INF]
	var top_col: int = VGBodyShape.ROWS - 2
	var side_col: int = VGBodyShape.ROW_SIDE_GLASS_LO + 2
	var rear_frame: float = 0.0
	var panes: Array = []
	var run: float = 0.0
	for i: int in range(bg.ns - 1):
		var a: PackedVector3Array = sh.grid[i]
		var b: PackedVector3Array = sh.grid[i + 1]
		var s_mid: float = (sh.stations[i] + sh.stations[i + 1]) * 0.5
		if bg.cell(i, top_col) == VGBodyGenerator.Cell.GLASS:
			var k: int = 0 if s_mid < sh.s_roof_front else 1
			lo[k] = minf(lo[k], minf(a[top_col].y, b[top_col].y))
			hi[k] = maxf(hi[k], maxf(a[top_col].y, b[top_col].y))
		elif s_mid > sh.s_roof_rear and bg.cell(i, top_col) == VGBodyGenerator.Cell.FRAME:
			rear_frame += absf(a[top_col].y - b[top_col].y)
		if bg.cell(i, side_col) == VGBodyGenerator.Cell.GLASS:
			run += a[side_col].distance_to(b[side_col])
		elif run > 0.0:
			panes.append(run)
			run = 0.0
	if run > 0.0:
		panes.append(run)
	m["windshield_height"] = maxf(hi[0] - lo[0], 0.0)
	m["side_panes"] = panes
	if m["windshield_height"] < MIN_WINDSHIELD_H:
		f["windshield"] = "windshield %.0f mm tall" % (m["windshield_height"] * 1000.0)
	for p: float in panes:
		if p < MIN_PANE:
			f["side_glass_sliver"] = "side window only %.0f mm long" % (p * 1000.0)
	if not sh.is_chassis_cab: # its rear window is a separate panel
		m["rear_glass_height"] = maxf(hi[1] - lo[1], 0.0)
		m["rear_glass_stations"] = sh.s_bl1 - sh.s_bl0
		if m["rear_glass_height"] < MIN_REAR_GLASS_H:
			f["rear_glass"] = "rear window %s (%.0f mm tall, station range %.0f mm)" % ["missing" if m["rear_glass_height"] <= 0.0 else "squashed", m["rear_glass_height"] * 1000.0, m["rear_glass_stations"] * 1000.0]
		m["rear_frame_share"] = rear_frame / maxf(rear_frame + m["rear_glass_height"], 0.001)
		if m["rear_frame_share"] > MAX_REAR_FRAME and not f.has("rear_glass"):
			f["rear_frame"] = "black surround takes %.0f%% of the rear window opening" % (m["rear_frame_share"] * 100.0)


## The end caps must meet the side loft along their whole perimeter.
func _seams(sh: VGBodyShape, m: Dictionary, f: Dictionary) -> void:
	m["last_station_short"] = sh.L - sh.stations[sh.stations.size() - 1]
	for end: int in [0, 1]:
		if end == 1 and sh.is_chassis_cab:
			continue
		var s_end: float = 0.0 if end == 0 else sh.L
		var half: PackedVector2Array = sh.section_half(s_end)
		var ring: PackedVector3Array = sh.grid[0 if end == 0 else sh.grid.size() - 1]
		var worst: float = 0.0
		var at: Vector3 = Vector3.ZERO
		for h: int in range(VGBodyShape.ROWS):
			var gap: float = sh.face_point(end, half[h].x, half[h].y).distance_to(ring[h])
			if h >= VGBodyShape.ROW_TOP - 1:
				# The cap bulges at its top centre only: a small notch on every car,
				# reported as a metric so it does not hide real cracks.
				m["cap_notch_front" if end == 0 else "cap_notch_rear"] = gap # centre row is last
				continue
			if gap > worst:
				worst = gap
				at = ring[h]
		var id: String = "end_seam_front" if end == 0 else "end_seam_rear"
		m[id] = worst
		if worst > MAX_SEAM_GAP:
			f[id] = "end cap and side skin are %.0f mm apart at x=%.2f y=%.2f z=%.2f" % [worst * 1000.0, at.x, at.y, at.z]


## Skin cells whose face points against a neighbour: pinches and overlaps.
func _folds(sh: VGBodyShape, d: VehicleDefinition, m: Dictionary, f: Dictionary) -> void:
	var bg: VGBodyGenerator = VGBodyGenerator.new(sh, d)
	bg._classify_all()
	var count: int = 0
	var at: Vector3 = Vector3.ZERO
	var prev: Array = []
	for i: int in range(bg.ns - 1):
		var row: Array = []
		for j: int in range(bg.nc - 1):
			var a: PackedVector3Array = sh.grid[i]
			var b: PackedVector3Array = sh.grid[i + 1]
			var n: Vector3 = (b[j + 1] - a[j]).cross(b[j] - a[j + 1])
			var ok: bool = bg.cell(i, j) != VGBodyGenerator.Cell.NONE and n.length() > 2e-5
			row.append(n.normalized() if ok else Vector3.ZERO)
			for o: Vector3 in [row[j - 1] if j > 0 else Vector3.ZERO, prev[j] if i > 0 else Vector3.ZERO]:
				if (row[j] as Vector3).dot(o) < -0.2:
					count += 1
					at = a[j]
		prev = row
	m["skin_folds"] = count
	if count > 0:
		f["skin_fold"] = "%d folded skin cells, last near x=%.2f y=%.2f z=%.2f" % [count, at.x, at.y, at.z]


func _stance(ctx: VGBuildContext, m: Dictionary, f: Dictionary) -> void:
	var sh: VGBodyShape = ctx.shape
	var tw: float = ctx.def.wheels.tire_width()
	for axle: int in [0, 1]:
		if axle == 1 and sh.is_chassis_cab:
			continue
		var nm: String = "front" if axle == 0 else "rear"
		var a: Dictionary = sh.arches[axle]
		var top: Vector2 = sh.arch_point(a, PI * 0.5)
		var outer: float = absf(ctx.wheel_positions[axle * 2 + 1].x) + tw * 0.5
		var poke: float = outer - sh.half_width_at(top.x, top.y + 0.01)
		var gap: float = top.y - 2.0 * ctx.def.wheels.tire_radius()
		m["tire_poke_" + nm] = poke
		m["tire_gap_" + nm] = gap
		if poke > MAX_POKE:
			f["tire_poke"] = "%s tires stick out %.0f mm past the arch" % [nm, poke * 1000.0]
		if poke < -MAX_SUNK:
			f["tire_sunk"] = "%s tires sit %.0f mm inside the arch" % [nm, -poke * 1000.0]
		if gap < MIN_TIRE_GAP:
			f["tire_gap"] = "%s tire to arch gap %.0f mm" % [nm, gap * 1000.0]


## Torn or smeared lamps show up as lens triangles with very long edges;
## also checks the plate against the tail lamps.
func _lamps(node: Node3D, ctx: VGBuildContext, m: Dictionary, f: Dictionary) -> void:
	var half_l: float = ctx.shape.L * 0.5
	var tail: Dictionary = {} # side -> bounds of the tail lamp lens
	var plates: Array[AABB] = []
	var badges: PackedVector3Array = PackedVector3Array()
	var mesh: ArrayMesh = (node.get_node("Exterior") as MeshInstance3D).mesh
	for si: int in range(mesh.get_surface_count()):
		var slot: String = mesh.surface_get_name(si)
		if not slot in ["lamp_lens", "lamp_lens_red", "license_plate", "badge"]:
			continue
		var arr: Array = mesh.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if slot == "license_plate":
			for q: int in range(0, v.size(), 4):
				var pb: AABB = AABB(v[q], Vector3.ZERO)
				for c: int in range(1, 4):
					pb = pb.expand(v[q + c])
				if pb.position.z > 0.0:
					plates.append(pb)
			continue
		if slot == "badge":
			badges = v
			continue
		var longest: float = 0.0
		var reach: float = 0.0
		var outer: float = 0.0
		for t: int in range(0, ix.size(), 3):
			for e: int in range(3):
				longest = maxf(longest, v[ix[t + e]].distance_to(v[ix[t + (e + 1) % 3]]))
		for p: Vector3 in v:
			reach = maxf(reach, half_l - absf(p.z))
			if p.z < 0.0:
				outer = maxf(outer, absf(p.x))
			if slot == "lamp_lens_red":
				var side: int = 0 if p.x > 0.0 else 1
				tail[side] = tail[side].expand(p) if tail.has(side) else AABB(p, Vector3.ZERO)
		m[slot + "_longest_edge"] = longest
		m[slot + "_reach"] = reach
		if slot == "lamp_lens":
			m["headlight_outboard"] = outer / ctx.shape.half_w
			if m["headlight_outboard"] < MIN_LAMP_OUTBOARD:
				f["lamp_inboard"] = "headlights end at %.0f%% of the body half width" % (m["headlight_outboard"] * 100.0)
		if longest > MAX_LAMP_EDGE:
			f["lamp_stretch"] = "%s has a %.0f mm triangle edge" % [slot, longest * 1000.0]
		if reach > MAX_LAMP_REACH and not (slot == "lamp_lens_red" and ctx.shape.is_chassis_cab):
			f["lamp_reach"] = "%s runs %.0f mm along the side" % [slot, reach * 1000.0]
	var covered: int = 0
	for bp: Vector3 in badges:
		for tb: AABB in tail.values():
			if bp.z > 0.0 and bp.x > tb.position.x and bp.x < tb.end.x and bp.y > tb.position.y and bp.y < tb.end.y:
				covered += 1
	if covered > 0:
		f["badge_overlap"] = "rear badge runs into a tail lamp"
	for pl: AABB in plates:
		for tl: AABB in tail.values():
			if pl.position.x < tl.end.x and pl.end.x > tl.position.x and pl.position.y < tl.end.y and pl.end.y > tl.position.y:
				f["plate_overlap"] = "rear plate overlaps a tail lamp"


## Cabin parts showing through the skin (sampled).
func _interior(node: Node3D, ctx: VGBuildContext, m: Dictionary, f: Dictionary) -> void:
	var sh: VGBodyShape = ctx.shape
	var mi: MeshInstance3D = node.get_node_or_null("Interior") as MeshInstance3D
	if mi == null:
		return
	var worst: float = 0.0
	var where: String = ""
	for si: int in range(mi.mesh.get_surface_count()):
		var v: PackedVector3Array = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
		for k: int in range(0, v.size(), 7):
			var s: float = v[k].z + sh.L * 0.5
			if s < 0.0 or s > sh.L:
				continue
			# Also tested a little toward the middle of the car: on a steep tail a few
			# mm lengthwise otherwise reads as a huge sideways distance.
			var over: float = minf(_outside(sh, s, v[k]), _outside(sh, s + 0.04 * signf(sh.L * 0.5 - s), v[k]))
			if over > worst:
				worst = over
				where = "%s at x=%.2f y=%.2f z=%.2f" % [mi.mesh.surface_get_name(si), v[k].x, v[k].y, v[k].z]
	m["interior_outside"] = worst
	if worst > MAX_INTERIOR_OUT:
		f["interior_outside"] = "%s is %.0f mm outside the skin" % [where, worst * 1000.0]


static func _outside(sh: VGBodyShape, s: float, p: Vector3) -> float:
	var over: float = p.y - sh.top_z(s)
	if over < 0.0 and p.y > sh.c_lo.eval(s) + 0.1:
		var w: float = sh.half_width_at(s, p.y)
		if w > 0.05:
			over = absf(p.x) - w
	return over


## How different the seeds of one class are (VGShowcaseQC.distance).
static func _variety(defs: Array[VehicleDefinition], seeds: Array[int]) -> Dictionary:
	var nearest: Array[float] = []
	var best: float = INF
	var pair: String = "-"
	for i: int in range(defs.size()):
		var near: float = INF
		for j: int in range(defs.size()):
			if i == j:
				continue
			var dist: float = VGShowcaseQC.distance(defs[i], defs[j])
			near = minf(near, dist)
			if dist < best:
				best = dist
				pair = "%d/%d" % [seeds[i], seeds[j]]
		nearest.append(near)
	nearest.sort()
	if defs.size() < 2:
		return {"closest": pair, "closest_distance": 0.0, "median_nearest": 0.0}
	return {"closest": pair, "closest_distance": best, "median_nearest": nearest[nearest.size() / 2]}


static func _summarise(vehicles: Array, _n: int) -> Dictionary:
	var out: Dictionary = {}
	for v: Dictionary in vehicles:
		for id: String in v["findings"]:
			if not out.has(id):
				out[id] = {}
			if not (out[id] as Dictionary).has(v["class"]):
				out[id][v["class"]] = {"count": 0, "families": {}, "seeds": [], "example": v["findings"][id]}
			var r: Dictionary = out[id][v["class"]]
			r["count"] += 1
			r["families"][v["family"]] = int(r["families"].get(v["family"], 0)) + 1
			(r["seeds"] as Array).append(v["seed"])
	return out


# ---------------------------------------------------------------- render

func _render(args: Dictionary, out: String) -> void:
	var shots: VGShotRenderer = VGShotRenderer.new(self, Vector2i(int(args.get("w", "1280")), int(args.get("h", "720"))))
	for id: String in String(args["render"]).split(",", false):
		var arch: String = id.get_slice(":", 0)
		var s: int = int(id.get_slice(":", 1))
		shots.show_vehicle(VGShowcaseQC.candidate(arch, s), s)
		for part: String in String(args.get("hide", "")).split(",", false):
			(shots.vehicle.get_node(part) as Node3D).visible = false
		if args.has("views"):
			var n: int = 0
			for view: String in String(args["views"]).split(",", false):
				var img: Image = (await _custom(shots, view)) if view.begins_with("custom@") else (await shots.render(view))
				var path: String = out.path_join("%s_%d_%s.png" % [arch, s, "custom%d" % n if view.begins_with("custom@") else view])
				img.save_png(path)
				print("[inspect] ", path)
				n += 1
			continue
		var images: Array[Image] = []
		for view2: String in SHEET_VIEWS:
			images.append(await shots.render(view2))
		var sp: String = out.path_join("%s_%d_sheet.png" % [arch, s])
		VGShotRenderer.contact_sheet(images, 3, Vector2i(640, 360)).save_png(sp)
		print("[inspect] ", sp)


## custom@px|py|pz@tx|ty|tz@fov (vehicle frame, metres; -Z is forward).
func _custom(shots: VGShotRenderer, spec: String) -> Image:
	var p: PackedStringArray = spec.split("@")
	var a: PackedFloat64Array = p[1].split_floats("|")
	var b: PackedFloat64Array = p[2].split_floats("|")
	shots.cam.fov = float(p[3]) if p.size() > 3 else 35.0
	shots.cam.global_position = Vector3(a[0], a[1], a[2])
	shots.cam.look_at(Vector3(b[0], b[1], b[2]), Vector3.UP)
	shots.tree.root.debug_draw = Viewport.DEBUG_DRAW_DISABLED
	shots.cabin_light.visible = false
	for k: int in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img
