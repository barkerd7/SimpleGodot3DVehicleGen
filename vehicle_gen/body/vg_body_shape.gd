class_name VGBodyShape
extends RefCounted
## Analytic body shell: longitudinal profile curves + cross-section rule.
##
## Coordinate frames
##   Body frame: s = distance from front bumper (m), y = lateral half-width
##   (m, + = right), z = height above ground (m).
##   Vehicle frame (Godot): X = right, Y = up, -Z = forward. Origin on the
##   ground at mid-length. to_vehicle() converts.
##
## The half cross-section at station s is a fixed-topology chain of rows:
##   rows [0 .. ROW_BELT]            lower body, rocker (or arch edge) -> beltline
##   rows [ROW_BELT .. ROW_P3]       upper side: shoulder band, side glass zone, frame
##   rows [ROW_P3 .. ROW_TOP]        crown: frame band, then hood/roof/glass to centerline
## Because topology is fixed, window and trim regions are simply row/station
## ranges and every edge between materials lies exactly on grid lines.

const N_LOWER: int = 16
const ROW_BELT: int = N_LOWER
const ROW_SHOULDER: int = N_LOWER + 1 # end of belt molding band
const ROW_SIDE_GLASS_LO: int = N_LOWER + 2
const ROW_SIDE_GLASS_HI: int = N_LOWER + 7
const ROW_P3: int = N_LOWER + 8
const ROW_CROWN_GLASS_LO: int = N_LOWER + 9
const N_CROWN_INNER: int = 8
const ROW_TOP: int = ROW_CROWN_GLASS_LO + N_CROWN_INNER
const ROWS: int = ROW_TOP + 1

var dims: VGDimensions
var prof: VGBodyProfile
var surf: VGSurfaceDesign
var wheel: VGWheelSpec
## Surface-region boundaries (body frame, m): front fender -> doors at
## s_reg_front, doors -> rear quarter at s_reg_rear (see VGSurfaceDesign).
var s_reg_front: float = 0.0
var s_reg_rear: float = 0.0
const REGION_BLEND: float = 0.22
var L: float
## How far each end face bulges past the loft end (s = 0 / s = L).
var end_bulge: float = 0.0
var H: float
var W: float
var half_w: float

var c_top: VGProfileCurve
var c_gs: VGProfileCurve
var s_bl1_frame: float # end of the rubber surround below the backlight (arc length = glass_frame)
var tail_dz0: float # crown height (top minus glass side) where a two-box roof turns down
var c_belt: VGProfileCurve
var c_lo: VGProfileCurve
var c_wg: VGProfileCurve

## Arch descriptors: {s, z, r}
var arches: Array[Dictionary] = []
## Flare displacement (m) and reach (m) from the arch edge, per arch profile.
var arch_flare_amt: float = 0.0
var arch_flare_zone: float = 0.12
## Key stations (meters)
var s_hood: float
var s_cowl: float
var s_roof_front: float
var s_roof_rear: float
var s_deck_front: float
var s_deck_end: float
var s_ws0: float
var s_ws1: float
var s_bl0: float
var s_bl1: float
var s_side0: float
var s_side1: float
var s_b0: float
var s_b1: float
## Rear edge of the rearmost door's window (the window itself may run on as a quarter light).
var s_door_end: float
## Thin upright bars in the side glass: Vector2(centre, width).
var dividers: Array[Vector2] = []
## Leaning window edges: Vector3(station, shift at the belt, shift at the roof edge).
var leans: Array[Vector3] = []
const PILLAR_MIN: float = 0.10 # least painted width of the last pillar
const SIDE_FRAME: float = 0.02 # black surround at the ends of the side glass

var stations: PackedFloat32Array = PackedFloat32Array()
## grid[i] = PackedVector3Array of full-section points (vehicle frame)
var grid: Array = []
var grid_normals: Array = []
var detail: float = 1.0
## Two-box (hatchback / wagon / SUV / van): roof runs into a rear hatch.
var is_two_box: bool = false
## Open load bed (pickup, box-truck chassis): crown cells removed over [s_bed0, s_bed1].
var has_bed: bool = false
var s_bed0: float = 0.0
var s_bed1: float = 0.0
## Chassis cab (box truck): the body shell ends at s_cab_end behind the cab;
## the load body sits on an exposed chassis (see VGBedGenerator).
var is_chassis_cab: bool = false
var s_cab_end: float = 0.0
var cab_wall: bool = false
const CAB_GAP: float = 0.03
var extra_pillars: Array[float] = [] # centers of additional side pillars


func _init(d: VGDimensions, p: VGBodyProfile, w: VGWheelSpec, geometry_detail: float = 1.0, surface: VGSurfaceDesign = null) -> void:
	dims = d
	prof = p
	surf = surface if surface != null else VGSurfaceDesign.from_body(p)
	wheel = w
	detail = geometry_detail
	H = d.height * p.cab_height_ratio
	W = d.width * p.cab_width_ratio
	half_w = W * 0.5
	# The end faces bulge past the loft ends (bumper + face crown). Shrink the
	# loft so the overall length, bulges included, equals dimensions.length.
	L = d.length
	_build_curves()
	end_bulge = 0.0
	for e: int in [0, 1]:
		var zl: float = c_lo.eval(0.0 if e == 0 else L)
		var zt: float = c_top.eval(0.0 if e == 0 else L)
		for k: int in range(25):
			end_bulge = maxf(end_bulge, face_offset(e, lerpf(zl, zt, k / 24.0), 0.0))
	if surf.crowned: # the bumper ledge is added once the fascia is laid out
		end_bulge += p.bumper_protrusion
	L = d.length - 2.0 * end_bulge
	_build_curves()
	_build_arches()
	if surf.crowned:
		crowned = VGCrownedSection.new(self)
	_build_stations()
	_build_grid()


# ---------------------------------------------------------------- curves

