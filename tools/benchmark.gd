extends SceneTree
## Generation benchmark / profiler (spec 15 performance targets).
## Builds every archetype at every LOD several times (fresh, uncached) and
## reports median build time per stage, triangle counts and surface (draw
## call) counts, plus cache hit cost.
##
##   Godot --headless --path . -s res://tools/benchmark.gd -- [runs=5]
## Output: test_output/benchmark/benchmark.json and benchmark.md


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var runs: int = int(args.get("runs", "5"))
	var rows: Array = []
	var md: PackedStringArray = PackedStringArray(["# Generation benchmark", "", "%s, %d runs per row (median), %s, %d threads." % [Time.get_datetime_string_from_system(), runs, OS.get_processor_name(), OS.get_processor_count()], "",
		"| archetype | LOD | total ms | setup | body | exterior | wheels | interior | triangles | surfaces |", "|---|---|---|---|---|---|---|---|---|---|"])
	for arch: String in VGArchetypes.ids():
		for lod: int in range(3):
			var samples: Array = []
			var last: Dictionary
			for k: int in range(runs):
				var def: VehicleDefinition = VGArchetypes.load_or_create(arch)
				def.generation.lod = lod
				def.generation.use_cache = false
				var r: Dictionary = VehicleBuilder.build_with_report(def, 1 + k)
				samples.append(r["report"])
				last = r["report"]
				var node: Node3D = r["node"]
				if k == runs - 1:
					last["surfaces"] = _surfaces(node)
				node.free()
			var row: Dictionary = {"archetype": arch, "lod": lod, "build_ms": _median(samples, "build_ms", ""), "tris": last["total_tris"], "surfaces": last["surfaces"]}
			for st: String in ["setup", "body", "exterior", "wheels", "interior"]:
				row[st] = _median(samples, "stages_ms", st)
			rows.append(row)
			md.append("| %s | %d | %.0f | %.0f | %.0f | %.0f | %.0f | %.0f | %d | %d |" % [arch, lod, row["build_ms"], row["setup"], row["body"], row["exterior"], row["wheels"], row["interior"], row["tris"], row["surfaces"]])
			print("[bench] %s LOD%d %.0f ms, %d tris" % [arch, lod, row["build_ms"], row["tris"]])
	# Cache: second request for the same definition + seed.
	var cdef: VehicleDefinition = VGArchetypes.load_or_create("sedan")
	cdef.generation.use_cache = true
	VGCache.clear_disk()
	var t0: int = Time.get_ticks_usec()
	var a: Node3D = VGCache.build_cached(cdef, 77)
	var t1: int = Time.get_ticks_usec()
	var b: Node3D = VGCache.build_cached(cdef, 77)
	var t2: int = Time.get_ticks_usec()
	md.append("")
	md.append("Cache: first build %.0f ms, cached instance %.1f ms." % [(t1 - t0) / 1000.0, (t2 - t1) / 1000.0])
	a.free()
	b.free()
	var out: String = VGShotRenderer.out_dir("res://test_output/benchmark")
	var f: FileAccess = FileAccess.open(out.path_join("benchmark.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"rows": rows}, "  "))
	f.close()
	var f2: FileAccess = FileAccess.open(out.path_join("benchmark.md"), FileAccess.WRITE)
	f2.store_string("\n".join(md))
	f2.close()
	print("\n".join(md))
	quit(0)


func _median(samples: Array, key: String, sub: String) -> float:
	var v: Array[float] = []
	for s: Dictionary in samples:
		v.append(float(s[key]) if sub == "" else float((s[key] as Dictionary).get(sub, 0.0)))
	v.sort()
	return v[v.size() / 2]


func _surfaces(node: Node3D) -> int:
	var n: int = 0
	for mi: Node in node.find_children("*", "MeshInstance3D", true, false):
		n += (mi as MeshInstance3D).mesh.get_surface_count()
	return n
