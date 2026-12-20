class_name VGArchetypes
extends RefCounted
## Archetype factory. Each archetype is authored here once in code and saved
## as a .tres under res://definitions/archetypes/ (the .tres is what tools and
## users edit; this code is the reproducible source and a fallback).

const DIR: String = "res://definitions/archetypes/"


static func ids() -> PackedStringArray:
	return PackedStringArray(["sedan", "hatchback", "wagon", "coupe", "suv", "pickup", "van", "box_truck", "compact_sedan", "fullsize_sedan", "sports_car", "compact_suv", "fullsize_suv"])


static func create(id: String) -> VehicleDefinition:
	match id:
		"sedan":
			return sedan()
		"hatchback":
			return hatchback()
		"wagon":
			return wagon()
		"coupe":
			return coupe()
		"suv":
			return suv()
		"pickup":
			return pickup()
		"van":
			return van()
		"box_truck":
			return box_truck()
		"compact_sedan":
			return compact_sedan()
		"fullsize_sedan":
			return fullsize_sedan()
		"sports_car":
			return sports_car()
		"compact_suv":
			return compact_suv()
		"fullsize_suv":
			return fullsize_suv()
	push_error("VGArchetypes: unknown archetype '%s'" % id)
	return null


static func load_or_create(id: String) -> VehicleDefinition:
	var path: String = DIR + id + ".tres"
	if ResourceLoader.exists(path):
		var d: VehicleDefinition = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as VehicleDefinition
		if d != null:
			d.ensure_complete()
			return d
	return create(id)


static func save_all() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for id: String in ids():
		var d: VehicleDefinition = create(id)
		var err: int = ResourceSaver.save(d, DIR + id + ".tres")
		if err != OK:
			push_error("VGArchetypes: failed to save %s (%d)" % [id, err])


static func _rule(target: String, mode: int, lo: float, hi: float, choices: Array = [], stream: String = "variation") -> VGVariationRule:
	var r: VGVariationRule = VGVariationRule.new()
	r.target = target
	r.mode = mode
	r.min_value = lo
	r.max_value = hi
	r.choices = choices
	r.stream = stream
	return r


## Mid-size four-door sedan, the benchmark archetype.
static func sedan() -> VehicleDefinition:
	var d: VehicleDefinition = VehicleDefinition.new()
	d.archetype_id = &"sedan"
	d.display_name = "Mid-size Sedan"
	d.category = VehicleDefinition.Category.SEDAN
	d.door_count = 4
	d.ensure_complete()
	sedan_proportions(d)
	var M: int = VGVariationRule.Mode.RANGE_ADD
	var S: int = VGVariationRule.Mode.RANGE_SCALE
	var C: int = VGVariationRule.Mode.CHOICE
	d.variation_rules = [
		_rule("dimensions:length", M, -0.08, 0.10, [], "proportions"),
		_rule("dimensions:wheelbase", M, -0.04, 0.05, [], "proportions"),
		_rule("dimensions:height", M, -0.03, 0.03, [], "proportions"),
		_rule("body:roof_width", M, -0.02, 0.015, [], "proportions"),
		_rule("body:roof_rear", M, -0.012, 0.012, [], "proportions"),
		_rule("body:deck_height", M, -0.015, 0.015, [], "proportions"),
		_rule("body:beltline_height", M, -0.01, 0.012, [], "proportions"),
		_rule("wheels:rim_design", C, 0, 0, [VGWheelSpec.RimDesign.FIVE_SPOKE, VGWheelSpec.RimDesign.SPLIT_SPOKE, VGWheelSpec.RimDesign.MULTI_SPOKE, VGWheelSpec.RimDesign.STEEL_HUBCAP, VGWheelSpec.RimDesign.TURBINE], "wheels"),
		_rule("wheels:rim_diameter_in", C, 0, 0, [15, 16, 16, 17], "wheels"),
		_rule("appearance:paint_color", C, 0, 0, [Color(0.55, 0.06, 0.07), Color(0.08, 0.12, 0.25), Color(0.6, 0.62, 0.64), Color(0.05, 0.05, 0.055), Color(0.9, 0.9, 0.88), Color(0.2, 0.28, 0.22), Color(0.42, 0.44, 0.47), Color(0.55, 0.45, 0.3)], "paint"),
		_rule("appearance:paint_color", VGVariationRule.Mode.COLOR_JITTER, 0, 0.15, [], "paint_jitter"),
		_rule("appearance:paint_finish", C, 0, 0, [VGAppearance.PaintFinish.SOLID, VGAppearance.PaintFinish.METALLIC, VGAppearance.PaintFinish.METALLIC, VGAppearance.PaintFinish.PEARL], "paint"),
		_rule("appearance:upholstery_color", C, 0, 0, [Color(0.3, 0.29, 0.28), Color(0.55, 0.5, 0.42), Color(0.12, 0.12, 0.13), Color(0.32, 0.2, 0.14)], "interior"),
		_rule("exterior:grille_style", C, 0, 0, [VGExteriorSpec.GrilleStyle.HORIZONTAL_BARS, VGExteriorSpec.GrilleStyle.MESH, VGExteriorSpec.GrilleStyle.EGG_CRATE], "trim"),
		_rule("exterior:chrome_window_trim", C, 0, 0, [false, false, true], "trim"),
		_rule("exterior:headlight_width", S, -0.08, 0.08, [], "lights"),
	]
	d.surface = sedan_surface()
	var _s: int = S
	return d


