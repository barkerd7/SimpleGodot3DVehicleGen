class_name VGDesignTheme
extends RefCounted
## Coordinated looks. A seed first picks a mood its family
## allows, then a front, a rear, a window outline and trim that suit the mood.
## To add variety, add an entry here: no code needs to know about it.
##
## Keys are "x" exterior, "b" body, "s" surface. Body and surface numbers are
## added to the class's own values, exterior values replace them.

enum Mood { SOFT, FORMAL, CRISP, SPORT }

const H = VGExteriorSpec.HeadlightStyle
const T = VGExteriorSpec.TaillightStyle
const G = VGExteriorSpec.GrilleStyle
const O = VGExteriorSpec.GrilleShape

const MOODS_BY_FAMILY: Dictionary = {
	VGDesignLanguage.Family.NEUTRAL: [Mood.SOFT, Mood.FORMAL, Mood.CRISP, Mood.SPORT],
	VGDesignLanguage.Family.JAPANESE: [Mood.SOFT, Mood.SOFT, Mood.CRISP, Mood.SPORT],
	VGDesignLanguage.Family.AMERICAN: [Mood.FORMAL, Mood.FORMAL, Mood.SOFT, Mood.SPORT],
	VGDesignLanguage.Family.EUROPEAN: [Mood.CRISP, Mood.CRISP, Mood.SPORT, Mood.FORMAL],
}

## Whole-body character of each mood, for cars.
const MOOD_BODY: Dictionary = {
	Mood.SOFT: {"b": {"deck_height": -0.012, "nose_height": -0.02, "roof_crown": 0.008, "front_plan_radius": 0.05, "rear_plan_radius": 0.05, "tail_radius": 0.03}, "s": {"nose_sweep": 0.03, "tail_sweep": 0.03}},
	Mood.FORMAL: {"b": {"deck_height": 0.012, "tail_height": 0.015, "hood_front_height": 0.015, "nose_height": 0.03, "front_plan_radius": -0.10, "rear_plan_radius": -0.06, "tail_radius": -0.03, "roof_front": 0.004}, "s": {"nose_sweep": -0.03, "tail_sweep": -0.02, "door_flatness": 0.15}},
	Mood.CRISP: {"b": {"beltline_rise": 0.010, "front_plan_radius": -0.05, "tail_radius": -0.02, "hood_crown": 0.004}, "s": {"fender_top_sharpness": 0.2, "deck_shoulder_sharpness": 0.2, "rear_haunch_swell": 0.004}},
	Mood.SPORT: {"b": {"nose_height": -0.03, "hood_front_height": -0.008, "beltline_rise": 0.020, "deck_height": 0.018, "roof_rear": -0.008}, "s": {"rear_haunch_swell": 0.008, "front_fender_swell": 0.005, "nose_sweep": 0.02}},
}

## The same for SUVs and vans.
const MOOD_BODY_TALL: Dictionary = {
	Mood.SOFT: {"b": {"front_plan_radius": 0.10, "rear_plan_radius": 0.06, "nose_height": -0.04, "hood_front_height": -0.015, "nose_radius": 0.04, "roof_crown": 0.012, "roof_front_radius": 0.10, "roof_width": -0.02}, "s": {"nose_sweep": 0.05, "tail_sweep": 0.03}},
	Mood.FORMAL: {"b": {"hood_front_height": 0.012, "roof_front": -0.010, "front_plan_radius": -0.06, "roof_width": 0.015, "roof_rear_radius": -0.02}, "s": {"nose_sweep": -0.03, "door_flatness": 0.1}},
	Mood.CRISP: {"b": {"beltline_rise": 0.020, "front_plan_radius": -0.03, "hood_crown": 0.010}, "s": {"fender_top_sharpness": 0.15, "rear_haunch_swell": 0.008, "front_fender_swell": 0.008}},
	Mood.SPORT: {"b": {"beltline_height": 0.014, "beltline_rise": 0.035, "roof_front": 0.010, "roof_crown": 0.006, "nose_height": -0.02}, "s": {"front_fender_swell": 0.014, "rear_haunch_swell": 0.016, "nose_sweep": 0.03}},
}

