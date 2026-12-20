extends SceneTree
## Realism probe: measures the body a seed really builds and sets it against
## real vehicles (docs/reference/real_vehicles.json).
## generation_inspector.gd answers "is it broken?"; this answers "is it
## proportioned and surfaced like a production vehicle?".
##
## Measure (headless):
##   Godot --headless --path . -s res://tools/realism_probe.gd -- [only=sedan,van] [seeds=1-4] [out=run1]
## Render (needs a window): flat side / front / rear / top plus two long-lens
## three-quarter views, so perspective does not distort the proportions.
##   Godot --path . -s res://tools/realism_probe.gd -- render=sedan:1,van:2 [mode=paint|clay|zebra] [crowned=0|1] [out=run1]
## clay and zebra hide the parts and show the painted skin alone; zebra stripes
## kink where the surface has a crease or a break in curvature.
##
## Vehicles are VGShowcaseQC.candidate(class, seed), as in the inspector.
## Output: test_output/realism/<out>/. Writes nowhere else.

const REFERENCE: String = "res://docs/reference/real_vehicles.json"
const ZEBRA: String = "shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec3 r = reflect(-VIEW, normalize(NORMAL));
	vec3 w = (INV_VIEW_MATRIX * vec4(r, 0.0)).xyz;
	float a = atan(w.y, length(w.xz)) * 26.0;
	float e = fwidth(a);
	ALBEDO = vec3(mix(0.04, 0.95, smoothstep(-e, e, sin(a))));
}"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var out: String = VGShotRenderer.out_dir("res://test_output/realism/" + String(args.get("out", "latest")))
	if args.has("render"):
		await _render(args, out)
	else:
		_measure_all(args, out)
	quit()


# --------------------------------------------------------------- measure

