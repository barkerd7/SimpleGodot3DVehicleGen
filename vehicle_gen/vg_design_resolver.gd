class_name VGDesignResolver
extends RefCounted
## Applies a VGDesignLanguage to a resolved definition (overhaul 4.1, 10).
##
## Runs in two stages around the flat variation rules:
##   apply_shape()       before the rules: proportions (stage 2) and body
##                       design (stage 3) as coupled deltas on the archetype.
##   apply_components()  after the rules: component choices that must agree
##                       with the family (stage 4), drawn from the "design"
##                       stream so they stay reproducible and isolated.
##
## Every trait is a delta e = 2 * (value - 0.5) in -1..1, so a language at 0.5
## leaves the archetype exactly as authored. Traits that belong together are
## driven together here rather than drawn independently.


static func _e(v: float) -> float:
	return clampf((v - 0.5) * 2.0, -1.0, 1.0)


static func apply_shape(d: VehicleDefinition) -> void:
	var l: VGDesignLanguage = d.design
	if l == null:
		return
	var b: VGBodyProfile = d.body
	var s: VGSurfaceDesign = d.surface
	var m: VGDimensions = d.dimensions
	var car: bool = b.architecture in [VGBodyProfile.Architecture.THREE_BOX, VGBodyProfile.Architecture.TWO_BOX, VGBodyProfile.Architecture.WAGON]

	# ---- Stage 2: proportions
	var eh: float = _e(l.hood_length)
	# Long hood: cabin moves back as a unit (windshield rake kept), hood edge rises.
	b.cowl += 0.03 * eh
	b.roof_front += 0.026 * eh
	b.hood_front_height += 0.01 * eh
	var eg: float = _e(l.greenhouse_height)
	b.beltline_height -= 0.03 * eg
	b.cowl_height -= 0.015 * eg
	b.roof_width = clampf(b.roof_width + 0.025 * eg, 0.55, 0.9)
	var er: float = _e(l.roof_curvature)
	b.roof_front_radius *= 1.0 + 0.3 * er
	b.roof_rear_radius *= 1.0 + 0.3 * er
	b.roof_crown = maxf(0.0, b.roof_crown + 0.01 * er)
	b.c_pillar_lag = maxf(0.0, b.c_pillar_lag + 0.03 * er)
	var erc: float = _e(l.rear_character)
	if not _two_box(b):
		b.deck_height += 0.018 * erc
		if b.architecture == VGBodyProfile.Architecture.THREE_BOX: # trucks keep their upright cab back
			b.deck_front = clampf(b.deck_front + 0.01 * erc, b.roof_rear + 0.06, b.deck_end - 0.06)
	b.tail_radius *= 1.0 - 0.35 * erc
	var ea: float = _e(l.aggressiveness)
	b.nose_height -= 0.02 * ea
	b.hood_front_height -= 0.012 * ea
	b.front_bumper_bottom = maxf(0.08, b.front_bumper_bottom - 0.015 * ea)
	b.beltline_rise += 0.02 * ea
	if car:
		m.ground_clearance = maxf(0.11, m.ground_clearance - 0.01 * ea)
	d.wheels.arch_gap = clampf(d.wheels.arch_gap - 0.01 * ea, 0.02, 0.1)

	# ---- Stage 3: body design
	var ec: float = _e(l.corner_treatment)
	b.front_plan_radius *= 1.0 - 0.28 * ec
	b.rear_plan_radius *= 1.0 - 0.28 * ec
	b.nose_radius *= 1.0 - 0.35 * ec
	s.fender_flatness = clampf(s.fender_flatness + 0.22 * ec, 0.0, 1.0)
	s.door_flatness = clampf(s.door_flatness + 0.25 * ec, 0.0, 1.0)
	s.quarter_flatness = clampf(s.quarter_flatness + 0.22 * ec, 0.0, 1.0)
	var es: float = _e(l.shoulder_prominence)
	s.fender_top_sharpness = clampf(s.fender_top_sharpness + 0.18 * ec + 0.15 * es, 0.0, 1.0)
	s.deck_shoulder_sharpness = clampf(s.deck_shoulder_sharpness + 0.18 * ec + 0.15 * es, 0.0, 1.0)
	s.door_belt_tuck = maxf(0.01, s.door_belt_tuck + 0.01 * es)
	s.quarter_belt_tuck = maxf(0.01, s.quarter_belt_tuck + 0.008 * es)
	var ef: float = _e(l.fender_definition)
	s.front_fender_swell = maxf(0.0, s.front_fender_swell * (1.0 + 0.7 * ef) + 0.004 * ef)
	s.rear_haunch_swell = maxf(0.0, s.rear_haunch_swell * (1.0 + 0.7 * ef) + 0.004 * ef + 0.006 * maxf(es, 0.0))
	b.arch_flare = maxf(0.0, b.arch_flare + 0.004 * ef)
	# Arch outline and lip: Japanese cars of the period favour a wider,
	# flatter-topped opening; defined fenders get a crisper rolled lip.
	if l.family == VGDesignLanguage.Family.JAPANESE and s.arch_profile == VGSurfaceDesign.ArchProfile.CIRCULAR:
		s.arch_profile = VGSurfaceDesign.ArchProfile.FLATTENED
	s.arch_lip = clampf(s.arch_lip + 0.004 * ef, 0.0, 0.03)
	var ehc: float = _e(l.hood_character)
	s.hood_bulge = maxf(0.0, s.hood_bulge + 0.006 * ehc)
	s.hood_crease_depth = maxf(0.0, s.hood_crease_depth + 0.003 * ehc)
	b.hood_crown = maxf(0.004, b.hood_crown * (1.0 - 0.3 * ehc))
	var ex: float = _e(l.surface_complexity)
	var lines: Array[VGFeatureLine] = []
	for fl: VGFeatureLine in s.feature_lines:
		if fl == null:
			continue
		var c: VGFeatureLine = fl.duplicate() as VGFeatureLine
		if c.kind == VGFeatureLine.Kind.SHOULDER:
			c.depth *= 1.0 + 0.7 * es
			c.sharpness = clampf(c.sharpness + 0.25 * ec, 0.0, 1.0)
		else:
			c.depth *= 1.0 + 0.4 * ex
		# Simple surfaces drop the secondary lines.
		if ex < -0.4 and c.kind != VGFeatureLine.Kind.SHOULDER:
			continue
		lines.append(c)
	if ex > 0.4:
		# Complex surfaces add a crisp sill line above the rocker.
		lines.append(VGFeatureLine.make(VGFeatureLine.Kind.RIDGE, 0.12, 0.14, 0.22, 0.8, 0.003 * ex, 0.012, 0.8, 0.2))
	s.feature_lines = lines