const CAR_FRONTS: Array = [
	{"id": "swept", "moods": [Mood.SOFT, Mood.SPORT], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.43, "headlight_height": 0.165, "headlight_taper": 0.38, "grille_shape": O.TRAPEZOID, "grille_style": G.MESH, "grille_width": 0.54, "grille_height": 0.10, "grille_chrome_surround": false}},
	{"id": "oval", "moods": [Mood.SOFT], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.37, "headlight_height": 0.17, "headlight_taper": -0.25, "grille_shape": O.OVAL, "grille_style": G.EGG_CRATE, "grille_width": 0.46, "grille_height": 0.115, "grille_chrome_surround": true}},
	{"id": "upright", "moods": [Mood.FORMAL], "x": {"headlight_style": H.RECTANGULAR, "headlight_width": 0.40, "headlight_height": 0.135, "headlight_taper": 0.0, "grille_shape": O.RECTANGLE, "grille_style": G.VERTICAL_BARS, "grille_width": 0.62, "grille_height": 0.19, "grille_chrome_surround": true}},
	{"id": "wide_bar", "moods": [Mood.FORMAL, Mood.SOFT], "x": {"headlight_style": H.RECTANGULAR, "headlight_width": 0.36, "headlight_height": 0.13, "headlight_taper": 0.2, "grille_shape": O.TRAPEZOID, "grille_style": G.SLOT, "grille_width": 0.84, "grille_height": 0.12, "grille_chrome_surround": true}},
	{"id": "twin_round", "moods": [Mood.CRISP, Mood.SPORT], "x": {"headlight_style": H.ROUND_TWIN, "headlight_width": 0.40, "headlight_height": 0.165, "grille_shape": O.SPLIT, "grille_style": G.VERTICAL_BARS, "grille_width": 0.50, "grille_height": 0.15, "grille_chrome_surround": true}},
	{"id": "slim", "moods": [Mood.CRISP, Mood.SPORT], "x": {"headlight_style": H.SLIM, "headlight_width": 0.46, "headlight_height": 0.145, "projector_lamps": true, "grille_shape": O.RECTANGLE, "grille_style": G.HORIZONTAL_BARS, "grille_width": 0.58, "grille_height": 0.075, "grille_chrome_surround": false}},
	{"id": "shield", "moods": [Mood.CRISP, Mood.FORMAL], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.40, "headlight_height": 0.14, "headlight_taper": 0.12, "projector_lamps": true, "grille_shape": O.TRAPEZOID, "grille_style": G.HORIZONTAL_BARS, "grille_width": 0.60, "grille_height": 0.185, "grille_chrome_surround": true}},
	{"id": "slot_nose", "moods": [Mood.SPORT], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.40, "headlight_height": 0.15, "headlight_taper": 0.5, "projector_lamps": true, "grille_shape": O.OVAL, "grille_style": G.MESH, "grille_width": 0.42, "grille_height": 0.055, "grille_chrome_surround": false, "fog_lights": true}},
]

const CAR_REARS: Array = [
	{"id": "wrap", "moods": [Mood.SOFT, Mood.CRISP], "x": {"taillight_style": T.WRAPAROUND, "taillight_width": 0.42, "taillight_height": 0.145, "taillight_taper": 0.2}},
	{"id": "full_width", "moods": [Mood.FORMAL], "x": {"taillight_style": T.HORIZONTAL_BAR, "taillight_width": 0.44, "taillight_height": 0.135, "rear_garnish": true}},
	{"id": "tall_corner", "moods": [Mood.SOFT, Mood.FORMAL], "x": {"taillight_style": T.WRAPAROUND, "taillight_width": 0.27, "taillight_height": 0.20, "taillight_taper": -0.2}},
	{"id": "round", "moods": [Mood.SPORT], "x": {"taillight_style": T.ROUND, "taillight_width": 0.36, "taillight_height": 0.15}},
	{"id": "wedge", "moods": [Mood.CRISP, Mood.SPORT], "x": {"taillight_style": T.TRIANGLE, "taillight_width": 0.36, "taillight_height": 0.18}},
	{"id": "block", "moods": [Mood.CRISP, Mood.FORMAL], "x": {"taillight_style": T.HORIZONTAL_BAR, "taillight_width": 0.33, "taillight_height": 0.17}},
]

