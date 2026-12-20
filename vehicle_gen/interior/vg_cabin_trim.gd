class_name VGCabinTrim
extends RefCounted
## Door panels, centre console, floor mats and roof-lining details.
##
## Door panels follow the inner trim surface (VGInteriorGenerator.inner_half_width)
## so the armrest, handle, pocket and speaker sit on the door instead of
## floating in front of it.

var g: VGInteriorGenerator
var ctx: VGBuildContext
var spec: VGInteriorSpec
var shape: VGBodyShape


func _init(gen: VGInteriorGenerator) -> void:
	g = gen
	ctx = gen.ctx
	spec = gen.spec
	shape = gen.shape


## Station ranges [start, end] of the doors on one side, front first.
func door_spans() -> Array:
	var s_bc: float = (shape.s_b0 + shape.s_b1) * 0.5
	var fa: Dictionary = shape.arches[0]
	var out: Array = [[maxf(maxf(float(fa["s"]) + float(fa["r"]) + 0.07, shape.s_cowl - 0.1) + 0.12, ctx.cabin_front_s + 0.3), s_bc - 0.04]]
	if ctx.def.door_count >= 4:
		out.append([s_bc + 0.06, minf(shape.s_door_end, float(shape.arches[1]["s"]) - 0.02) - 0.04])
	return out


## Point on the door's inner surface at (s, z), lifted by `off` into the cabin.
func on_door(s: float, z: float, side: float, off: float = 0.0) -> Vector3:
	return g.P(s, (g.inner_half_width(s, z) - off) * side, z)


# ================================================================ doors

func doors(mb: VGMeshBuilder) -> void:
	var spans: Array = door_spans()
	for side: float in [1.0, -1.0]:
		for k: int in range(spans.size()):
			var s0: float = spans[k][0]
			var s1: float = spans[k][1]
			if s1 - s0 < 0.25:
				continue
			_door(mb, s0, s1, side, k == 0, side * g.lhd_sign < 0.0 and k == 0)


