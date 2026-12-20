class_name VGFasciaLayout
extends RefCounted
## Everything on the nose and tail, solved once and in order.
##
## All outlines are in the end view (lateral, height) for the +x side unless they
## sit on the centreline. Lamps are placed first, then the grille takes what is
## left between them, then the bumper line runs under both, then intake, fogs and
## plate share the bumper. No part works out another part's edge for itself, so
## parts cannot overlap.

const GAP: float = 0.022

var shape: VGBodyShape
var ext: VGExteriorSpec

# Front
var f_top: float
var f_bump: float # top edge of the front bumper
var f_low: float
var head: Array[PackedVector2Array] = [] # one lamp, or two round ones
var head_box: Rect2
var grilles: Array[PackedVector2Array] = []
var grille_box: Rect2
var intake: PackedVector2Array = PackedVector2Array()
var fog: Vector3 = Vector3.ZERO # lateral, height, radius (0 = none)
var plate_f: float
var strip_f: float
# Rear
var r_top: float
var r_bump: float
var r_low: float
var tail: Array[PackedVector2Array] = []
var tail_box: Rect2
var plate_r: float
var plate_pocket: PackedVector2Array = PackedVector2Array()
var strip_r: float


func _init(sh: VGBodyShape, spec: VGExteriorSpec) -> void:
	shape = sh
	ext = spec
	_front()
	if not shape.is_chassis_cab:
		_rear()


static func _bounds(o: PackedVector2Array) -> Rect2:
	var r: Rect2 = Rect2(o[0], Vector2.ZERO)
	for p: Vector2 in o:
		r = r.expand(p)
	return r


## Widest lateral position that is still within `depth` of the end of the car
## over a height range (further back an end-view outline smears along the side).
func _wrap_limit(end: int, z0: float, z1: float, depth: float) -> float:
	var s: float = depth if end == 0 else shape.L - depth
	var y: float = INF
	for z: float in [z0, (z0 + z1) * 0.5, z1 - 0.005]:
		var w: float = shape.half_width_at(s, z)
		if w > 0.3:
			y = minf(y, w)
	return (y if y < INF else shape.half_w * 0.8) - 0.012


