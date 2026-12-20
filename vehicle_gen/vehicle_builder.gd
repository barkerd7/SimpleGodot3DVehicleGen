class_name VehicleBuilder
extends RefCounted
## Entry point of the generation framework.
##
##   var vehicle: Node3D = VehicleBuilder.build(definition)
##
## Pipeline: resolve variation -> build context (shape, layout, materials) ->
## component generators write into VGMeshBuilders -> assemble a lightweight
## node tree (one MeshInstance3D per assembly, shared wheel mesh instanced 4x).
## The returned scene has no dependency on the generator at runtime.

const GENERATOR_VERSION: int = VGRng.GENERATOR_VERSION


static func build(definition: VehicleDefinition, seed_override: int = -1) -> Node3D:
	var result: Dictionary = build_with_report(definition, seed_override)
	return result["node"]


static func build_with_report(definition: VehicleDefinition, seed_override: int = -1) -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	definition.ensure_complete()
	var seed_value: int = definition.generation.random_seed if seed_override < 0 else seed_override
	var rng: VGRng = VGRng.new(seed_value, String(definition.archetype_id))
	var resolved: VehicleDefinition = VGVariation.resolve(definition, rng)
	var ctx: VGBuildContext = VGBuildContext.new(resolved, rng)
	var stages: Dictionary = {}
	var t_stage: int = Time.get_ticks_usec()
	stages["setup"] = float(t_stage - t0) / 1000.0

	var root: Node3D = Node3D.new()
	root.name = "Vehicle_%s_%d" % [String(resolved.archetype_id), seed_value]
	root.set_meta("archetype", resolved.archetype_id)
	root.set_meta("seed", seed_value)
	root.set_meta("generator_version", GENERATOR_VERSION)
	root.set_meta("fingerprint", resolved.fingerprint())
	root.set_meta("damage", ctx.damage.describe())

	var report: Dictionary = {"seed": seed_value, "parts": {}}

	# Body shell
	var body_mb: VGMeshBuilder = VGMeshBuilder.new()
	var body_gen: VGBodyGenerator = VGBodyGenerator.new(ctx.shape, resolved, ctx.damage)
	body_gen.build(body_mb)
	var sweep: VGSweep = VGSweep.new(ctx.shape) if ctx.shape.crowned != null else null
	var ext_gen: VGExteriorGenerator = VGExteriorGenerator.new(ctx)
	VGFasciaGenerator.new(ext_gen, ctx.fascia).cut_body(body_mb, body_gen.gaps)
	if sweep != null:
		sweep.apply(body_mb)
	# Double sided: the open wheel wells would otherwise leak sunlight into the shadow.
	_add_mesh(root, "Body", body_mb, ctx, report).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	t_stage = _lap(stages, "body", t_stage)

	# Exterior components
	var ext_mb: VGMeshBuilder = VGMeshBuilder.new()
	ext_gen.build(ext_mb)
	ext_gen.release()
	VGBedGenerator.new(ctx).build(ext_mb)
	if sweep != null:
		sweep.apply(ext_mb)
	_add_mesh(root, "Exterior", ext_mb, ctx, report)
	t_stage = _lap(stages, "exterior", t_stage)

	# Wheels: one shared mesh, instanced at each corner (mirrored on the left);
	# damaged corners (missing hubcap, flat tire) get their own cached variant.
	var wheel_mesh: ArrayMesh = VGWheelGenerator.new(ctx).build_mesh()
	var wheels: Node3D = Node3D.new()
	wheels.name = "Wheels"
	root.add_child(wheels)
	var names: Array[String] = ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]
	for k: int in range(4):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = names[k]
		var dmg_cap: bool = ctx.damage.missing_hubcaps.has(k)
		var dmg_flat: bool = ctx.damage.flat_tire == k
		mi.mesh = wheel_mesh if not (dmg_cap or dmg_flat) else VGWheelGenerator.new(ctx).build_mesh(dmg_cap, dmg_flat)
		var pos: Vector3 = ctx.wheel_positions[k]
		if dmg_flat:
			pos.y -= VGWheelGenerator.FLAT_DROP
		# Wheel mesh is authored for the right side (outer face toward +X).
		var basis: Basis = Basis.IDENTITY if pos.x > 0.0 else Basis(Vector3.UP, PI)
		mi.transform = Transform3D(basis, pos)
		wheels.add_child(mi)
	# Inner wheels of dual rear axles share the same mesh.
	for k2: int in range(ctx.inner_wheel_positions.size()):
		var mi2: MeshInstance3D = MeshInstance3D.new()
		mi2.name = ["WheelRLInner", "WheelRRInner"][k2]
		mi2.mesh = wheel_mesh
		var p2: Vector3 = ctx.inner_wheel_positions[k2]
		mi2.transform = Transform3D(Basis.IDENTITY if p2.x > 0.0 else Basis(Vector3.UP, PI), p2)
		wheels.add_child(mi2)
	report["parts"]["Wheel(x4)"] = {"tris": _mesh_tris(wheel_mesh)}
	t_stage = _lap(stages, "wheels", t_stage)

	# Interior
	if resolved.generation.interior:
		var int_mb: VGMeshBuilder = VGMeshBuilder.new()
		var int_gen: VGInteriorGenerator = VGInteriorGenerator.new(ctx)
		int_gen.build(int_mb)
		int_gen.release()
		if sweep != null:
			sweep.apply(int_mb)
		_add_mesh(root, "Interior", int_mb, ctx, report)
		t_stage = _lap(stages, "interior", t_stage)

	_set_owner_recursive(root, root)
	report["build_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	report["stages_ms"] = stages
	var total: int = 0
	for k: String in (report["parts"] as Dictionary).keys():
		var tris: int = report["parts"][k]["tris"]
		total += tris * (4 if k == "Wheel(x4)" else 1)
	report["total_tris"] = total
	root.set_meta("report", report)
	return {"node": root, "report": report, "context": ctx}


## Builds LOD0..LOD2 of the same vehicle (same seed, so identical identity)
## under one root, switched by GeometryInstance3D visibility ranges.
## ranges: end distance (m) of LOD0 and LOD1; LOD2 is visible to max_dist.
static func build_lod_group(definition: VehicleDefinition, seed_value: int = -1, ranges: Vector2 = Vector2(22.0, 55.0), max_dist: float = 250.0) -> Node3D:
	var group: Node3D = Node3D.new()
	var begins: Array[float] = [0.0, ranges.x, ranges.y]
	var ends: Array[float] = [ranges.x, ranges.y, max_dist]
	for lod: int in range(3):
		var d: VehicleDefinition = definition.duplicate(true) as VehicleDefinition
		d.ensure_complete()
		d.generation.lod = lod
		var v: Node3D = build(d, seed_value)
		v.name = "LOD%d" % lod
		if lod == 0:
			group.name = String(v.name).replace("LOD0", "") + "Vehicle_LOD"
			group.set_meta("seed", v.get_meta("seed"))
			group.set_meta("archetype", v.get_meta("archetype"))
		for mi: Node in v.find_children("*", "GeometryInstance3D", true, false):
			var gi: GeometryInstance3D = mi as GeometryInstance3D
			gi.visibility_range_begin = begins[lod]
			gi.visibility_range_end = ends[lod]
			gi.visibility_range_begin_margin = 2.0 if lod > 0 else 0.0
			gi.visibility_range_end_margin = 2.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		group.add_child(v)
	_set_owner_recursive(group, group)
	return group


static func _add_mesh(root: Node3D, node_name: String, mb: VGMeshBuilder, ctx: VGBuildContext, report: Dictionary) -> MeshInstance3D:
	var mesh: ArrayMesh = mb.commit(ctx.materials)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	root.add_child(mi)
	report["parts"][node_name] = {"tris": mb.triangle_count(), "verts": mb.vertex_count(), "surfaces": mesh.get_surface_count()}
	_warn_missing_materials(mb, ctx)
	return mi


static func _warn_missing_materials(mb: VGMeshBuilder, ctx: VGBuildContext) -> void:
	for s: String in mb.slots():
		if not ctx.materials.has(s):
			push_warning("VehicleBuilder: no material for slot '%s'" % s)


static func _mesh_tris(m: ArrayMesh) -> int:
	if m.has_meta("tris"):
		return int(m.get_meta("tris"))
	var t: int = 0
	for s: int in range(m.get_surface_count()):
		var arr: Array = m.surface_get_arrays(s)
		t += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return t


static func _set_owner_recursive(n: Node, owner_node: Node) -> void:
	for c: Node in n.get_children():
		c.owner = owner_node
		_set_owner_recursive(c, owner_node)


static func _lap(stages: Dictionary, name: String, since: int) -> int:
	var now: int = Time.get_ticks_usec()
	stages[name] = float(now - since) / 1000.0
	return now