func _door(mb: VGMeshBuilder, s0: float, s1: float, side: float, front: bool, driver: bool) -> void:
	var belt: float = shape.belt_z((s0 + s1) * 0.5)
	var fl: float = ctx.floor_y
	var z_arm: float = clampf(belt - 0.25, g.h_point_z + 0.17, belt - 0.12)
	var inward: Vector3 = Vector3(-side, 0, 0)
	# Shut line at the back of the door: a dark groove from sill to belt.
	var seam: Array = []
	for k: int in range(8):
		var z: float = lerpf(fl + 0.06, belt - 0.02, float(k) / 7.0)
		seam.append({"pos": on_door(s1, z, side, -0.002), "normal": inward})
	g._ext().strip(mb, seam, 0.006, 0.002, "plastic_black", false)
	# Armrest: a padded roll along the door with a rounded front.
	var a0: float = s0 + (0.07 if front else 0.05)
	var a1: float = s1 - 0.06
	var depth: float = 0.065
	var arm_y: float = INF
	for k2: int in range(6):
		var s: float = lerpf(a0, a1, float(k2) / 5.0)
		arm_y = minf(arm_y, g.inner_half_width(s, z_arm))
	var org: Vector3 = g.P(a0, (arm_y + 0.01) * side, z_arm - 0.045)
	var arm: Callable = func(t: float) -> Array:
		return VGSeatBuilder.section(depth * 0.5 + 0.005, 0.05, 0.0, [], 16 if ctx.lod == 0 else 10, 3.0)
	# Section x across the armrest (into the cabin), y up, swept rearward.
	VGSeatBuilder.sweep(mb, org + inward * (depth * 0.5), Vector3(side, 0, 0), Vector3.UP, Vector3(0, 0, 1), a1 - a0, 8, arm, 0.12, ["vinyl", "vinyl", "vinyl"])
	# A sculpted hollow under the armrest's front: the pull cup.
	var cup_s: float = a0 + 0.09
	mb.add_rounded_box("plastic_black", on_door(cup_s, z_arm + 0.007, side, depth - 0.022), Vector3(0.05, 0.014, 0.11), 0.7, 10, 4)
	# Window switches (driver: a pod of four) or a crank.
	if spec.radio or front:
		var pod_s: float = a0 + (0.2 if driver else 0.18)
		var pc: Vector3 = on_door(pod_s, z_arm + 0.008, side, depth * 0.55)
		var n_sw: int = 4 if driver else 1
		mb.add_rounded_box("interior_trim_dark", pc, Vector3(0.05, 0.012, 0.03 + 0.024 * float(n_sw)), 0.6, 8, 4)
		for q: int in range(n_sw):
			var off: float = (float(q) - float(n_sw - 1) * 0.5) * 0.024
			mb.add_rounded_box("plastic_black", pc + Vector3(0, 0.008, off), Vector3(0.016, 0.008, 0.018), 0.7, 6, 2, Basis(Vector3.RIGHT, deg_to_rad(-8.0)))
	# Inner handle in a recessed bezel, upper front of the panel.
	var hs: float = s0 + 0.1
	var hz: float = belt - 0.09
	var bez: Vector3 = on_door(hs, hz, side, 0.004)
	mb.add_rounded_box("interior_trim_dark", bez, Vector3(0.012, 0.045, 0.13), 0.6, 8, 4)
	mb.add_rounded_box("chrome" if spec.upholstery != VGInteriorSpec.Upholstery.VINYL else "plastic_black", bez + inward * 0.01 + Vector3(0, 0.0, -0.012), Vector3(0.012, 0.016, 0.085), 0.7, 8, 4)
	# Lock knob on the sill, at the back of the window.
	var lk: Vector3 = on_door(s1 - 0.08, belt + 0.01, side, 0.03)
	mb.add_tube("chrome" if ctx.def.appearance.seat_trim == 2 else "plastic_black", PackedVector3Array([lk, lk + Vector3(0, 0.022, 0)]), 0.0045, 8)
	# Map pocket along the bottom: a lip with a dark opening behind it.
	var p0: float = s0 + 0.06
	var p1: float = minf(s1 - 0.1, s0 + 0.48)
	if p1 - p0 > 0.15:
		var pz: float = fl + 0.2
		var py: float = g.inner_half_width((p0 + p1) * 0.5, pz)
		mb.add_rounded_box("interior_plastic", g.P((p0 + p1) * 0.5, (py - 0.028) * side, pz), Vector3(0.022, 0.09, p1 - p0), 0.5, 10, 4)
		mb.add_rounded_box("plastic_black", g.P((p0 + p1) * 0.5, (py - 0.012) * side, pz + 0.03), Vector3(0.012, 0.035, p1 - p0 - 0.02), 0.5, 8, 2)
	# Speaker: grille ring and dark mesh, forward and low.
	var ss: float = s0 + (0.17 if front else 0.15)
	var sz: float = fl + (0.31 if front else 0.28)
	var sp: Vector3 = on_door(ss, sz, side, 0.003)
	var r: float = 0.065 if front else 0.055
	g._disc(mb, "plastic_black", sp, inward, Vector3(0, 0, 1), Vector3.UP, r, r, 24)
	var ring: PackedVector3Array = PackedVector3Array()
	for k3: int in range(29):
		var a: float = TAU * float(k3) / 28.0
		ring.append(sp + Vector3(0, sin(a), cos(a)) * (r + 0.004))
	mb.add_tube("interior_trim_dark", ring, 0.0045, 6, true, false)
	for k4: int in range(5):
		var y: float = -r * 0.6 + r * 0.3 * float(k4)
		var hw: float = sqrt(maxf(r * r - y * y, 0.0)) * 0.9
		mb.add_tube("interior_trim_dark", PackedVector3Array([sp + inward * 0.002 + Vector3(0, y, -hw), sp + inward * 0.002 + Vector3(0, y, hw)]), 0.0015, 4)
	# Sill scuff plate under the door.
	var sill: Array = []
	for k5: int in range(6):
		var s2: float = lerpf(s0 - 0.02, s1 + 0.02, float(k5) / 5.0)
		sill.append({"pos": on_door(s2, fl + 0.045, side, 0.012), "normal": inward})
	g._ext().strip(mb, sill, 0.05, 0.012, "interior_trim_dark")


# ================================================================ console