const CAR_WINDOWS: Array = [
	{"id": "six_light", "moods": [Mood.SOFT, Mood.CRISP], "x": {}, "set": {"quarter_window": true, "c_pillar_belt": 0.32}},
	{"id": "four_light", "moods": [Mood.FORMAL, Mood.SPORT], "x": {}, "set": {"quarter_window": false, "c_pillar_belt": 0.50}},
	{"id": "fast", "moods": [Mood.SPORT, Mood.SOFT], "x": {}, "set": {"quarter_window": true, "c_pillar_belt": 0.28}, "b": {"deck_front": 0.016, "roof_rear_radius": 0.10}},
	{"id": "limousine", "moods": [Mood.FORMAL, Mood.CRISP], "x": {}, "set": {"quarter_window": true, "c_pillar_belt": 0.42}, "b": {"roof_rear": 0.014, "deck_front": -0.012, "roof_rear_radius": -0.06}},
]

const TALL_REARS: Array = [
	{"id": "column", "moods": [Mood.FORMAL, Mood.CRISP], "x": {"taillight_style": T.VERTICAL, "taillight_width": 0.16, "taillight_height": 0.22, "taillight_taper": 0.0}},
	{"id": "leaning", "moods": [Mood.SOFT, Mood.SPORT], "x": {"taillight_style": T.VERTICAL, "taillight_width": 0.22, "taillight_height": 0.19, "taillight_taper": 0.45}},
	{"id": "boot", "moods": [Mood.SOFT, Mood.CRISP], "x": {"taillight_style": T.VERTICAL, "taillight_width": 0.22, "taillight_height": 0.18, "taillight_taper": -0.4}},
	{"id": "shield", "moods": [Mood.FORMAL, Mood.SPORT], "x": {"taillight_style": T.WRAPAROUND, "taillight_width": 0.25, "taillight_height": 0.22, "taillight_taper": 0.25}},
]

const TRUCK_FRONTS: Array = [
	{"id": "crate", "moods": [Mood.FORMAL], "x": {"headlight_style": H.RECTANGULAR, "headlight_width": 0.33, "headlight_height": 0.19, "headlight_taper": 0.0, "grille_shape": O.RECTANGLE, "grille_style": G.EGG_CRATE, "grille_width": 1.06, "grille_height": 0.24, "grille_chrome_surround": true}},
	{"id": "barred", "moods": [Mood.FORMAL, Mood.CRISP], "x": {"headlight_style": H.RECTANGULAR, "headlight_width": 0.27, "headlight_height": 0.23, "headlight_taper": 0.0, "grille_shape": O.TRAPEZOID, "grille_style": G.SLOT, "grille_width": 1.10, "grille_height": 0.26, "grille_chrome_surround": true}},
	{"id": "round", "moods": [Mood.SPORT, Mood.CRISP], "x": {"headlight_style": H.ROUND_TWIN, "headlight_width": 0.36, "headlight_height": 0.17, "grille_shape": O.RECTANGLE, "grille_style": G.VERTICAL_BARS, "grille_width": 0.84, "grille_height": 0.19, "grille_chrome_surround": false}},
	{"id": "swept", "moods": [Mood.SOFT, Mood.SPORT], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.38, "headlight_height": 0.20, "headlight_taper": 0.35, "grille_shape": O.TRAPEZOID, "grille_style": G.MESH, "grille_width": 0.82, "grille_height": 0.17, "grille_chrome_surround": false}},
	{"id": "nostrils", "moods": [Mood.SOFT, Mood.CRISP], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.34, "headlight_height": 0.18, "headlight_taper": 0.15, "grille_shape": O.SPLIT, "grille_style": G.HORIZONTAL_BARS, "grille_width": 0.84, "grille_height": 0.18, "grille_chrome_surround": true}},
]

const BED_REARS: Array = [
	{"id": "column", "moods": [Mood.FORMAL, Mood.CRISP], "x": {"taillight_style": T.VERTICAL, "taillight_width": 0.14, "taillight_height": 0.16, "taillight_taper": 0.0}},
	{"id": "tall", "moods": [Mood.SOFT, Mood.FORMAL], "x": {"taillight_style": T.VERTICAL, "taillight_width": 0.17, "taillight_height": 0.21, "taillight_taper": 0.2}},
	{"id": "block", "moods": [Mood.SPORT, Mood.CRISP], "x": {"taillight_style": T.HORIZONTAL_BAR, "taillight_width": 0.20, "taillight_height": 0.22}},
]