func _build_curves() -> void:
	var p: VGBodyProfile = prof
	s_hood = p.hood_start * L
	s_cowl = p.cowl * L
	s_roof_front = p.roof_front * L
	s_roof_rear = p.roof_rear * L
	s_deck_front = p.deck_front * L
	s_deck_end = p.deck_end * L
	var z_nose: float = p.nose_height * H
	var z_hood_f: float = p.hood_front_height * H
	var z_cowl: float = p.cowl_height * H
	var z_deck: float = p.deck_height * H
	var z_tail: float = p.tail_height * H
	var cr: bool = surf.crowned
	# The roof arch rises above its knots: lower them so the height still holds.
	var z_roof: float = H - (surf.roof_arch * 0.9 if cr else 0.0)
	var z_roof_side: float = p.roof_side_height * H - (surf.roof_arch * 0.9 if cr else 0.0)
	var z_belt: float = p.beltline_height * H
	is_two_box = p.architecture == VGBodyProfile.Architecture.TWO_BOX or p.architecture == VGBodyProfile.Architecture.WAGON or p.architecture == VGBodyProfile.Architecture.VAN
	has_bed = p.architecture == VGBodyProfile.Architecture.PICKUP or p.architecture == VGBodyProfile.Architecture.BOX_TRUCK
	if has_bed:
		s_bed0 = s_deck_front + 0.05
		# Tailgate thickness, plus room for the rounded rear corners so the tail
		# lamps on the corners stay behind the tailgate inner wall.
		s_bed1 = L - 0.055 - p.rear_plan_radius * 0.6
	is_chassis_cab = p.architecture == VGBodyProfile.Architecture.BOX_TRUCK
	# Pickups: the cab always ends in an upright wall with its own window
	# (VGBodyGenerator._emit_pickup_cab_back); the bed starts behind a small gap.
	cab_wall = cr and p.architecture == VGBodyProfile.Architecture.PICKUP
	if cab_wall:
		s_deck_front = s_roof_rear + CAB_GAP
		s_bed0 = s_deck_front + 0.05
	s_cab_end = s_bed0 if is_chassis_cab else L

	# The windshield meets the roof in a tight header bend on the crowned body;
	# a long one there makes the roof dome over the glass.
	var r_header: float = minf(p.roof_front_radius * 0.45, 0.11) if cr else p.roof_front_radius

	# Centerline top (side silhouette).
	var kt: PackedVector2Array = PackedVector2Array()
	var rt: PackedFloat32Array = PackedFloat32Array()
	kt.append(Vector2(0.0, z_nose)); rt.append(0.0)
	kt.append(Vector2(s_hood, z_hood_f)); rt.append(p.nose_radius)
	kt.append(Vector2(s_cowl, z_cowl)); rt.append(p.cowl_radius)
	kt.append(Vector2(s_roof_front, z_roof)); rt.append(r_header)
	kt.append(Vector2(s_roof_rear, z_roof - p.roof_crown * 0.4)); rt.append(0.0 if cab_wall else p.roof_rear_radius)
	if is_two_box:
		kt.append(Vector2(s_deck_end, z_tail)); rt.append(p.tail_radius)
	else:
		kt.append(Vector2(s_deck_front, z_deck)); rt.append(0.0 if cab_wall else p.deck_front_radius)
		kt.append(Vector2(s_deck_end, z_deck - 0.01)); rt.append(p.tail_radius)
	kt.append(Vector2(L, z_tail)); rt.append(0.0)
	var side_arch: Array[float] = [0.004, surf.hood_arch, surf.windshield_arch, surf.roof_arch]
	if is_two_box:
		side_arch.append_array([surf.backlight_arch, 0.0])
	elif has_bed:
		side_arch.append_array([0.004, 0.0, 0.0])
	else:
		side_arch.append_array([surf.backlight_arch, surf.deck_arch, 0.002])
	c_top = _curve(kt, rt, side_arch)

	# Greenhouse side / deck edge height (P3). Follows the top minus crown on
	# hood and deck, and the A/C pillar lines on the greenhouse.
	var kg: PackedVector2Array = PackedVector2Array()
	var rg: PackedFloat32Array = PackedFloat32Array()
	kg.append(Vector2(0.0, z_nose - p.hood_crown * 0.5)); rg.append(0.0)
	kg.append(Vector2(s_hood, z_hood_f - p.hood_crown)); rg.append(p.nose_radius)
	kg.append(Vector2(s_cowl + p.a_pillar_lag * 0.15, z_cowl - p.hood_crown * 0.6)); rg.append(p.cowl_radius)
	kg.append(Vector2(s_roof_front + p.a_pillar_lag, z_roof_side)); rg.append(r_header * 0.8)
	if is_two_box:
		# Hatch: side edge turns down exactly with the centerline so station
		# lines across the hatch stay level (straight glass edges).
		kg.append(Vector2(s_roof_rear, z_roof_side - p.roof_crown * 0.3)); rg.append(p.roof_rear_radius)
	else:
		var lag: float = 0.0 if cab_wall else p.c_pillar_lag
		kg.append(Vector2(s_roof_rear - lag, z_roof_side - p.roof_crown * 0.3)); rg.append(0.0 if cab_wall else p.roof_rear_radius * 0.8)
	if is_two_box:
		kg.append(Vector2(s_deck_end - 0.02, z_tail - p.deck_crown)); rg.append(p.tail_radius)
	else:
		kg.append(Vector2(s_deck_front - p.c_pillar_lag * 0.15, z_deck - p.deck_crown)); rg.append(0.0 if cab_wall else p.deck_front_radius)
		kg.append(Vector2(s_deck_end, z_deck - p.deck_crown - 0.01)); rg.append(p.tail_radius)
	kg.append(Vector2(L, z_tail - p.deck_crown)); rg.append(0.0)
	c_gs = _curve(kg, rg, side_arch)

	# Beltline / fender top (P2).
	var kb: PackedVector2Array = PackedVector2Array()
	var rb: PackedFloat32Array = PackedFloat32Array()
	var sh: float = p.shoulder_height
	kb.append(Vector2(0.0, z_nose - sh - p.hood_crown * 0.5)); rb.append(0.0)
	kb.append(Vector2(s_hood, z_hood_f - p.hood_crown - sh)); rb.append(p.nose_radius)
	kb.append(Vector2(s_cowl, minf(z_belt, z_cowl - p.hood_crown - sh * 0.5))); rb.append(0.25)
	kb.append(Vector2(s_deck_front, z_belt + p.beltline_rise)); rb.append(0.3)
	kb.append(Vector2(s_deck_end, minf(z_belt + p.beltline_rise, z_deck - p.deck_crown - sh))); rb.append(p.tail_radius)
	kb.append(Vector2(L, z_tail - p.deck_crown - sh)); rb.append(0.0)
	c_belt = _curve(kb, rb, [0.004, surf.hood_arch, surf.belt_arch, 0.0, 0.0])

	# Body bottom (rocker / bumper bottoms).
	var z_rocker: float = dims.ground_clearance + 0.06
	# Bumper undersides: on the crowned body they run closer to the sill line
	# instead of lifting the overhangs.
	var lift: float = 0.45 if cr else 1.0
	var z_fb: float = lerpf(z_rocker, p.front_bumper_bottom * H, lift)
	var z_rb: float = lerpf(z_rocker, p.rear_bumper_bottom * H, lift)
	var kl: PackedVector2Array = PackedVector2Array()
	var rl: PackedFloat32Array = PackedFloat32Array()
	kl.append(Vector2(0.0, z_fb + 0.02)); rl.append(0.0)
	kl.append(Vector2(0.10, z_fb)); rl.append(0.06)
	kl.append(Vector2(front_axle_s(), z_fb * 0.92)); rl.append(0.3)
	kl.append(Vector2(front_axle_s() + 0.5, z_rocker)); rl.append(0.3)
	kl.append(Vector2(rear_axle_s() - 0.5, z_rocker)); rl.append(0.3)
	kl.append(Vector2(rear_axle_s(), z_rb * 0.92)); rl.append(0.3)
	kl.append(Vector2(L - 0.10, z_rb)); rl.append(0.06)
	kl.append(Vector2(L, z_rb + 0.03)); rl.append(0.0)
	c_lo = VGProfileCurve.build(kl, rl)

	# Greenhouse half-width at P3.
	# Beltline half-width at the front fender and rear quarter: the region
	# belt tuck, plus the door-plane inset where the swell has faded.
	var sd: VGSurfaceDesign = surf
	var wb: float = half_w - sd.fender_belt_tuck - (sd.max_swell() - sd.front_fender_swell * sd.swell_at_belt)
	var wb_r: float = half_w - sd.quarter_belt_tuck - (sd.max_swell() - sd.rear_haunch_swell * sd.swell_at_belt)
	if cr:
		wb = half_w - sd.door_belt_tuck
		wb_r = wb
	var kw: PackedVector2Array = PackedVector2Array()
	var rw: PackedFloat32Array = PackedFloat32Array()
	kw.append(Vector2(0.0, wb - p.shoulder_inset)); rw.append(0.0)
	kw.append(Vector2(s_cowl, minf(wb - p.shoulder_inset, p.cowl_width * half_w))); rw.append(0.2)
	kw.append(Vector2(s_roof_front + p.a_pillar_lag, p.roof_width * half_w)); rw.append(0.3)
	kw.append(Vector2(s_roof_rear if cab_wall else s_roof_rear - p.c_pillar_lag, p.roof_width * half_w * 0.99)); rw.append(0.0 if cab_wall else 0.3)
	if is_two_box:
		# The hatch widens as the tail drops toward the beltline, so the rear
		# corners keep an even D-pillar instead of a wedge that widens to the belt.
		kw.append(Vector2(s_roof_rear + 0.04, p.roof_width * half_w * 0.98)); rw.append(0.1)
		kw.append(Vector2(L, wb_r - p.shoulder_inset * 0.3 - 0.015)); rw.append(0.0)
	else:
		kw.append(Vector2(s_deck_front, wb_r - p.shoulder_inset)); rw.append(0.0 if cab_wall else 0.25)
		kw.append(Vector2(L, wb_r - p.shoulder_inset)); rw.append(0.0)
	c_wg = _curve(kw, rw, [0.0, 0.006, 0.008, 0.0, 0.0])

	# Window station ranges.
	var fr: float = p.glass_frame
	s_ws0 = s_cowl + fr
	s_ws1 = s_roof_front - fr * 1.5
	s_side0 = s_cowl + p.side_glass_start * (s_roof_front - s_cowl)
	if is_two_box:
		s_side1 = s_deck_end - p.c_pillar_width
		# Hatch glass on the sloping crown between the roof end and the tail;
		# the painted hatch panel below it carries the lamps and plate.
		s_bl0 = s_roof_rear + fr * 1.5
		# Down to just above the beltline (a tailgate window), not partway.
		s_bl1 = clampf(_s_tail(c_belt.eval(s_deck_end) + 0.09), lerpf(s_roof_rear, s_deck_end, 0.5), lerpf(s_roof_rear, s_deck_end, 0.85))
	else:
		s_side1 = s_roof_rear - p.c_pillar_width * 0.35
		s_bl0 = s_roof_rear + fr * 1.5
		s_bl1 = s_deck_front - fr
	# On a steep hatch a station step is a large height step: size the surround
	# below the glass by arc length, not by station.
	var slope: float = absf(c_top.eval(s_bl1 + 0.01) - c_top.eval(s_bl1 - 0.01)) / 0.02
	s_bl1_frame = s_bl1 + fr / sqrt(1.0 + slope * slope)
	tail_dz0 = maxf(c_top.eval(s_roof_rear) - c_gs.eval(s_roof_rear), 0.004)
	var sb: float = lerpf(s_side0, s_side1, p.b_pillar_position)
	s_b0 = sb - p.b_pillar_width * 0.5
	s_b1 = sb + p.b_pillar_width * 0.5
	s_door_end = s_side1
	_side_leans()
	# Long greenhouses (wagons, SUVs, vans) get an extra pillar between the
	# rear door glass and the rear quarter glass.
	extra_pillars.clear()
	var run: float = s_side1 - s_b1
	if is_two_box and surf.crowned:
		run += lean_shift(s_side1 - 0.001, ROW_SHOULDER) * 0.6 # its rear edge leans back
	if is_two_box and run > 1.1:
		extra_pillars.append(s_b1 + run * (0.5 if run < 1.8 else 0.42))


## A side-view or plan curve: crowned arcs with smooth corners on the crowned
## body, straight runs with fillets on the older one. The quintic corner is
## tighter than a fillet of the same reach, hence the longer reach.
func _curve(knots: PackedVector2Array, radii: PackedFloat32Array, arches_m: Array) -> VGProfileCurve:
	if not surf.crowned:
		return VGProfileCurve.build(knots, radii)
	var rr: PackedFloat32Array = PackedFloat32Array()
	for r: float in radii:
		rr.append(r * 1.6)
	var cc: PackedFloat32Array = PackedFloat32Array()
	for k: int in range(knots.size() - 1):
		cc.append(float(arches_m[k]) if k < arches_m.size() else 0.0)
	return VGCrownCurve.make(knots, rr, cc)