func _front() -> void:
	f_low = shape.c_lo.eval(0.0)
	f_top = maxf(shape.section_half(shape.s_hood)[VGBodyShape.ROW_BELT].y, shape.section_half(0.0)[VGBodyShape.ROW_BELT].y)
	var face: float = f_top - f_low
	var bump_min: float = clampf(shape.prof.bumper_height, 0.2, face * 0.6)
	var z1: float = f_top - 0.014
	var h: float = minf(ext.headlight_height, face - bump_min - 0.05)
	var z0: float = z1 - h
	var wrap: bool = ext.headlight_style in [VGExteriorSpec.HeadlightStyle.WRAPAROUND, VGExteriorSpec.HeadlightStyle.SLIM]
	var y_out: float = _wrap_limit(0, z0, z1, 0.25 if wrap else 0.11)
	var y_in: float = maxf(y_out - ext.headlight_width, 0.16)
	var tp: float = ext.headlight_taper
	match ext.headlight_style:
		VGExteriorSpec.HeadlightStyle.ROUND_TWIN:
			var r: float = minf(h * 0.5, 0.085)
			var zc: float = z1 - r
			head.append(VGExteriorGenerator.rrect(y_out - r, zc, r * 2.0, r * 2.0, r, 6))
			var r2: float = r * 0.86
			head.append(VGExteriorGenerator.rrect(y_out - r * 2.0 - 0.022 - r2, zc, r2 * 2.0, r2 * 2.0, r2, 6))
		VGExteriorSpec.HeadlightStyle.RECTANGULAR:
			head.append(VGExteriorGenerator.lamp_outline(y_in, y_out, z0 + h * tp * 0.25, z1, z0, z1, 0.018))
		VGExteriorSpec.HeadlightStyle.SLIM:
			head.append(VGExteriorGenerator.lamp_outline(y_in, y_out, z1 - h * 0.62, z1 - h * 0.1, z1 - h * 0.78, z1, 0.028))
		_:
			# Deep inboard, sweeping up and back around the corner (or the reverse).
			head.append(VGExteriorGenerator.lamp_outline(y_in, y_out, z0 + h * maxf(-tp, 0.0), z1 - 0.006, z0 + h * maxf(tp, 0.0), z1, 0.032))
	head_box = _bounds(head[0])
	for o: PackedVector2Array in head:
		head_box = head_box.merge(_bounds(o))
	# Grille between the lamps.
	var gw: float = minf(ext.grille_width, (head_box.position.x - GAP) * 2.0)
	var gh: float = minf(ext.grille_height, face - bump_min - 0.04)
	f_bump = minf(head_box.position.y, f_top - 0.02 - gh) - 0.02
	# Tall noses keep a painted panel between the lamps and the bumper.
	f_bump = minf(f_bump, f_low + bump_min * 1.45)
	if gw > 0.2 and gh > 0.035:
		var gz1: float = f_top - 0.02
		var gz0: float = gz1 - gh
		var zc2: float = (gz0 + gz1) * 0.5
		match ext.grille_shape:
			VGExteriorSpec.GrilleShape.TRAPEZOID:
				grilles.append(_sym([Vector2(gw * 0.5, gz1), Vector2(gw * 0.5 - gh * 0.45, gz0)], minf(0.03, gh * 0.3)))
			VGExteriorSpec.GrilleShape.OVAL:
				grilles.append(VGExteriorGenerator.rrect(0.0, zc2, gw, gh, gh * 0.48, 8))
			VGExteriorSpec.GrilleShape.SPLIT:
				var hw: float = (gw - 0.05) * 0.5
				for sd: float in [1.0, -1.0]:
					grilles.append(VGExteriorGenerator.rrect(sd * (0.025 + hw * 0.5), zc2, hw, gh, minf(0.035, gh * 0.35), 5))
			_:
				grilles.append(VGExteriorGenerator.rrect(0.0, zc2, gw, gh, minf(0.022, gh * 0.3), 5))
		grille_box = Rect2(-gw * 0.5, gz0, gw, gh)
	# Bumper: rub line in the upper part, opening below it, plate across both.
	var bh: float = f_bump - f_low
	strip_f = f_bump - bh * 0.30
	var i1: float = f_bump - bh * 0.46
	var i0: float = f_low + maxf(bh * 0.13, 0.035)
	plate_f = maxf(f_low + 0.1, i1 - 0.02)
	if ext.lower_intake and i1 - i0 > 0.045:
		var iw: float = minf(shape.half_w * 1.02, (shape.half_width_at(0.0, (i0 + i1) * 0.5) - 0.06) * 2.0)
		if ext.fog_lights:
			iw = minf(iw, shape.half_w * 0.86)
		intake = _sym([Vector2(iw * 0.5 - (i1 - i0) * 0.22, i1), Vector2(iw * 0.5, i0)], minf(0.024, (i1 - i0) * 0.35))
	if ext.fog_lights:
		var fr: float = clampf((i1 - i0) * 0.4, 0.026, 0.045)
		var inner: float = (_bounds(intake).end.x if not intake.is_empty() else 0.3) + 0.03 + fr
		var outer: float = _wrap_limit(0, i0, i1, 0.16) - fr - 0.02
		if outer > inner:
			fog = Vector3(minf(inner + 0.05, outer), (i0 + i1) * 0.5, fr)