func console(mb: VGMeshBuilder) -> void:
	var s0: float = g.s_dash_face + 0.1
	var s1: float = ctx.front_seat_s + 0.22
	var fl: float = ctx.floor_y
	var top_z: float = fl + 0.2
	var w: float = 0.2
	# Body: a rounded section swept from the stack to between the seats,
	# falling a little toward the back.
	var body: Callable = func(t: float) -> Array:
		return VGSeatBuilder.section(w * 0.5 * lerpf(1.08, 0.96, t), lerpf(top_z - fl + 0.04, top_z - fl, smoothstep(0.0, 0.3, t)), 0.0, [], 16 if ctx.lod == 0 else 8, 5.0)
	VGSeatBuilder.sweep(mb, g.P(s0, 0, fl - 0.01), Vector3.RIGHT, Vector3.UP, Vector3(0, 0, 1), s1 - s0, 10, body, 0.04, ["interior_plastic", "interior_plastic", "interior_plastic"])
	var top: float = top_z - 0.01
	# Selector.
	var sh_s: float = s0 + 0.14
	if spec.transmission == VGInteriorSpec.Transmission.MANUAL:
		# Leather gaiter: a soft cone from a square bezel to the lever.
		mb.add_rounded_box("interior_trim_dark", g.P(sh_s, 0, top + 0.004), Vector3(0.11, 0.012, 0.13), 0.5, 10, 4)
		var boot: Callable = func(t: float) -> Array:
			return VGSeatBuilder.section(lerpf(0.045, 0.012, t) , 0.02, 0.0, [], 14, 2.0)
		var gaiter_axis: Vector3 = Vector3(0, 1, -0.1).normalized()
		VGSeatBuilder.sweep(mb, g.P(sh_s, 0, top + 0.01) - Vector3(0, 0, 0.0), Vector3.RIGHT, Vector3(0, 0, 1), gaiter_axis, 0.08, 6, boot, 0.0, ["vinyl", "vinyl", "vinyl"])
		var lever_top: Vector3 = g.P(sh_s - 0.03, 0, top + 0.17)
		mb.add_tube("metal_dark", PackedVector3Array([g.P(sh_s, 0, top + 0.08), lever_top]), 0.007, 8)
		mb.add_rounded_box("plastic_black", lever_top + Vector3(0, 0.02, 0), Vector3(0.045, 0.045, 0.045), 0.95, 12, 6)
	elif spec.transmission == VGInteriorSpec.Transmission.AUTOMATIC:
		# Gate plate with its slot and the P R N D lamps, lever with a button.
		mb.add_rounded_box("interior_trim_dark", g.P(sh_s, 0, top + 0.006), Vector3(0.085, 0.012, 0.2), 0.5, 10, 4)
		mb.add_rounded_box("plastic_black", g.P(sh_s, 0, top + 0.012), Vector3(0.012, 0.004, 0.13), 0.6, 6, 2)
		for k: int in range(4):
			mb.add_rounded_box("interior_plastic_light", g.P(sh_s - 0.055 + 0.035 * float(k), 0.025, top + 0.0125), Vector3(0.008, 0.002, 0.008), 0.5, 4, 2)
		var lv0: Vector3 = g.P(sh_s - 0.03, 0, top + 0.012)
		var lv1: Vector3 = lv0 + Vector3(0, 0.12, -0.015)
		mb.add_tube("interior_trim_dark", PackedVector3Array([lv0, lv1]), 0.009, 10)
		mb.add_rounded_box("vinyl", lv1 + Vector3(0, 0.025, 0), Vector3(0.04, 0.065, 0.055), 0.85, 12, 6)
		mb.add_rounded_box("chrome", lv1 + Vector3(-0.022, 0.04, 0), Vector3(0.006, 0.014, 0.014), 0.6, 6, 2)
	# Handbrake: lever with a grip, folded down beside the selector.
	if true:
		var hb: Vector3 = g.P(sh_s + 0.24, 0.0, top + 0.008)
		mb.add_rounded_box("plastic_black", hb + Vector3(0, 0.002, 0.03), Vector3(0.05, 0.012, 0.16), 0.5, 8, 4)
		var tilt: Basis = Basis(Vector3.RIGHT, deg_to_rad(-14.0))
		mb.add_rounded_box("interior_trim_dark", hb + Vector3(0, 0.03, 0.02), Vector3(0.032, 0.03, 0.2), 0.8, 10, 4, tilt)
		mb.add_rounded_box("vinyl", hb + Vector3(0, 0.05, -0.06), Vector3(0.036, 0.036, 0.1), 0.9, 10, 6, tilt)
		mb.add_tube("chrome", PackedVector3Array([hb + Vector3(0, 0.05, -0.115), hb + Vector3(0, 0.05, -0.122)]), 0.007, 10)
	# Cup holders sunk into the top.
	for k2: int in range(2):
		var cp: Vector3 = g.P(sh_s + 0.43 + float(k2) * 0.085, 0.0, top + 0.002)
		var rim: PackedVector3Array = PackedVector3Array()
		for k3: int in range(21):
			var a: float = TAU * float(k3) / 20.0
			rim.append(cp + Vector3(cos(a), 0, sin(a)) * 0.038)
		mb.add_tube("interior_trim_dark", rim, 0.004, 6, true, false)
		g._disc(mb, "plastic_black", cp + Vector3(0, 0.001, 0), Vector3.UP, Vector3.RIGHT, Vector3(0, 0, 1), 0.036, 0.036, 16)
	# Armrest lid with a seam round its edge.
	if s1 - (sh_s + 0.55) > 0.1:
		var lid_c: Vector3 = g.P(s1 - 0.16, 0, top + 0.045)
		mb.add_rounded_box("plastic_black", lid_c - Vector3(0, 0.012, 0), Vector3(w * 0.96, 0.04, 0.3), 0.5, 12, 4)
		mb.add_rounded_box("vinyl", lid_c, Vector3(w * 0.93, 0.055, 0.29), 0.7, 14, 6)