func _build_arches() -> void:
	arches.clear()
	var rt: float = wheel.tire_radius()
	var ra: float = rt * prof.arch_scale + wheel.arch_gap * 0.5
	# Opening outline per surface design: "r" is the horizontal half-width,
	# "rz" the height above the wheel centre, "n" the superellipse exponent.
	var rx: float = ra
	var rz: float = ra
	var n: float = 2.0
	arch_flare_amt = prof.arch_flare
	arch_flare_zone = 0.12
	match surf.arch_profile:
		VGSurfaceDesign.ArchProfile.FLATTENED:
			rx = ra * 1.1
			n = 2.2
		VGSurfaceDesign.ArchProfile.SQUARED:
			rx = ra * 1.03
			n = 3.2
		VGSurfaceDesign.ArchProfile.FLARED:
			rx = ra * 1.04
			rz = ra * 1.02
			arch_flare_amt = maxf(prof.arch_flare * 1.8, 0.02)
			arch_flare_zone = 0.17
		VGSurfaceDesign.ArchProfile.AERO:
			ra = rt * minf(prof.arch_scale, 1.03) + wheel.arch_gap * 0.3
			rx = ra
			rz = ra
			arch_flare_amt = 0.0
	for s: float in [front_axle_s(), rear_axle_s()]:
		arches.append({"s": s, "z": rt, "r": rx, "rz": rz, "n": n})
	# Region boundaries: the front door line (just behind the front arch, or
	# at the cowl on long-hood cars) and the rear door's trailing edge
	# (ahead of the rear arch).
	s_reg_front = maxf(front_axle_s() + ra + 0.07, s_cowl - 0.10)
	s_reg_rear = maxf(rear_axle_s() - ra - 0.02, s_reg_front + 0.3)


## Blend weights (front fender, doors, rear quarter) at station s. The
## fascia regions take the fender / quarter values.
func region_weights(s: float) -> Vector3:
	var wf: float = 1.0 - smoothstep(s_reg_front - REGION_BLEND, s_reg_front + REGION_BLEND, s)
	var wq: float = smoothstep(s_reg_rear - REGION_BLEND, s_reg_rear + REGION_BLEND, s)
	return Vector3(wf, maxf(0.0, 1.0 - wf - wq), wq)


static func _rv(w: Vector3, f: float, d: float, q: float) -> float:
	return w.x * f + w.y * d + w.z * q


## Plan-view swell (fender / haunch) at station s, before height weighting.
func swell_at(s: float) -> float:
	var out: float = 0.0
	var sd: VGSurfaceDesign = surf
	for k: int in range(arches.size()):
		var amt: float = sd.front_fender_swell if k == 0 else sd.rear_haunch_swell
		if amt <= 0.0:
			continue
		var a: Dictionary = arches[k]
		var t: float = absf(s - float(a["s"])) / (float(a["r"]) * sd.swell_length)
		out += amt * (1.0 - smoothstep(0.35, 1.0, t))
	return minf(out, sd.max_swell())


## Weight of the hood shaping (bulge, creases) at station s.
func hood_weight(s: float) -> float:
	return smoothstep(s_hood, s_hood + 0.25, s) * (1.0 - smoothstep(s_cowl - 0.22, s_cowl - 0.04, s))


func arch_bottom_z(s: float) -> float:
	## Height of the arch edge above station s, or -INF outside arches.
	for a: Dictionary in arches:
		var u: float = absf(s - float(a["s"])) / float(a["r"])
		if u < 1.0:
			var n: float = a["n"]
			return float(a["z"]) + float(a["rz"]) * pow(1.0 - pow(u, n), 1.0 / n)
	return -INF


## Point on arch a's outline at angle ang (0 = front foot, PI/2 = top,
## PI = rear foot), in body (s, z). grow pushes the outline out (m).
func arch_point(a: Dictionary, ang: float, grow: float = 0.0) -> Vector2:
	var e: float = 2.0 / float(a["n"])
	var c: float = cos(ang)
	var sn: float = absf(sin(ang))
	return Vector2(float(a["s"]) - (float(a["r"]) + grow) * signf(c) * pow(absf(c), e), float(a["z"]) + (float(a["rz"]) + grow) * pow(sn, e))


## Approximate distance (m) from (s, z) to arch a's outline, positive outside.
func arch_distance(a: Dictionary, s: float, z: float) -> float:
	var rx: float = a["r"]
	var u: float = absf(s - float(a["s"])) / rx
	var dz: float = z - float(a["z"])
	if dz <= 0.0:
		return (u - 1.0) * rx
	var n: float = a["n"]
	var v: float = dz / float(a["rz"])
	return (pow(pow(u, n) + pow(v, n), 1.0 / n) - 1.0) * rx


func arch_flare_at(s: float, z: float) -> float:
	## Fender flare displacement near the arch edge.
	if arch_flare_amt <= 0.0:
		return 0.0
	var best: float = 0.0
	for a: Dictionary in arches:
		var d: float = arch_distance(a, s, z)
		if d > -0.01 and d < arch_flare_zone:
			best = maxf(best, 1.0 - smoothstep(0.0, arch_flare_zone, d))
	return best * arch_flare_amt


# ---------------------------------------------------------------- sections

func plan_factor(s: float) -> float:
	if crowned != null:
		return crowned.plan(s)
	var f: float = 1.0
	var rf: float = prof.front_plan_radius
	if s < rf:
		var t: float = 1.0 - clampf(s / rf, 0.0, 1.0)
		f = lerpf(prof.front_face_width, 1.0, sqrt(maxf(0.0, 1.0 - t * t)))
	var rr: float = prof.rear_plan_radius
	if s > L - rr:
		var t2: float = 1.0 - clampf((L - s) / rr, 0.0, 1.0)
		f = minf(f, lerpf(prof.rear_face_width, 1.0, sqrt(maxf(0.0, 1.0 - t2 * t2))))
	return f


var crowned: VGCrownedSection = null
## Top edge height of the bumpers (front, rear); set with the fascia layout.
var bumper_top: PackedFloat32Array = PackedFloat32Array([0.0, 0.0])
var _section_memo: Dictionary = {}

## Half section at station s: ROWS points (y >= 0, z), bottom to centerline top.
## Memoized per build (component placement queries the same stations often).
func section_half(s: float) -> PackedVector2Array:
	var key: int = int(round(s * 100000.0))
	if _section_memo.has(key):
		return _section_memo[key]
	var r: PackedVector2Array = _compute_section(s)
	if _section_memo.size() < 200000:
		_section_memo[key] = r
	return r


## Fast section for surface queries (component placement: sample, widths,
## row lookups). Sections are computed exactly on a fixed Q_STEP grid of
## stations (lazily, memoized) and interpolated between. A query at an
## arbitrary station used to compute a whole new section, and a lamp outline
## projected onto a rounded corner did that a dozen times per vertex. The
## body grid itself still uses the exact section_half().
## True when the VGNative GDExtension (bin/vg_native.gdextension) is loaded.
static var NATIVE: bool = ClassDB.class_exists(&"VGNative")

const Q_STEP: float = 0.002
var _q_memo: Dictionary = {}

func section_q(s: float) -> PackedVector2Array:
	var x: float = clampf(s, 0.0, L) / Q_STEP
	var i0: int = int(floor(x))
	var t: float = x - float(i0)
	var a: PackedVector2Array = _q_section(i0)
	if t < 1e-4:
		return a
	var b: PackedVector2Array = _q_section(i0 + 1)
	var o: PackedVector2Array = a.duplicate()
	for r: int in range(o.size()):
		o[r] = a[r].lerp(b[r], t)
	return o


func _q_section(i: int) -> PackedVector2Array:
	var hit: Variant = _q_memo.get(i)
	if hit != null:
		return hit
	var sec: PackedVector2Array = _compute_section(minf(float(i) * Q_STEP, L))
	_q_memo[i] = sec
	return sec


## Half section of the crowned body. Same rows as the layered one, so windows,
## trim and parts find their places; only the shape of the skin differs.
## Height of the edge between the side and the roof, glass or deck (row P3).
func roof_edge_z(s: float) -> float:
	var z_top: float = c_top.eval(s)
	if is_two_box and s > s_roof_rear:
		return z_top - lerpf(tail_dz0, maxf(prof.deck_crown, 0.004), smoothstep(s_roof_rear, L, s))
	return minf(c_gs.eval(s), z_top - 0.004)


## Station behind the roof where that edge has come down to height z: the rear
## outline of the last pillar.
func _pillar_back(z: float) -> float:
	var a: float = s_roof_rear - 0.25
	var b: float = L
	if roof_edge_z(b) >= z:
		return L
	for k: int in range(24):
		var m: float = (a + b) * 0.5
		if roof_edge_z(m) > z:
			a = m
		else:
			b = m
	return (a + b) * 0.5