const VAN_FRONTS: Array = [
	{"id": "swept", "moods": [Mood.SOFT, Mood.SPORT], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.46, "headlight_height": 0.16, "headlight_taper": 0.4, "grille_shape": O.TRAPEZOID, "grille_style": G.MESH, "grille_width": 0.60, "grille_height": 0.085, "grille_chrome_surround": false}},
	{"id": "chrome_bar", "moods": [Mood.FORMAL, Mood.CRISP], "x": {"headlight_style": H.RECTANGULAR, "headlight_width": 0.40, "headlight_height": 0.15, "headlight_taper": 0.2, "grille_shape": O.TRAPEZOID, "grille_style": G.HORIZONTAL_BARS, "grille_width": 0.80, "grille_height": 0.115, "grille_chrome_surround": true}},
	{"id": "oval", "moods": [Mood.SOFT, Mood.FORMAL], "x": {"headlight_style": H.WRAPAROUND, "headlight_width": 0.38, "headlight_height": 0.17, "headlight_taper": -0.15, "grille_shape": O.OVAL, "grille_style": G.EGG_CRATE, "grille_width": 0.56, "grille_height": 0.11, "grille_chrome_surround": true}},
]

## Third pillar of tall two-box bodies.
const TALL_WINDOWS: Array = [
	{"id": "airy", "moods": [Mood.SOFT, Mood.CRISP], "x": {}},
	{"id": "thick_pillar", "moods": [Mood.SPORT, Mood.FORMAL], "x": {}, "b": {"c_pillar_width": 0.10, "c_pillar_belt": 0.10}},
	{"id": "raked", "moods": [Mood.SPORT, Mood.SOFT], "x": {}, "b": {"roof_rear": -0.025, "roof_rear_radius": 0.06}},
	{"id": "square", "moods": [Mood.FORMAL, Mood.CRISP], "x": {}, "b": {"roof_rear": 0.008, "roof_rear_radius": -0.03}},
]

## Body shape of an SUV, on top of its class and mood. "size" scales dimensions,
## "x" here is applied with the components.
const SUV_SHAPES: Array = [
	{"id": "estate", "moods": [Mood.SOFT, Mood.FORMAL, Mood.CRISP, Mood.SPORT], "x": {}},
	{"id": "box", "moods": [Mood.FORMAL, Mood.CRISP], "x": {"spare_wheel": true, "roof_rails": false},
		"size": {"height": 1.035, "length": 0.975},
		"b": {"roof_front": -0.045, "cowl": 0.012, "roof_rear": 0.034, "deck_end": 0.004, "roof_rear_radius": -0.05, "roof_front_radius": -0.06, "roof_width": 0.035, "roof_crown": -0.008, "nose_height": 0.03, "hood_front_height": 0.022, "cowl_height": 0.004, "beltline_height": -0.012, "beltline_rise": -0.03, "front_plan_radius": -0.12, "rear_plan_radius": -0.06, "c_pillar_width": 0.02},
		"s": {"nose_sweep": -0.05, "tail_sweep": -0.04, "windshield_sweep": -0.06, "backlight_sweep": -0.05, "roof_arch": -0.010, "door_flatness": 0.25, "fender_flatness": 0.25, "glass_bow": -0.008}},
	{"id": "crossover", "moods": [Mood.SOFT, Mood.SPORT], "x": {},
		"size": {"height": 0.945, "ground_clearance": 0.94},
		"b": {"roof_front": 0.020, "cowl": -0.018, "roof_rear": -0.085, "roof_rear_radius": 0.16, "roof_front_radius": 0.10, "roof_width": -0.035, "roof_crown": 0.010, "nose_height": -0.035, "hood_front_height": -0.015, "beltline_rise": 0.045, "front_plan_radius": 0.14, "rear_plan_radius": 0.08, "nose_radius": 0.05, "c_pillar_width": 0.06},
		"s": {"nose_sweep": 0.04, "tail_sweep": 0.03, "roof_arch": 0.010, "door_flatness": -0.35, "fender_flatness": -0.3, "rear_haunch_swell": 0.012, "front_fender_swell": 0.008}, "arch": VGSurfaceDesign.ArchProfile.CIRCULAR},
	{"id": "long_roof", "moods": [Mood.FORMAL, Mood.SOFT], "x": {"roof_rails": true},
		"size": {"length": 1.035},
		"b": {"roof_rear": 0.026, "roof_rear_radius": -0.02, "cowl": -0.008, "roof_front": -0.018, "c_pillar_width": -0.03, "beltline_height": -0.010, "beltline_rise": -0.02}},
	{"id": "short", "moods": [Mood.CRISP, Mood.SPORT], "doors": 2, "classes": [&"suv", &"compact_suv"], "x": {"spare_wheel": true},
		"size": {"length": 0.915, "wheelbase": 0.915, "height": 1.01},
		"b": {"roof_front": -0.005, "cowl": 0.018, "roof_rear": 0.012, "b_pillar_position": 0.09, "c_pillar_width": 0.08, "beltline_rise": 0.015, "rear_plan_radius": 0.02},
		"s": {"front_fender_swell": 0.010, "rear_haunch_swell": 0.010}, "arch": VGSurfaceDesign.ArchProfile.FLARED},
]