# ======================================================== derived archetypes
# Each starts from the sedan (shared rule set and component defaults) and
# overrides what makes it a different vehicle. Heights in the body profile
# are fractions of the (cab) height; stations are fractions of the length.

static func _derive(id: String, display: String, cat: int, arch: int) -> VehicleDefinition:
	var d: VehicleDefinition = sedan()
	d.archetype_id = StringName(id)
	d.display_name = display
	d.category = cat
	d.body.architecture = arch
	return d


## Replace the choices of an existing rule (e.g. truck wheel sizes).
static func _choices(d: VehicleDefinition, target: String, choices: Array) -> void:
	for r: VGVariationRule in d.variation_rules:
		if r.target == target and r.mode == VGVariationRule.Mode.CHOICE:
			r.choices = choices


static func hatchback() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("hatchback", "Compact Hatchback", VehicleDefinition.Category.HATCHBACK, VGBodyProfile.Architecture.TWO_BOX)
	var m: VGDimensions = d.dimensions
	m.length = 4.17; m.width = 1.72; m.height = 1.44; m.wheelbase = 2.60; m.front_overhang = 0.83
	m.track_front = 1.48; m.track_rear = 1.47; m.ground_clearance = 0.14
	var b: VGBodyProfile = d.body
	b.cowl = 0.32; b.roof_front = 0.5; b.roof_rear = 0.855; b.deck_end = 0.985
	b.deck_front = b.roof_rear # unused by two-box; keeps station order valid
	b.tail_height = 0.64; b.roof_rear_radius = 0.22; b.tail_radius = 0.08
	b.c_pillar_width = 0.2; b.rear_plan_radius = 0.2; b.roof_width = 0.76
	d.wheels.tire_width_mm = 195; d.wheels.aspect_ratio = 60; d.wheels.rim_diameter_in = 15
	_choices(d, "wheels:rim_diameter_in", [14, 15, 15, 16])
	d.exterior.headlight_width = 0.36; d.exterior.taillight_style = VGExteriorSpec.TaillightStyle.VERTICAL
	d.exterior.taillight_width = 0.16; d.exterior.taillight_height = 0.13
	d.interior.rear_parcel_shelf = false
	return d


static func wagon() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("wagon", "Estate Wagon", VehicleDefinition.Category.WAGON, VGBodyProfile.Architecture.WAGON)
	d.dimensions.length = 4.88
	var b: VGBodyProfile = d.body
	b.roof_rear = 0.905; b.deck_end = 0.99; b.tail_height = 0.66
	b.deck_front = b.roof_rear
	b.roof_rear_radius = 0.12; b.tail_radius = 0.06; b.c_pillar_width = 0.12
	# Boxy estate: little tumblehome and tight rear corners, so the D-pillar
	# stays a narrow band beside the tailgate glass.
	b.rear_plan_radius = 0.16; b.roof_width = 0.76
	d.exterior.taillight_style = VGExteriorSpec.TaillightStyle.VERTICAL
	d.exterior.taillight_width = 0.16; d.exterior.taillight_height = 0.14
	d.interior.rear_parcel_shelf = false
	d.exterior.roof_rails = true
	return d


static func coupe() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("coupe", "Sport Coupe", VehicleDefinition.Category.COUPE, VGBodyProfile.Architecture.THREE_BOX)
	d.door_count = 2
	var m: VGDimensions = d.dimensions
	m.length = 4.62; m.height = 1.38; m.wheelbase = 2.64; m.front_overhang = 0.95; m.ground_clearance = 0.135
	var b: VGBodyProfile = d.body
	b.cowl = 0.33; b.roof_front = 0.5; b.roof_rear = 0.72; b.deck_front = 0.855
	b.b_pillar_position = 0.74; b.roof_rear_radius = 0.42; b.roof_front_radius = 0.38
	b.c_pillar_lag = 0.12; b.side_glass_start = 0.38
	d.wheels.tire_width_mm = 225; d.wheels.aspect_ratio = 45; d.wheels.rim_diameter_in = 17
	_choices(d, "wheels:rim_diameter_in", [16, 17, 17, 18])
	d.interior.front_seat_style = VGInteriorSpec.SeatStyle.SPORT_BUCKET
	d.interior.seat_height = 0.18
	d.surface.arch_profile = VGSurfaceDesign.ArchProfile.FLATTENED
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.SLIM
	return d