func _section_crowned(s: float) -> PackedVector2Array:
	var p: VGBodyProfile = prof
	var sd: VGSurfaceDesign = surf
	var z_top: float = c_top.eval(s)
	var z_gs: float = roof_edge_z(s)
	var z_belt: float = minf(c_belt.eval(s), z_gs - 0.012)
	var z_lo: float = minf(c_lo.eval(s), z_belt - 0.15)
	var za: float = arch_bottom_z(s)
	if za > z_lo:
		z_lo = minf(za, z_belt - 0.06)
	var out: PackedVector2Array = PackedVector2Array()
	for z: float in crowned.row_heights(s, z_lo, z_belt, N_LOWER):
		out.append(Vector2(half_w - crowned.tuck(s, z), z))

	# Upper side: the side glass (a shallow arc) where there is a greenhouse, the
	# shoulder (one convex corner from fender side to hood or deck) elsewhere.
	var p2: Vector2 = out[N_LOWER]
	var p3: Vector2 = Vector2(minf(c_wg.eval(s), p2.x - 0.01), z_gs)
	var g: float = smoothstep(0.05, 0.24, z_gs - z_belt)
	var head: float = z_top - z_gs
	var crease: float = hood_weight(s) * clampf(sd.hood_crease_depth * 60.0, 0.0, 0.6)
	var lean: float = (crowned.tuck(s, z_belt) - crowned.tuck(s, z_belt - 0.006)) / 0.006
	var edge: float = (_crown_drop(1.0, crease) - _crown_drop(0.98, crease)) / 0.02 * head / p3.x
	var corner: Vector2 = VGCrownCurve._meet(p2, Vector2(-lean, 1.0).normalized(), p3, Vector2(-1.0, edge).normalized(), Vector2(p2.x, p3.y))
	var sharp: float = lerpf(sd.fender_top_sharpness, sd.deck_shoulder_sharpness, smoothstep(s_cowl, s_roof_rear, s))
	var full: float = lerpf(0.62, 0.92, sharp)
	var chord: Vector2 = p3 - p2
	var len: float = chord.length()
	var nrm: Vector2 = Vector2(chord.y, -chord.x) / maxf(len, 1e-6)
	var band: float = minf(0.025, len * 0.12) / len
	var frame: float = minf(p.glass_frame, len * 0.12) / len
	for k: int in range(8):
		var t: float = band if k == 0 else (1.0 if k == 7 else lerpf(band + frame, 1.0 - frame, float(k - 1) / 5.0))
		var glass: Vector2 = p2 + chord * t + nrm * (sd.glass_bow * 4.0 * t * (1.0 - t) * g)
		out.append(VGCrownCurve.corner_point(p2, corner, p3, t, full).lerp(glass, g))

	# Crown: hood, glass, roof or deck to the centreline. On the roof the side
	# glass first turns over through a rounded roof edge.
	var roof: float = g * smoothstep(s_roof_front - 0.12, s_roof_front + 0.12, s) * (1.0 - smoothstep(s_roof_rear - 0.12, s_roof_rear + 0.06, s))
	var q_roof: float = head * 0.4
	var gdir: Vector2 = (chord.normalized() - nrm * (sd.glass_bow * 4.0 / maxf(len, 0.05))).normalized()
	var leg: float = (head - q_roof) / maxf(gdir.y, 0.2)
	var rc: Vector2 = p3 + gdir * leg
	var xe: float = rc.x - maxf(leg * 2.0, 0.08)
	var re: Vector2 = Vector2(xe, z_top - q_roof * pow(xe / p3.x, 2.0))
	var r_len: float = (leg + (rc - re).length()) * 0.94
	var cl: float = p3.x + head * 0.5
	var cframe: float = minf(p.glass_frame * 1.2, cl * 0.1)
	for k: int in range(N_CROWN_INNER + 1):
		var d: float = cframe if k == 0 else lerpf(cframe, cl, 1.0 - pow(1.0 - float(k) / float(N_CROWN_INNER), 1.35))
		var u: float = 1.0 - d / cl
		var q: Vector2 = Vector2(p3.x * u, z_top - head * _crown_drop(u, crease))
		if roof > 0.0:
			# Four rows take the roof edge, the rest spread over the roof.
			var rq: Vector2
			if k < 5:
				rq = VGCrownCurve.corner_point(p3, rc, re, [minf(cframe / r_len, 0.2), 0.4, 0.6, 0.8, 1.0][k], 0.75)
			else:
				var x: float = xe * (1.0 - float(k - 4) / float(N_CROWN_INNER - 4))
				rq = Vector2(x, z_top - q_roof * pow(x / p3.x, 2.0))
			q = q.lerp(rq, roof)
		out.append(q)
	out[ROWS - 1].x = 0.0
	var pf: float = crowned.plan(s)
	for r: int in range(ROWS):
		out[r].x *= pf
	return out


## Fall of the crown from the centre (u = 0) to its edge (u = 1), 0..1. Convex,
## with an optional crease where the hood's centre panel turns down.
func _crown_drop(u: float, crease: float) -> float:
	if crease <= 0.0:
		return u * u
	var c: float = surf.hood_crease_position
	var r: float = lerpf(0.12, 0.03, surf.hood_crease_sharpness)
	var base: float = VGCrownedSection._ramp(-c, r)
	return lerpf(u * u, (VGCrownedSection._ramp(u - c, r) - base) / (VGCrownedSection._ramp(1.0 - c, r) - base), crease)


func _compute_section(s: float) -> PackedVector2Array:
	if crowned != null:
		return _section_crowned(s)
	var p: VGBodyProfile = prof
	var sd: VGSurfaceDesign = surf
	# Region-blended side section (front fender / doors / rear quarter).
	var rw: Vector3 = region_weights(s)
	var rocker_tuck: float = _rv(rw, sd.fender_rocker_tuck, sd.door_rocker_tuck, sd.quarter_rocker_tuck)
	var belt_tuck: float = _rv(rw, sd.fender_belt_tuck, sd.door_belt_tuck, sd.quarter_belt_tuck)
	var mwp: float = _rv(rw, sd.fender_max_width_position, sd.door_max_width_position, sd.quarter_max_width_position)
	var flat: float = _rv(rw, sd.fender_flatness, sd.door_flatness, sd.quarter_flatness)
	# Plan-view volume: the door plane sits max_swell inside the overall
	# width; fenders and haunch swell back out. Part of the swell (the belt
	# share) moves the whole section; the rest is a bulge on the lower rows.
	var swell: float = swell_at(s)
	var w_max: float = half_w - sd.max_swell() + swell * sd.swell_at_belt
	var w_lo: float = w_max - rocker_tuck
	var w_belt: float = w_max - belt_tuck
	var z_top: float = c_top.eval(s)
	var z_gs: float = minf(c_gs.eval(s), z_top - 0.004)
	if is_two_box and s > s_roof_rear:
		# Hatch: keep the side edge a fixed small drop below the centerline
		# (easing to the deck crown) so station lines across the hatch stay
		# level. Two separately filleted curves drift apart on the steep tail
		# and make wavy glass edges and a lumpy hatch.
		var tt: float = smoothstep(s_roof_rear, L, s)
		z_gs = z_top - lerpf(tail_dz0, maxf(p.deck_crown, 0.004), tt)
	var z_belt: float = minf(c_belt.eval(s), z_gs - 0.012)
	var z_lo: float = minf(c_lo.eval(s), z_belt - 0.15)
	var w_g: float = minf(c_wg.eval(s), w_belt - 0.01)
	var z_bulge: float = lerpf(z_lo, z_belt, mwp)

	var za: float = arch_bottom_z(s)
	# Feature lines active at this station (height in metres, weight).
	var lines: Array = _active_lines(s, z_lo, z_belt)
	# Shoulder sharpness beside the hood and the deck (see _section_core_gd).
	var sharp: float = sd.fender_top_sharpness * (1.0 - smoothstep(s_cowl - 0.1, s_cowl + 0.1, s))
	sharp = maxf(sharp, sd.deck_shoulder_sharpness * smoothstep(s_roof_rear - 0.1, s_roof_rear + 0.1, s))
	var hw: float = hood_weight(s)
	var crease_on: bool = hw > 0.0 and sd.hood_crease_depth > 0.0
	# Side and crown curves: the C++ kernel when the VGNative extension is built
	# (native/, bin/), otherwise the same maths in GDScript.
	var out: PackedVector2Array = PackedVector2Array()
	if NATIVE:
		var prm: PackedFloat64Array = PackedFloat64Array([flat, w_lo, w_max, w_belt, z_lo, z_bulge, z_belt, za, w_g, z_gs, z_top, sharp, hw, 1.0 if crease_on else 0.0, p.glass_frame, sd.hood_crease_position, sd.hood_crease_sharpness, N_LOWER, ROWS, N_CROWN_INNER, ROW_CROWN_GLASS_LO, lines.size()])
		for e: Dictionary in lines:
			var fl: VGFeatureLine = e["line"]
			prm.append(e["z"])
			prm.append(e["w"])
			prm.append(fl.width)
			prm.append(fl.sharpness)
			prm.append(float(fl.kind)) # enum Kind { RIDGE, SHOULDER, SCALLOP } = 0, 1, 2
			prm.append(fl.depth)
		# Post-processing inputs (same expressions as the GDScript path below).
		var th_n: float = clampf((s - s_hood) / maxf(s_cowl - s_hood, 0.1), 0.0, 1.0)
		prm.append_array(PackedFloat64Array([1.0 if (hw > 0.0 and (sd.hood_bulge > 0.0 or crease_on)) else 0.0,
				pow(sin(PI * clampf(th_n * 0.85 + 0.1, 0.0, 1.0)), 0.6), lerpf(0.12, 0.02, sd.hood_crease_sharpness),
				sd.hood_bulge, sd.hood_crease_depth, plan_factor(s), bumper_weight(s), c_lo.eval(s) + p.bumper_height,
				lerpf(z_lo, z_belt, sd.swell_height), swell * (1.0 - sd.swell_at_belt), p.bumper_protrusion,
				arch_flare_amt, arch_flare_zone, s, surf.arch_lip, float(arches[0]["z"]), ROW_P3, ROW_BELT, arches.size()]))
		for a: Dictionary in arches:
			prm.append_array(PackedFloat64Array([a["s"], a["z"], a["r"], a["rz"], a["n"]]))
		out = ClassDB.class_call_static(&"VGNative", &"section_core", prm)
		if out.size() == ROWS:
			return out
	out = _section_core_gd(flat, w_lo, w_max, w_belt, z_lo, z_bulge, z_belt, za, lines, w_g, z_gs, z_top, sharp, hw, crease_on)

	# Hood bulge and creases (crown rows over the hood).
	if hw > 0.0 and (sd.hood_bulge > 0.0 or crease_on):
		var th: float = clampf((s - s_hood) / maxf(s_cowl - s_hood, 0.1), 0.0, 1.0)
		var lw: float = pow(sin(PI * clampf(th * 0.85 + 0.1, 0.0, 1.0)), 0.6)
		var sw: float = lerpf(0.12, 0.02, sd.hood_crease_sharpness)
		for r: int in range(ROW_P3 + 1, ROWS):
			var q2: Vector2 = out[r]
			var u: float = clampf(q2.x / maxf(w_g, 0.05), 0.0, 1.0)
			var dz: float = sd.hood_bulge * pow(1.0 - u * u, 2.0) * lw
			if crease_on:
				dz += sd.hood_crease_depth * (1.0 - smoothstep(sd.hood_crease_position - sw, sd.hood_crease_position + sw, u))
			out[r] = Vector2(q2.x, q2.y + dz * hw)

	# Plan-view rounding, character lines, bulge, bumpers and arch flares.
	var pf: float = plan_factor(s)
	var bump: float = bumper_weight(s)
	var z_bump_top: float = c_lo.eval(s) + p.bumper_height
	var z_sw: float = lerpf(z_lo, z_belt, sd.swell_height)
	var bulge: float = swell * (1.0 - sd.swell_at_belt)
	for r: int in range(ROWS):
		var q: Vector2 = out[r]
		q.x *= pf
		if r <= ROW_P3:
			# Shoulder lines tuck the surface above them in, up through the
			# side glass (fading to nothing at the roof edge).
			var up_w: float = 1.0 if r <= ROW_BELT else 1.0 - float(r - ROW_BELT) / float(ROW_P3 - ROW_BELT)
			q.x += _line_offset(lines, q.y, r <= ROW_BELT, up_w)
		if r <= ROW_BELT:
			if bulge > 0.0:
				# Swell bulge: full at the swell height, easing to zero at the belt
				# and to 60 % at the rocker.
				var v: float = 1.0 - smoothstep(z_sw, z_belt, q.y) if q.y > z_sw else lerpf(0.6, 1.0, smoothstep(z_lo, z_sw, q.y))
				q.x += bulge * v
			# Bumper band stands proud near the ends.
			if bump > 0.0:
				q.x += p.bumper_protrusion * bump * (1.0 - smoothstep(z_bump_top - 0.03, z_bump_top + 0.01, q.y))
			q.x += arch_flare_at(s, q.y)
			# Rolled fender lip: the cut edge turns in toward the wheel.
			if za > z_lo and r <= 1 and surf.arch_lip > 0.0:
				q.x -= surf.arch_lip * (1.0 if r == 0 else 0.3) * smoothstep(float(arches[0]["z"]), float(arches[0]["z"]) + 0.08, za)
		out[r] = q
	return out