const A = VGBodyProfile.Architecture


## Before the size jitter: picks the theme and shapes the body.
static func apply_shape(d: VehicleDefinition, rng: VGRng) -> void:
	if not _wanted(d):
		return
	var m: int = mood(d, rng)
	var arch: int = d.body.architecture
	var tall: bool = arch in [A.PICKUP, A.VAN, A.BOX_TRUCK] or d.category == VehicleDefinition.Category.SUV
	if not tall:
		_add(d, MOOD_BODY[m])
	elif arch in [A.TWO_BOX, A.VAN]:
		_add(d, MOOD_BODY_TALL[m])
		d.dimensions.height *= 1.0 + [0.0, 0.012, 0.0, -0.018][m] * d.generation.variation_intensity
	if d.category == VehicleDefinition.Category.SUV and arch == A.TWO_BOX:
		var t: Dictionary = suv_shape(d, m, rng)
		_add(d, t)
		for k: String in t.get("size", {}):
			d.dimensions.set(k, float(d.dimensions.get(k)) * lerpf(1.0, float(t["size"][k]), minf(d.generation.variation_intensity, 1.0)))
		d.door_count = t.get("doors", d.door_count)
		if t.has("arch"):
			d.surface.arch_profile = t["arch"]
		d.body.deck_front = d.body.roof_rear
	if arch == A.THREE_BOX:
		_add(d, _pick(CAR_WINDOWS, m, rng, "windows"))
	elif arch in [A.TWO_BOX, A.WAGON] and d.category != VehicleDefinition.Category.SUV:
		_add(d, _pick(TALL_WINDOWS, m, rng, "windows"))
	# Width, track and tires grow together.
	var r: RandomNumberGenerator = rng.keyed("theme", "size")
	var f: float = r.randf_range(-0.014, 0.014) * d.generation.variation_intensity
	var dw: float = d.dimensions.width * f
	d.dimensions.width += dw
	d.dimensions.track_front += dw
	d.dimensions.track_rear += dw
	if f > 0.007:
		d.wheels.tire_width_mm += 10


