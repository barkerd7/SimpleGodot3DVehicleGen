class_name VGShowcaseQC
extends RefCounted
## Quality control and selection for the showcase film.
##
## A candidate is an archetype + seed + design family + variation amount, the
## same knobs the preview app exposes, so every pick can be rebuilt there.
## Candidates pass three automatic gates before anyone looks at them:
##   1. the resolved definition validates and has believable proportions
##      (VGAesthetics), scored by how far it sits inside the class ranges;
##   2. the built meshes are complete, finite, inside their envelope and stand
##      on the ground (mesh_issues);
##   3. the three picks of a class are the passing trio that differ the most
##      (distance), so near-duplicates never make the cut.
## tools/showcase_pick.gd runs this and renders sheets for the visual review.

const MIN_FENDER_CLEARANCE: float = 0.05
const FAMILIES: PackedStringArray = ["authored", "japanese", "american", "european"]
const INTENSITIES: PackedFloat64Array = [1.0, 1.4, 1.8]

## Property -> difference that counts as "clearly different" (one point).
const SHAPE_SCALE: Dictionary = {
	"dimensions:length": 0.15, "dimensions:height": 0.05, "dimensions:wheelbase": 0.08,
	"body:beltline_height": 0.03, "body:roof_width": 0.03, "body:cowl": 0.03, "body:roof_rear": 0.02,
	"body:deck_height": 0.025, "body:front_plan_radius": 0.1, "body:nose_height": 0.02,
	"exterior:grille_width": 0.2, "exterior:grille_height": 0.06, "wheels:rim_diameter_in": 1.0,
}
const STYLE_WEIGHT: Dictionary = {
	"wheels:rim_design": 1.2, "exterior:grille_style": 1.0, "exterior:headlight_style": 1.2,
	"exterior:grille_shape": 1.0, "exterior:taillight_style": 0.8, "exterior:spare_wheel": 0.8,
	"exterior:roof_rails": 0.3, "exterior:chrome_window_trim": 0.4, "appearance:paint_finish": 0.3,
}


static func candidate(arch: String, seed_value: int) -> VehicleDefinition:
	var def: VehicleDefinition = VGArchetypes.load_or_create(arch)
	var family: String = FAMILIES[seed_value % FAMILIES.size()]
	if family != "authored":
		def.design = VGDesignLanguage.preset(VGDesignLanguage.family_from_name(family))
	def.generation.variation_intensity = INTENSITIES[seed_value % INTENSITIES.size()]
	def.generation.random_seed = seed_value
	return def


static func family_of(def: VehicleDefinition) -> String:
	if def.design == null or def.design.family == VGDesignLanguage.Family.NEUTRAL:
		return "Neutral"
	return String(VGDesignLanguage.Family.keys()[def.design.family]).capitalize()


static func resolve(def: VehicleDefinition) -> VehicleDefinition:
	return VGVariation.resolve(def, VGRng.new(def.generation.random_seed, String(def.archetype_id)))


## {"score": 0..1, "issues": [...]}; any issue means reject.
static func score(resolved: VehicleDefinition) -> Dictionary:
	var issues: PackedStringArray = resolved.validate()
	var res: Dictionary = VGAesthetics.evaluate(resolved)
	issues.append_array(res["issues"])
	var clearance: float = fender_clearance(resolved)
	if clearance < MIN_FENDER_CLEARANCE:
		issues.append("front arch cuts into the hood (%.0f mm of fender above it)" % (clearance * 1000.0))
	var ranges: Dictionary = VGAesthetics.RANGES[VGAesthetics.group_of(resolved)]
	var total: float = 0.0
	for k: String in ranges:
		var lo: float = ranges[k][0]
		var hi: float = ranges[k][1]
		# 1 in the middle half of the range, falling to 0 at either limit.
		var edge: float = minf(float(res["metrics"][k]) - lo, hi - float(res["metrics"][k])) / (hi - lo)
		total += clampf(edge / 0.25, 0.0, 1.0)
	return {"score": total / float(ranges.size()), "issues": issues}