## Crown height at lateral offset x on a dense crown polyline (x decreasing).
static func _crown_z_at(c: PackedVector2Array, x: float) -> float:
	for k: int in range(1, c.size()):
		if c[k].x <= x:
			var a: Vector2 = c[k - 1]
			var b: Vector2 = c[k]
			var t: float = clampf((a.x - x) / maxf(a.x - b.x, 1e-6), 0.0, 1.0)
			return lerpf(a.y, b.y, t)
	return c[c.size() - 1].y


## GDScript version of the VGNative.section_core kernel (native/src/vg_native.cpp):
## lower side, upper side and crown rows of a section, plus the hood-crease
## row snap. Used when the extension is not built; keep the two in step.
func _section_core_gd(flat: float, w_lo: float, w_max: float, w_belt: float, z_lo: float, z_bulge: float, z_belt: float, za: float, lines: Array, w_g: float, z_gs: float, z_top: float, sharp: float, hw: float, crease_on: bool) -> PackedVector2Array:
	var p: VGBodyProfile = prof
	var sd: VGSurfaceDesign = surf
	# Dense lower curve P0 -> P1 -> P2. Flatness turns the even bow into a
	# flat flank with tighter turns at the rocker and the belt.
	var dense: PackedVector2Array = PackedVector2Array()
	var nd: int = 32
	var n_lo: float = lerpf(2.0, 5.0, flat)
	var p_up: float = lerpf(2.0, 4.5, flat)
	for k: int in range(nd + 1):
		var t: float = float(k) / float(nd)
		var a: float = t * PI * 0.5
		var cx: float = pow(sin(a), 2.0 / n_lo)
		var cz: float = 1.0 - pow(cos(a), 2.0 / n_lo)
		dense.append(Vector2(w_lo + (w_max - w_lo) * cx, z_lo + (z_bulge - z_lo) * cz))
	for k: int in range(1, nd + 1):
		var t: float = float(k) / float(nd)
		dense.append(Vector2(w_max - (w_max - w_belt) * pow(t, p_up), z_bulge + (z_belt - z_bulge) * t))
	# Arch cut: start the lower body at the arch edge.
	var z_start: float = z_lo
	if za > z_lo:
		z_start = minf(za, z_belt - 0.06)
		dense = _cut_from_z(dense, z_start)
	var out: PackedVector2Array = _resample_lines(dense, N_LOWER + 1, lines)

	# Upper side P2 -> P3 (Hermite; straight for greenhouse, rounded for shoulder).
	var p2: Vector2 = Vector2(w_belt, z_belt)
	var p3: Vector2 = Vector2(w_g, z_gs)
	var g: float = smoothstep(0.06, 0.20, z_gs - z_belt)
	var chord: Vector2 = p3 - p2
	var k_len: float = chord.length()
	var t2: Vector2 = Vector2(0, 1).lerp(chord.normalized(), g).normalized() * k_len
	var t3: Vector2 = Vector2(-1, 0).lerp(chord.normalized(), g).normalized() * k_len
	var upper_dense: PackedVector2Array = _hermite_dense(p2, t2, p3, t3, 24)
	# Shoulder sharpness beside the hood and the deck: a superellipse corner
	# (flat fender top, defined shoulder) instead of the soft quarter-round.
	sharp *= 1.0 - g
	if sharp > 0.001:
		var n_se: float = lerpf(2.0, 7.0, sharp)
		for k: int in range(upper_dense.size()):
			var a2: float = float(k) / float(upper_dense.size() - 1) * PI * 0.5
			var se: Vector2 = Vector2(p3.x + (p2.x - p3.x) * pow(cos(a2), 2.0 / n_se), p2.y + (p3.y - p2.y) * pow(sin(a2), 2.0 / n_se))
			upper_dense[k] = upper_dense[k].lerp(se, minf(1.0, sharp * 1.5))
	var up_len: float = _poly_len(upper_dense)
	var band: float = minf(0.025, up_len * 0.12)
	var frame: float = minf(p.glass_frame, up_len * 0.12)
	var ud: PackedFloat32Array = PackedFloat32Array([band, band + frame])
	var g0: float = band + frame
	var g1: float = up_len - frame
	for k: int in range(1, 5):
		ud.append(lerpf(g0, g1, float(k) / 5.0))
	ud.append(g1)
	ud.append(up_len)
	for d: float in ud:
		out.append(_at_length(upper_dense, d))

	# Crown P3 -> P4.
	var p4: Vector2 = Vector2(0.0, z_top)
	var crown_dir: Vector2 = Vector2(-1, 0).lerp(chord.normalized(), g * 0.45).normalized()
	var cr_len_est: float = p3.distance_to(p4)
	var crown_dense: PackedVector2Array = _hermite_dense(p3, crown_dir * cr_len_est * 0.9, p4, Vector2(-1, 0) * cr_len_est * 0.9, 32)
	# Keep the crown monotone (never rising above the centerline, never dipping
	# back down toward the center): Hermite overshoot on near-level decks made
	# sagging centers and wavy glass edges.
	var zmax: float = crown_dense[0].y
	var xmin: float = crown_dense[0].x
	for k: int in range(crown_dense.size()):
		var q: Vector2 = crown_dense[k]
		zmax = clampf(maxf(zmax, q.y), crown_dense[0].y, z_top)
		xmin = minf(xmin, q.x)
		crown_dense[k] = Vector2(xmin, zmax)
	var cl: float = _poly_len(crown_dense)
	var cframe: float = minf(p.glass_frame * 1.2, cl * 0.1)
	out.append(_at_length(crown_dense, cframe))
	for k: int in range(1, N_CROWN_INNER + 1):
		var t: float = float(k) / float(N_CROWN_INNER)
		# Bias rows toward the side where curvature is highest.
		var tt: float = 1.0 - pow(1.0 - t, 1.35)
		out.append(_at_length(crown_dense, lerpf(cframe, cl, tt)))
	out[ROWS - 1] = Vector2(0.0, out[ROWS - 1].y)
	if crease_on:
		# Pull the two crown rows nearest the crease onto either side of it,
		# so the step is resolved by grid lines instead of being smeared.
		var yc: float = sd.hood_crease_position * w_g
		var half_gap: float = lerpf(0.05, 0.012, sd.hood_crease_sharpness)
		var r_in: int = -1
		var best: float = INF
		for r: int in range(ROW_CROWN_GLASS_LO, ROWS - 2):
			var dd: float = absf(out[r].x - yc)
			if dd < best:
				best = dd
				r_in = r
		if r_in > 0:
			var xa: float = lerpf(out[r_in].x, yc + half_gap, hw)
			var xb: float = lerpf(out[r_in + 1].x, yc - half_gap, hw)
			if xa < out[r_in - 1].x and xb > out[r_in + 2].x and xb < xa:
				out[r_in] = Vector2(xa, _crown_z_at(crown_dense, xa))
				out[r_in + 1] = Vector2(xb, _crown_z_at(crown_dense, xb))
	return out


## Feature lines active at station s: [{z, w (longitudinal weight), line}].
func _active_lines(s: float, z_lo: float, z_belt: float) -> Array:
	var res: Array = []
	for fl: VGFeatureLine in surf.feature_lines:
		if fl == null or fl.depth <= 0.0:
			continue
		var s0: float = fl.s_start * L
		var s1: float = fl.s_end * L
		if s < s0 or s > s1 or s1 - s0 < 0.01:
			continue
		var fd: float = minf(fl.fade, (s1 - s0) * 0.5)
		var lw: float = 1.0
		if fd > 0.0:
			lw = smoothstep(s0, s0 + fd, s) * (1.0 - smoothstep(s1 - fd, s1, s))
		if lw <= 0.0:
			continue
		var h: float = lerpf(fl.height_start, fl.height_end, (s - s0) / (s1 - s0))
		res.append({"z": lerpf(z_lo, z_belt, h), "w": lw, "line": fl})
	return res


