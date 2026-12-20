extends SceneTree
## Painted width of the front (A) and rear (C or D) pillar at five heights of
## the side glass, in mm. A pillar that reads 60, 30, 0 is a lone body triangle
## beside the window; a good one keeps its width, or has no paint at all.
##
##   Godot --headless --path . -s res://tools/pillar_probe.gd -- [ids=suv,van] [seeds=1-8]

const AT: Array[float] = [0.12, 0.3, 0.5, 0.7, 0.88]


func _initialize() -> void:
	var probe: GDScript = load("res://tools/realism_probe.gd")
	var args: Dictionary = VGShotRenderer.parse_args()
	var ids: PackedStringArray = String(args["ids"]).split(",") if args.has("ids") else VGArchetypes.ids()
	for id: String in ids:
		for s: int in probe._seeds(String(args.get("seeds", "1-4"))):
			var m: Dictionary = measure(VGShowcaseQC.resolve(probe._candidate(id, s, {})))
			print("%-18s A %s   rear %s%s" % [id + ":" + str(s), m["front"], m["rear"], "   <-- triangle" if sliver(m["front"]) or sliver(m["rear"]) else ""])
	quit()


## True when the paint runs out on the way up (a C-pillar may widen at its foot).
static func sliver(w: Array) -> bool:
	var low: float = maxf(w[0], w[1])
	return low > 8.0 and minf(w[2], minf(w[3], w[4])) < 20.0


static func measure(d: VehicleDefinition) -> Dictionary:
	var sh: VGBodyShape = VGBodyShape.new(d.dimensions, d.body, d.wheels, 1.0, d.surface)
	var g: VGBodyGenerator = VGBodyGenerator.new(sh, d)
	g._classify_all()
	var lo: float = sh.belt_z(sh.s_b0) + 0.02
	var hi: float = sh.sample(sh.s_b0, float(VGBodyShape.ROW_P3))["pos"].y - 0.02
	var mid: float = (sh.s_side1 - 0.1 if sh.has_bed else (sh.s_b0 + sh.s_b1) * 0.5) - sh.L * 0.5
	var front: Array = []
	var rear: Array = []
	for f: float in AT:
		var y: float = lerpf(lo, hi, f)
		var sum: Array[float] = [0.0, 0.0]
		for i: int in range(g.ns - 1):
			for j: int in range(VGBodyShape.ROW_BELT - 2, VGBodyShape.ROWS - 1):
				if g.cell(i, j) != VGBodyGenerator.Cell.PAINT:
					continue
				var q: Array[Vector3] = [sh.grid[i][j], sh.grid[i + 1][j], sh.grid[i + 1][j + 1], sh.grid[i][j + 1]]
				if absf((q[2] - q[0]).cross(q[3] - q[1]).normalized().x) < 0.5: # faces up or back, not sideways
					continue
				var z0: float = INF
				var z1: float = -INF
				for k: int in range(4):
					var a: Vector3 = q[k]
					var b: Vector3 = q[(k + 1) % 4]
					if (a.y - y) * (b.y - y) < 0.0:
						var z: float = lerpf(a.z, b.z, (y - a.y) / (b.y - a.y))
						z0 = minf(z0, z)
						z1 = maxf(z1, z)
				if z1 > z0:
					sum[0 if z0 < mid else 1] += z1 - z0
		front.append(roundi(sum[0] * 1000.0))
		rear.append(roundi(sum[1] * 1000.0))
	return {"front": front, "rear": rear}