static func suv() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("suv", "Mid-size SUV", VehicleDefinition.Category.SUV, VGBodyProfile.Architecture.TWO_BOX)
	var m: VGDimensions = d.dimensions
	m.length = 4.75; m.width = 1.87; m.height = 1.84; m.wheelbase = 2.82; m.front_overhang = 0.88
	m.track_front = 1.6; m.track_rear = 1.6; m.ground_clearance = 0.21
	var b: VGBodyProfile = d.body
	b.cowl = 0.315; b.roof_front = 0.47; b.roof_rear = 0.93; b.deck_end = 0.99
	b.deck_front = b.roof_rear
	b.nose_height = 0.55; b.hood_front_height = 0.6; b.cowl_height = 0.635; b.beltline_height = 0.64
	b.tail_height = 0.6; b.roof_side_height = 0.965; b.roof_width = 0.84; b.roof_rear_radius = 0.1
	b.rear_plan_radius = 0.18
	b.tail_radius = 0.06; b.c_pillar_width = 0.14; b.arch_flare = 0.025; b.arch_scale = 1.08
	b.front_bumper_bottom = 0.2; b.rear_bumper_bottom = 0.21
	d.wheels.tire_width_mm = 255; d.wheels.aspect_ratio = 65; d.wheels.rim_diameter_in = 17
	_suv_body(d)
	d.surface.nose_sweep = 0.11
	d.wheels.tread_pattern = VGWheelSpec.TreadPattern.BLOCK_OFFROAD
	_choices(d, "wheels:rim_diameter_in", [16, 17, 17, 18])
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.RECTANGULAR
	d.exterior.taillight_style = VGExteriorSpec.TaillightStyle.VERTICAL
	d.exterior.taillight_width = 0.18; d.exterior.taillight_height = 0.2
	d.exterior.headlight_height = 0.19; d.exterior.headlight_width = 0.36; d.exterior.grille_height = 0.2; d.exterior.grille_width = 0.95
	d.exterior.cladding = 1
	d.exterior.bumper_style = VGExteriorSpec.BumperStyle.BLACK_PLASTIC
	d.interior.seat_height = 0.3
	d.interior.rear_parcel_shelf = false
	d.exterior.roof_rails = true; d.exterior.mud_flaps = false
	return d


static func pickup() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("pickup", "Full-size Pickup", VehicleDefinition.Category.PICKUP, VGBodyProfile.Architecture.PICKUP)
	d.door_count = 2
	var m: VGDimensions = d.dimensions
	m.length = 5.30; m.width = 2.0; m.height = 1.87; m.wheelbase = 3.10; m.front_overhang = 0.93
	m.track_front = 1.66; m.track_rear = 1.66; m.ground_clearance = 0.22
	var b: VGBodyProfile = d.body
	d.surface.arch_profile = VGSurfaceDesign.ArchProfile.SQUARED; d.surface.arch_lip = 0.01
	d.surface.nose_sweep = 0.1; d.surface.tail_sweep = 0.02; d.surface.windshield_sweep = 0.09
	# Slab-sided truck: flat panels, no fender swell, crisp fender tops.
	d.surface.door_flatness = 0.6; d.surface.fender_flatness = 0.5; d.surface.quarter_flatness = 0.55
	d.surface.front_fender_swell = 0.0; d.surface.rear_haunch_swell = 0.0; d.surface.fender_top_sharpness = 0.75
	b.hood_start = 0.03; b.cowl = 0.275; b.roof_front = 0.402; b.roof_rear = 0.535; b.deck_front = 0.546; b.deck_end = 0.99
	b.nose_height = 0.55; b.hood_front_height = 0.6; b.cowl_height = 0.63; b.beltline_height = 0.6
	b.deck_height = 0.62; b.tail_height = 0.61; b.roof_side_height = 0.97; b.roof_width = 0.78
	b.roof_rear_radius = 0.05; b.deck_front_radius = 0.03; b.tail_radius = 0.02; b.c_pillar_width = 0.08
	b.c_pillar_lag = 0.0; b.b_pillar_position = 0.9; b.side_glass_start = 0.3
	b.front_plan_radius = 0.3; b.rear_plan_radius = 0.04; b.rear_face_width = 0.97; b.face_bulge = 0.03
	b.front_bumper_bottom = 0.22; b.rear_bumper_bottom = 0.24; b.arch_scale = 1.1; b.arch_flare = 0.02
	d.wheels.tire_width_mm = 245; d.wheels.aspect_ratio = 75; d.wheels.rim_diameter_in = 16
	d.wheels.rim_design = VGWheelSpec.RimDesign.STEEL_PLAIN; d.wheels.lug_count = 6
	d.wheels.tread_pattern = VGWheelSpec.TreadPattern.BLOCK_OFFROAD
	_choices(d, "wheels:rim_diameter_in", [15, 16, 16, 17])
	_choices(d, "wheels:rim_design", [VGWheelSpec.RimDesign.STEEL_PLAIN, VGWheelSpec.RimDesign.STEEL_HUBCAP, VGWheelSpec.RimDesign.FIVE_SPOKE, VGWheelSpec.RimDesign.MULTI_SPOKE])
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.RECTANGULAR
	d.exterior.headlight_height = 0.19; d.exterior.headlight_width = 0.36
	d.exterior.grille_width = 1.0; d.exterior.grille_height = 0.24
	d.exterior.taillight_style = VGExteriorSpec.TaillightStyle.VERTICAL
	d.exterior.taillight_width = 0.14; d.exterior.taillight_height = 0.14
	d.exterior.bumper_style = VGExteriorSpec.BumperStyle.CHROME; d.exterior.mirror_style = VGExteriorSpec.MirrorStyle.TRUCK
	d.interior.seat_rows = 1; d.interior.front_seat_style = VGInteriorSpec.SeatStyle.BENCH
	d.interior.dashboard_type = VGInteriorSpec.DashboardType.UTILITARIAN; d.interior.rear_parcel_shelf = false
	d.interior.upholstery = VGInteriorSpec.Upholstery.VINYL
	d.interior.seat_height = 0.34
	d.exterior.antenna_style = 0; d.exterior.mud_flaps = false
	return d