## Lateral displacement of the feature lines at height z. Only SHOULDER lines
## act above the belt (lower = false), scaled by up_w.
static func _line_offset(lines: Array, z: float, lower: bool, up_w: float) -> float:
	var off: float = 0.0
	for e: Dictionary in lines:
		var fl: VGFeatureLine = e["line"]
		var u: float = (z - float(e["z"])) / fl.width
		var lw: float = e["w"]
		var sh: float = fl.sharpness
		match fl.kind:
			VGFeatureLine.Kind.RIDGE:
				if lower:
					off += fl.depth * lw * lerpf(exp(-u * u), exp(-2.2 * absf(u)), sh)
			VGFeatureLine.Kind.SHOULDER:
				# Small ridge on the line, the surface above tucked in by depth.
				var k: float = lerpf(1.5, 7.0, sh)
				var step: float = 0.5 + 0.5 * tanh(u * k)
				var ridge: float = lerpf(exp(-u * u), exp(-2.2 * absf(u)), sh) * 0.35 if lower else 0.0
				off += fl.depth * lw * (ridge - step * (1.0 if lower else up_w))
			VGFeatureLine.Kind.SCALLOP:
				if lower:
					# Crisp upper edge, broad fade below.
					var hu: float = exp(-pow(u * lerpf(1.5, 6.0, sh), 2.0)) if u > 0.0 else exp(-pow(u / 2.5, 2.0))
					off -= fl.depth * lw * hu
	return off


## Resample the lower curve to count rows, packing rows around active
## feature lines so a crisp line is carried by grid lines.
static func _resample_lines(p: PackedVector2Array, count: int, lines: Array) -> PackedVector2Array:
	if lines.is_empty():
		return _resample(p, count)
	var cum: PackedFloat32Array = PackedFloat32Array([0.0])
	for k: int in range(1, p.size()):
		var zm: float = (p[k].y + p[k - 1].y) * 0.5
		var dens: float = 1.0
		for e: Dictionary in lines:
			var fl: VGFeatureLine = e["line"]
			var u: float = (zm - float(e["z"])) / (fl.width * 0.8)
			dens += float(e["w"]) * (0.6 + 2.4 * fl.sharpness) * exp(-u * u)
		cum.append(cum[k - 1] + p[k].distance_to(p[k - 1]) * dens)
	var total: float = cum[cum.size() - 1]
	var o: PackedVector2Array = PackedVector2Array()
	var seg: int = 1
	for k2: int in range(count):
		var target: float = total * float(k2) / float(count - 1)
		while seg < p.size() - 1 and cum[seg] < target:
			seg += 1
		var t: float = clampf((target - cum[seg - 1]) / maxf(cum[seg] - cum[seg - 1], 1e-9), 0.0, 1.0)
		o.append(p[seg - 1].lerp(p[seg], t))
	return o


## 1 at the very ends, fading to 0 by the wheel arches (front and rear bumper zones).
func bumper_weight(s: float) -> float:
	var fa: Dictionary = arches[0]
	var ra: Dictionary = arches[1]
	var f_end: float = float(fa["s"]) - float(fa["r"]) - 0.02
	var r_start: float = float(ra["s"]) + float(ra["r"]) + 0.02
	if s < f_end:
		return 1.0 - smoothstep(f_end - 0.12, f_end, s)
	if s > r_start:
		return smoothstep(r_start, r_start + 0.12, s)
	return 0.0


## Forward (front) / rearward (rear) bulge of an end face at height z and
## normalized lateral position u = |y| / half_width_at_that_height (0..1).
func face_offset(end: int, z: float, u: float) -> float:
	var p: VGBodyProfile = prof
	var s_end: float = 0.0 if end == 0 else L
	var z_lo: float = c_lo.eval(s_end)
	var z_bump_top: float = z_lo + p.bumper_height
	if surf.crowned:
		# One pillow: level at the middle, closing to nothing all round.
		var v: float = clampf((z - z_lo) / maxf(c_top.eval(s_end) - z_lo, 0.05), 0.0, 1.0) * 2.0 - 1.0
		var o: float = p.face_bulge * (1.0 - pow(u, 2.4)) * (1.0 - v * v * v * v)
		# The bumper stands proud of it: a rounded ledge on top, tucked in below.
		var zt: float = bumper_top[end]
		if zt > 0.0:
			var edge_u: float = 1.0 - pow(u, 5.0)
			o += p.bumper_protrusion * edge_u * (1.0 - smoothstep(zt - 0.035, zt + 0.004, z)) * smoothstep(z_lo - 0.10, z_lo + 0.09, z)
		return o
	var edge: float = 1.0 - smoothstep(0.55, 1.0, u)
	var bumper: float = p.bumper_protrusion * (1.0 - smoothstep(z_bump_top - 0.03, z_bump_top + 0.01, z))
	bumper *= smoothstep(z_lo - 0.01, z_lo + 0.06, z) * 0.6 + 0.4
	var top_z: float = c_top.eval(s_end)
	var upper: float = p.face_bulge * (1.0 - smoothstep(z_lo, top_z, z) * 0.6)
	# Fades to zero at the face perimeter so the face meets the side loft exactly.
	return (bumper + upper * edge) * (1.0 - smoothstep(0.72, 1.0, u))


## Point on an end face (end 0 = front, 1 = rear) at lateral y and height z.
func face_point(end: int, y: float, z: float) -> Vector3:
	var s_end: float = 0.0 if end == 0 else L
	var hw: float = maxf(half_width_at(s_end, z), 0.01)
	var u: float = clampf(absf(y) / hw, 0.0, 1.0)
	var off: float = face_offset(end, z, u)
	var s: float = s_end - off if end == 0 else s_end + off
	return to_vehicle(s, y, z)


## Projects along the vehicle's long axis onto the outermost surface at the
## given end: the end face where |y| is within the face, otherwise the
## rounded side corner (found by bisection on s). Returns {pos, normal}.
## This lets lamps and trims wrap continuously from the face around the corner.
func project_end(end: int, y: float, z: float) -> Dictionary:
	var s_end: float = 0.0 if end == 0 else L
	var hw0: float = half_width_at(s_end, z)
	var ay: float = absf(y)
	var sgn: float = 1.0 if y >= 0.0 else -1.0
	if ay <= hw0 - 0.002:
		return {"pos": face_point(end, y, z), "normal": face_normal(end, y, z)}
	# Search along s from the end inward for the station whose width reaches |y|.
	# (At least a few mm: near the centreline above the nose the end station
	# has zero width, which would otherwise snap the point down to the nose.)
	var ay_s: float = maxf(ay, 0.006)
	var lo: float = 0.0
	var hi: float = maxf(prof.front_plan_radius, prof.rear_plan_radius) + 0.3
	# 13 halvings of a <= 0.6 m bracket: < 0.1 mm, well under a vertex spacing.
	for k: int in range(13):
		var mid: float = (lo + hi) * 0.5
		var s: float = mid if end == 0 else L - mid
		if _section_width_at(s, z) < ay_s:
			lo = mid
		else:
			hi = mid
	# Snap to a 0.2 mm grid so neighbouring lamp/trim vertices share memoized
	# sections (sample() evaluates several sections per call).
	hi = snappedf(hi, 0.0002)
	var s_hit: float = hi if end == 0 else L - hi
	var hit: Dictionary = sample(s_hit, row_at_height(s_hit, z), sgn)
	# On the raked face above the nose the section's crown is almost level, so a
	# height barely fixes the lateral position (lamp outlines came out torn).
	# Look the row up by lateral offset there instead.
	if absf(absf((hit["pos"] as Vector3).x) - ay) > 0.0015:
		var by_y: Dictionary = sample(s_hit, row_at_lateral(s_hit, ay), sgn)
		if _miss(by_y["pos"], ay, z) < _miss(hit["pos"], ay, z):
			return by_y
	return hit


static func _miss(p: Vector3, ay: float, z: float) -> float:
	return Vector2(absf(p.x) - ay, p.y - z).length()


## Like half_width_at, but interpolates the neighbouring sections before
## measuring. half_width_at blends two widths, which is wrong where one of the
## sections does not reach height z at all (its width is 0).
func _section_width_at(s: float, z: float) -> float:
	var x: float = clampf(s, 0.0, L) / Q_STEP
	var i0: int = int(floor(x))
	var ts: float = x - float(i0)
	var h0: PackedVector2Array = _q_section(i0)
	if ts < 1e-4:
		return _width_in(h0, z)
	var h1: PackedVector2Array = _q_section(i0 + 1)
	var prev: Vector2 = h0[0].lerp(h1[0], ts)
	for r: int in range(1, ROWS):
		var cur: Vector2 = h0[r].lerp(h1[r], ts)
		if cur.y >= z:
			return lerpf(prev.x, cur.x, clampf((z - prev.y) / maxf(cur.y - prev.y, 1e-6), 0.0, 1.0))
		prev = cur
	return 0.0


## Fractional half-row on the crown/upper side whose lateral offset is |y|
## at station s (searches from P2 toward the centerline).
func row_at_lateral(s: float, y: float) -> float:
	# Interpolates the two neighbouring grid sections row by row (same values as
	# section_q(s), without allocating a new array per query).
	var x: float = clampf(s, 0.0, L) / Q_STEP
	var i0: int = int(floor(x))
	var ts: float = x - float(i0)
	var h0: PackedVector2Array = _q_section(i0)
	var h1: PackedVector2Array = h0 if ts < 1e-4 else _q_section(i0 + 1)
	if ts < 1e-4:
		ts = 0.0
	var ay: float = absf(y)
	var prev: float = h0[ROW_BELT].lerp(h1[ROW_BELT], ts).x
	for r: int in range(ROW_BELT + 1, ROWS):
		var cur: float = h0[r].lerp(h1[r], ts).x
		if cur <= ay:
			var a: float = prev
			var b: float = cur
			return float(r - 1) + clampf((a - ay) / maxf(a - b, 1e-6), 0.0, 1.0)
		prev = cur
	return float(ROWS - 1)


## Point on the top surface (hood, glass, roof, deck) at station s, lateral y.
func top_point(s: float, y: float) -> Dictionary:
	return sample(s, row_at_lateral(s, y), 1.0 if y >= 0.0 else -1.0)