func _rear() -> void:
	r_low = shape.c_lo.eval(shape.L)
	r_top = shape.section_half(shape.L)[VGBodyShape.ROW_BELT].y
	var face: float = r_top - r_low
	r_bump = r_low + clampf(shape.prof.bumper_height * 1.12, 0.2, face * 0.5)
	var z1: float = r_top - 0.016
	var z_min: float = r_bump + 0.03
	var h: float = minf(ext.taillight_height, z1 - z_min)
	var z0: float = z1 - h
	var tp: float = ext.taillight_taper
	var corner: bool = ext.taillight_style in [VGExteriorSpec.TaillightStyle.WRAPAROUND, VGExteriorSpec.TaillightStyle.VERTICAL, VGExteriorSpec.TaillightStyle.TRIANGLE]
	var y_out: float = _wrap_limit(1, z0, z1, minf(0.2, shape.prof.rear_plan_radius * 0.8) if corner else 0.04)
	var y_in: float = maxf(y_out - ext.taillight_width, 0.1)
	match ext.taillight_style:
		VGExteriorSpec.TaillightStyle.ROUND:
			var r: float = minf(h * 0.5, 0.075)
			for k: int in range(2):
				tail.append(VGExteriorGenerator.rrect(y_out - r - float(k) * (r * 2.0 + 0.018), z1 - r - 0.004, r * 2.0, r * 2.0, r, 6))
		VGExteriorSpec.TaillightStyle.VERTICAL:
			var w: float = clampf(ext.taillight_width, 0.13, 0.22)
			var zb: float = maxf(z_min, z1 - maxf(h * 2.1, 0.3))
			if shape.has_bed:
				z1 -= 0.05
			tail.append(VGExteriorGenerator.lamp_outline(y_out - w * (1.0 - 0.5 * maxf(tp, 0.0)), y_out, zb, z1, zb, z1, 0.022))
			if absf(tp) > 0.05:
				# Narrower at one end: an upright lamp that leans into the corner.
				tail[0] = VGExteriorGenerator.quad_outline([Vector2(y_out, z1), Vector2(y_out - w * (1.0 - maxf(tp, 0.0)), z1), Vector2(y_out - w * (1.0 + minf(tp, 0.0)), zb), Vector2(y_out, zb)], 0.022)
		VGExteriorSpec.TaillightStyle.TRIANGLE:
			tail.append(VGExteriorGenerator.quad_outline([Vector2(y_out, z1), Vector2(y_in, z1), Vector2(y_in + (y_out - y_in) * 0.42, z0), Vector2(y_out, z0)], 0.028))
		VGExteriorSpec.TaillightStyle.HORIZONTAL_BAR:
			tail.append(VGExteriorGenerator.lamp_outline(y_in, y_out, z0, z1, z0, z1, 0.014))
		_:
			tail.append(VGExteriorGenerator.lamp_outline(y_in, y_out, z0 + h * maxf(-tp, 0.0), z1, z0 + h * maxf(tp, 0.0), z1, 0.028))
	tail_box = _bounds(tail[0])
	for o: PackedVector2Array in tail:
		tail_box = tail_box.merge(_bounds(o))
	# Plate: between the lamps on the lid when there is room, else in the bumper.
	var bh: float = r_bump - r_low
	strip_r = r_bump - bh * 0.34
	var room: float = r_top - 0.05 - r_bump
	if tail_box.position.x > 0.27 and room > 0.2 and not shape.has_bed and not ext.spare_wheel:
		plate_r = clampf((r_top - 0.04 + r_bump) * 0.5, r_bump + 0.11, r_top - 0.15)
		plate_pocket = VGExteriorGenerator.rrect(0.0, plate_r, 0.40, 0.19, 0.02, 4)
	else:
		plate_r = r_low + bh * 0.52
		if shape.has_bed:
			plate_r = r_bump + 0.12


## Outline symmetric about the centreline from its +x points, top to bottom.
static func _sym(right: Array[Vector2], r: float) -> PackedVector2Array:
	var pts: Array[Vector2] = []
	for p: Vector2 in right:
		pts.append(p)
	for k: int in range(right.size() - 1, -1, -1):
		pts.append(Vector2(-right[k].x, right[k].y))
	return VGExteriorGenerator.quad_outline(pts, r)
