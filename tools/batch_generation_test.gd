extends SceneTree
## Batch generation (spec 12.3 / 17): builds N variations of one or more
## archetypes, measures them, checks uniqueness and validity, renders a
## comparison grid and writes a report.
##
##   Godot --path . -s res://tools/batch_generation_test.gd -- archetypes=sedan,pickup count=12
##       [start_seed=1] [conditions=new,used,neglected,abandoned] [shot=front_34] [norender=1]
##
## Output: test_output/batch/<archetype>_grid.png, batch_report.json, batch_report.md

var _args: Dictionary


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_args = VGShotRenderer.parse_args()
	var archetypes: PackedStringArray = String(_args.get("archetypes", "sedan")).split(",")
	if archetypes[0] == "all":
		archetypes = VGArchetypes.ids()
	var count: int = int(_args.get("count", "12"))
	var start: int = int(_args.get("start_seed", "1"))
	var conds: PackedStringArray = String(_args.get("conditions", "new")).split(",")
	var cmap: Dictionary = {"new": 0, "used": 1, "neglected": 2, "abandoned": 3}
	var shot: String = _args.get("shot", "front_34")
	var render: bool = not _args.has("norender")
	var out: String = VGShotRenderer.out_dir("res://test_output/batch")
	var renderer: VGShotRenderer = VGShotRenderer.new(self, Vector2i(640, 360)) if render else null

	var report: Dictionary = {"time": Time.get_datetime_string_from_system(), "generator_version": VehicleBuilder.GENERATOR_VERSION, "archetypes": {}}
	var md: PackedStringArray = PackedStringArray(["# Batch generation report", "", "Generated %s, generator v%d." % [report["time"], VehicleBuilder.GENERATOR_VERSION], ""])
	var all_ok: bool = true
	for arch: String in archetypes:
		var rows: Array = []
		var images: Array[Image] = []
		var fingerprints: Dictionary = {}
		var paints: Dictionary = {}
		var ms: Array[float] = []
		var tris: Array[int] = []
		for k: int in range(count):
			var s: int = start + k
			var def: VehicleDefinition = VGArchetypes.load_or_create(arch)
			def.appearance.condition = cmap.get(conds[k % conds.size()], 0)
			var r: Dictionary
			if render:
				r = renderer.show_vehicle(def, s)
			else:
				r = VehicleBuilder.build_with_report(def, s)
			var rep: Dictionary = r["report"]
			var node: Node3D = r["node"]
			var ctx: VGBuildContext = r["context"]
			var issues: PackedStringArray = ctx.def.validate()
			var fp: String = node.get_meta("fingerprint")
			fingerprints[fp] = true
			paints[ctx.def.appearance.paint_color.to_html(false)] = true
			ms.append(float(rep["build_ms"]))
			tris.append(int(rep["total_tris"]))
			var row: Dictionary = {"seed": s, "condition": conds[k % conds.size()], "build_ms": rep["build_ms"], "tris": rep["total_tris"],
				"length": snappedf(ctx.def.dimensions.length, 0.001), "wheelbase": snappedf(ctx.def.dimensions.wheelbase, 0.001),
				"paint": ctx.def.appearance.paint_color.to_html(false), "rims": VGWheelSpec.RimDesign.keys()[ctx.def.wheels.rim_design],
				"rim_in": ctx.def.wheels.rim_diameter_in, "issues": issues, "damage": node.get_meta("damage")}
			rows.append(row)
			if not issues.is_empty():
				all_ok = false
			if render:
				images.append(await renderer.render(shot, 4))
			else:
				node.free()
		var unique: int = fingerprints.size()
		var summary: Dictionary = {"count": count, "unique_definitions": unique, "distinct_paints": paints.size(),
			"build_ms_min": ms.min(), "build_ms_max": ms.max(), "build_ms_avg": _avg(ms),
			"tris_min": tris.min(), "tris_max": tris.max(), "rows": rows}
		if unique < count:
			all_ok = false
		report["archetypes"][arch] = summary
		md.append("## %s" % arch)
		md.append("")
		md.append("%d variations, %d unique definitions, %d distinct paints. Build %.0f-%.0f ms (avg %.0f). Triangles %d-%d." % [count, unique, paints.size(), ms.min(), ms.max(), _avg(ms), tris.min(), tris.max()])
		md.append("")
		md.append("| seed | condition | ms | tris | length | wheelbase | paint | rims | issues |")
		md.append("|---|---|---|---|---|---|---|---|---|")
		for row: Dictionary in rows:
			md.append("| %d | %s | %.0f | %d | %.3f | %.3f | #%s | %s %d\" | %s |" % [row["seed"], row["condition"], row["build_ms"], row["tris"], row["length"], row["wheelbase"], row["paint"], row["rims"], row["rim_in"], ", ".join(row["issues"]) if not (row["issues"] as PackedStringArray).is_empty() else "-"])
		md.append("")
		if render and not images.is_empty():
			var cols: int = int(ceil(sqrt(float(images.size()))))
			var sheet: Image = VGShotRenderer.contact_sheet(images, cols, Vector2i(400, 225))
			var grid_path: String = out.path_join("%s_grid.png" % arch)
			sheet.save_png(grid_path)
			md.append("Grid (row-major, seeds %d..%d): `%s_grid.png`" % [start, start + count - 1, arch])
			md.append("")
		print("[batch] %s: %d built, %d unique, avg %.0f ms" % [arch, count, unique, _avg(ms)])
	if renderer != null:
		renderer.clear()
	var f: FileAccess = FileAccess.open(out.path_join("batch_report.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	var f2: FileAccess = FileAccess.open(out.path_join("batch_report.md"), FileAccess.WRITE)
	f2.store_string("\n".join(md))
	f2.close()
	print("[batch] report written to ", out, " ok=", all_ok)
	quit(0 if all_ok else 1)


func _avg(a: Array[float]) -> float:
	var t: float = 0.0
	for v: float in a:
		t += v
	return t / float(maxi(a.size(), 1))