## After the variation rules: lamps, grille and trim.
static func apply_components(d: VehicleDefinition, rng: VGRng) -> void:
	if not _wanted(d):
		return
	var m: int = mood(d, rng)
	var arch: int = d.body.architecture
	var x: VGExteriorSpec = d.exterior
	var suv: bool = d.category == VehicleDefinition.Category.SUV
	var fronts: Array = CAR_FRONTS
	if arch == A.VAN:
		fronts = VAN_FRONTS
	elif suv or arch in [A.PICKUP, A.BOX_TRUCK]:
		fronts = TRUCK_FRONTS
	_assign(x, _pick(fronts, m, rng, "front")["x"])
	if suv and d.dimensions.width < 1.84: # the truck faces are drawn for a two-metre nose
		x.grille_width *= 0.84
		x.headlight_width *= 0.92
		x.headlight_height *= 0.9
		x.grille_height *= 0.85
	if arch == A.PICKUP:
		_assign(x, _pick(BED_REARS, m, rng, "rear")["x"])
	elif arch != A.BOX_TRUCK:
		_assign(x, _pick(CAR_REARS if arch == A.THREE_BOX else TALL_REARS, m, rng, "rear")["x"])
	if arch == A.BOX_TRUCK:
		x.side_molding = false
	var r: RandomNumberGenerator = rng.keyed("theme", "trim")
	x.headlight_width *= r.randf_range(0.95, 1.06)
	x.taillight_width *= r.randf_range(0.95, 1.06)
	var car: bool = not suv and arch in [A.THREE_BOX, A.TWO_BOX, A.WAGON]
	if car:
		x.chrome_window_trim = m == Mood.FORMAL or (m == Mood.CRISP and r.randf() < 0.4)
		x.side_molding = m in [Mood.FORMAL, Mood.SOFT] or r.randf() < 0.4
		x.rub_strips = m == Mood.FORMAL or (m == Mood.SOFT and r.randf() < 0.5)
		x.handle_style = VGExteriorSpec.HandleStyle.FLUSH if m != Mood.CRISP and r.randf() < 0.35 else VGExteriorSpec.HandleStyle.PULL_BAR
		x.antenna_style = [1, 0, 2, 3][r.randi_range(0, 3)]
		x.fog_lights = x.fog_lights or m == Mood.SPORT
		if m == Mood.SPORT:
			x.exhaust_tips = 2
	elif suv:
		# Cladding is the clearest difference between two SUVs of one shape.
		if x.bumper_style != VGExteriorSpec.BumperStyle.CHROME:
			var c: float = r.randf()
			x.cladding = 1 if c < 0.4 else (2 if c < 0.7 else 0)
			x.bumper_style = VGExteriorSpec.BumperStyle.BODY_COLOR if x.cladding == 0 else VGExteriorSpec.BumperStyle.BLACK_PLASTIC
		x.roof_rails = r.randf() < 0.75
		x.fog_lights = r.randf() < 0.6
		if arch == A.TWO_BOX:
			_assign(x, suv_shape(d, m, rng)["x"])
			if x.spare_wheel:
				x.rear_garnish = false
			# A tailgate needs some run: on a vertical one the glass cannot be cut.
			d.body.roof_rear = minf(d.body.roof_rear, d.body.deck_end - 0.2 / d.dimensions.length)
			d.body.deck_front = d.body.roof_rear
	elif arch == A.PICKUP:
		if r.randf() < 0.3:
			x.bumper_style = VGExteriorSpec.BumperStyle.BODY_COLOR if m in [Mood.SOFT, Mood.SPORT] else VGExteriorSpec.BumperStyle.CHROME
		x.side_molding = r.randf() < 0.6
	elif arch == A.VAN:
		x.bumper_style = VGExteriorSpec.BumperStyle.BODY_COLOR if r.randf() < 0.6 else VGExteriorSpec.BumperStyle.BLACK_PLASTIC
		x.side_molding = r.randf() < 0.7
		x.roof_rails = r.randf() < 0.4


	_interior(d, m, rng)


## Cabin colours: [dash and doors, secondary, seats, carpet, two-tone].
const CABINS: Array = [
	{"id": "graphite", "moods": [Mood.SPORT, Mood.CRISP, Mood.FORMAL], "c": [Color(0.07, 0.07, 0.075), Color(0.2, 0.2, 0.21), Color(0.12, 0.12, 0.13), Color(0.06, 0.06, 0.065), 0.0]},
	{"id": "grey", "moods": [Mood.SOFT, Mood.CRISP], "c": [Color(0.19, 0.19, 0.2), Color(0.42, 0.42, 0.42), Color(0.3, 0.3, 0.31), Color(0.12, 0.12, 0.13), 0.0]},
	{"id": "beige", "moods": [Mood.SOFT, Mood.FORMAL], "c": [Color(0.33, 0.3, 0.25), Color(0.6, 0.56, 0.48), Color(0.58, 0.53, 0.44), Color(0.26, 0.22, 0.17), 0.0]},
	{"id": "two_tone", "moods": [Mood.FORMAL, Mood.SOFT, Mood.SPORT], "c": [Color(0.07, 0.07, 0.075), Color(0.55, 0.5, 0.41), Color(0.52, 0.47, 0.38), Color(0.08, 0.08, 0.085), 0.85]},
	{"id": "blue_grey", "moods": [Mood.CRISP, Mood.SOFT], "c": [Color(0.14, 0.16, 0.2), Color(0.38, 0.4, 0.45), Color(0.24, 0.27, 0.33), Color(0.1, 0.11, 0.14), 0.0]},
	{"id": "oxblood", "moods": [Mood.FORMAL, Mood.SPORT], "c": [Color(0.07, 0.07, 0.075), Color(0.3, 0.12, 0.12), Color(0.2, 0.05, 0.06), Color(0.07, 0.065, 0.065), 0.0]},
]


