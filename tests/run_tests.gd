extends SceneTree
## Headless structural test suite (spec 17.1).
##
##   Godot --headless --path . -s res://tests/run_tests.gd
##   Godot --headless --path . -s res://tests/run_tests.gd -- only=determinism
##
## Exit code 0 when every test passes, 1 otherwise. Results are also written
## to test_output/test_results.json for TESTING.md.

var _results: Array[Dictionary] = []
var _current: String = ""
var _failures: int = 0


func _initialize() -> void:
	# Deferred so the root viewport is inside the tree (nodes get _ready).
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var only: String = args.get("only", "")
	var tests: Array[String] = [
		"profile_curve", "rng_streams", "definitions_load", "definition_validation",
		"mesh_validity", "winding_and_normals", "materials_assigned",
		"determinism", "seed_variation", "variation_isolation", "wheel_alignment",
		"interior_consistency", "lod_reduction", "cache_roundtrip",
		"export_roundtrip", "scene_instantiation", "all_archetypes", "conditions",
		"edit_constraints", "aesthetics", "batch_coherence",
		"native_sections", "calm_panels", "window_pillars",
	]
	for t: String in tests:
		if only != "" and not only.split(",").has(t):
			continue
		_current = t
		var t0: int = Time.get_ticks_msec()
		var before: int = _failures
		call("test_" + t)
		var ok: bool = _failures == before
		_results.append({"test": t, "ok": ok, "ms": Time.get_ticks_msec() - t0})
		print("%s %s (%d ms)" % ["PASS" if ok else "FAIL", t, Time.get_ticks_msec() - t0])
	var abs_out: String = ProjectSettings.globalize_path("res://test_output")
	DirAccess.make_dir_recursive_absolute(abs_out)
	var f: FileAccess = FileAccess.open(abs_out.path_join("test_results.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"time": Time.get_datetime_string_from_system(), "results": _results, "failures": _failures}, "  "))
	f.close()
	var passed: int = 0
	for r: Dictionary in _results:
		if r["ok"]:
			passed += 1
	print("\n%d/%d tests passed" % [passed, _results.size()])
	quit(0 if _failures == 0 else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("  [%s] %s" % [_current, msg])


func _sedan() -> VehicleDefinition:
	return VGArchetypes.load_or_create("sedan")


func _build(def: VehicleDefinition, seed_value: int = 1) -> Dictionary:
	return VehicleBuilder.build_with_report(def, seed_value)


func _meshes(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c: Node in n.get_children():
		out.append_array(_meshes(c))
	return out


func _geometry_hash(n: Node) -> int:
	var parts: Array = []
	for mi: MeshInstance3D in _meshes(n):
		var m: Mesh = mi.mesh
		parts.append(str(mi.name))
		parts.append(str(mi.transform))
		for s: int in range(m.get_surface_count()):
			var arr: Array = m.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			parts.append(v.size())
			# Sample vertices (full hashing is slow for 100k verts).
			for k: int in range(0, v.size(), maxi(1, v.size() / 64)):
				parts.append("%.5f,%.5f,%.5f" % [v[k].x, v[k].y, v[k].z])
	return VGRng.stable_hash(parts)


# ------------------------------------------------------------------ tests

func test_profile_curve() -> void:
	var c: VGProfileCurve = VGProfileCurve.build(PackedVector2Array([Vector2(0, 0), Vector2(1, 1), Vector2(2, 1)]), PackedFloat32Array([0, 0.3, 0]))
	check(is_equal_approx(c.eval(0.0), 0.0), "start value")
	check(is_equal_approx(c.eval(2.0), 1.0), "end value")
	check(c.eval(1.0) < 1.0 and c.eval(1.0) > 0.8, "fillet rounds the corner below the knot (got %f)" % c.eval(1.0))
	check(absf(c.eval(0.5) - 0.5) < 0.01, "straight run stays straight")
	var prev: float = -1.0
	var monotone: bool = true
	for k: int in range(201):
		var y: float = c.eval(float(k) / 100.0)
		if y < prev - 1e-5:
			monotone = false
		prev = y
	check(monotone, "no overshoot on a monotone profile")


func test_rng_streams() -> void:
	var a: VGRng = VGRng.new(42)
	var b: VGRng = VGRng.new(42)
	var x1: float = a.stream("body").randf()
	a.stream("paint").randf() # consuming another stream must not affect "body"
	var x2: float = a.stream("body").randf()
	var y1: float = b.stream("body").randf()
	var y2: float = b.stream("body").randf()
	check(x1 == y1 and x2 == y2, "streams are independent and reproducible")
	check(VGRng.new(1).stream("body").randf() != VGRng.new(2).stream("body").randf(), "different seeds differ")
	check(VGRng.stable_hash(["a", 1]) == VGRng.stable_hash(["a", 1]), "stable hash")


func test_definitions_load() -> void:
	for id: String in VGArchetypes.ids():
		var path: String = VGArchetypes.DIR + id + ".tres"
		check(ResourceLoader.exists(path), "archetype resource exists: " + path)
		var d: VehicleDefinition = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as VehicleDefinition
		check(d != null, "loads as VehicleDefinition: " + path)
		if d != null:
			check(d.dimensions != null and d.body != null and d.wheels != null, "sub-resources present: " + id)
			check(String(d.archetype_id) == id, "archetype id matches file: " + id)


func test_definition_validation() -> void:
	for id: String in VGArchetypes.ids():
		var errs: PackedStringArray = VGArchetypes.create(id).validate()
		check(errs.is_empty(), "%s validates: %s" % [id, ", ".join(errs)])
	var bad: VehicleDefinition = _sedan()
	bad.dimensions.wheelbase = 4.6
	check(not bad.validate().is_empty(), "invalid overhang is reported")


func test_mesh_validity() -> void:
	var r: Dictionary = _build(_sedan())
	var root: Node3D = r["node"]
	var meshes: Array[MeshInstance3D] = _meshes(root)
	check(meshes.size() >= 7, "body, exterior, interior and four wheels exist (got %d)" % meshes.size())
	for mi: MeshInstance3D in meshes:
		var m: Mesh = mi.mesh
		check(m != null and m.get_surface_count() > 0, "%s has surfaces" % mi.name)
		for s: int in range(m.get_surface_count()):
			var arr: Array = m.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var sname: String = "%s/%s" % [mi.name, m.surface_get_name(s)]
			check(idx.size() % 3 == 0 and idx.size() > 0, sname + " index count multiple of 3")
			check(n.size() == v.size() and uv.size() == v.size(), sname + " normals/uvs per vertex")
			var bad_idx: int = 0
			for i: int in idx:
				if i < 0 or i >= v.size():
					bad_idx += 1
			check(bad_idx == 0, sname + " indices in range")
			var bad_n: int = 0
			var bad_v: int = 0
			for k: int in range(v.size()):
				if not (absf(n[k].length() - 1.0) < 0.02):
					bad_n += 1
				if not v[k].is_finite() or not uv[k].is_finite():
					bad_v += 1
			check(bad_n == 0, "%s unit normals (%d bad)" % [sname, bad_n])
			check(bad_v == 0, "%s finite positions/uvs (%d bad)" % [sname, bad_v])
		var aabb: AABB = m.get_aabb()
		check(aabb.size.length() < 20.0, "%s bounds sane" % mi.name)
	root.free()


func test_winding_and_normals() -> void:
	# Godot front faces are clockwise: geometric normal (b-a)x(c-a) must point
	# against the shading normal. Count the fraction of triangles that agree.
	for id: String in VGArchetypes.ids():
		_winding_for(VGArchetypes.create(id), id)


func _winding_for(def: VehicleDefinition, id: String) -> void:
	var r: Dictionary = _build(def)
	var root: Node3D = r["node"]
	for mi: MeshInstance3D in _meshes(root):
		var m: Mesh = mi.mesh
		for s: int in range(m.get_surface_count()):
			var sname: String = m.surface_get_name(s)
			if sname in ["glass", "glass_ws", "glass_dark"]:
				continue # double sided
			var arr: Array = m.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var good: int = 0
			var total: int = 0
			for t: int in range(0, idx.size(), 3):
				var a: Vector3 = v[idx[t]]
				var g: Vector3 = (v[idx[t + 1]] - a).cross(v[idx[t + 2]] - a)
				if g.length_squared() < 1e-14:
					continue
				var sn: Vector3 = n[idx[t]] + n[idx[t + 1]] + n[idx[t + 2]]
				total += 1
				if g.dot(sn) < 0.0:
					good += 1
			var frac: float = float(good) / float(maxi(total, 1))
			check(frac > 0.97, "%s %s/%s winding agrees with normals (%.1f%%)" % [id, mi.name, sname, frac * 100.0])
	root.free()


func test_materials_assigned() -> void:
	var r: Dictionary = _build(_sedan())
	var root: Node3D = r["node"]
	for mi: MeshInstance3D in _meshes(root):
		for s: int in range(mi.mesh.get_surface_count()):
			check(mi.mesh.surface_get_material(s) != null, "%s/%s has a material" % [mi.name, mi.mesh.surface_get_name(s)])
	root.free()


func test_determinism() -> void:
	var a: Dictionary = _build(_sedan(), 7)
	var b: Dictionary = _build(_sedan(), 7)
	check(_geometry_hash(a["node"]) == _geometry_hash(b["node"]), "same seed -> identical geometry")
	check((a["node"] as Node).get_meta("fingerprint") == (b["node"] as Node).get_meta("fingerprint"), "same seed -> same resolved fingerprint")
	(a["node"] as Node).free()
	(b["node"] as Node).free()


func test_seed_variation() -> void:
	var hashes: Dictionary = {}
	for s: int in range(1, 6):
		var r: Dictionary = _build(_sedan(), s)
		hashes[_geometry_hash(r["node"])] = true
		(r["node"] as Node).free()
	check(hashes.size() >= 4, "different seeds produce different vehicles (%d unique of 5)" % hashes.size())


func test_variation_isolation() -> void:
	# Adding an unrelated rule must not change the outcome of existing rules.
	var d1: VehicleDefinition = _sedan()
	var d2: VehicleDefinition = _sedan()
	var extra: VGVariationRule = VGVariationRule.new()
	extra.target = "appearance:trim_color"
	extra.mode = VGVariationRule.Mode.COLOR_JITTER
	extra.max_value = 0.5
	extra.stream = "unrelated"
	d2.variation_rules.insert(0, extra)
	var r1: VehicleDefinition = VGVariation.resolve(d1, VGRng.new(11))
	var r2: VehicleDefinition = VGVariation.resolve(d2, VGRng.new(11))
	check(is_equal_approx(r1.dimensions.length, r2.dimensions.length), "length unchanged by unrelated rule")
	check(r1.appearance.paint_color == r2.appearance.paint_color, "paint unchanged by unrelated rule")
	check(r1.wheels.rim_design == r2.wheels.rim_design, "rim unchanged by unrelated rule")


func test_wheel_alignment() -> void:
	for id: String in VGArchetypes.ids():
		var d: VehicleDefinition = VGArchetypes.create(id)
		d.generation.variation_intensity = 0.0
		var r: Dictionary = _build(d)
		var ctx: VGBuildContext = r["context"]
		var shape: VGBodyShape = ctx.shape
		var tr: float = d.wheels.tire_radius()
		for k: int in range(ctx.wheel_positions.size()):
			var wp: Vector3 = ctx.wheel_positions[k]
			check(absf(wp.y - tr) < 0.001, "%s wheel %d touches the ground" % [id, k])
			var arch: Dictionary = shape.arches[0 if k < 2 else 1]
			var s_w: float = wp.z + shape.L * 0.5
			check(absf(s_w - float(arch["s"])) < 0.001, "%s wheel %d centered in its arch" % [id, k])
			check(float(arch["r"]) > tr + 0.01, "%s arch clears the tire" % id)
			var outer: float = absf(wp.x) + d.wheels.tire_width() * 0.5
			# Rear duals of a chassis cab sit under the cargo box, which is wider than the cab.
			var limit: float = d.dimensions.width * 0.5 if shape.is_chassis_cab and k >= 2 else shape.half_w + 0.03
			check(outer <= limit, "%s wheel %d within the body width (%.3f vs %.3f)" % [id, k, outer, limit])
			var well: float = VGBodyGenerator.new(shape, ctx.def).well_inner_y()
			check(absf(wp.x) - d.wheels.tire_width() * 0.5 > well, "%s wheel %d clears the inner well" % [id, k])
		(r["node"] as Node).free()


func test_interior_consistency() -> void:
	for id: String in VGArchetypes.ids():
		var d: VehicleDefinition = VGArchetypes.create(id)
		if not d.generation.interior:
			continue
		d.generation.variation_intensity = 0.0
		var r: Dictionary = _build(d)
		var ctx: VGBuildContext = r["context"]
		var ig: VGInteriorGenerator = VGInteriorGenerator.new(ctx)
		var hz: float = ig.h_point_z
		# Seats fit inside the cabin trim.
		var seat_outer: float = absf(ctx.driver_x) + 0.25
		check(seat_outer < ig.inner_half_width(ctx.front_seat_s, hz + 0.1), "%s front seats fit the cabin width" % id)
		# Head clearance under the roof.
		var head_z: float = hz + 0.62 + 0.1
		check(head_z < ctx.shape.top_z(ctx.front_seat_s) - 0.03, "%s front head clearance" % id)
		# Dashboard sits behind the windshield base and ahead of the seats.
		check(ig.s_dash_face > ctx.shape.s_cowl, "%s dash behind cowl" % id)
		check(ig.s_dash_face < ctx.front_seat_s - 0.4, "%s dash ahead of seats" % id)
		check(ctx.floor_y > d.dimensions.ground_clearance, "%s floor above ground clearance" % id)
		if d.interior.seat_rows >= 2:
			check(ctx.rear_seat_s > ctx.front_seat_s + (0.5 if d.door_count >= 4 else 0.38), "%s rear seat behind front seat" % id)
			check(ctx.rear_seat_s < ctx.cabin_rear_s, "%s rear seat inside cabin" % id)
		# Containment: no interior vertex may rise through the roof skin.
		var interior: MeshInstance3D = (r["node"] as Node).get_node_or_null("Interior") as MeshInstance3D
		if interior != null:
			var poking: int = 0
			var worst: float = 0.0
			var L: float = ctx.shape.L
			for si: int in range(interior.mesh.get_surface_count()):
				var verts: PackedVector3Array = interior.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
				for k: int in range(0, verts.size(), 3):
					var v: Vector3 = verts[k]
					var s: float = v.z + L * 0.5
					if s < 0.02 or s > L - 0.02:
						continue
					var roof: float = (ctx.shape.top_point(s, v.x)["pos"] as Vector3).y
					# 8 mm tolerance: the headliner reveal at the glass edges sits behind the frame.
					if v.y > roof + 0.008:
						poking += 1
						worst = maxf(worst, v.y - roof)
			check(poking == 0, "%s interior stays under the roof skin (%d verts poke through, worst %.3f m)" % [id, poking, worst])
		(r["node"] as Node).free()


func test_lod_reduction() -> void:
	var tris: Array[int] = []
	for lod: int in range(3):
		var d: VehicleDefinition = _sedan()
		d.generation.lod = lod
		var r: Dictionary = _build(d)
		tris.append(int(r["report"]["total_tris"]))
		(r["node"] as Node).free()
	check(tris[1] < tris[0] and tris[2] < tris[1], "LOD triangle counts decrease: %s" % str(tris))
	check(tris[2] < tris[0] * 0.5, "LOD2 is under half of LOD0")


func test_cache_roundtrip() -> void:
	VGCache.clear_disk()
	var d: VehicleDefinition = _sedan()
	var k1: String = VGCache.key_for(d, 3)
	var k2: String = VGCache.key_for(d, 3)
	var k3: String = VGCache.key_for(d, 4)
	check(k1 == k2, "cache key stable")
	check(k1 != k3, "seed changes cache key")
	var d2: VehicleDefinition = _sedan()
	d2.dimensions.length += 0.05
	check(VGCache.key_for(d2, 3) != k1, "definition change invalidates key")
	var d3: VehicleDefinition = _sedan()
	d3.generation.lod = 1
	check(VGCache.key_for(d3, 3) != k1, "LOD change invalidates key")
	var a: Node3D = VGCache.build_cached(d, 3)
	check(VGCache.has(k1), "first build writes the cache")
	var b: Node3D = VGCache.build_cached(d, 3)
	check(b.get_meta("from_cache", false), "second build is served from cache")
	check(_geometry_hash(a) == _geometry_hash(b), "cached geometry identical")
	a.free()
	b.free()


func test_export_roundtrip() -> void:
	var r: Dictionary = _build(_sedan(), 5)
	var root: Node3D = r["node"]
	var path: String = "res://test_output/export_test/sedan_s5.scn"
	var res: Dictionary = VGExporter.export_scene(root, path)
	check(res.get("ok", false), "export succeeded: %s" % str(res))
	var ps: PackedScene = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	check(ps != null, "exported scene loads")
	if ps != null:
		var inst: Node = ps.instantiate()
		check(_meshes(inst).size() == _meshes(root).size(), "exported scene has all mesh instances")
		check(_geometry_hash(inst) == _geometry_hash(root), "exported geometry identical")
		# Runtime independence: no generator scripts referenced by the asset.
		var deps: PackedStringArray = ResourceLoader.get_dependencies(path)
		var bad: int = 0
		for dep: String in deps:
			if dep.contains("vehicle_gen/") and dep.ends_with(".gd"):
				bad += 1
		check(bad == 0, "exported asset has no generator script dependencies (%s)" % str(deps))
		inst.free()
	root.free()


func test_scene_instantiation() -> void:
	var ps: PackedScene = load("res://scenes/preview/vehicle_preview.tscn") as PackedScene
	check(ps != null, "preview scene loads")
	var node: VGVehicleNode = VGVehicleNode.new()
	root.add_child(node)
	check(node.vehicle() != null, "VGVehicleNode builds on ready")
	node.random_seed = 9
	node.rebuild()
	check(node.vehicle() != null and node.vehicle().get_meta("seed") == 9, "VGVehicleNode rebuilds with new seed")
	node.free()


func test_all_archetypes() -> void:
	for id: String in VGArchetypes.ids():
		for s: int in [1, 2, 3]:
			var r: Dictionary = _build(VGArchetypes.create(id), s)
			var rep: Dictionary = r["report"]
			check(int(rep["total_tris"]) > 20000, "%s seed %d produced substantial geometry (%d tris)" % [id, s, rep["total_tris"]])
			check(float(rep["build_ms"]) < 5000.0, "%s seed %d builds in under 5 s (%.0f ms)" % [id, s, rep["build_ms"]])
			(r["node"] as Node).free()


func test_conditions() -> void:
	var a: VGAppearance = VGAppearance.new()
	var vals: Array[float] = []
	for c: int in range(4):
		a.condition = c
		vals.append(float(VGMaterialLibrary.condition_values(a)["dirt"]))
	check(vals[0] < vals[1] and vals[1] < vals[2] and vals[2] <= vals[3], "dirt increases with condition: %s" % str(vals))
	var d: VehicleDefinition = _sedan()
	d.appearance.condition = VGAppearance.Condition.ABANDONED
	var r: Dictionary = _build(d)
	var ctx: VGBuildContext = r["context"]
	var paint: ShaderMaterial = ctx.materials["paint"]
	var upholstery: ShaderMaterial = ctx.materials["upholstery"]
	check(float(paint.get_shader_parameter("dirt")) > 0.5, "exterior paint dirty when abandoned")
	check(float(upholstery.get_shader_parameter("dirt")) > 0.5, "interior grimy when abandoned (consistent condition)")
	(r["node"] as Node).free()
	# Damage plan: none when new, deterministic per seed, and abandoned cars
	# across seeds show a range of physical damage.
	var damaged: int = 0
	for s: int in range(1, 11):
		var dn: VehicleDefinition = _sedan()
		var plan_new: VGDamagePlan = VGDamagePlan.create(dn, VGRng.new(s))
		check(not plan_new.is_damaged(), "seed %d: no damage when NEW" % s)
		dn.appearance.condition = VGAppearance.Condition.ABANDONED
		var p1: Dictionary = VGDamagePlan.create(dn, VGRng.new(s)).describe()
		var p2: Dictionary = VGDamagePlan.create(dn, VGRng.new(s)).describe()
		check(str(p1) == str(p2), "seed %d: damage plan deterministic" % s)
		if VGDamagePlan.create(dn, VGRng.new(s)).is_damaged():
			damaged += 1
	check(damaged >= 9, "abandoned vehicles are physically damaged (%d/10)" % damaged)
	# Condition must not change identity: the painted body skin is identical.
	var d_new: VehicleDefinition = _sedan()
	var d_old: VehicleDefinition = _sedan()
	d_old.appearance.condition = VGAppearance.Condition.ABANDONED
	var rn: Dictionary = _build(d_new, 5)
	var ro: Dictionary = _build(d_old, 5)
	var bn: Mesh = ((rn["node"] as Node).get_node("Body") as MeshInstance3D).mesh
	var bo: Mesh = ((ro["node"] as Node).get_node("Body") as MeshInstance3D).mesh
	var pn: PackedVector3Array = bn.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var po: PackedVector3Array = bo.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	check(bn.surface_get_name(0) == "paint" and pn == po, "condition leaves the body shape unchanged")
	(rn["node"] as Node).free()
	(ro["node"] as Node).free()


## Preview-app edits: every slider driven to both ends of its range (and far
## beyond, as a typed value) keeps the definition valid, and dependents follow.
## The C++ section kernel (VGNative, native/) must give exactly the GDScript
## rows, so builds are the same with or without the extension. Skipped when
## the extension is not built.
func test_native_sections() -> void:
	if not ClassDB.class_exists(&"VGNative"):
		print("    (VGNative not built: skipped)")
		return
	var was: bool = VGBodyShape.NATIVE
	for id: String in VGArchetypes.ids():
		var d: VehicleDefinition = VGArchetypes.load_or_create(id).duplicate(true) as VehicleDefinition
		d.ensure_complete()
		var rng: VGRng = VGRng.new(7, id)
		var sh: VGBodyShape = VGBuildContext.new(VGVariation.resolve(d, rng), rng).shape
		for i: int in range(60):
			var s: float = sh.L * (float(i) + 0.41) / 60.0
			VGBodyShape.NATIVE = true
			var a: PackedVector2Array = sh._compute_section(s)
			VGBodyShape.NATIVE = false
			var b: PackedVector2Array = sh._compute_section(s)
			check(a == b, "%s: native section at s=%.3f differs from GDScript" % [id, s])
	VGBodyShape.NATIVE = was


## Fairness gate: the crowned body side may not ripple (bulge to hollow and back)
## in any vertical or level lengthwise cut, on any class.
func test_calm_panels() -> void:
	var probe: GDScript = load("res://tools/realism_probe.gd")
	for id: String in VGArchetypes.ids():
		for s: int in [1, 2]:
			var d: VehicleDefinition = VGShowcaseQC.resolve(probe._candidate(id, s, {"crowned": "1"}))
			var m: Dictionary = probe._ripples(VGBodyShape.new(d.dimensions, d.body, d.wheels, 0.5, d.surface))
			check(float(m["ripples_vertical"]) <= 0.05, "%s:%d body side ripples in height (%.2f per cut)" % [id, s, m["ripples_vertical"]])
			check(float(m["ripples_lengthwise"]) <= 1.0, "%s:%d body side ripples lengthwise (%.2f per cut)" % [id, s, m["ripples_lengthwise"]])


## No lone triangle of body paint beside a window: a painted pillar keeps its
## width from the belt to the roof, on every class and seed tried.
func test_window_pillars() -> void:
	var probe: GDScript = load("res://tools/realism_probe.gd")
	var pillars: GDScript = load("res://tools/pillar_probe.gd")
	for id: String in VGArchetypes.ids():
		for s: int in range(1, 13):
			var m: Dictionary = pillars.measure(VGShowcaseQC.resolve(probe._candidate(id, s, {})))
			check(not pillars.sliver(m["front"]), "%s:%d front pillar paint runs out: %s mm" % [id, s, m["front"]])
			check(not pillars.sliver(m["rear"]), "%s:%d rear pillar paint runs out: %s mm" % [id, s, m["rear"]])


func test_edit_constraints() -> void:
	var app_script: GDScript = load("res://vehicle_gen/preview/vg_preview_app.gd")
	for id: String in VGArchetypes.ids():
		for spec: Array in app_script.SLIDERS:
			var key: String = spec[0]
			var base: VehicleDefinition = VGArchetypes.load_or_create(id)
			var rg: Vector2 = app_script.slider_range(spec, base)
			for target: float in [rg.x, rg.y, rg.x - (rg.y - rg.x) * 3.0, rg.y + (rg.y - rg.x) * 3.0]:
				var d: VehicleDefinition = base.duplicate(true) as VehicleDefinition
				VGConstraints.apply(d, key, target)
				var errs: PackedStringArray = d.validate()
				check(errs.is_empty(), "%s %s -> %.3f leaves an invalid definition: %s" % [id, key, target, ", ".join(errs)])
	var s: VehicleDefinition = _sedan().duplicate(true) as VehicleDefinition
	var wb: float = s.dimensions.wheelbase
	VGConstraints.apply(s, "dimensions.length", s.dimensions.length - 1.0)
	check(s.dimensions.wheelbase < wb, "shortening the car shortens the wheelbase")
	var w0: float = s.dimensions.track_front
	VGConstraints.apply(s, "dimensions.width", s.dimensions.width * 1.1)
	check(s.dimensions.track_front > w0, "widening the car widens the track")


## Every archetype, resolved over a batch of seeds (design layer + seed
## variation), keeps believable proportions for its class (VGAesthetics).
func test_aesthetics() -> void:
	var bad: int = 0
	for id: String in VGArchetypes.ids():
		var src: VehicleDefinition = VGArchetypes.create(id)
		for s: int in range(1, 21):
			var res: Dictionary = VGAesthetics.evaluate(VGVariation.resolve(src, VGRng.new(s)))
			for msg: String in res["issues"]:
				if bad < 12:
					printerr("    seed %d: %s" % [s, msg])
				bad += 1
	check(bad == 0, "%d aesthetic range violations over 13 archetypes x 20 seeds" % bad)
	# The validator has teeth: a cartoon greenhouse and toy wheels are flagged.
	var broken: VehicleDefinition = VGArchetypes.create("sedan")
	broken.body.beltline_height = 0.45
	broken.wheels.rim_diameter_in = 12; broken.wheels.aspect_ratio = 45
	var issues: PackedStringArray = VGAesthetics.evaluate(broken)["issues"]
	check(issues.size() >= 2, "broken proportions are flagged (%s)" % ", ".join(issues))


## Large-batch coherence (overhaul Phase 6): a batch of seeds per archetype
## stays recognisably that archetype (overall size within a band around the
## authored package) while still producing distinct vehicles.
func test_batch_coherence() -> void:
	for id: String in VGArchetypes.ids():
		var src: VehicleDefinition = VGArchetypes.create(id)
		src.ensure_complete()
		var prints: Dictionary = {}
		for s: int in range(1, 31):
			var d: VehicleDefinition = VGVariation.resolve(src, VGRng.new(s))
			prints[d.fingerprint()] = true
			for k: String in ["length", "width", "height", "wheelbase"]:
				var a: float = float(src.dimensions.get(k))
				var b: float = float(d.dimensions.get(k))
				check(absf(b / a - 1.0) < 0.12, "%s seed %d %s %.2f within 12%% of %.2f" % [id, s, k, b, a])
		check(prints.size() >= 25, "%s: 30 seeds give %d distinct vehicles" % [id, prints.size()])
