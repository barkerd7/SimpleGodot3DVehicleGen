extends SceneTree
## Renders the standard shot list for a vehicle to PNG.
##
##   Godot --path . -s res://tools/vehicle_shots.gd -- archetype=sedan seed=1 out=test_output/shots shots=front_34,side
##
## Needs a rendering device (desktop window, or xvfb + opengl3 on Linux).
## Optional: condition=new|used|neglected|abandoned, sheet=1 (contact sheet),
## lod=0..2, interior_hide=1 (hide body/glass for interior debug views).

var _args: Dictionary = {}


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _run() -> void:
	var arch: String = _args.get("archetype", "sedan")
	var seed_value: int = int(_args.get("seed", "1"))
	var out_dir: String = _args.get("out", "res://test_output/shots")
	if not out_dir.begins_with("res://") and not out_dir.begins_with("user://") and not out_dir.is_absolute_path():
		out_dir = "res://" + out_dir
	var abs_out: String = ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_out)
	var def: VehicleDefinition = VGArchetypes.load_or_create(arch)
	if _args.has("condition"):
		var cmap: Dictionary = {"new": 0, "used": 1, "neglected": 2, "abandoned": 3}
		def.appearance.condition = cmap.get(_args["condition"], 0)
	if _args.has("lod"):
		def.generation.lod = int(_args["lod"])
	if _args.has("novar"):
		def.generation.variation_intensity = 0.0
	if _args.has("family"):
		def.design = VGDesignLanguage.preset(VGDesignLanguage.family_from_name(_args["family"]))
	if _args.has("surface_scale"):
		# Design review: exaggerate the surface-design features to check each one.
		var k: float = float(_args["surface_scale"])
		var sd: VGSurfaceDesign = def.surface
		sd.front_fender_swell *= k; sd.rear_haunch_swell *= k; sd.hood_bulge *= k; sd.hood_crease_depth *= k
		for fl: VGFeatureLine in sd.feature_lines:
			fl.depth *= k
	if _args.has("legacy_surface"):
		# Before/after comparisons: the pre-overhaul single-section body.
		def.surface = VGSurfaceDesign.from_body(def.body)

	root.size = Vector2i(int(_args.get("w", "1280")), int(_args.get("h", "720")))
	VGStudio.create(root)
	var result: Dictionary = VehicleBuilder.build_with_report(def, seed_value)
	var vehicle: Node3D = result["node"]
	var ctx: VGBuildContext = result["context"]
	root.add_child(vehicle)
	if _args.has("hide"):
		for part: String in (_args["hide"] as String).split(","):
			var pn: Node3D = vehicle.get_node_or_null(part) as Node3D
			if pn != null:
				pn.visible = false
	print("[shots] built ", vehicle.name, " report: ", JSON.stringify(result["report"]))

	var cam: Camera3D = Camera3D.new()
	cam.near = 0.02
	root.add_child(cam)
	cam.make_current()
	var cabin_light: OmniLight3D = VGStudio.add_cabin_light(root, ctx)

	var names: PackedStringArray
	if _args.has("shots"):
		names = (_args["shots"] as String).split(",")
	else:
		names = VGShotList.all_names()
	var images: Array[Image] = []
	for shot_name: String in names:
		var shot: Dictionary
		if shot_name.begins_with("custom"):
			# custom@px|py|pz@tx|ty|tz@fov  (vehicle frame, metres; -Z is forward)
			var p: PackedStringArray = shot_name.split("@")
			var a: PackedFloat64Array = p[1].split_floats("|")
			var b: PackedFloat64Array = p[2].split_floats("|")
			shot = {"pos": Vector3(a[0], a[1], a[2]), "target": Vector3(b[0], b[1], b[2]), "fov": float(p[3]) if p.size() > 3 else 35.0, "wire": false, "interior": false}
			shot_name = "custom%d" % images.size()
		else:
			shot = VGShotList.get_shot(shot_name, ctx)
		cam.fov = shot["fov"]
		cam.global_position = shot["pos"]
		cam.look_at(shot["target"], Vector3.UP)
		root.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if shot["wire"] else Viewport.DEBUG_DRAW_DISABLED
		cabin_light.visible = shot["interior"]
		for k: int in range(6):
			await process_frame
		var img: Image = root.get_texture().get_image()
		var path: String = abs_out.path_join("%s_%s_s%d_%s.png" % [arch, _args.get("condition", "new"), seed_value, shot_name])
		img.save_png(path)
		images.append(img)
		print("[shots] saved ", path)
	if _args.get("sheet", "0") == "1" and images.size() > 1:
		var sheet: Image = _contact_sheet(images, 3)
		var sp: String = abs_out.path_join("%s_s%d_sheet.png" % [arch, seed_value])
		sheet.save_png(sp)
		print("[shots] sheet ", sp)
	quit(0)


func _contact_sheet(images: Array[Image], cols: int) -> Image:
	var cw: int = 640
	var ch: int = 360
	var rows: int = int(ceil(float(images.size()) / float(cols)))
	var sheet: Image = Image.create(cw * cols, ch * rows, false, Image.FORMAT_RGB8)
	for k: int in range(images.size()):
		var im: Image = images[k].duplicate() as Image
		im.convert(Image.FORMAT_RGB8)
		im.resize(cw, ch, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(im, Rect2i(0, 0, cw, ch), Vector2i((k % cols) * cw, (k / cols) * ch))
	return sheet