static func van() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("van", "Passenger Van", VehicleDefinition.Category.VAN, VGBodyProfile.Architecture.VAN)
	var m: VGDimensions = d.dimensions
	# Minivan: ~5.0 x 1.95 x 1.75 m, long front overhang, short steeply
	# rising hood flowing into a fast windshield, high beltline.
	m.length = 5.1; m.width = 1.97; m.height = 1.76; m.wheelbase = 3.0; m.front_overhang = 0.96
	m.track_front = 1.68; m.track_rear = 1.68; m.ground_clearance = 0.15
	var b: VGBodyProfile = d.body
	b.hood_start = 0.03; b.cowl = 0.205; b.roof_front = 0.4; b.roof_rear = 0.965; b.deck_end = 0.99
	b.deck_front = b.roof_rear
	b.nose_height = 0.44; b.hood_front_height = 0.54; b.cowl_height = 0.64; b.beltline_height = 0.6
	b.tail_height = 0.64; b.roof_side_height = 0.975; b.roof_width = 0.81; b.roof_rear_radius = 0.1
	b.roof_front_radius = 0.3; b.cowl_radius = 0.12; b.tail_radius = 0.06; b.c_pillar_width = 0.14
	b.hood_crown = 0.03
	b.b_pillar_position = 0.3; b.side_glass_start = 0.2; b.rear_plan_radius = 0.16
	d.surface.nose_sweep = 0.17; d.surface.windshield_sweep = 0.15; d.surface.tail_sweep = 0.05; d.surface.backlight_sweep = 0.06
	# Tall flat flanks (period minivans): little swell, flatter doors.
	d.surface.door_flatness = 0.5; d.surface.quarter_flatness = 0.45; d.surface.rear_haunch_swell = 0.006
	d.wheels.tire_width_mm = 235; d.wheels.aspect_ratio = 60; d.wheels.rim_diameter_in = 17
	_choices(d, "wheels:rim_diameter_in", [16, 17, 17])
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.RECTANGULAR
	d.exterior.taillight_style = VGExteriorSpec.TaillightStyle.VERTICAL
	d.exterior.taillight_width = 0.16; d.exterior.taillight_height = 0.28
	d.exterior.headlight_height = 0.14; d.exterior.headlight_width = 0.4
	d.exterior.sliding_door = true
	d.exterior.bumper_style = VGExteriorSpec.BumperStyle.BLACK_PLASTIC
	d.interior.rear_parcel_shelf = false
	return d


