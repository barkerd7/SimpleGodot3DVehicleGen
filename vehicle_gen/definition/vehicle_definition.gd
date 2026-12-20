@tool
class_name VehicleDefinition
extends Resource
## Data-driven description of one vehicle archetype or configured vehicle.
##
## Composition, not inheritance: a definition aggregates focused
## sub-resources. A new archetype is a new .tres (plus, when the body
## architecture is genuinely different, a new body architecture class), never
## a copy of the generator.

enum Category { SEDAN, COUPE, HATCHBACK, WAGON, CONVERTIBLE, COMPACT, LUXURY, PICKUP, SUV, OFFROAD, VAN, BOX_TRUCK, BUS, MOTORCYCLE, THREE_WHEELER, RV }

@export var archetype_id: StringName = &"sedan"
@export var display_name: String = "Sedan"
@export var category: Category = Category.SEDAN
@export_range(2, 6, 1) var door_count: int = 4
@export var dimensions: VGDimensions
@export var body: VGBodyProfile
## Surface-design regions, shoulders, hood shaping and character lines.
@export var surface: VGSurfaceDesign
## Design language (stylistic layer above the archetype); null = none.
@export var design: VGDesignLanguage
@export var wheels: VGWheelSpec
@export var exterior: VGExteriorSpec
@export var interior: VGInteriorSpec
@export var appearance: VGAppearance
@export var generation: VGGenerationSettings
## Controlled variation rules (see VGVariationRule).
@export var variation_rules: Array[VGVariationRule] = []


static func create_default() -> VehicleDefinition:
	var d: VehicleDefinition = VehicleDefinition.new()
	d.ensure_complete()
	return d


## Fill any missing sub-resource with defaults so generators never see null.
func ensure_complete() -> void:
	if dimensions == null:
		dimensions = VGDimensions.new()
	if body == null:
		body = VGBodyProfile.new()
	if surface == null:
		surface = VGSurfaceDesign.from_body(body)
	if wheels == null:
		wheels = VGWheelSpec.new()
	if exterior == null:
		exterior = VGExteriorSpec.new()
	if interior == null:
		interior = VGInteriorSpec.new()
	if appearance == null:
		appearance = VGAppearance.new()
	if generation == null:
		generation = VGGenerationSettings.new()


func validate() -> PackedStringArray:
	ensure_complete()
	var e: PackedStringArray = dimensions.validate()
	var b: VGBodyProfile = body
	# Two-box bodies (hatch / wagon / van) have no trunk deck: deck_front is unused.
	var two_box: bool = b.architecture in [VGBodyProfile.Architecture.TWO_BOX, VGBodyProfile.Architecture.WAGON, VGBodyProfile.Architecture.VAN]
	if not (b.cowl < b.roof_front and b.roof_front < b.roof_rear and b.roof_rear < b.deck_end):
		e.append("body stations must increase: cowl < roof_front < roof_rear < deck_end")
	elif not two_box and not (b.roof_rear <= b.deck_front and b.deck_front < b.deck_end):
		e.append("trunk deck must lie between roof_rear and deck_end (roof_rear <= deck_front < deck_end)")
	var tire_d: float = wheels.tire_radius() * 2.0
	if tire_d > dimensions.height * 0.75:
		e.append("tire diameter %.2f m is implausibly large for height %.2f m" % [tire_d, dimensions.height])
	# The tires must sit inside the body length (bumpers ahead of and behind them).
	var rt: float = wheels.tire_radius()
	if dimensions.front_overhang < rt + 0.12:
		e.append("front overhang %.2f m leaves the front tire outside the body (needs >= %.2f m)" % [dimensions.front_overhang, rt + 0.12])
	if dimensions.rear_overhang() < rt + 0.12:
		e.append("rear overhang %.2f m leaves the rear tire outside the body (needs >= %.2f m)" % [dimensions.rear_overhang(), rt + 0.12])
	return e


## Stable fingerprint of every generation input (used in cache keys).
func fingerprint() -> String:
	ensure_complete()
	var parts: Array = [archetype_id, door_count, category]
	for r: Resource in [dimensions, body, surface, design, wheels, exterior, interior, appearance, generation]:
		parts.append(_resource_signature(r))
	for fl: VGFeatureLine in surface.feature_lines:
		parts.append(_resource_signature(fl))
	for rule: VGVariationRule in variation_rules:
		parts.append(_resource_signature(rule))
	return "%016x" % VGRng.stable_hash(parts)


static func _resource_signature(r: Resource) -> String:
	if r == null:
		return "null"
	var out: PackedStringArray = PackedStringArray()
	for p: Dictionary in r.get_property_list():
		var usage: int = p["usage"]
		if usage & PROPERTY_USAGE_STORAGE == 0:
			continue
		var pname: String = p["name"]
		if pname in ["resource_path", "resource_name", "resource_local_to_scene", "script", "resource_scene_unique_id", "feature_lines"]:
			continue
		out.append("%s=%s" % [pname, var_to_str(r.get(pname))])
	return ";".join(out)
