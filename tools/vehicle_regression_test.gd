extends SceneTree
## Visual regression (spec 17.2). Renders a fixed set of standard shots for
## every archetype (seed 1, variation off, NEW condition, plus one ABANDONED
## sedan) and compares them with the approved references in tests/reference.
##
##   Godot --path . -s res://tools/vehicle_regression_test.gd            compare
##   Godot --path . -s res://tools/vehicle_regression_test.gd -- approve=1  accept current renders
##   ... -- archetypes=sedan,pickup  shots=front_34,driver
##
## A shot fails when more than `max_changed` of sampled pixels differ by more
## than 12% (any channel). Output: test_output/regression/{current,diff}/,
## regression_report.json/.md. Exit 1 on failure or missing references.

const REF_DIR: String = "res://tests/reference"
const SHOTS: PackedStringArray = ["front_34", "rear_34", "side", "front", "rear", "elevated_34", "driver", "dashboard"]
const SIZE: Vector2i = Vector2i(480, 270)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var approve: bool = args.has("approve")
	var max_changed: float = float(args.get("max_changed", "0.02"))
	var archetypes: PackedStringArray = VGArchetypes.ids() if not args.has("archetypes") else String(args["archetypes"]).split(",")
	var shots: PackedStringArray = SHOTS if not args.has("shots") else String(args["shots"]).split(",")
	var cur_dir: String = VGShotRenderer.out_dir("res://test_output/regression/current")
	var diff_dir: String = VGShotRenderer.out_dir("res://test_output/regression/diff")
	var ref_dir: String = VGShotRenderer.out_dir(REF_DIR)
	var renderer: VGShotRenderer = VGShotRenderer.new(self, SIZE)
	var cases: Array = []
	for a: String in archetypes:
		cases.append({"arch": a, "cond": 0})
	cases.append({"arch": "sedan", "cond": VGAppearance.Condition.ABANDONED})
	var results: Array = []
	var failures: int = 0
	for c: Dictionary in cases:
		var def: VehicleDefinition = VGArchetypes.load_or_create(c["arch"])
		def.generation.variation_intensity = 0.0
		def.generation.use_cache = false
		def.appearance.condition = c["cond"]
		renderer.show_vehicle(def, 1)
		for shot: String in shots:
			var name: String = "%s_%s_%s.png" % [c["arch"], VGAppearance.Condition.keys()[c["cond"]].to_lower(), shot]
			var img: Image = await renderer.render(shot, 6)
			img.save_png(cur_dir.path_join(name))
			var ref_path: String = ref_dir.path_join(name)
			var res: Dictionary = {"image": name}
			if approve:
				img.save_png(ref_path)
				res["status"] = "approved"
			elif not FileAccess.file_exists(ref_path):
				res["status"] = "missing_reference"
				failures += 1
			else:
				var ref: Image = Image.load_from_file(ref_path)
				ref.convert(Image.FORMAT_RGB8)
				var d: Dictionary = VGShotRenderer.diff(img, ref)
				res.merge(d)
				var ok: bool = float(d["changed"]) <= max_changed
				res["status"] = "pass" if ok else "FAIL"
				if not ok:
					failures += 1
					_diff_image(img, ref).save_png(diff_dir.path_join(name))
			results.append(res)
			print("[regression] %s %s" % [name, res["status"]])
	renderer.clear()
	var out: String = VGShotRenderer.out_dir("res://test_output/regression")
	var f: FileAccess = FileAccess.open(out.path_join("regression_report.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"time": Time.get_datetime_string_from_system(), "approve": approve, "max_changed": max_changed, "failures": failures, "results": results}, "  "))
	f.close()
	var md: PackedStringArray = PackedStringArray(["# Visual regression", "", "%d shots, %d failures (threshold %.1f%% changed pixels)." % [results.size(), failures, max_changed * 100.0], "", "| image | status | mean diff | changed |", "|---|---|---|---|"])
	for r: Dictionary in results:
		md.append("| %s | %s | %s | %s |" % [r["image"], r["status"], ("%.4f" % r["mean"]) if r.has("mean") else "-", ("%.2f%%" % (float(r["changed"]) * 100.0)) if r.has("changed") else "-"])
	var f2: FileAccess = FileAccess.open(out.path_join("regression_report.md"), FileAccess.WRITE)
	f2.store_string("\n".join(md))
	f2.close()
	print("[regression] %d shots, %d failures" % [results.size(), failures])
	quit(0 if failures == 0 else 1)


## Red-highlighted difference image (current dimmed, changed pixels red).
func _diff_image(a: Image, b: Image) -> Image:
	var out: Image = a.duplicate() as Image
	for y: int in range(a.get_height()):
		for x: int in range(a.get_width()):
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			var d: float = maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b)))
			out.set_pixel(x, y, Color(1, 0, 0) if d > 0.12 else ca.darkened(0.6))
	return out