func _measure_all(args: Dictionary, out: String) -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE))
	var archs: PackedStringArray = String(args["only"]).split(",") if args.has("only") else VGArchetypes.ids()
	var report: Dictionary = {}
	for arch: String in archs:
		var runs: Array = []
		for s: int in _seeds(String(args.get("seeds", "1-4"))):
			var d: VehicleDefinition = VGShowcaseQC.resolve(_candidate(arch, s, args))
			var m: Dictionary = measure(d)
			m["seed"] = s
			runs.append(m)
		report[arch] = {"seeds": runs, "real": _compare(arch, runs, ref)}
		_print_class(arch, report[arch]["real"])
	var f: FileAccess = FileAccess.open(out.path_join("realism.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	print("[realism] ", out.path_join("realism.json"))


## crowned=1 / crowned=0 forces the new or the old body surface.
static func _candidate(arch: String, s: int, args: Dictionary) -> VehicleDefinition:
	var d: VehicleDefinition = VGShowcaseQC.candidate(arch, s)
	if args.has("crowned"):
		d.ensure_complete()
		d.surface.crowned = String(args["crowned"]) == "1"
	return d


static func _seeds(spec: String) -> Array[int]:
	var out: Array[int] = []
	for part: String in spec.split(","):
		var r: PackedStringArray = part.split("-")
		for s: int in range(int(r[0]), int(r[r.size() - 1]) + 1):
			out.append(s)
	return out


## Metres, degrees and shares, taken from the built shape rather than from the
## definition (fillets, end bulges and clamps all move the result).
static func measure(d: VehicleDefinition) -> Dictionary:
	var sh: VGBodyShape = VGBodyShape.new(d.dimensions, d.body, d.wheels, 0.5, d.surface)
	var dm: VGDimensions = d.dimensions
	var tire: float = 2.0 * d.wheels.tire_radius()
	var cowl: float = sh.s_cowl + sh.end_bulge # from the bumper tip
	var mid: float = (sh.s_side0 + sh.s_side1) * 0.5
	var sec: PackedVector2Array = sh.section_half(mid)
	var belt: Vector2 = sec[VGBodyShape.ROW_BELT]
	var p3: Vector2 = sec[VGBodyShape.ROW_P3]
	var m: Dictionary = {
		"length": dm.length, "width": dm.width, "height": dm.height, "wheelbase": dm.wheelbase,
		"track_front": dm.track_front, "track_rear": dm.track_rear, "ground_clearance": dm.ground_clearance,
		"tire_diameter": tire,
		"wheelbase_share": dm.wheelbase / dm.length, "width_height": dm.width / dm.height,
		"front_overhang_share": dm.front_overhang / dm.length,
		"rear_overhang_share": dm.rear_overhang() / dm.length,
		"tire_height_share": tire / sh.H,
		"cowl_share": cowl / dm.length,
		"dash_to_axle_m": sh.s_cowl - sh.front_axle_s(),
		"windshield_deg": _slope(sh, sh.s_cowl, sh.s_roof_front),
		"hood_deg": _slope(sh, sh.s_hood, sh.s_cowl),
		"belt_share": belt.y / sh.H,
		"side_glass_m": sec[VGBodyShape.ROW_SIDE_GLASS_HI].y - sec[VGBodyShape.ROW_SIDE_GLASS_LO].y,
		"tumblehome_deg": rad_to_deg(atan2(belt.x - p3.x, p3.y - belt.y)),
	}
	# Cabin at its base: windshield foot to backlight foot (tail on two-box cars).
	var cabin_end: float = sh.s_deck_end if sh.is_two_box else sh.s_deck_front
	m["greenhouse_share"] = (cabin_end - sh.s_cowl) / dm.length
	if not sh.is_chassis_cab:
		m["backlight_deg"] = absf(_slope(sh, sh.s_roof_rear, sh.s_bl1 if sh.is_two_box else sh.s_deck_front))
	# How far the door skin bows out between the arches, seen from above, and
	# between sill and belt, seen from the end. 0 = a straight extrusion.
	# Taken between the points where the fender and haunch swells have faded out,
	# otherwise the swells hide the (missing) bow of the door itself.
	var reach: float = 1.0 if d.surface.crowned else maxf(d.surface.swell_length, 1.0)
	var s0: float = float(sh.arches[0]["s"]) + float(sh.arches[0]["r"]) * reach + 0.02
	var s1: float = float(sh.arches[1]["s"]) - float(sh.arches[1]["r"]) * reach - 0.02
	if sh.is_chassis_cab:
		s1 = sh.s_cab_end - 0.05
	var z_mid: float = lerpf(sec[0].y, belt.y, 0.6)
	m["door_plan_bow_mm"] = 1000.0 * (sh.half_width_at((s0 + s1) * 0.5, z_mid) - 0.5 * (sh.half_width_at(s0, z_mid) + sh.half_width_at(s1, z_mid)))
	var bow: float = 0.0
	for r: int in range(VGBodyShape.ROW_BELT + 1):
		var t: float = (sec[r].y - sec[0].y) / maxf(belt.y - sec[0].y, 0.01)
		bow = maxf(bow, sec[r].x - lerpf(sec[0].x, belt.x, t))
	m["door_section_bow_mm"] = bow * 1000.0
	# Share of the centreline (nose to tail) that is dead straight: below
	# 0.02 1/m of curvature, i.e. a radius over 50 m. Sheet metal is never flat.
	var flat: float = 0.0
	var total: float = 0.0
	var h: float = 0.04
	var s: float = 0.08
	var end: float = (sh.s_bed0 if sh.has_bed else sh.L) - 0.08
	while s < end:
		var d1: float = (_skin_z(sh, s + h) - _skin_z(sh, s - h)) / (2.0 * h)
		var d2: float = (_skin_z(sh, s + h) - 2.0 * _skin_z(sh, s) + _skin_z(sh, s - h)) / (h * h)
		var arc: float = sqrt(1.0 + d1 * d1)
		total += arc
		if absf(d2) / pow(arc, 3.0) < 0.02:
			flat += arc
		s += 0.02
	m["straight_top_share"] = flat / maxf(total, 0.01)
	m.merge(_ripples(sh))
	return m


## Height of the built skin on the centreline (hood bulge included).
static func _skin_z(sh: VGBodyShape, s: float) -> float:
	return sh.section_half(s)[VGBodyShape.ROWS - 1].y


## Ripples on the body side: how often the curvature changes sign (bulging to
## hollow and back) per vertical cut and per level lengthwise cut. Curvature under
## 0.15 1/m (a 6.7 m radius) is ignored. A calm panel scores 0. The lengthwise
## cuts skip wheel openings and whatever lies above the belt, and use 8 cm
## steps: finer ones pick up the facets between mesh rows.
static func _ripples(sh: VGBodyShape) -> Dictionary:
	var end: float = minf(sh.L, sh.s_cab_end)
	var up: float = 0.0
	var n: int = 0
	var st: float = 0.12
	while st < end - 0.12:
		var lo: float = maxf(sh.c_lo.eval(st), sh.arch_bottom_z(st)) + 0.03
		var hi: float = sh.belt_z(st) - 0.02
		if hi - lo > 0.15:
			up += _flips(func(z: float) -> float: return sh.half_width_at(st, z), lo, hi, 0.02)
			n += 1
		st += 0.1
	var along: float = 0.0
	var cuts: Array[float] = [0.35, 0.45, 0.55, 0.65, 0.75, 0.85]
	var mid: float = (sh.front_axle_s() + minf(sh.rear_axle_s(), end)) * 0.5
	var z_lo: float = sh.c_lo.eval(mid)
	var z_hi: float = sh.belt_z(mid)
	for c: float in cuts:
		var z: float = lerpf(z_lo, z_hi, c)
		along += _flips(func(s: float) -> float:
			var open: bool = z > maxf(sh.c_lo.eval(s), sh.arch_bottom_z(s)) + 0.01 and z < sh.belt_z(s) - 0.01
			return sh.half_width_at(s, z) if open else NAN, 0.45, end - 0.45, 0.08)
	return {"ripples_vertical": up / maxf(n, 1), "ripples_lengthwise": along / cuts.size()}


static func _flips(f: Callable, a: float, b: float, e: float) -> int:
	var last: int = 0
	var count: int = 0
	var x: float = a + e
	while x < b - e:
		var k: float = (f.call(x + e) - 2.0 * f.call(x) + f.call(x - e)) / (e * e)
		if not is_nan(k) and absf(k) >= 0.15:
			var now: int = 1 if k > 0.0 else -1
			if last != 0 and now != last:
				count += 1
			last = now
		x += e * 0.5
	return count


## Angle from horizontal of the middle half of a centreline run.
static func _slope(sh: VGBodyShape, a: float, b: float) -> float:
	var s0: float = lerpf(a, b, 0.25)
	var s1: float = lerpf(a, b, 0.75)
	return rad_to_deg(atan2(sh.c_top.eval(s1) - sh.c_top.eval(s0), s1 - s0))


static func _compare(arch: String, runs: Array, ref: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var cars: Array = ref["published"].get(arch, []).duplicate(true)
	for c: Dictionary in cars: # derived shares from published figures
		if c.has("wheelbase") and c.has("length"):
			c["wheelbase_share"] = c["wheelbase"] / c["length"]
		if c.has("width") and c.has("height"):
			c["width_height"] = c["width"] / c["height"]
	for k: String in runs[0]:
		if k == "seed":
			continue
		var lo: float = INF
		var hi: float = -INF
		for r: Dictionary in runs:
			lo = minf(lo, r.get(k, INF))
			hi = maxf(hi, r.get(k, -INF))
		var row: Dictionary = {"built": [lo, hi]}
		var known: Array = cars.filter(func(c: Dictionary) -> bool: return c.has(k))
		if not known.is_empty():
			var v: Array = known.map(func(c: Dictionary) -> float: return c[k])
			row["published"] = [v.min(), v.max()]
			# 4 % either side: trims and model choice, not style.
			row["miss"] = _miss(lo, hi, float(v.min()) * 0.96, float(v.max()) * 1.04)
		elif (ref["estimated"].get(arch, {}) as Dictionary).has(k):
			var e: Array = ref["estimated"][arch][k]
			row["estimated"] = e
			row["miss"] = _miss(lo, hi, e[0], e[1])
		out[k] = row
	return out


static func _miss(lo: float, hi: float, a: float, b: float) -> String:
	if hi < a:
		return "low"
	if lo > b:
		return "high"
	return "some seeds" if lo < a or hi > b else ""


static func _print_class(arch: String, rows: Dictionary) -> void:
	print("[realism] ", arch)
	for k: String in rows:
		var r: Dictionary = rows[k]
		var kind: String = "published" if r.has("published") else "estimated"
		if r.has(kind):
			print("  %-22s built %8.3f .. %8.3f   %s %8.3f .. %8.3f   %s" % [k, r["built"][0], r["built"][1], kind, r[kind][0], r[kind][1], String(r["miss"]).to_upper()])


# ---------------------------------------------------------------- render

func _render(args: Dictionary, out: String) -> void:
	var mode: String = String(args.get("mode", "paint"))
	var shots: VGShotRenderer = VGShotRenderer.new(self, Vector2i(1280, 720))
	for id: String in String(args["render"]).split(",", false):
		var arch: String = id.get_slice(":", 0)
		var s: int = int(id.get_slice(":", 1))
		shots.show_vehicle(_candidate(arch, s, args), s)
		if mode != "paint":
			_bare_skin(shots.vehicle, mode)
		var dm: VGDimensions = shots.ctx.def.dimensions
		var c: Vector3 = Vector3(0, dm.height * 0.5, 0)
		var wide: float = maxf(dm.length * 1.08 * 9.0 / 16.0, dm.height * 1.15)
		var images: Array[Image] = []
		images.append(await _shot(shots, c + Vector3(20, 0, 0), c, wide))
		images.append(await _shot(shots, c + Vector3(0, 0, -20), c, dm.height * 1.25))
		images.append(await _shot(shots, c + Vector3(0, 0, 20), c, dm.height * 1.25))
		images.append(await _shot(shots, c + Vector3(0, 20, 0), c, wide, Vector3(-1, 0, 0)))
		# The reference photos are front-left three-quarter views at eye level.
		var far: float = maxf(dm.length, dm.height * 2.2) * 2.9
		images.append(await _shot(shots, c + Vector3(-0.62 * far, 0.9, -0.78 * far), c, 0.0))
		images.append(await _shot(shots, c + Vector3(0.62 * far, 0.9, 0.78 * far), c, 0.0))
		var path: String = out.path_join("%s_%d_%s.png" % [arch, s, mode])
		VGShotRenderer.contact_sheet(images, 2, Vector2i(960, 540)).save_png(path)
		print("[realism] ", path)


## size > 0: flat (orthographic) view that many metres tall; 0: long lens.
func _shot(shots: VGShotRenderer, pos: Vector3, target: Vector3, size: float, up: Vector3 = Vector3.UP) -> Image:
	shots.cam.projection = Camera3D.PROJECTION_ORTHOGONAL if size > 0.0 else Camera3D.PROJECTION_PERSPECTIVE
	if size > 0.0:
		shots.cam.size = size
	else:
		shots.cam.fov = 16.0
	shots.cam.global_position = pos
	shots.cam.look_at(target, up)
	shots.cabin_light.visible = false
	for k: int in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


static func _bare_skin(vehicle: Node3D, mode: String) -> void:
	for part: String in ["Exterior", "Interior"]:
		var n: Node3D = vehicle.get_node_or_null(part) as Node3D
		if n != null:
			n.visible = false
	var mat: Material
	if mode == "zebra":
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = Shader.new()
		sm.shader.code = ZEBRA
		mat = sm
	else:
		var st: StandardMaterial3D = StandardMaterial3D.new()
		st.albedo_color = Color(0.62, 0.58, 0.54)
		st.roughness = 0.45
		mat = st
	var body: MeshInstance3D = vehicle.get_node("Body") as MeshInstance3D
	for si: int in range(body.mesh.get_surface_count()):
		if String(body.mesh.surface_get_name(si)).begins_with("paint"):
			body.set_surface_override_material(si, mat)
