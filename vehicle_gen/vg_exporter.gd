class_name VGExporter
extends RefCounted
## Packages generated vehicles as standalone assets (spec 13).
##
## export_scene: a PackedScene (.scn/.tscn) whose meshes and materials are
##   embedded; its only external dependencies are the runtime shaders in
##   res://vehicle_runtime/shaders/. No generator code is referenced.
## export_package: scene + separate mesh resources (.res, shared wheel mesh
##   saved once) + the resolved definition (.tres) for regeneration + a
##   JSON manifest (seed, generator version, fingerprint, triangle counts).
## export_gltf: glTF 2.0 binary for use outside Godot.

static func _prepare(root: Node3D) -> Node3D:
	# Owners must be set for packing; strip editor-only metadata that would
	# pull generator objects into the asset.
	var copy: Node3D = root.duplicate() as Node3D
	_own(copy, copy)
	for k: StringName in copy.get_meta_list():
		if k == &"report":
			copy.remove_meta(k)
	return copy


static func _own(n: Node, owner_node: Node) -> void:
	for c: Node in n.get_children():
		c.owner = owner_node
		_own(c, owner_node)


static func export_scene(root: Node3D, path: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var copy: Node3D = _prepare(root)
	var ps: PackedScene = PackedScene.new()
	var err: int = ps.pack(copy)
	copy.free()
	if err != OK:
		return {"ok": false, "error": "pack failed %d" % err}
	err = ResourceSaver.save(ps, path, ResourceSaver.FLAG_COMPRESS)
	return {"ok": err == OK, "path": path, "error": err}


static func export_package(root: Node3D, definition: VehicleDefinition, dir: String) -> Dictionary:
	var abs_dir: String = ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(abs_dir.path_join("meshes"))
	var copy: Node3D = _prepare(root)
	var saved: Dictionary = {} # mesh instance id -> path (shared wheel mesh saved once)
	var mesh_files: PackedStringArray = PackedStringArray()
	for mi: MeshInstance3D in _mesh_instances(copy):
		var m: Mesh = mi.mesh
		var mid: int = m.get_instance_id()
		if not saved.has(mid):
			var mp: String = dir.path_join("meshes/%s.res" % String(mi.name).to_snake_case())
			var e: int = ResourceSaver.save(m, mp, ResourceSaver.FLAG_COMPRESS)
			if e != OK:
				copy.free()
				return {"ok": false, "error": "mesh save failed %s" % mp}
			saved[mid] = mp
			mesh_files.append(mp)
		mi.mesh = ResourceLoader.load(saved[mid], "", ResourceLoader.CACHE_MODE_REUSE) as Mesh
	var ps: PackedScene = PackedScene.new()
	var err: int = ps.pack(copy)
	var scene_path: String = dir.path_join("%s.tscn" % String(root.name).to_snake_case())
	if err == OK:
		err = ResourceSaver.save(ps, scene_path)
	var def_path: String = dir.path_join("definition.tres")
	if definition != null:
		ResourceSaver.save(definition.duplicate(true), def_path)
	var report: Dictionary = root.get_meta("report", {})
	var manifest: Dictionary = {
		"scene": scene_path,
		"meshes": mesh_files,
		"definition": def_path,
		"archetype": str(root.get_meta("archetype", "")),
		"seed": root.get_meta("seed", 0),
		"generator_version": root.get_meta("generator_version", 0),
		"fingerprint": root.get_meta("fingerprint", ""),
		"total_tris": report.get("total_tris", 0),
		"exported": Time.get_datetime_string_from_system(),
	}
	var f: FileAccess = FileAccess.open(abs_dir.path_join("manifest.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(manifest, "  "))
	f.close()
	copy.free()
	return {"ok": err == OK, "scene": scene_path, "manifest": manifest}


static func export_gltf(root: Node3D, path: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var doc: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	var copy: Node3D = _prepare(root)
	_to_standard_materials(copy)
	var err: int = doc.append_from_scene(copy, state)
	if err == OK:
		err = doc.write_to_filesystem(state, ProjectSettings.globalize_path(path))
	copy.free()
	return {"ok": err == OK, "path": path, "error": err}


static func _mesh_instances(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c: Node in n.get_children():
		out.append_array(_mesh_instances(c))
	return out


## glTF only carries metallic-roughness PBR, so the custom runtime shaders are
## baked to equivalent StandardMaterial3D values (base colour, roughness,
## metalness, transparency, emission). Procedural wear patterns (dirt, rust,
## scratches) are not baked; condition shows as darkened/desaturated albedo.
static func _to_standard_materials(n: Node) -> void:
	var cache: Dictionary = {}
	for mi: MeshInstance3D in _mesh_instances(n):
		var src: Mesh = mi.mesh
		var am: ArrayMesh = ArrayMesh.new()
		for si: int in range(src.get_surface_count()):
			# COLOR holds shader masks (AO / wear exposure); glTF would treat it as
			# a base-colour multiplier, so it is dropped.
			var arr: Array = src.surface_get_arrays(si)
			arr[Mesh.ARRAY_COLOR] = null
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			am.surface_set_name(si, (src as ArrayMesh).surface_get_name(si) if src is ArrayMesh else "s%d" % si)
			var m: Material = src.surface_get_material(si)
			if m is ShaderMaterial:
				if not cache.has(m):
					cache[m] = _bake_material(m as ShaderMaterial, am.surface_get_name(si))
				m = cache[m]
			am.surface_set_material(si, m)
		mi.mesh = am


static func _bake_material(sm: ShaderMaterial, slot: String) -> StandardMaterial3D:
	var s: StandardMaterial3D = StandardMaterial3D.new()
	s.resource_name = slot
	var path: String = sm.shader.resource_path if sm.shader != null else ""
	if path.ends_with("vg_glass.gdshader"):
		var tint: Color = sm.get_shader_parameter("tint")
		s.albedo_color = tint
		s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s.roughness = 0.05
		s.metallic_specular = 0.9
	elif path.ends_with("vg_lamp.gdshader"):
		s.albedo_color = sm.get_shader_parameter("inner_color")
		s.roughness = 0.2
		var e: float = float(sm.get_shader_parameter("emission_strength"))
		if e > 0.0:
			s.emission_enabled = true
			s.emission = sm.get_shader_parameter("lens_color")
			s.emission_energy_multiplier = e
	else:
		var c: Color = sm.get_shader_parameter("albedo")
		var dirt: float = float(sm.get_shader_parameter("dirt") if sm.get_shader_parameter("dirt") != null else 0.0)
		var fade: float = float(sm.get_shader_parameter("fade") if sm.get_shader_parameter("fade") != null else 0.0)
		var rust: float = float(sm.get_shader_parameter("rust") if sm.get_shader_parameter("rust") != null else 0.0)
		var grey: float = c.get_luminance()
		c = c.lerp(Color(grey, grey, grey, c.a), fade * 0.5)
		c = c.lerp(Color(0.32, 0.27, 0.2, c.a), dirt * 0.3 + rust * 0.15)
		s.albedo_color = c
		if c.a < 0.999:
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s.roughness = clampf(float(sm.get_shader_parameter("roughness")) + dirt * 0.3, 0.0, 1.0)
		s.metallic = float(sm.get_shader_parameter("metallic"))
		var cc: float = float(sm.get_shader_parameter("clearcoat") if sm.get_shader_parameter("clearcoat") != null else 0.0)
		if cc > 0.0:
			s.clearcoat_enabled = true
			s.clearcoat = cc
	return s
