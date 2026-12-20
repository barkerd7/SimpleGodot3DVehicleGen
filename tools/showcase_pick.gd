extends SceneTree
## Chooses the showcase cast: three varied, quality-checked vehicles per class.
##
##   Godot --path . -s res://tools/showcase_pick.gd -- [seeds=60] [only=sedan,van] [reject=sedan:12,van:7]
##
## Writes definitions/showcase/<class>_<1..3>.tres (loadable in the preview
## app), definitions/showcase/picks.json (scores + seeds turned down by eye,
## which stay turned down) and review sheets to test_output/showcase/.

const DIR: String = "res://definitions/showcase/"
const PILLARS: GDScript = preload("res://tools/pillar_probe.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var seeds: int = int(args.get("seeds", "60"))
	var archs: PackedStringArray = String(args["only"]).split(",") if args.has("only") else VGArchetypes.ids()
	var data: Dictionary = {"picks": {}, "rejected": []}
	if FileAccess.file_exists(DIR + "picks.json"):
		data = JSON.parse_string(FileAccess.get_file_as_string(DIR + "picks.json"))
	for r: String in String(args.get("reject", "")).split(",", false):
		if not (data["rejected"] as Array).has(r):
			(data["rejected"] as Array).append(r)
	var shots: VGShotRenderer = VGShotRenderer.new(self, Vector2i(960, 540))
	var out: String = VGShotRenderer.out_dir("res://test_output/showcase")
	var paints: Array[Color] = []
	if args.has("only"):
		for other: String in VGArchetypes.ids():
			for n: int in range(1, 4):
				var op: String = "%s%s_%d.tres" % [DIR, other, n]
				if not archs.has(other) and ResourceLoader.exists(op):
					paints.append(VGShowcaseQC.resolve(load(op)).appearance.paint_color)
	for arch: String in archs:
		var pool: Array = []
		var failed: int = 0
		for s: int in range(1, seeds + 1):
			if (data["rejected"] as Array).has("%s:%d" % [arch, s]):
				continue
			var def: VehicleDefinition = VGShowcaseQC.candidate(arch, s)
			var resolved: VehicleDefinition = VGShowcaseQC.resolve(def)
			var q: Dictionary = VGShowcaseQC.score(resolved)
			if not (q["issues"] as PackedStringArray).is_empty():
				failed += 1
				continue
			pool.append({"seed": s, "def": def, "resolved": resolved, "score": q["score"], "repeat": _repeats(resolved.appearance.paint_color, paints)})
		pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])
		print("[pick] %s: %d candidates, %d failed the proportion check" % [arch, seeds, failed])
		# Keep the better half, then look for the most varied trio whose meshes are sound.
		pool = pool.slice(0, maxi(6, pool.size() / 2))
		var trio: Array = []
		var images: Array[Image] = []
		while pool.size() >= 3:
			trio = VGShowcaseQC.most_varied_trio(pool)
			images.clear()
			var bad: Array = []
			for it: Dictionary in trio:
				var issues: PackedStringArray = VGShowcaseQC.mesh_issues(shots.show_vehicle(it["def"], it["seed"]))
				var pillars: Dictionary = PILLARS.measure(it["resolved"])
				if PILLARS.sliver(pillars["front"]) or PILLARS.sliver(pillars["rear"]):
					issues.append("lone painted triangle beside a window")
				if not issues.is_empty():
					print("[pick] %s seed %d dropped: %s" % [arch, it["seed"], "; ".join(issues)])
					bad.append(it)
					continue
				for view: String in ["front_34", "rear_34", "side"]:
					images.append(await shots.render(view))
			if bad.is_empty():
				break
			for b: Dictionary in bad:
				pool.erase(b)
			trio = []
		if trio.is_empty():
			printerr("[pick] %s: no sound trio found" % arch)
			continue
		var rows: Array = []
		for k: int in range(3):
			var it2: Dictionary = trio[k]
			ResourceSaver.save(it2["def"], "%s%s_%d.tres" % [DIR, arch, k + 1])
			rows.append({"seed": it2["seed"], "family": VGShowcaseQC.family_of(it2["def"]), "variation": (it2["def"] as VehicleDefinition).generation.variation_intensity, "score": snappedf(it2["score"], 0.001)})
		for it3: Dictionary in trio:
			paints.append((it3["resolved"] as VehicleDefinition).appearance.paint_color)
		data["picks"][arch] = rows
		VGShotRenderer.contact_sheet(images, 3, Vector2i(640, 360)).save_png(out.path_join("%s.png" % arch))
		print("[pick] %s -> %s" % [arch, JSON.stringify(rows)])
	var f: FileAccess = FileAccess.open(DIR + "picks.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	quit()


static func _repeats(c: Color, paints: Array[Color]) -> int:
	var n: int = 0
	for p: Color in paints:
		if Vector3(p.r - c.r, p.g - c.g, p.b - c.b).length() < 0.16:
			n += 1
	return n