func face_normal(end: int, y: float, z: float) -> Vector3:
	var e: float = 0.01
	var px: Vector3 = face_point(end, y + e, z) - face_point(end, y - e, z)
	var pz: Vector3 = face_point(end, y, z + e) - face_point(end, y, z - e)
	var n: Vector3 = px.cross(pz).normalized()
	var want: Vector3 = Vector3(0, 0, -1) if end == 0 else Vector3(0, 0, 1)
	return n if n.dot(want) > 0.0 else -n


static func _hermite_dense(p0: Vector2, t0: Vector2, p1: Vector2, t1: Vector2, n: int) -> PackedVector2Array:
	var o: PackedVector2Array = PackedVector2Array()
	for k: int in range(n + 1):
		var t: float = float(k) / float(n)
		var t2: float = t * t
		var t3: float = t2 * t
		var h00: float = 2.0 * t3 - 3.0 * t2 + 1.0
		var h10: float = t3 - 2.0 * t2 + t
		var h01: float = -2.0 * t3 + 3.0 * t2
		var h11: float = t3 - t2
		o.append(p0 * h00 + t0 * h10 + p1 * h01 + t1 * h11)
	return o


static func _poly_len(p: PackedVector2Array) -> float:
	var l: float = 0.0
	for k: int in range(1, p.size()):
		l += p[k].distance_to(p[k - 1])
	return l


static func _at_length(p: PackedVector2Array, d: float) -> Vector2:
	var acc: float = 0.0
	for k: int in range(1, p.size()):
		var seg: float = p[k].distance_to(p[k - 1])
		if acc + seg >= d:
			var t: float = (d - acc) / maxf(seg, 1e-9)
			return p[k - 1].lerp(p[k], clampf(t, 0.0, 1.0))
		acc += seg
	return p[p.size() - 1]


static func _resample(p: PackedVector2Array, count: int) -> PackedVector2Array:
	var total: float = _poly_len(p)
	var o: PackedVector2Array = PackedVector2Array()
	for k: int in range(count):
		o.append(_at_length(p, total * float(k) / float(count - 1)))
	return o


static func _cut_from_z(p: PackedVector2Array, z: float) -> PackedVector2Array:
	var o: PackedVector2Array = PackedVector2Array()
	for k: int in range(1, p.size()):
		if p[k].y >= z:
			var a: Vector2 = p[k - 1]
			var b: Vector2 = p[k]
			var t: float = clampf((z - a.y) / maxf(b.y - a.y, 1e-9), 0.0, 1.0)
			o.append(a.lerp(b, t))
			for m: int in range(k, p.size()):
				o.append(p[m])
			return o
	return p


# ---------------------------------------------------------------- grid

func _build_stations() -> void:
	var req: Array[float] = [0.0, L]
	var key: Array[float] = [s_hood, s_cowl, s_ws0, s_ws1, s_roof_front, s_side0 - SIDE_FRAME, s_side0, s_b0, s_b1, s_side1, s_side1 + SIDE_FRAME, s_roof_rear, s_bl0, s_bl1, s_deck_front, s_deck_end]
	if has_bed:
		key.append_array([s_bed0, s_bed1])
	for pc: float in extra_pillars:
		key.append_array([pc - prof.b_pillar_width * 0.5, pc + prof.b_pillar_width * 0.5])
	for dv: Vector2 in dividers:
		key.append_array([dv.x - dv.y * 0.5, dv.x + dv.y * 0.5])
	for k: float in key:
		if k > 0.0 and k < L:
			req.append(k)
	# Dense arch sampling so the arch edge is a smooth curve.
	var arch_n: int = int(round(18.0 * detail))
	for a: Dictionary in arches:
		var sc: float = a["s"]
		var r: float = a["r"]
		for k: int in range(arch_n + 1):
			req.append(arch_point(a, PI * float(k) / float(arch_n)).x)
		req.append(sc - r - 0.03)
		req.append(sc + r + 0.03)
		# Even spacing through the flare zone: the flare varies with both s
		# and z, and coarse stations there shade as diagonal streaks.
		if arch_flare_amt > 0.0 and crowned == null:
			var fs: float = sc - r - arch_flare_zone
			while fs < sc + r + arch_flare_zone:
				req.append(fs)
				fs += 0.03 / detail
	# Fine at the rounded ends, coarser along straight runs.
	var end_step: float = 0.025 / detail
	var mid_step: float = 0.075 / detail
	var s: float = 0.0
	while s < L:
		req.append(s)
		var near_end: bool = s < prof.front_plan_radius + 0.15 or s > L - prof.rear_plan_radius - 0.15
		s += end_step if near_end else mid_step
	req.sort()
	stations.clear()
	for v: float in req:
		v = clampf(v, 0.0, L)
		if stations.size() > 0 and v - stations[stations.size() - 1] < 0.006:
			continue
		stations.append(v)
	# The last station must be exactly the end: the corner is so steep there that
	# being 1 mm short left a see-through crack beside the rear cap (GD-04).
	if L - stations[stations.size() - 1] < 0.006 and stations.size() > 1:
		stations[stations.size() - 1] = L
	else:
		stations.append(L)


func full_columns() -> int:
	return ROWS * 2 - 1


## Hatch bodies: the side glass ends at a station, but the tail leans forward
## as it rises, so a vertical glass edge leaves a painted wedge (wide at the
## belt, narrow at the roof) between the side glass and the hatch. Shearing
## the station sampling of the greenhouse rows around s_side1 makes the glass
## edge follow the tail instead, leaving a D-pillar of even width.
var row_shear: PackedFloat32Array = PackedFloat32Array()

func _compute_row_shear() -> void:
	row_shear = PackedFloat32Array()
	row_shear.resize(ROWS)
	row_shear.fill(0.0)
	if not is_two_box:
		return
	var half: PackedVector2Array = section_half(s_side1)
	var base: float = _s_tail(half[ROW_SHOULDER].y)
	# Capped, and halved on the P3 row, so the greenhouse rows never pull far
	# from the (unsheared) crown rows above them: long skewed quads fold the
	# surface normals over.
	for h: int in range(ROW_SHOULDER, ROW_P3 + 1):
		row_shear[h] = clampf(_s_tail(half[h].y) - base, -0.12, 0.0)
	row_shear[ROW_P3] *= 0.5


## Station where the centerline top drops to height z on the tail (L below it).
func _s_tail(z: float) -> float:
	if c_top.eval(L) >= z:
		return L
	var a: float = s_roof_rear
	var b: float = L
	for k: int in range(30):
		var m: float = (a + b) * 0.5
		if c_top.eval(m) > z:
			a = m
		else:
			b = m
	return (a + b) * 0.5


## Window edges that lean: the grid columns that form them slide along the
## surface between belt and roof edge, and the columns between them follow in
## proportion. The surface itself does not change.
func _side_leans() -> void:
	leans.clear()
	dividers.clear()
	if not surf.crowned:
		return
	var p: VGBodyProfile = prof
	if has_bed:
		# One door per side: the glass ends at its frame and the cab corner is painted.
		s_side1 = minf(s_b0, _pillar_back(lerpf(c_belt.eval(s_b0), roof_edge_z(s_b0), 0.9)) - PILLAR_MIN + SIDE_FRAME)
		if is_chassis_cab:
			s_side1 = minf(s_side1, minf(s_cab_end, s_roof_rear) - PILLAR_MIN)
		s_door_end = s_b0
		leans = [Vector3(s_side0, 0.0, 0.0), Vector3(s_side1, 0.0, -0.015), Vector3(s_roof_rear if cab_wall else s_bed0, 0.0, 0.0)]
		return
	leans.append(Vector3(s_side0, 0.0, 0.0))
	leans.append(Vector3((s_b0 + s_b1) * 0.5, -0.01, 0.02))
	if is_two_box:
		# The rear edge of the side glass runs parallel to the tailgate, so the
		# painted pillar between them keeps its width from belt to roof. The
		# column is anchored at the roof and leans back below it: anchored at the
		# belt, its top would fold over the falling tail edge.
		var w: float = clampf(p.c_pillar_width * 0.8, PILLAR_MIN, 0.24) + SIDE_FRAME
		var z_hi: float = lerpf(c_belt.eval(s_roof_rear), roof_edge_z(s_roof_rear - w), 0.93)
		var foot: float = minf(_pillar_back(c_belt.eval(s_deck_end) + 0.04), s_deck_end) - w
		s_side1 = minf(_pillar_back(z_hi), s_roof_rear + 0.06) - w
		leans.append(Vector3(s_side1, maxf(foot - s_side1, 0.0), 0.0))
		leans.append(Vector3(L, 0.0, 0.0))
		return
	var reach: float = s_deck_front - p.c_pillar_belt - s_side1
	if p.c_pillar_belt <= 0.0 or reach < 0.06:
		leans.append(Vector3(s_side1, 0.0, 0.0))
		leans.append(Vector3(s_deck_front, 0.0, 0.0))
		return
	reach = minf(reach, (s_deck_front - s_side1) * 0.62)
	# The edge runs from just behind the door at the top to the pillar at the
	# belt. It stops ahead of the rear glass, so the pillar always joins the roof.
	var foot: float = s_side1 + reach
	var split: bool = p.quarter_window and reach > 0.16 and s_side1 - s_b1 > 0.35
	var dv: float = s_side1 - 0.055
	var head: float = _pillar_back(lerpf(c_belt.eval(s_side1), roof_edge_z(s_side1), 0.9)) - PILLAR_MIN - SIDE_FRAME
	s_side1 = minf(s_side1 + 0.02, minf(head, s_roof_rear - PILLAR_MIN))
	if split:
		dv = minf(dv, s_side1 - 0.05)
		dividers.append(Vector2(dv, 0.028))
		leans.append(Vector3(dv, 0.004, -0.02))
	leans.append(Vector3(s_side1, foot - s_side1, 0.0))
	leans.append(Vector3(s_deck_front + 0.02, 0.0, 0.0))