# ================================================================ floor

func floor_mats(mb: VGMeshBuilder) -> void:
	var fl: float = ctx.floor_y
	var slot: String = "rubber" if ctx.def.body.architecture in [VGBodyProfile.Architecture.PICKUP, VGBodyProfile.Architecture.BOX_TRUCK, VGBodyProfile.Architecture.VAN] else "interior_trim_dark"
	var front_toe: float = g.s_dash_face - 0.25 + 0.38
	var spans: Array = [[front_toe, ctx.front_seat_s - 0.5, 0.46]]
	if spec.seat_rows >= 2:
		spans.append([ctx.front_seat_s + 0.14, ctx.rear_seat_s - 0.48, 0.44])
	for sp: Array in spans:
		var s0: float = sp[0]
		var s1: float = sp[1]
		if s1 - s0 < 0.15:
			continue
		for side: float in [1.0, -1.0]:
			var w: float = minf(float(sp[2]) * 0.5 - 0.02, (g.inner_half_width((s0 + s1) * 0.5, fl + 0.05) - 0.22) * 0.5 + 0.12)
			var yc: float = side * (0.2 + w + 0.01)
			if absf(yc) + w > g.inner_half_width((s0 + s1) * 0.5, fl + 0.05) - 0.02:
				yc = side * (g.inner_half_width((s0 + s1) * 0.5, fl + 0.05) - 0.03 - w)
			var c: Vector3 = g.P((s0 + s1) * 0.5, yc, fl + 0.006)
			mb.add_rounded_box(slot, c, Vector3(w * 2.0, 0.008, s1 - s0), 0.4, 12, 2)
			if slot == "rubber": # moulded ribs
				for k: int in range(5):
					mb.add_rounded_box("rubber", c + Vector3(0, 0.005, lerpf(-(s1 - s0) * 0.35, (s1 - s0) * 0.35, float(k) / 4.0)), Vector3(w * 1.7, 0.004, 0.012), 0.6, 6, 2)


# ================================================================ roof

