extends SceneTree
## Generation bot (spec 17.3): a headless stress / fuzz run over the
## generator. For every archetype it builds many seeds across conditions and
## LODs, plus randomly perturbed definitions (every exported float of the
## dimensions and body profile nudged within its declared range), and checks
## each result for:
##   * build completes with geometry in every part (body, exterior, wheels, interior)
##   * no NaN / infinite vertices, all surfaces have materials
##   * the vehicle stays inside its declared envelope (length / width / height)
##   * wheels touch the ground (tire bottom within 1 cm of y = 0, or a flat tire)
##   * determinism: rebuilding the same seed gives an identical fingerprint and triangle count
##
##   Godot --headless --path . -s res://tools/vehicle_generation_bot.gd -- [seeds=12] [fuzz=6] [archetypes=all]
##
## Output: test_output/bot/generation_bot.json, exit 1 on any failure.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var seeds: int = int(args.get("seeds", "12"))
	var fuzz: int = int(args.get("fuzz", "6"))
	var archetypes: PackedStringArray = VGArchetypes.ids() if args.get("archetypes", "all") == "all" else String(args["archetypes"]).split(",")
	var failures: Array = []
	var builds: int = 0
	var t0: int = Time.get_ticks_msec()
	for arch: String in archetypes:
		for s: int in range(1, seeds + 1):
			var def: VehicleDefinition = VGArchetypes.load_or_create(arch)
			def.appearance.condition = s % 4
			def.generation.lod = (s / 4) % 3
			builds += 1
			_check(def, s, "%s seed %d cond %d lod %d" % [arch, s, s % 4, def.generation.lod], failures, s <= 2)
		# Parameter fuzz: random but valid definitions.
		var fr: RandomNumberGenerator = RandomNumberGenerator.new()
		fr.seed = VGRng.stable_hash(["bot", arch])
		for k: int in range(fuzz):
			var def2: VehicleDefinition = VGArchetypes.create(arch)
			_perturb(def2.dimensions, fr, 0.08)
			_perturb(def2.body, fr, 0.05)
			if not def2.validate().is_empty():
				continue # invalid combination: the validator rejects it, which is correct
			builds += 1
			_check(def2, 100 + k, "%s fuzz %d" % [arch, k], failures, false)
		print("[bot] %s done (%d failures so far)" % [arch, failures.size()])
	var out: String = VGShotRenderer.out_dir("res://test_output/bot")
	var f: FileAccess = FileAccess.open(out.path_join("generation_bot.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"time": Time.get_datetime_string_from_system(), "builds": builds, "seconds": (Time.get_ticks_msec() - t0) / 1000.0, "failures": failures}, "  "))
	f.close()
	print("[bot] %d builds in %.1f s, %d failures" % [builds, (Time.get_ticks_msec() - t0) / 1000.0, failures.size()])
	for fl: String in failures:
		printerr("  ", fl)
	quit(0 if failures.is_empty() else 1)


func _check(def: VehicleDefinition, s: int, label: String, failures: Array, check_determinism: bool) -> void:
	var r: Dictionary = VehicleBuilder.build_with_report(def, s)
	var node: Node3D = r["node"]
	var ctx: VGBuildContext = r["context"]
	var dims: VGDimensions = ctx.def.dimensions
	for part: String in ["Body", "Exterior", "Interior"]:
		if part == "Interior" and not ctx.def.generation.interior:
			continue
		var mi: MeshInstance3D = node.get_node_or_null(part) as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			failures.append("%s: part %s empty" % [label, part])
	var aabb: AABB = AABB()
	var first: bool = true
	for mi2: Node in node.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi2
		for si: int in range(m.mesh.get_surface_count()):
			if m.mesh.surface_get_material(si) == null:
				failures.append("%s: %s surface %s has no material" % [label, m.name, m.mesh.surface_get_name(si)])
			var verts: PackedVector3Array = m.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				if not v.is_finite():
					failures.append("%s: non-finite vertex in %s" % [label, m.name])
					break
		var wb: AABB = m.transform * m.mesh.get_aabb()
		aabb = wb if first else aabb.merge(wb)
		first = false
	var tol: float = 0.12 # mirrors, bumpers and the cargo box may exceed the nominal envelope slightly
	if aabb.size.z > dims.length + tol:
		failures.append("%s: length %.2f exceeds %.2f" % [label, aabb.size.z, dims.length])
	if aabb.size.x > dims.width + 0.45: # mirrors stick out
		failures.append("%s: width %.2f exceeds %.2f" % [label, aabb.size.x, dims.width])
	if aabb.end.y > dims.height + tol:
		failures.append("%s: height %.2f exceeds %.2f" % [label, aabb.end.y, dims.height])
	for k: int in range(4):
		var w: MeshInstance3D = node.get_node("Wheels").get_child(k) as MeshInstance3D
		var bottom: float = w.position.y - ctx.def.wheels.tire_radius()
		var flat: bool = ctx.damage.flat_tire == k
		if not flat and absf(bottom) > 0.01:
			failures.append("%s: wheel %d floats/sinks (%.3f m)" % [label, k, bottom])
	if check_determinism:
		var r2: Dictionary = VehicleBuilder.build_with_report(def, s)
		if r2["node"].get_meta("fingerprint") != node.get_meta("fingerprint") or r2["report"]["total_tris"] != r["report"]["total_tris"]:
			failures.append("%s: rebuild is not deterministic" % label)
		(r2["node"] as Node).free()
	node.free()


func _perturb(res: Resource, r: RandomNumberGenerator, amount: float) -> void:
	for p: Dictionary in res.get_property_list():
		if p["type"] != TYPE_FLOAT or (int(p["usage"]) & PROPERTY_USAGE_EDITOR) == 0:
			continue
		if p["hint"] != PROPERTY_HINT_RANGE:
			continue
		var parts: PackedStringArray = String(p["hint_string"]).split(",")
		var lo: float = float(parts[0])
		var hi: float = float(parts[1])
		var v: float = res.get(p["name"])
		res.set(p["name"], clampf(v + r.randf_range(-1.0, 1.0) * amount * (hi - lo), lo, hi))
