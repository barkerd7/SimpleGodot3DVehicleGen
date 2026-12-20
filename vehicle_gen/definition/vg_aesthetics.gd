class_name VGAesthetics
extends RefCounted
## Aesthetic validation (overhaul Phase 2/6). VehicleDefinition.validate()
## only rejects definitions that cannot be built; this checks whether a
## resolved definition still has believable automotive proportions for its
## class: greenhouse-to-body ratio, dash-to-axle, wheel size against body
## height, wheel-arch gap, overhang balance, beltline height, track fitment.
##
## Ranges come from the reference photos and
## typical 1998-2008 production dimensions, with margin for seed variation.
## They are deliberately wide: they catch broken proportions (a cartoon
## greenhouse, toy wheels, a tire scraping its arch), not style choices.
##
## Usage:
##   var res: Dictionary = VGAesthetics.evaluate(resolved_def)
##   res["metrics"] -> {name: value};  res["issues"] -> PackedStringArray

enum Group { CAR, SPORT, SUV, PICKUP, UTILITY }

## Metric ranges per group: name -> [min, max]. Missing = not checked.
const RANGES: Dictionary = {
	Group.CAR: {
		"greenhouse_ratio": [0.24, 0.42], "belt_ratio": [0.52, 0.72],
		"dash_to_axle": [0.04, 0.32], "wheel_height_ratio": [0.36, 0.56],
		"arch_gap": [0.0, 0.05], "overhang_balance": [0.6, 1.8],
		"track_width_ratio": [0.78, 0.93], "width_height_ratio": [1.05, 1.45],
	},
	Group.SPORT: {
		"greenhouse_ratio": [0.22, 0.40], "belt_ratio": [0.5, 0.72],
		"dash_to_axle": [0.08, 0.40], "wheel_height_ratio": [0.40, 0.62],
		"arch_gap": [0.0, 0.045], "overhang_balance": [0.6, 1.8],
		"track_width_ratio": [0.78, 0.94], "width_height_ratio": [1.2, 1.65],
	},
	Group.SUV: {
		"greenhouse_ratio": [0.24, 0.42], "belt_ratio": [0.52, 0.72],
		"dash_to_axle": [0.04, 0.32], "wheel_height_ratio": [0.34, 0.52],
		"arch_gap": [0.0, 0.07], "overhang_balance": [0.6, 1.8],
		"track_width_ratio": [0.78, 0.93], "width_height_ratio": [0.9, 1.2],
	},
	Group.PICKUP: {
		"greenhouse_ratio": [0.22, 0.42], "wheel_height_ratio": [0.32, 0.52],
		"arch_gap": [0.0, 0.1], "overhang_balance": [0.5, 1.6],
		"track_width_ratio": [0.78, 0.93],
	},
	Group.UTILITY: {
		"wheel_height_ratio": [0.18, 0.5], "arch_gap": [0.0, 0.12],
		"track_width_ratio": [0.72, 0.95],
	},
}


static func group_of(def: VehicleDefinition) -> Group:
	match def.category:
		VehicleDefinition.Category.SUV, VehicleDefinition.Category.OFFROAD:
			return Group.SUV
		VehicleDefinition.Category.PICKUP:
			return Group.PICKUP
		VehicleDefinition.Category.VAN, VehicleDefinition.Category.BOX_TRUCK, VehicleDefinition.Category.BUS, VehicleDefinition.Category.RV:
			return Group.UTILITY
	if def.archetype_id == "sports_car":
		return Group.SPORT
	return Group.CAR


static func metrics(def: VehicleDefinition) -> Dictionary:
	var m: VGDimensions = def.dimensions
	var b: VGBodyProfile = def.body
	var w: VGWheelSpec = def.wheels
	var rt: float = w.tire_radius()
	var rear_oh: float = m.length - m.wheelbase - m.front_overhang
	return {
		# Side glass height over overall height.
		"greenhouse_ratio": b.roof_side_height - b.beltline_height,
		# Beltline over overall height.
		"belt_ratio": b.beltline_height,
		# Cowl (base of the windshield) to front axle, over the wheelbase:
		# long on rear-drive / prestige cars, short on cab-forward cars.
		"dash_to_axle": (b.cowl * m.length - m.front_overhang) / m.wheelbase,
		"wheel_height_ratio": 2.0 * rt / m.height,
		# Radial gap between the tire and its arch (m).
		"arch_gap": rt * (b.arch_scale - 1.0) + w.arch_gap * 0.5,
		"overhang_balance": m.front_overhang / maxf(rear_oh, 0.05),
		"track_width_ratio": maxf(m.track_front, m.track_rear) / m.width,
		"width_height_ratio": m.width / m.height,
	}


static func evaluate(def: VehicleDefinition) -> Dictionary:
	def.ensure_complete()
	var mt: Dictionary = metrics(def)
	var ranges: Dictionary = RANGES[group_of(def)]
	var issues: PackedStringArray = PackedStringArray()
	for k: String in ranges:
		var r: Array = ranges[k]
		var v: float = mt[k]
		if v < float(r[0]) or v > float(r[1]):
			issues.append("%s %s = %.3f outside [%.2f, %.2f]" % [def.archetype_id, k, v, r[0], r[1]])
	return {"metrics": mt, "issues": issues}