func roof(mb: VGMeshBuilder) -> void:
	# Rear-view mirror on a stalk from the windshield top.
	var s_m: float = shape.s_ws1 - 0.04
	var top: Vector3 = (shape.top_point(s_m, 0.0)["pos"] as Vector3) - Vector3(0, 0.035, 0)
	mb.add_rounded_box("interior_trim_dark", top + Vector3(0, 0.005, 0), Vector3(0.05, 0.02, 0.06), 0.7, 8, 4)
	var head: Vector3 = top + Vector3(0, -0.07, 0.05)
	mb.add_tube("interior_trim_dark", PackedVector3Array([top, head]), 0.008, 8)
	mb.add_rounded_box("plastic_black", head, Vector3(0.25, 0.07, 0.035), 0.85, 16, 6, Basis(Vector3.RIGHT, deg_to_rad(-6.0)))
	mb.add_rounded_box("mirror_glass", head + Vector3(0, -0.002, 0.016), Vector3(0.23, 0.054, 0.004), 0.85, 14, 2, Basis(Vector3.RIGHT, deg_to_rad(-6.0)))
	# Sun visors with a vanity mirror, clip and hinge rod.
	for side: float in [1.0, -1.0]:
		var vs: float = shape.s_roof_front + 0.13
		var vy: float = side * shape.half_w * 0.36
		var lowest: float = INF
		for ds: float in [-0.1, 0.0, 0.1]:
			for dy: float in [-0.19, 0.19]:
				lowest = minf(lowest, g._headliner_z(vs + ds, vy + dy))
		var vp: Vector3 = (shape.top_point(vs, vy)["pos"] as Vector3)
		vp.y = lowest - 0.022
		var b: Basis = Basis(Vector3.RIGHT, deg_to_rad(-8.0))
		mb.add_rounded_box("headliner", vp, Vector3(0.36, 0.022, 0.16), 0.7, 14, 4, b)
		mb.add_rounded_box("interior_trim_dark", vp + b * Vector3(0, -0.012, 0.01), Vector3(0.12, 0.003, 0.06), 0.6, 8, 2, b)
		mb.add_rounded_box("mirror_glass", vp + b * Vector3(0, -0.0135, 0.01), Vector3(0.11, 0.002, 0.05), 0.5, 6, 2, b)
		var inner_end: Vector3 = vp + Vector3(-side * 0.2, 0.004, -0.05)
		mb.add_rounded_box("interior_trim_dark", inner_end, Vector3(0.025, 0.02, 0.025), 0.6, 6, 4)
		mb.add_tube("interior_trim_dark", PackedVector3Array([vp + Vector3(side * 0.17, 0.0, -0.06), vp + Vector3(side * 0.22, 0.012, -0.06)]), 0.006, 6)
		# Grab handles over the passenger doors: a U bar on two pivots.
		for gs: float in [ctx.front_seat_s - 0.05, ctx.rear_seat_s - 0.05]:
			if side * g.lhd_sign < 0.0 and gs == ctx.front_seat_s - 0.05:
				continue
			if spec.seat_rows < 2 and gs == ctx.rear_seat_s - 0.05:
				continue
			var row: float = float(VGBodyShape.ROW_P3) + 0.5
			var gp: Dictionary = shape.sample(gs, row, side)
			var n: Vector3 = gp["normal"]
			var base: Vector3 = (gp["pos"] as Vector3) - n * 0.045
			var bar: PackedVector3Array = PackedVector3Array()
			for k: int in range(9):
				var t: float = float(k) / 8.0
				var dz: float = lerpf(-0.08, 0.08, t)
				var out: float = 0.032 * sin(t * PI) + 0.008
				bar.append(base + Vector3(0, 0, dz) - n * out)
			mb.add_tube("interior_plastic", bar, 0.009, 8)
	# Dome light: housing and diffuser, with a switch.
	var s_dl: float = (ctx.front_seat_s + ctx.rear_seat_s) * 0.5 if spec.seat_rows >= 2 else ctx.front_seat_s - 0.1
	var dl: Vector3 = g.P(s_dl, 0.0, g._headliner_z(s_dl, 0.0))
	mb.add_rounded_box("interior_trim_dark", dl - Vector3(0, 0.006, 0), Vector3(0.18, 0.014, 0.1), 0.6, 10, 4)
	mb.add_rounded_box("lamp_clear", dl - Vector3(0, 0.012, 0), Vector3(0.14, 0.008, 0.07), 0.8, 10, 2)
	mb.add_rounded_box("plastic_black", dl - Vector3(0, 0.012, -0.042), Vector3(0.02, 0.008, 0.01), 0.6, 4, 2)