func lean_shift(s: float, h: int) -> float:
	if h < ROW_BELT - 5 or h > ROW_P3 or leans.size() < 2 or s <= leans[0].x or s >= leans[leans.size() - 1].x:
		return 0.0
	var k: int = 1
	while leans[k].x < s:
		k += 1
	var a: Vector3 = leans[k - 1]
	var v: Vector3 = a.lerp(leans[k], (s - a.x) / maxf(leans[k].x - a.x, 1e-4))
	if h <= ROW_SHOULDER:
		return v.y * smoothstep(0.0, 1.0, float(h - ROW_BELT + 6) / 6.0)
	var o: float = lerpf(v.y, v.z, float(h - ROW_SHOULDER) / float(ROW_SIDE_GLASS_HI - ROW_SHOULDER))
	return o * 0.5 if h == ROW_P3 else o


func _shear_weight(s: float) -> float:
	if s <= s_side1:
		return clampf(1.0 - (s_side1 - s) / 0.6, 0.0, 1.0)
	return clampf(1.0 - (s - s_side1) / maxf(L - s_side1, 0.05), 0.0, 1.0)

## Half-row index and side sign for a full-section column j.
## j = 0 is the right rocker, j = ROWS-1 the centerline top, j = 2*ROWS-2 the left rocker.
static func half_row(j: int) -> int:
	return j if j < ROWS else 2 * ROWS - 2 - j


static func side_sign(j: int) -> float:
	if j < ROWS - 1:
		return 1.0
	if j > ROWS - 1:
		return -1.0
	return 0.0


func to_vehicle(s: float, y: float, z: float) -> Vector3:
	return Vector3(y, z, s - L * 0.5)


func _build_grid() -> void:
	grid.clear()
	var nc: int = full_columns()
	_compute_row_shear()
	for i: int in range(stations.size()):
		var s: float = stations[i]
		var half: PackedVector2Array = section_half(s)
		var w: float = _shear_weight(s)
		var sheared: Dictionary = {}
		var row: PackedVector3Array = PackedVector3Array()
		row.resize(nc)
		for j: int in range(nc):
			var h: int = half_row(j)
			var q: Vector2 = half[h]
			var sh: float = row_shear[h] * w if crowned == null else lean_shift(s, h)
			if absf(sh) > 1e-5:
				if not sheared.has(h):
					sheared[h] = section_half(s + sh)[h]
					if crowned != null and h < ROW_BELT: # keep the rows in order above a wheel opening
						var zh: float = lerpf(half[0].y, section_half(s + sh)[ROW_BELT].y, (half[h].y - half[0].y) / maxf(half[ROW_BELT].y - half[0].y, 0.01))
						sheared[h] = Vector2(crowned.side_x(s + sh, zh), zh)
				q = sheared[h]
				row[j] = to_vehicle(s + sh, q.x * side_sign(j) if j != ROWS - 1 else 0.0, q.y)
				continue
			row[j] = to_vehicle(s, q.x * side_sign(j) if j != ROWS - 1 else 0.0, q.y)
		grid.append(row)
	grid_normals.clear()
	for i: int in range(grid.size()):
		var nr: PackedVector3Array = PackedVector3Array()
		nr.resize(nc)
		for j: int in range(nc):
			var n: Vector3 = VGMeshBuilder._grid_normal(grid, i, j, false) if crowned == null else _crowned_normal(i, j)
			# Sheared greenhouse rows next to unsheared crown rows make skewed
			# quads whose cross product can fold the normal inward: the side
			# rows always face outward.
			var hr: int = half_row(j)
			var sg: float = side_sign(j)
			if sg != 0.0 and hr >= ROW_SHOULDER and hr <= ROW_CROWN_GLASS_LO and n.x * sg < 0.0:
				n = Vector3(-n.x, n.y, n.z).normalized()
			nr[j] = n
		grid_normals.append(nr)


## Normals of the crowned body. The side takes them from the surface itself, so
## rows squeezed over a wheel opening do not shade as a patch. Elsewhere: slopes
## from the neighbours, weighted for uneven spacing.
func _crowned_normal(i: int, j: int) -> Vector3:
	var row: PackedVector3Array = grid[i]
	var h: int = half_row(j)
	var sg: float = side_sign(j)
	if h <= ROW_BELT:
		var sn: Vector3 = crowned.side_normal(row[j].z + L * 0.5, row[j].y)
		return Vector3(sn.x * sg, sn.y, sn.z)
	var ip: int = maxi(i - 1, 0)
	var iq: int = mini(i + 1, grid.size() - 1)
	if cab_wall: # the cab and the bed do not shade into each other across the gap
		if stations[i] < s_roof_rear + 0.004 and stations[iq] > s_roof_rear + 0.004:
			iq = i
		elif stations[i] > s_deck_front - 0.004 and stations[ip] < s_deck_front - 0.004:
			ip = i
	var di: Vector3 = _slope3(grid[ip][j], row[j], grid[iq][j])
	var dj: Vector3 = _slope3(row[maxi(j - 1, 0)], row[j], row[mini(j + 1, row.size() - 1)])
	var n: Vector3 = dj.cross(di)
	return n.normalized() if n.length_squared() > 1e-16 else Vector3.UP


static func _slope3(a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var la: float = a.distance_to(b)
	var lc: float = b.distance_to(c)
	if la < 1e-6:
		return (c - b) / maxf(lc, 1e-6)
	if lc < 1e-6:
		return (b - a) / la
	return ((b - a) / la * lc + (c - b) / lc * la) / (la + lc)


# ---------------------------------------------------------------- queries

## Point on the surface at arbitrary station s and fractional half-row,
## on the given side (+1 right, -1 left). Returns {pos, normal}.
func sample(s: float, row_f: float, side: float = 1.0) -> Dictionary:
	var p: Vector3 = _point(s, row_f, side)
	var ds: float = 0.01
	var dr: float = 0.05
	var ps: Vector3 = _point(minf(s + ds, L), row_f, side) - _point(maxf(s - ds, 0.0), row_f, side)
	var pr: Vector3 = _point(s, minf(row_f + dr, float(ROWS - 1)), side) - _point(s, maxf(row_f - dr, 0.0), side)
	var n: Vector3 = pr.cross(ps) if side > 0.0 else ps.cross(pr)
	if n.length_squared() < 1e-14:
		n = Vector3(side, 0, 0)
	return {"pos": p, "normal": n.normalized()}


func _point(s: float, row_f: float, side: float) -> Vector3:
	var x: float = clampf(s, 0.0, L) / Q_STEP
	var i0: int = int(floor(x))
	var ts: float = x - float(i0)
	var a: PackedVector2Array = _q_section(i0)
	var r0: int = clampi(int(floor(row_f)), 0, ROWS - 1)
	var r1: int = mini(r0 + 1, ROWS - 1)
	var t: float = row_f - float(r0)
	var q: Vector2 = a[r0].lerp(a[r1], t)
	if ts > 1e-4:
		var b: PackedVector2Array = _q_section(i0 + 1)
		q = q.lerp(b[r0].lerp(b[r1], t), ts)
	return to_vehicle(s, q.x * side, q.y)


## Row (fractional) on the lower body whose height is z at station s.
func row_at_height(s: float, z: float) -> float:
	var x: float = clampf(s, 0.0, L) / Q_STEP
	var i0: int = int(floor(x))
	var ts: float = x - float(i0)
	var h0: PackedVector2Array = _q_section(i0)
	var h1: PackedVector2Array = h0 if ts < 1e-4 else _q_section(i0 + 1)
	if ts < 1e-4:
		ts = 0.0
	var prev: float = h0[0].lerp(h1[0], ts).y
	for r: int in range(1, ROWS):
		var cur: float = h0[r].lerp(h1[r], ts).y
		if cur >= z:
			return float(r - 1) + clampf((z - prev) / maxf(cur - prev, 1e-6), 0.0, 1.0)
		prev = cur
	return float(ROWS - 1)


## Half-width of the outer skin at station s and height z (lower body/sides).
func half_width_at(s: float, z: float) -> float:
	var x: float = clampf(s, 0.0, L) / Q_STEP
	var i0: int = int(floor(x))
	var ts: float = x - float(i0)
	var wa: float = _width_in(_q_section(i0), z)
	if ts < 1e-4:
		return wa
	return lerpf(wa, _width_in(_q_section(i0 + 1), z), ts)


func _width_in(half: PackedVector2Array, z: float) -> float:
	for r: int in range(1, ROWS):
		if half[r].y >= z:
			var a: Vector2 = half[r - 1]
			var b: Vector2 = half[r]
			var t: float = clampf((z - a.y) / maxf(b.y - a.y, 1e-6), 0.0, 1.0)
			return lerpf(a.x, b.x, t)
	return 0.0


func top_z(s: float) -> float:
	return c_top.eval(s)


func belt_z(s: float) -> float:
	var x: float = clampf(s, 0.0, L) / Q_STEP
	var i0: int = int(floor(x))
	var ts: float = x - float(i0)
	var a: Vector2 = _q_section(i0)[ROW_BELT]
	if ts < 1e-4:
		return a.y
	return a.lerp(_q_section(i0 + 1)[ROW_BELT], ts).y


func is_side_glass(s: float) -> bool:
	return (s > s_side0 and s < s_b0) or (s > s_b1 and s < s_side1)


func is_side_window_zone(s: float) -> bool:
	return s > s_side0 and s < s_side1


func is_windshield(s: float) -> bool:
	return s > s_ws0 and s < s_ws1


func is_backlight(s: float) -> bool:
	return s > s_bl0 and s < s_bl1


## Axle stations in the body frame. Overhangs are measured from the bumper
## tips, which sit end_bulge beyond the loft ends.
func front_axle_s() -> float:
	return dims.front_axle_s() - end_bulge


func rear_axle_s() -> float:
	return dims.rear_axle_s() - end_bulge