static func box_truck() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("box_truck", "Box Truck", VehicleDefinition.Category.BOX_TRUCK, VGBodyProfile.Architecture.BOX_TRUCK)
	d.door_count = 2
	var m: VGDimensions = d.dimensions
	m.length = 6.9; m.width = 2.3; m.height = 3.25; m.wheelbase = 4.0; m.front_overhang = 0.98
	m.track_front = 1.72; m.track_rear = 1.80; m.ground_clearance = 0.22
	var b: VGBodyProfile = d.body
	d.surface.nose_sweep = 0.1; d.surface.windshield_sweep = 0.1
	# Cutaway cab: 2.0 m wide, ~2.3 m tall, under a 2.3 m wide cargo box.
	b.cab_height_ratio = 0.71; b.cab_width_ratio = 0.87
	b.hood_start = 0.02; b.cowl = 0.145; b.roof_front = 0.243; b.roof_rear = 0.315; b.deck_front = 0.33; b.deck_end = 0.995
	b.nose_height = 0.5; b.hood_front_height = 0.59; b.cowl_height = 0.665; b.beltline_height = 0.66
	b.roof_front_radius = 0.25; b.cowl_radius = 0.18
	b.deck_height = 0.48; b.tail_height = 0.47; b.roof_side_height = 0.97; b.roof_width = 0.84
	b.roof_rear_radius = 0.04; b.deck_front_radius = 0.02; b.tail_radius = 0.02; b.c_pillar_width = 0.06
	b.c_pillar_lag = 0.0; b.b_pillar_position = 0.95; b.side_glass_start = 0.25
	b.front_plan_radius = 0.25; b.rear_plan_radius = 0.06; b.rear_face_width = 0.98; b.face_bulge = 0.02
	b.front_bumper_bottom = 0.11; b.rear_bumper_bottom = 0.12
	d.wheels.tire_width_mm = 225; d.wheels.aspect_ratio = 75; d.wheels.rim_diameter_in = 16
	d.wheels.rim_design = VGWheelSpec.RimDesign.STEEL_PLAIN; d.wheels.lug_count = 8
	d.wheels.dual_rear = true
	_choices(d, "wheels:rim_diameter_in", [16])
	_choices(d, "wheels:rim_design", [VGWheelSpec.RimDesign.STEEL_PLAIN])
	_choices(d, "appearance:paint_color", [Color(0.9, 0.9, 0.88), Color(0.9, 0.9, 0.88), Color(0.08, 0.12, 0.25), Color(0.55, 0.06, 0.07)])
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.RECTANGULAR
	d.exterior.bumper_style = VGExteriorSpec.BumperStyle.BLACK_PLASTIC; d.exterior.mirror_style = VGExteriorSpec.MirrorStyle.TRUCK
	d.exterior.headlight_width = 0.3; d.exterior.headlight_height = 0.2
	d.exterior.grille_width = 0.9; d.exterior.grille_height = 0.3
	d.exterior.mud_flaps = true
	d.interior.seat_rows = 1; d.interior.front_seat_style = VGInteriorSpec.SeatStyle.BENCH
	d.interior.dashboard_type = VGInteriorSpec.DashboardType.UTILITARIAN; d.interior.rear_parcel_shelf = false
	d.interior.upholstery = VGInteriorSpec.Upholstery.VINYL
	d.interior.seat_height = 0.34
	d.exterior.antenna_style = 0
	return d


## Surface design of the benchmark mid-size sedan (reference photos: Camry,
## Accord, Altima, Sonata): taut doors with a soft fender swell, a defined
## fender top beside the hood, an upper shoulder line and a lower door scallop.
static func sedan_surface() -> VGSurfaceDesign:
	var s: VGSurfaceDesign = VGSurfaceDesign.new()
	s.crowned = true
	s.fender_rocker_tuck = 0.06; s.door_rocker_tuck = 0.065; s.quarter_rocker_tuck = 0.06
	s.fender_belt_tuck = 0.03; s.door_belt_tuck = 0.045; s.quarter_belt_tuck = 0.035
	s.fender_max_width_position = 0.5; s.door_max_width_position = 0.56; s.quarter_max_width_position = 0.55
	s.fender_flatness = 0.25; s.door_flatness = 0.4; s.quarter_flatness = 0.3
	s.front_fender_swell = 0.012; s.rear_haunch_swell = 0.015; s.swell_at_belt = 0.4
	s.arch_profile = VGSurfaceDesign.ArchProfile.CIRCULAR; s.arch_lip = 0.008
	s.fender_top_sharpness = 0.55; s.deck_shoulder_sharpness = 0.5
	s.hood_bulge = 0.008; s.hood_crease_depth = 0.004; s.hood_crease_position = 0.55; s.hood_crease_sharpness = 0.6
	s.feature_lines = [
		VGFeatureLine.make(VGFeatureLine.Kind.SHOULDER, 0.86, 0.9, 0.06, 0.95, 0.006, 0.02, 0.7, 0.35),
		VGFeatureLine.make(VGFeatureLine.Kind.SCALLOP, 0.36, 0.38, 0.3, 0.74, 0.005, 0.03, 0.6, 0.25),
	]
	return s


## Mid-size sedan package and side silhouette (reference photos REF-011
## Camry, Accord, Altima): cab-forward, the windshield base
## about half a metre behind the front axle, an arched roof, a short high deck.
static func sedan_proportions(d: VehicleDefinition) -> void:
	var m: VGDimensions = d.dimensions
	m.length = 4.82; m.width = 1.80; m.height = 1.45; m.wheelbase = 2.72; m.front_overhang = 0.97
	m.track_front = 1.55; m.track_rear = 1.54; m.ground_clearance = 0.145
	var b: VGBodyProfile = d.body
	b.hood_start = 0.03; b.cowl = 0.305; b.roof_front = 0.49; b.roof_rear = 0.705; b.deck_front = 0.835; b.deck_end = 0.975
	b.a_pillar_lag = 0.09; b.c_pillar_lag = 0.10
	b.nose_height = 0.36; b.hood_front_height = 0.54; b.cowl_height = 0.65
	b.beltline_height = 0.63; b.beltline_rise = 0.06; b.deck_height = 0.72; b.tail_height = 0.665
	b.front_bumper_bottom = 0.17; b.rear_bumper_bottom = 0.21
	b.front_face_width = 0.78; b.front_plan_radius = 0.36; b.rear_plan_radius = 0.24
	b.nose_radius = 0.03; b.cowl_radius = 0.08; b.roof_front_radius = 0.48; b.roof_rear_radius = 0.48; b.roof_crown = 0.03
	b.deck_front_radius = 0.08; b.tail_radius = 0.09
	b.bumper_height = 0.23; b.bumper_protrusion = 0.025; b.face_bulge = 0.035
	d.exterior.headlight_height = 0.14
	d.exterior.taillight_height = 0.16; d.exterior.taillight_width = 0.42
	b.c_pillar_width = 0.30; b.side_glass_start = 0.30
	d.wheels.tire_width_mm = 205; d.wheels.aspect_ratio = 60; d.wheels.rim_diameter_in = 16


