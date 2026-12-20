extends SceneTree
## Contact sheet for reviewing looks: one row per vehicle, chosen views.
##
##   Godot --path . -s res://tools/lineup.gd -- [ids=sedan:1,van:2] [views=f34,r34,side] [mode=paint|clay|zebra] [cols=N] [zoom=1.0] [out=name] [color=r,g,b]
##
## Without ids: one seed of every class. Writes test_output/lineup/<out>.png.

const VIEWS: Dictionary = {
	"f34": [Vector3(-0.72, 0.16, -0.95), 0.0], "r34": [Vector3(0.72, 0.2, 0.95), 0.0],
	"f34hi": [Vector3(-0.8, 0.55, -0.85), 0.0], "side": [Vector3(-1.2, 0.04, 0.0), 0.0],
	"front": [Vector3(0.0, 0.05, -1.2), 0.0], "rear": [Vector3(0.0, 0.05, 1.2), 0.0], "top": [Vector3(0.001, 1.3, 0.0), 0.0],
	"apillar": [Vector3(-0.9, 0.45, -0.6), 0.0], "cpillar": [Vector3(0.8, 0.5, 0.8), 0.0],
	"abase": [Vector3(-0.9, 0.25, -0.5), 0.0], "dpillar": [Vector3(0.9, 0.12, 0.55), 0.0],
	"nose": [Vector3(-0.55, 0.18, -0.8), 1.0], "tail": [Vector3(0.55, 0.2, 0.8), 2.0], "wheel": [Vector3(-1.0, 0.1, -0.3), 3.0],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var probe: GDScript = load("res://tools/realism_probe.gd")
	var args: Dictionary = VGShotRenderer.parse_args()
	var ids: PackedStringArray = String(args["ids"]).split(",") if args.has("ids") else PackedStringArray()
	if ids.is_empty():
		for id: String in VGArchetypes.ids():
			ids.append(id + ":" + String(args.get("seed", "1")))
	var views: PackedStringArray = String(args.get("views", "f34,r34")).split(",")
	var mode: String = String(args.get("mode", "paint"))
	var shots: VGShotRenderer = VGShotRenderer.new(self, Vector2i(1280, 720))
	var images: Array[Image] = []
	var t_build: int = 0
	for id: String in ids:
		var s: int = int(id.get_slice(":", 1))
		var d: VehicleDefinition = probe._candidate(id.get_slice(":", 0), s, args)
		if args.has("color"):
			var c: PackedStringArray = String(args["color"]).split(",")
			d.variation_rules = d.variation_rules.filter(func(r: VGVariationRule) -> bool: return not r.target.begins_with("appearance:paint_color"))
			d.appearance.paint_color = Color(float(c[0]), float(c[1]), float(c[2]))
		var t0: int = Time.get_ticks_msec()
		var rep: Dictionary = shots.show_vehicle(d, s)["report"]
		t_build += Time.get_ticks_msec() - t0
		print("[lineup] %s %d ms, %d tris %s" % [id, Time.get_ticks_msec() - t0, rep["total_tris"], rep["stages_ms"]])
		if mode != "paint":
			probe._bare_skin(shots.vehicle, mode)
		for v: String in views:
			images.append(await _shot(shots, v, float(args.get("zoom", "1.0"))))
	var cols: int = int(args.get("cols", str(views.size())))
	var path: String = VGShotRenderer.out_dir("res://test_output/lineup").path_join(String(args.get("out", "lineup")) + ".png")
	VGShotRenderer.contact_sheet(images, cols, Vector2i(960, 540) if cols <= 2 else Vector2i(640, 360)).save_png(path)
	print("[lineup] ", path)
	quit()


func _shot(shots: VGShotRenderer, view: String, zoom: float) -> Image:
	# Cabin with the shell hidden: seat / dash / door seen from outside the car.
	if view.begins_with("x_"):
		var c: VGBuildContext = shots.ctx
		for n: Node in shots.vehicle.get_children():
			if n is Node3D:
				(n as Node3D).visible = n.name == "Interior"
		var tgt: Vector3 = Vector3(c.driver_x, c.h_point_z + 0.1, c.s_to_z(c.front_seat_s - 0.15))
		var eye: Vector3 = Vector3(-1.2, 1.0, -1.4)
		match view:
			"x_seat":
				eye = Vector3(-0.9, 0.9, -1.2)
			"x_rear":
				tgt = Vector3(0, c.h_point_z + 0.15, c.s_to_z(c.rear_seat_s - 0.15))
				eye = Vector3(0.5, 0.9, -1.4)
			"x_dash":
				tgt = Vector3(0, c.h_point_z + 0.35, c.s_to_z(c.front_seat_s - 0.65))
				eye = Vector3(0.25, 0.35, 1.4)
			"x_gauge":
				tgt = Vector3(c.driver_x, c.h_point_z + 0.45, c.s_to_z(c.front_seat_s - 0.85))
				eye = Vector3(0.0, 0.08, 1.0)
			"x_stack":
				tgt = Vector3(0, c.h_point_z + 0.3, c.s_to_z(c.front_seat_s - 0.75))
				eye = Vector3(0.35, 0.05, 1.0)
			"x_back":
				tgt = Vector3(0, c.h_point_z + 0.3, c.s_to_z(c.front_seat_s))
				eye = Vector3(0.6, 0.5, 1.4)
		shots.cam.fov = 40.0
		shots.cam.global_position = tgt + eye.normalized() * 1.6 / zoom
		shots.cam.look_at(tgt, Vector3.UP)
		shots.cabin_light.visible = false
		for k: int in range(6):
			await process_frame
		await RenderingServer.frame_post_draw
		var ix: Image = root.get_texture().get_image()
		ix.convert(Image.FORMAT_RGB8)
		for n2: Node in shots.vehicle.get_children():
			if n2 is Node3D:
				(n2 as Node3D).visible = true
		return ix
	if VGShotList.INTERIOR.has(view): # cabin shots from the standard list
		var im: Image = await shots.render(view)
		im.convert(Image.FORMAT_RGB8)
		return im
	var dm: VGDimensions = shots.ctx.def.dimensions
	var v: Array = VIEWS[view]
	var target: Vector3 = Vector3(0, dm.height * 0.46, 0)
	var span: float = maxf(dm.length * (0.92 if absf((v[0] as Vector3).x) > 0.3 else 0.55), dm.height * 1.9)
	match int(v[1]):
		1:
			target = Vector3(-dm.width * 0.18, dm.height * 0.36, -dm.length * 0.5 + 0.25)
			span = dm.width * 1.25
		2:
			target = Vector3(dm.width * 0.18, dm.height * 0.42, dm.length * 0.5 - 0.25)
			span = dm.width * 1.25
		3:
			target = Vector3(-dm.width * 0.5, dm.height * 0.28, -dm.length * 0.5 + dm.front_overhang)
			span = 1.3
	match view:
		"apillar":
			target = Vector3(-dm.width * 0.38, dm.height * 0.9, shots.ctx.s_to_z(shots.ctx.shape.s_roof_front))
			span = 0.9
		"abase":
			target = Vector3(-dm.width * 0.42, dm.height * 0.72, shots.ctx.s_to_z(lerpf(shots.ctx.shape.s_cowl, shots.ctx.shape.s_roof_front, 0.35)))
			span = 1.2
		"dpillar":
			target = Vector3(dm.width * 0.4, dm.height * 0.76, shots.ctx.s_to_z(shots.ctx.shape.s_side1))
			span = 1.5
		"cpillar":
			target = Vector3(dm.width * 0.3, dm.height * 0.85, shots.ctx.s_to_z(shots.ctx.shape.s_roof_rear))
			span = 1.1
	if view == "top":
		span = dm.length * 1.12
	shots.cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	shots.cam.fov = 20.0
	var dist: float = span / zoom / (2.0 * tan(deg_to_rad(10.0)) * 1.6)
	shots.cam.global_position = target + (v[0] as Vector3).normalized() * dist
	shots.cam.look_at(target, Vector3.UP if view != "top" else Vector3(-1, 0, 0))
	shots.cabin_light.visible = false
	for k: int in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img