## Dash design, wheel, seats and cabin colours, from the class and the mood.
static func _interior(d: VehicleDefinition, m: int, rng: VGRng) -> void:
	var r: RandomNumberGenerator = rng.keyed("theme", "interior")
	var i: VGInteriorSpec = d.interior
	var a: VGAppearance = d.appearance
	var arch: int = d.body.architecture
	var D = VGInteriorSpec.DashboardType
	var work: bool = arch in [A.PICKUP, A.BOX_TRUCK, A.VAN]
	if work:
		i.dashboard_type = D.UTILITARIAN if r.randf() < 0.7 else D.TWIN_COWL
	elif d.category == VehicleDefinition.Category.SUV:
		i.dashboard_type = [D.UTILITARIAN, D.TWIN_COWL, D.WRAP_AROUND][r.randi_range(0, 2)]
	else:
		i.dashboard_type = [[D.WRAP_AROUND, D.FLAT_TOP], [D.FLAT_TOP, D.TWIN_COWL], [D.TWIN_COWL, D.FLAT_TOP], [D.TWIN_COWL, D.WRAP_AROUND]][m][r.randi_range(0, 1)]
	i.steering_spokes = [[2, 3, 4], [4, 4, 3], [3, 4, 3], [3, 3, 3]][m][r.randi_range(0, 2)]
	var pick: Dictionary = _pick(CABINS, m, rng, "cabin")
	if work and pick["id"] in ["two_tone", "oxblood"]:
		pick = CABINS[1]
	var c: Array = pick["c"]
	a.interior_primary = c[0]
	a.interior_secondary = c[1]
	a.upholstery_color = c[2]
	a.carpet_color = c[3]
	a.interior_two_tone = c[4]
	var lux: float = [0.25, 0.6, 0.15, 0.3][m] * (0.3 if work else 1.0)
	var t: float = r.randf()
	a.seat_trim = 2 if t < lux else (1 if t < lux + 0.2 and m != Mood.SPORT else 0)
	if a.seat_trim == 2:
		i.upholstery = VGInteriorSpec.Upholstery.LEATHER


static func suv_shape(d: VehicleDefinition, m: int, rng: VGRng) -> Dictionary:
	var fit: Array = SUV_SHAPES.filter(func(t: Dictionary) -> bool: return d.archetype_id in t.get("classes", [d.archetype_id]))
	return _pick(fit, m, rng, "suv_shape")


static func mood(d: VehicleDefinition, rng: VGRng) -> int:
	var fam: int = d.design.family if d.design != null else VGDesignLanguage.Family.NEUTRAL
	var list: Array = MOODS_BY_FAMILY[fam]
	if d.archetype_id == &"sports_car":
		list = [Mood.SPORT, Mood.SPORT, Mood.CRISP]
	elif d.archetype_id == &"coupe":
		list = [Mood.SPORT, Mood.CRISP, Mood.SOFT]
	return list[rng.keyed("theme", "mood").randi_range(0, list.size() - 1)]


static func _wanted(d: VehicleDefinition) -> bool:
	return d.generation.design_themes and d.generation.variation_intensity > 0.0


static func _pick(list: Array, m: int, rng: VGRng, what: String) -> Dictionary:
	var fit: Array = list.filter(func(t: Dictionary) -> bool: return m in (t["moods"] as Array))
	return fit[rng.keyed("theme", what).randi_range(0, fit.size() - 1)]


static func _assign(target: Resource, values: Dictionary) -> void:
	for k: String in values:
		target.set(k, values[k])


static func _add(d: VehicleDefinition, t: Dictionary) -> void:
	_assign(d.body, t.get("set", {}))
	for part: Array in [["b", d.body], ["s", d.surface]]:
		var res: Resource = part[1]
		var add: Dictionary = t.get(part[0], {})
		for k: String in add:
			res.set(k, maxf(0.0, float(res.get(k)) + float(add[k])))