# ======================================================== segment archetypes
# Packages are typical early-2000s class values (general automotive knowledge;
# proportions checked against the reference photos, which shows the same
# classes from the front three-quarter view only).

## Compact sedan (Neon, Elantra, Ion, Rio):
## shorter, taller greenhouse relative to the body, smaller wheels.
static func compact_sedan() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("compact_sedan", "Compact Sedan", VehicleDefinition.Category.COMPACT, VGBodyProfile.Architecture.THREE_BOX)
	var m: VGDimensions = d.dimensions
	m.length = 4.45; m.width = 1.70; m.height = 1.42; m.wheelbase = 2.61; m.front_overhang = 0.88
	m.track_front = 1.48; m.track_rear = 1.47; m.ground_clearance = 0.14
	var b: VGBodyProfile = d.body
	b.cowl = 0.30; b.roof_front = 0.495; b.roof_rear = 0.72; b.deck_front = 0.85; b.deck_end = 0.975
	b.beltline_height = 0.60; b.deck_height = 0.705; b.roof_width = 0.72
	d.wheels.tire_width_mm = 185; d.wheels.aspect_ratio = 65; d.wheels.rim_diameter_in = 15
	_choices(d, "wheels:rim_diameter_in", [14, 15, 15, 16])
	_choices(d, "wheels:rim_design", [VGWheelSpec.RimDesign.STEEL_HUBCAP, VGWheelSpec.RimDesign.STEEL_HUBCAP, VGWheelSpec.RimDesign.MULTI_SPOKE, VGWheelSpec.RimDesign.FIVE_SPOKE])
	d.exterior.headlight_width = 0.36
	d.design = VGDesignLanguage.preset(VGDesignLanguage.Family.JAPANESE)
	return d


## Full-size sedan (Crown Victoria, Town Car, Q45):
## long hood and rear overhang, formal upright greenhouse, slab sides.
static func fullsize_sedan() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("fullsize_sedan", "Full-size Sedan", VehicleDefinition.Category.LUXURY, VGBodyProfile.Architecture.THREE_BOX)
	var m: VGDimensions = d.dimensions
	m.length = 5.35; m.width = 1.98; m.height = 1.47; m.wheelbase = 2.92; m.front_overhang = 1.06
	m.track_front = 1.66; m.track_rear = 1.67; m.ground_clearance = 0.15
	var b: VGBodyProfile = d.body
	b.cowl = 0.345; b.roof_front = 0.505; b.roof_rear = 0.715; b.deck_front = 0.80; b.deck_end = 0.982
	b.roof_front_radius = 0.22; b.roof_rear_radius = 0.16; b.roof_crown = 0.02
	b.c_pillar_lag = 0.04; b.c_pillar_width = 0.36; b.a_pillar_lag = 0.08
	b.deck_height = 0.70; b.tail_height = 0.665; b.beltline_height = 0.64; b.beltline_rise = 0.02
	b.front_plan_radius = 0.26; b.rear_plan_radius = 0.18; b.front_face_width = 0.86; b.rear_face_width = 0.88
	b.hood_front_height = 0.56; b.nose_height = 0.4; b.roof_width = 0.745
	d.surface.door_flatness = 0.6; d.surface.quarter_flatness = 0.5; d.surface.fender_flatness = 0.45
	d.surface.door_belt_tuck = 0.03; d.surface.rear_haunch_swell = 0.0; d.surface.front_fender_swell = 0.006
	d.wheels.tire_width_mm = 225; d.wheels.aspect_ratio = 60; d.wheels.rim_diameter_in = 16
	_choices(d, "wheels:rim_diameter_in", [16, 16, 17])
	_choices(d, "wheels:rim_design", [VGWheelSpec.RimDesign.TURBINE, VGWheelSpec.RimDesign.MULTI_SPOKE, VGWheelSpec.RimDesign.STEEL_HUBCAP])
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.RECTANGULAR
	d.exterior.headlight_width = 0.38; d.exterior.grille_width = 0.6; d.exterior.grille_height = 0.15
	d.exterior.taillight_style = VGExteriorSpec.TaillightStyle.HORIZONTAL_BAR
	d.exterior.chrome_window_trim = true
	d.design = VGDesignLanguage.preset(VGDesignLanguage.Family.AMERICAN)
	return d


