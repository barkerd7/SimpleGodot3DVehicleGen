class_name VGConstraints
extends RefCounted
## Keeps a VehicleDefinition valid while a single parameter is edited
## (preview app sliders, tools). Editing one value pushes the values that
## depend on it, the way a CAD dimension would:
##
##   - length / wheelbase / front overhang / rim size keep both overhangs
##     long enough to cover the tires (length grows, or the wheelbase shrinks);
##   - width scales the track so the wheels stay in the arches;
##   - body stations stay ordered (cowl < roof front < roof rear <= deck front
##     < deck end), neighbours are pushed along;
##   - height and rim size keep the tire in proportion.
##
## When the pushed values still cannot satisfy validate(), the edited value is
## pulled back toward where it started until the definition validates.
## apply() returns {"value": final value, "note": text when it was limited}.

## Parameter ids are "<sub resource>.<property>", e.g. "dimensions.length".
const STATIONS: Array[String] = ["cowl", "roof_front", "roof_rear", "deck_front", "deck_end"]
const STATION_GAP: Dictionary = {"roof_front": 0.08, "roof_rear": 0.15, "deck_front": 0.0, "deck_end": 0.04}


static func get_value(def: VehicleDefinition, id: String) -> float:
	var p: PackedStringArray = id.split(".")
	return float((def.get(p[0]) as Resource).get(p[1]))


static func set_value(def: VehicleDefinition, id: String, v: float) -> void:
	var p: PackedStringArray = id.split(".")
	var r: Resource = def.get(p[0])
	if typeof(r.get(p[1])) == TYPE_INT:
		r.set(p[1], int(round(v)))
	else:
		r.set(p[1], v)


## Sets id to value on def (in place), adjusts dependent values and returns
## {"value": float, "note": String}.
static func apply(def: VehicleDefinition, id: String, value: float) -> Dictionary:
	def.ensure_complete()
	var old: float = get_value(def, id)
	var start: VehicleDefinition = def.duplicate(true) as VehicleDefinition
	_try(def, start, id, value)
	var errs: PackedStringArray = def.validate()
	if errs.is_empty():
		return {"value": get_value(def, id), "note": ""}
	var first_err: String = errs[0]
	# Pull the edited value back toward its old value until it validates.
	var lo: float = 0.0 # known good fraction (the start state)
	var hi: float = 1.0
	for _k: int in range(14):
		var mid: float = (lo + hi) * 0.5
		_try(def, start, id, lerpf(old, value, mid))
		if def.validate().is_empty():
			lo = mid
		else:
			hi = mid
	_try(def, start, id, lerpf(old, value, lo))
	if not def.validate().is_empty():
		# Start state itself was invalid (e.g. a hand-edited config): keep the
		# requested value so the user can work their way out.
		_try(def, start, id, value)
	return {"value": get_value(def, id), "note": "Limited: " + first_err}


## Restores def from start, then sets id = v and pushes dependents.
static func _try(def: VehicleDefinition, start: VehicleDefinition, id: String, v: float) -> void:
	_restore(def, start)
	set_value(def, id, v)
	_push(def, start, id)


static func _restore(def: VehicleDefinition, start: VehicleDefinition) -> void:
	for sub: String in ["dimensions", "body", "wheels"]:
		var src: Resource = start.get(sub)
		var dst: Resource = def.get(sub)
		for p: Dictionary in src.get_property_list():
			if (int(p["usage"]) & PROPERTY_USAGE_STORAGE) != 0 and p["name"] != "script" and not String(p["name"]).begins_with("resource_"):
				dst.set(p["name"], src.get(p["name"]))


static func _push(def: VehicleDefinition, start: VehicleDefinition, id: String) -> void:
	var d: VGDimensions = def.dimensions
	var w: VGWheelSpec = def.wheels
	var prop: String = id.split(".")[1]
	match id:
		"dimensions.width":
			var k: float = d.width / maxf(start.dimensions.width, 0.01)
			d.track_front = minf(start.dimensions.track_front * k, d.width - 0.04)
			d.track_rear = minf(start.dimensions.track_rear * k, d.width - 0.04)
		"dimensions.height":
			# Keep the tire in proportion: smaller rims on a low body.
			while w.tire_radius() * 2.0 > d.height * 0.75 and w.rim_diameter_in > 12:
				w.rim_diameter_in -= 1
	var min_end: float = w.tire_radius() + 0.13 # each overhang covers its tire
	var min_ro: float = maxf(0.21, min_end)
	match id:
		"dimensions.length":
			if d.rear_overhang() < min_ro:
				d.wheelbase = maxf(d.length - d.front_overhang - min_ro, 1.5)
			if d.rear_overhang() < min_ro:
				d.front_overhang = maxf(d.length - d.wheelbase - min_ro, min_end)
		"dimensions.wheelbase", "dimensions.front_overhang", "wheels.rim_diameter_in", "dimensions.height":
			if id == "wheels.rim_diameter_in" or id == "dimensions.height":
				d.front_overhang = maxf(d.front_overhang, min_end)
			d.length = maxf(d.length, d.front_overhang + d.wheelbase + min_ro)
	if prop in STATIONS and id.begins_with("body."):
		_push_stations(def.body, start.body, prop)


## Minimum spacing between neighbours is STATION_GAP, or the spacing the
## definition started with when that is already tighter (box truck cab).
static func _push_stations(b: VGBodyProfile, b0: VGBodyProfile, changed: String) -> void:
	var two_box: bool = b.architecture in [VGBodyProfile.Architecture.TWO_BOX, VGBodyProfile.Architecture.WAGON, VGBodyProfile.Architecture.VAN]
	var names: Array[String] = STATIONS.duplicate()
	if two_box:
		names.erase("deck_front") # unused; kept equal to roof_rear below
	var k: int = names.find(changed)
	if k < 0:
		k = names.find("roof_rear")
	for i: int in range(k + 1, names.size()):
		var lo: float = float(b.get(names[i - 1])) + _gap(b0, names[i - 1], names[i])
		if float(b.get(names[i])) < lo:
			b.set(names[i], minf(lo, 1.0))
	for i2: int in range(k - 1, -1, -1):
		var hi: float = float(b.get(names[i2 + 1])) - _gap(b0, names[i2], names[i2 + 1])
		if float(b.get(names[i2])) > hi:
			b.set(names[i2], maxf(hi, 0.0))
	if two_box:
		b.deck_front = maxf(b.deck_front, b.roof_rear)
	b.deck_end = minf(b.deck_end, 1.0)


static func _gap(b0: VGBodyProfile, a: String, b: String) -> float:
	var g: float = float(STATION_GAP[b])
	var g0: float = float(b0.get(b)) - float(b0.get(a))
	return clampf(g0, 0.0 if g == 0.0 else 0.02, g)
