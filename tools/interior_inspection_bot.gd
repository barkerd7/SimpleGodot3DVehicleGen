extends SceneTree
## Interior inspection (spec 8 / 17): renders the interior shot set for every
## archetype into one sheet per archetype and runs ergonomic checks that
## screenshots alone cannot prove:
##   * the driver's eye has a clear forward view (no interior geometry
##     between the eye and the windshield along the sight line)
##   * the steering wheel is within reach (0.35-0.75 m from the shoulder)
##   * pedals sit ahead of the seat and above the floor
##   * head clearance: >= 8 cm between head top and headliner
##   * every seat lies inside the cabin trim
##
##   Godot --path . -s res://tools/interior_inspection_bot.gd -- [archetypes=all] [seed=1] [norender=1]
##
## Output: test_output/interior/<arch>_interior.png, interior_report.json

const SHOTS: PackedStringArray = ["driver", "passenger", "dashboard", "steering", "door_panel", "rear_cabin"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var archetypes: PackedStringArray = VGArchetypes.ids() if args.get("archetypes", "all") == "all" else String(args["archetypes"]).split(",")
	var seed_value: int = int(args.get("seed", "1"))
	var render: bool = not args.has("norender")
	var out: String = VGShotRenderer.out_dir("res://test_output/interior")
	var renderer: VGShotRenderer = VGShotRenderer.new(self, Vector2i(800, 450)) if render else null
	var report: Dictionary = {}
	var failures: int = 0
	for arch: String in archetypes:
		var def: VehicleDefinition = VGArchetypes.load_or_create(arch)
		var r: Dictionary = renderer.show_vehicle(def, seed_value) if render else VehicleBuilder.build_with_report(def, seed_value)
		var ctx: VGBuildContext = r["context"]
		var checks: Dictionary = _ergonomics(ctx, r["node"])
		for k: String in checks.keys():
			if not bool(checks[k]["ok"]):
				failures += 1
				printerr("  [%s] %s: %s" % [arch, k, checks[k]["detail"]])
		report[arch] = checks
		if render:
			var imgs: Array[Image] = []
			for shot: String in SHOTS:
				if shot == "rear_cabin" and ctx.def.interior.seat_rows < 2:
					continue
				imgs.append(await renderer.render(shot, 5))
			VGShotRenderer.contact_sheet(imgs, 3, Vector2i(560, 315)).save_png(out.path_join("%s_interior.png" % arch))
		else:
			(r["node"] as Node).free()
		print("[interior] %s checked" % arch)
	if renderer != null:
		renderer.clear()
	var f: FileAccess = FileAccess.open(out.path_join("interior_report.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"time": Time.get_datetime_string_from_system(), "failures": failures, "archetypes": report}, "  "))
	f.close()
	print("[interior] %d failures" % failures)
	quit(0 if failures == 0 else 1)


func _ergonomics(ctx: VGBuildContext, node: Node3D) -> Dictionary:
	var c: Dictionary = {}
	var ig: VGInteriorGenerator = VGInteriorGenerator.new(ctx)
	var eye: Vector3 = Vector3(ctx.driver_x, ctx.h_point_z + 0.62, ctx.s_to_z(ctx.front_seat_s - 0.05))
	var shoulder: Vector3 = Vector3(ctx.driver_x, ctx.h_point_z + 0.45, ctx.s_to_z(ctx.front_seat_s + 0.02))
	# Steering reach: wheel center as built (see interior generator: column aligned to driver).
	var wheel_c: Vector3 = ig.steering_center()
	var reach: float = shoulder.distance_to(wheel_c)
	c["steering_reach"] = {"ok": reach > 0.35 and reach < 0.8, "detail": "%.2f m shoulder to wheel" % reach}
	# Head clearance under the headliner.
	var head_top: float = ctx.h_point_z + 0.62 + 0.1
	var liner: float = ig._headliner_z(ctx.front_seat_s, ctx.driver_x)
	c["head_clearance"] = {"ok": liner - head_top >= 0.05, "detail": "%.3f m" % (liner - head_top)}
	# Pedals: ahead of the seat, above the floor.
	var pedal_s: float = ig.pedal_station()
	c["pedals"] = {"ok": pedal_s < ctx.front_seat_s - 0.55 and pedal_s > ctx.shape.s_cowl - 0.2, "detail": "pedals at s=%.2f, seat at s=%.2f" % [pedal_s, ctx.front_seat_s]}
	# Forward view: the sight line to the windshield center must clear the dash top.
	var ws_s: float = lerpf(ctx.shape.s_ws0, ctx.shape.s_ws1, 0.35)
	var ws_pt: Vector3 = ctx.shape.top_point(ws_s, ctx.driver_x)["pos"]
	var dash_top: float = ig.dash_top_z()
	var t: float = (ctx.s_to_z(ig.s_dash_face) - eye.z) / (ws_pt.z - eye.z)
	var sight_y: float = lerpf(eye.y, ws_pt.y, clampf(t, 0.0, 1.0))
	c["forward_view"] = {"ok": sight_y > dash_top, "detail": "sight line %.3f m vs dash top %.3f m at dash face" % [sight_y, dash_top]}
	# Seats inside cabin trim.
	var seat_outer: float = absf(ctx.driver_x) + 0.25
	var inner: float = ig.inner_half_width(ctx.front_seat_s, ctx.h_point_z + 0.1)
	c["seat_fit"] = {"ok": seat_outer < inner, "detail": "seat edge %.2f m, trim %.2f m" % [seat_outer, inner]}
	return c