## Sports car (Mustang, Tiburon): long hood, low nose and
## roof, fastback greenhouse, large wheels, rear haunch.
static func sports_car() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("sports_car", "Sports Car", VehicleDefinition.Category.COUPE, VGBodyProfile.Architecture.THREE_BOX)
	d.door_count = 2
	var m: VGDimensions = d.dimensions
	m.length = 4.60; m.width = 1.85; m.height = 1.33; m.wheelbase = 2.60; m.front_overhang = 0.94
	m.track_front = 1.55; m.track_rear = 1.56; m.ground_clearance = 0.12
	var b: VGBodyProfile = d.body
	b.cowl = 0.36; b.roof_front = 0.545; b.roof_rear = 0.70; b.deck_front = 0.86; b.deck_end = 0.98
	b.roof_front_radius = 0.4; b.roof_rear_radius = 0.42; b.c_pillar_lag = 0.14; b.side_glass_start = 0.38
	b.b_pillar_position = 0.74; b.c_pillar_width = 0.2
	b.nose_height = 0.36; b.hood_front_height = 0.575; b.cowl_height = 0.655; b.beltline_height = 0.645 # hood clears the front tires
	b.beltline_rise = 0.05; b.deck_height = 0.73; b.tail_height = 0.68; b.roof_width = 0.70
	d.surface.rear_haunch_swell = 0.028; d.surface.front_fender_swell = 0.018; d.surface.swell_at_belt = 0.35
	d.wheels.tire_width_mm = 245; d.wheels.aspect_ratio = 45; d.wheels.rim_diameter_in = 17
	_choices(d, "wheels:rim_diameter_in", [17, 17, 18])
	_choices(d, "wheels:rim_design", [VGWheelSpec.RimDesign.FIVE_SPOKE, VGWheelSpec.RimDesign.SPLIT_SPOKE, VGWheelSpec.RimDesign.MULTI_SPOKE])
	d.interior.front_seat_style = VGInteriorSpec.SeatStyle.SPORT_BUCKET
	d.interior.seat_height = 0.17
	d.interior.seat_rows = 1; d.interior.rear_parcel_shelf = false
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.SLIM
	d.exterior.fog_lights = true; d.exterior.rub_strips = false; d.exterior.side_molding = false
	d.exterior.exhaust_tips = 2
	var l: VGDesignLanguage = VGDesignLanguage.new()
	l.aggressiveness = 0.85; l.shoulder_prominence = 0.7; l.fender_definition = 0.85; l.hood_character = 0.8
	l.hood_length = 0.7; l.roof_curvature = 0.7; l.greenhouse_height = 0.3; l.corner_treatment = 0.6; l.front_character = 0.35
	d.design = l
	d.surface.arch_profile = VGSurfaceDesign.ArchProfile.FLARED; d.surface.arch_lip = 0.012
	return d


## Shared two-box SUV body tuning (upright windshield, tall flat flanks,
## squared plan corners).
static func _suv_body(d: VehicleDefinition) -> void:
	var b: VGBodyProfile = d.body
	d.surface.arch_profile = VGSurfaceDesign.ArchProfile.SQUARED; d.surface.arch_lip = 0.01
	b.nose_radius = 0.035; b.hood_start = 0.02; b.front_face_width = maxf(b.front_face_width, 0.84); b.face_bulge = 0.02
	d.surface.hood_bulge = 0.004
	d.surface.door_flatness = 0.55; d.surface.fender_flatness = 0.45; d.surface.quarter_flatness = 0.45
	d.surface.door_belt_tuck = 0.03; d.surface.fender_top_sharpness = 0.7; d.surface.deck_shoulder_sharpness = 0.6
	d.surface.front_fender_swell = 0.0; d.surface.rear_haunch_swell = 0.0
	d.interior.rear_parcel_shelf = false
	d.exterior.taillight_style = VGExteriorSpec.TaillightStyle.VERTICAL