## Sheet metal left between the top of the front wheel arch and the hood edge (m).
static func fender_clearance(d: VehicleDefinition) -> float:
	var sh: VGBodyShape = VGBodyShape.new(d.dimensions, d.body, d.wheels, 0.5, d.surface)
	var a: Dictionary = sh.arches[0]
	return sh.section_half(a["s"])[VGBodyShape.ROW_BELT].y - sh.arch_point(a, PI * 0.5).y


static func _value(d: VehicleDefinition, id: String) -> Variant:
	var p: PackedStringArray = id.split(":")
	return (d.get(p[0]) as Resource).get(p[1])


static func distance(a: VehicleDefinition, b: VehicleDefinition) -> float:
	var t: float = 0.0
	for k: String in SHAPE_SCALE:
		t += minf(absf(float(_value(a, k)) - float(_value(b, k))) / float(SHAPE_SCALE[k]), 1.5) * 0.5
	for k2: String in STYLE_WEIGHT:
		if _value(a, k2) != _value(b, k2):
			t += float(STYLE_WEIGHT[k2])
	var pa: Color = a.appearance.paint_color
	var pb: Color = b.appearance.paint_color
	t += minf(Vector3(pa.r - pb.r, pa.g - pb.g, pa.b - pb.b).length() * 6.0, 3.0)
	return t


## items: [{"resolved", "score", ...}]. Returns the trio with the largest
## worst-pair difference, with quality as the tie-breaker.
static func most_varied_trio(items: Array) -> Array:
	var n: int = items.size()
	var dist: Array = []
	for i: int in range(n):
		var row: PackedFloat64Array = PackedFloat64Array()
		for j: int in range(n):
			row.append(distance(items[i]["resolved"], items[j]["resolved"]) if j > i else 0.0)
		dist.append(row)
	var best: Array = []
	var best_v: float = -INF
	for i2: int in range(n):
		for j2: int in range(i2 + 1, n):
			for k: int in range(j2 + 1, n):
				var ds: Array = [dist[i2][j2], dist[i2][k], dist[j2][k]]
				var q: float = float(items[i2]["score"]) + float(items[j2]["score"]) + float(items[k]["score"])
				# "repeat": how often this paint already appears in other classes.
				q -= 0.3 * float(int(items[i2].get("repeat", 0)) + int(items[j2].get("repeat", 0)) + int(items[k].get("repeat", 0)))
				var v: float = float(ds.min()) + 0.15 * (float(ds[0]) + float(ds[1]) + float(ds[2])) + q
				if v > best_v:
					best_v = v
					best = [items[i2], items[j2], items[k]]
	return best


## Checks a built vehicle (same rules as the generation bot).
static func mesh_issues(result: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var node: Node3D = result["node"]
	var ctx: VGBuildContext = result["context"]
	var dims: VGDimensions = ctx.def.dimensions
	for part: String in ["Body", "Exterior", "Interior"]:
		var mi: MeshInstance3D = node.get_node_or_null(part) as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			out.append("%s is empty" % part)
	var box: AABB = AABB()
	var first: bool = true
	for c: Node in node.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = c
		for si: int in range(m.mesh.get_surface_count()):
			if m.mesh.surface_get_material(si) == null:
				out.append("%s has a surface without material" % m.name)
			for v: Vector3 in m.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
				if not v.is_finite():
					out.append("%s has a non-finite vertex" % m.name)
					break
		var wheel_parent: bool = m.get_parent() != node
		var wb: AABB = ((m.get_parent() as Node3D).transform * m.transform if wheel_parent else m.transform) * m.mesh.get_aabb()
		box = wb if first else box.merge(wb)
		first = false
	# Room for mirrors, a spare wheel on the tail, roof rails and antennas.
	if box.size.z > dims.length + 0.35 or box.size.x > dims.width + 0.65 or box.end.y > dims.height + 0.25:
		out.append("exceeds its envelope: %s" % box.size)
	if absf(box.position.y) > 0.015:
		out.append("does not stand on the ground (%.3f m)" % box.position.y)
	return out
