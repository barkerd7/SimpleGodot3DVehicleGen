extends SceneTree
## Exports every archetype (seed 1) as a Godot package (scene + meshes +
## definition + manifest), a 3-level LOD scene and a glTF 2.0 binary, then
## re-imports each glTF to verify mesh and material counts survive.
##
##   Godot --headless --path . -s res://tools/export_all.gd -- [seed=1] [condition=new]
## Output: generated/exports/<archetype>/..., test_output/export/export_report.md


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var seed_value: int = int(args.get("seed", "1"))
	var cmap: Dictionary = {"new": 0, "used": 1, "neglected": 2, "abandoned": 3}
	var md: PackedStringArray = PackedStringArray(["# Export check", "", "| archetype | package | LOD scene | glTF | glTF size | meshes in/out | materials (glTF) |", "|---|---|---|---|---|---|---|"])
	var failures: int = 0
	for arch: String in VGArchetypes.ids():
		var def: VehicleDefinition = VGArchetypes.load_or_create(arch)
		def.appearance.condition = cmap.get(args.get("condition", "new"), 0)
		def.generation.use_cache = false
		var root: Node3D = VehicleBuilder.build(def, seed_value)
		var dir: String = "res://generated/exports/%s" % arch
		var pkg: Dictionary = VGExporter.export_package(root, def, dir)
		var lod: Node3D = VehicleBuilder.build_lod_group(def, seed_value)
		var lod_res: Dictionary = VGExporter.export_scene(lod, dir.path_join("%s_lods.scn" % arch))
		var glb: String = dir.path_join("%s.glb" % arch)
		var g: Dictionary = VGExporter.export_gltf(root, glb)
		# Re-import the glTF.
		var doc: GLTFDocument = GLTFDocument.new()
		var st: GLTFState = GLTFState.new()
		var ok_import: bool = doc.append_from_file(ProjectSettings.globalize_path(glb), st) == OK
		var meshes_out: int = st.get_meshes().size() if ok_import else 0
		var mats: int = st.get_materials().size() if ok_import else 0
		var meshes_in: int = root.find_children("*", "MeshInstance3D", true, false).size()
		var size_kb: float = FileAccess.get_file_as_bytes(glb).size() / 1024.0
		var ok: bool = pkg.get("ok", false) and lod_res.get("ok", false) and g.get("ok", false) and ok_import and meshes_out > 0 and mats > 5
		if not ok:
			failures += 1
		md.append("| %s | %s | %s | %s | %.0f KB | %d / %d | %d |" % [arch, "ok" if pkg.get("ok", false) else "FAIL", "ok" if lod_res.get("ok", false) else "FAIL", "ok" if ok_import else "FAIL", size_kb, meshes_in, meshes_out, mats])
		print("[export] %s ok=%s glb %.0f KB, %d materials" % [arch, ok, size_kb, mats])
		root.free()
		lod.free()
	var out: String = VGShotRenderer.out_dir("res://test_output/export")
	var f: FileAccess = FileAccess.open(out.path_join("export_report.md"), FileAccess.WRITE)
	f.store_string("\n".join(md))
	f.close()
	quit(0 if failures == 0 else 1)