## Compact SUV (Forester, Tracker, Explorer Sport):
## short, tall, short overhangs, grey lower cladding.
static func compact_suv() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("compact_suv", "Compact SUV", VehicleDefinition.Category.SUV, VGBodyProfile.Architecture.TWO_BOX)
	var m: VGDimensions = d.dimensions
	m.length = 4.42; m.width = 1.78; m.height = 1.68; m.wheelbase = 2.60; m.front_overhang = 0.84
	m.track_front = 1.52; m.track_rear = 1.52; m.ground_clearance = 0.19
	var b: VGBodyProfile = d.body
	b.cowl = 0.315; b.roof_front = 0.47; b.roof_rear = 0.93; b.deck_end = 0.99; b.deck_front = b.roof_rear
	b.nose_height = 0.52; b.hood_front_height = 0.59; b.cowl_height = 0.625; b.beltline_height = 0.62
	b.tail_height = 0.6; b.roof_side_height = 0.965; b.roof_width = 0.8; b.roof_rear_radius = 0.1
	b.rear_plan_radius = 0.16; b.tail_radius = 0.06; b.c_pillar_width = 0.14; b.arch_flare = 0.02; b.arch_scale = 1.06
	b.front_bumper_bottom = 0.19; b.rear_bumper_bottom = 0.2; b.bumper_height = 0.24
	_suv_body(d)
	d.surface.arch_profile = VGSurfaceDesign.ArchProfile.FLARED
	d.wheels.tire_width_mm = 215; d.wheels.aspect_ratio = 70; d.wheels.rim_diameter_in = 16
	d.wheels.tread_pattern = VGWheelSpec.TreadPattern.BLOCK_OFFROAD
	_choices(d, "wheels:rim_diameter_in", [15, 16, 16])
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.RECTANGULAR
	d.exterior.bumper_style = VGExteriorSpec.BumperStyle.BLACK_PLASTIC
	d.exterior.taillight_width = 0.16; d.exterior.taillight_height = 0.18
	d.exterior.headlight_height = 0.17; d.exterior.headlight_width = 0.36; d.exterior.grille_height = 0.16; d.exterior.grille_width = 0.85
	d.exterior.cladding = 2
	d.interior.seat_height = 0.29
	d.design = VGDesignLanguage.preset(VGDesignLanguage.Family.JAPANESE)
	d.exterior.roof_rails = true
	return d


## Full-size SUV (Suburban, Navigator, Sequoia):
## long, upright, flat creased hood, big chrome grille, three side windows.
static func fullsize_suv() -> VehicleDefinition:
	var d: VehicleDefinition = _derive("fullsize_suv", "Full-size SUV", VehicleDefinition.Category.SUV, VGBodyProfile.Architecture.TWO_BOX)
	var m: VGDimensions = d.dimensions
	m.length = 5.02; m.width = 2.0; m.height = 1.91; m.wheelbase = 2.97; m.front_overhang = 0.95
	m.track_front = 1.67; m.track_rear = 1.67; m.ground_clearance = 0.23
	var b: VGBodyProfile = d.body
	b.cowl = 0.295; b.roof_front = 0.44; b.roof_rear = 0.95; b.deck_end = 0.992; b.deck_front = b.roof_rear
	b.nose_height = 0.55; b.hood_front_height = 0.60; b.cowl_height = 0.64; b.beltline_height = 0.645
	b.tail_height = 0.6; b.roof_side_height = 0.97; b.roof_width = 0.86; b.roof_rear_radius = 0.08
	b.roof_front_radius = 0.2; b.front_plan_radius = 0.22; b.front_face_width = 0.88
	b.rear_plan_radius = 0.14; b.tail_radius = 0.05; b.c_pillar_width = 0.14; b.arch_flare = 0.025; b.arch_scale = 1.08
	b.front_bumper_bottom = 0.2; b.rear_bumper_bottom = 0.21; b.bumper_height = 0.26
	_suv_body(d)
	d.surface.nose_sweep = 0.09; d.surface.windshield_sweep = 0.1; d.surface.tail_sweep = 0.05
	d.surface.hood_crease_depth = 0.008; d.surface.hood_crease_position = 0.6; d.surface.hood_bulge = 0.0
	d.wheels.tire_width_mm = 265; d.wheels.aspect_ratio = 70; d.wheels.rim_diameter_in = 17
	d.wheels.tread_pattern = VGWheelSpec.TreadPattern.BLOCK_OFFROAD; d.wheels.lug_count = 6
	_choices(d, "wheels:rim_diameter_in", [16, 17, 17])
	_choices(d, "wheels:rim_design", [VGWheelSpec.RimDesign.MULTI_SPOKE, VGWheelSpec.RimDesign.FIVE_SPOKE, VGWheelSpec.RimDesign.STEEL_PLAIN])
	d.exterior.headlight_style = VGExteriorSpec.HeadlightStyle.RECTANGULAR
	d.exterior.headlight_height = 0.18; d.exterior.headlight_width = 0.34
	d.exterior.grille_width = 0.85; d.exterior.grille_height = 0.24
	d.exterior.bumper_style = VGExteriorSpec.BumperStyle.CHROME; d.exterior.mirror_style = VGExteriorSpec.MirrorStyle.TRUCK
	d.exterior.taillight_width = 0.16; d.exterior.taillight_height = 0.3
	d.interior.seat_height = 0.33
	d.design = VGDesignLanguage.preset(VGDesignLanguage.Family.AMERICAN)
	d.exterior.running_boards = true; d.exterior.roof_rails = true; d.exterior.antenna_style = 0; d.exterior.mirror_style = VGExteriorSpec.MirrorStyle.DOOR
	d.exterior.headlight_height = 0.2; d.exterior.headlight_width = 0.3
	return d