static func apply_components(d: VehicleDefinition, rng: VGRng) -> void:
	var l: VGDesignLanguage = d.design
	if l == null:
		return
	var x: VGExteriorSpec = d.exterior
	var r: RandomNumberGenerator = rng.keyed("design", "components")
	var efc: float = _e(l.front_character)
	x.grille_width = clampf(x.grille_width * (1.0 + 0.35 * efc), 0.25, 1.3)
	x.grille_height = clampf(x.grille_height * (1.0 + 0.5 * efc), 0.05, 0.45)
	x.grille_chrome_surround = efc > -0.3
	match l.family:
		VGDesignLanguage.Family.JAPANESE:
			x.grille_style = [VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS, VGExteriorSpec.GrilleStyle.MESH, VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS][r.randi_range(0, 2)]
			if x.headlight_style != VGExteriorSpec.HeadlightStyle.RECTANGULAR:
				x.headlight_style = VGExteriorSpec.HeadlightStyle.WRAPAROUND
			x.chrome_window_trim = false
		VGDesignLanguage.Family.AMERICAN:
			x.grille_style = [VGExteriorSpec.GrilleStyle.EGG_CRATE, VGExteriorSpec.GrilleStyle.VERTICAL_BARS, VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS][r.randi_range(0, 2)]
			x.side_molding = true
			x.chrome_window_trim = efc > 0.4
		VGDesignLanguage.Family.EUROPEAN:
			x.grille_style = [VGExteriorSpec.GrilleStyle.MESH, VGExteriorSpec.GrilleStyle.VERTICAL_BARS][r.randi_range(0, 1)]
			if x.headlight_style == VGExteriorSpec.HeadlightStyle.WRAPAROUND:
				x.headlight_style = [VGExteriorSpec.HeadlightStyle.SLIM, VGExteriorSpec.HeadlightStyle.ROUND_TWIN][r.randi_range(0, 1)]
			x.chrome_window_trim = r.randf() < 0.4
	# Aggressive designs carry fog lamps and no rub strips.
	var ea: float = _e(l.aggressiveness)
	x.fog_lights = x.fog_lights or ea > 0.2
	if ea > 0.3 and x.bumper_style == VGExteriorSpec.BumperStyle.BODY_COLOR:
		x.rub_strips = false


static func _two_box(b: VGBodyProfile) -> bool:
	return b.architecture in [VGBodyProfile.Architecture.TWO_BOX, VGBodyProfile.Architecture.WAGON, VGBodyProfile.Architecture.VAN]
