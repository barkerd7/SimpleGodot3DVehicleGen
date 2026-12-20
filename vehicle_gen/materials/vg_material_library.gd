class_name VGMaterialLibrary
extends RefCounted
## Builds and caches every material a vehicle uses, keyed by slot name.
##
## Slots are semantic ("paint", "chrome", "tire", "upholstery"...). Generators
## only name slots; this library decides how each slot looks for a given
## appearance and condition. Materials are cached per (slot, appearance
## signature) so variations that share a look share material instances.

const SURFACE_SHADER: Shader = preload("res://vehicle_runtime/shaders/vg_surface.gdshader")
const GLASS_SHADER: Shader = preload("res://vehicle_runtime/shaders/vg_glass.gdshader")
const LIGHT_SHADER: Shader = preload("res://vehicle_runtime/shaders/vg_lamp.gdshader")

static var _cache: Dictionary = {}
## Guards _cache: vehicles may be built on several threads (traffic).
static var _cache_mutex: Mutex = Mutex.new()
const CACHE_LIMIT: int = 256

## Condition presets: dirt, wear (scratches/scuffs), fade, rust, grime (interior).
const CONDITION_PRESETS: Dictionary = {
	VGAppearance.Condition.NEW: {"dirt": 0.0, "wear": 0.0, "fade": 0.0, "rust": 0.0, "grime": 0.0, "glass_dirt": 0.0},
	VGAppearance.Condition.USED: {"dirt": 0.35, "wear": 0.25, "fade": 0.05, "rust": 0.0, "grime": 0.2, "glass_dirt": 0.15},
	VGAppearance.Condition.NEGLECTED: {"dirt": 0.7, "wear": 0.55, "fade": 0.35, "rust": 0.35, "grime": 0.55, "glass_dirt": 0.45},
	VGAppearance.Condition.ABANDONED: {"dirt": 1.0, "wear": 0.9, "fade": 0.7, "rust": 0.8, "grime": 0.9, "glass_dirt": 0.8},
}


static func clear_cache() -> void:
	_cache_mutex.lock()
	_cache.clear()
	_cache_mutex.unlock()


static func condition_values(app: VGAppearance) -> Dictionary:
	var base: Dictionary = (CONDITION_PRESETS[app.condition] as Dictionary).duplicate()
	if app.condition_bias != 0.0:
		for k: String in base.keys():
			base[k] = clampf(float(base[k]) + app.condition_bias * 0.3, 0.0, 1.0)
	return base


static func get_materials(app: VGAppearance, wheel: VGWheelSpec) -> Dictionary:
	var key: String = "%s|%s" % [VehicleDefinition._resource_signature(app), VehicleDefinition._resource_signature(wheel)]
	_cache_mutex.lock()
	var hit: Variant = _cache.get(key)
	_cache_mutex.unlock()
	if hit != null:
		return hit
	var m: Dictionary = _build(app, wheel)
	_cache_mutex.lock()
	if _cache.size() >= CACHE_LIMIT:
		_cache.clear() # unbounded otherwise: every paint colour is a new key
	_cache[key] = m
	_cache_mutex.unlock()
	return m


static func _surface(albedo: Color, rough: float, metal: float, spec: float, cond: Dictionary, kind: int, extra: Dictionary = {}) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = SURFACE_SHADER
	mat.set_shader_parameter("albedo", albedo)
	mat.set_shader_parameter("roughness", rough)
	mat.set_shader_parameter("metallic", metal)
	mat.set_shader_parameter("specular_amount", spec)
	mat.set_shader_parameter("surface_kind", kind)
	mat.set_shader_parameter("dirt", cond.get("dirt", 0.0))
	mat.set_shader_parameter("wear", cond.get("wear", 0.0))
	mat.set_shader_parameter("fade", cond.get("fade", 0.0))
	mat.set_shader_parameter("rust", cond.get("rust", 0.0))
	for k: String in extra.keys():
		mat.set_shader_parameter(k, extra[k])
	return mat


## Surface kinds understood by vg_surface.gdshader.
enum Kind { PAINT = 0, PLASTIC = 1, METAL = 2, RUBBER = 3, FABRIC = 4, LEATHER = 5, CARPET = 6, CHROME = 7, TIRE = 8 }


static func _build(app: VGAppearance, wheel: VGWheelSpec) -> Dictionary:
	var c: Dictionary = condition_values(app)
	var interior_c: Dictionary = {"dirt": c["grime"], "wear": c["wear"], "fade": c["fade"] * 0.35, "rust": 0.0}
	var m: Dictionary = {}
	var paint_rough: float = 0.28
	var metallic: float = 0.0
	var flake: float = 0.0
	match app.paint_finish:
		VGAppearance.PaintFinish.SOLID:
			paint_rough = 0.30
		VGAppearance.PaintFinish.METALLIC:
			paint_rough = 0.32
			metallic = 0.45
			flake = 1.0
		VGAppearance.PaintFinish.PEARL:
			paint_rough = 0.26
			metallic = 0.25
			flake = 0.6
		VGAppearance.PaintFinish.MATTE:
			paint_rough = 0.75
	m["paint"] = _surface(app.paint_color, paint_rough, metallic, 0.5, c, Kind.PAINT, {"clearcoat": 0.0 if app.paint_finish == VGAppearance.PaintFinish.MATTE else 1.0, "flake": flake})
	m["trim_black"] = _surface(app.trim_color, 0.55, 0.0, 0.35, c, Kind.PLASTIC)
	m["plastic_black"] = _surface(Color(0.045, 0.045, 0.05), 0.75, 0.0, 0.3, c, Kind.PLASTIC)
	m["plastic_grey"] = _surface(Color(0.16, 0.16, 0.17), 0.7, 0.0, 0.3, c, Kind.PLASTIC)
	m["rubber"] = _surface(Color(0.025, 0.025, 0.028), 0.85, 0.0, 0.2, c, Kind.RUBBER)
	m["gap"] = _surface(Color(0.01, 0.01, 0.012), 0.9, 0.0, 0.05, {}, Kind.RUBBER)
	m["chrome"] = _surface(Color(0.85, 0.86, 0.88), 0.12, 1.0, 0.5, c, Kind.CHROME)
	m["metal_bare"] = _surface(Color(0.55, 0.55, 0.56), 0.45, 1.0, 0.5, c, Kind.METAL)
	m["metal_dark"] = _surface(Color(0.22, 0.22, 0.23), 0.55, 0.8, 0.5, c, Kind.METAL)
	m["underbody"] = _surface(Color(0.05, 0.05, 0.05), 0.9, 0.0, 0.1, {"dirt": maxf(0.4, c["dirt"]), "wear": 0.0, "fade": 0.0, "rust": c["rust"]}, Kind.PLASTIC)
	m["liner"] = _surface(Color(0.03, 0.03, 0.032), 0.9, 0.0, 0.1, {"dirt": maxf(0.3, c["dirt"]), "wear": 0.0, "fade": 0.0, "rust": 0.0}, Kind.PLASTIC)
	m["tire"] = _surface(Color(0.045, 0.045, 0.048), 0.88, 0.0, 0.25, {"dirt": c["dirt"] * 0.8, "wear": c["wear"], "fade": c["fade"], "rust": 0.0}, Kind.TIRE, {"tire_r": wheel.tire_radius(), "tread_kind": wheel.tread_pattern})
	m["rim"] = _surface(app.rim_color, 0.3, 0.85, 0.5, {"dirt": c["dirt"] * 0.7, "wear": c["wear"], "fade": 0.0, "rust": c["rust"] * 0.5}, Kind.METAL)
	m["rim_dark"] = _surface(app.rim_color.darkened(0.55), 0.45, 0.7, 0.5, {"dirt": c["dirt"] * 0.7, "wear": 0.0, "fade": 0.0, "rust": 0.0}, Kind.METAL)
	m["brake_disc"] = _surface(Color(0.42, 0.41, 0.40), 0.5, 0.9, 0.5, {"dirt": 0.2, "wear": 0.0, "fade": 0.0, "rust": maxf(0.25, c["rust"])}, Kind.METAL)
	m["caliper"] = _surface(wheel.caliper_color, 0.5, 0.2, 0.4, c, Kind.PLASTIC)
	m["license_plate"] = _surface(Color(0.92, 0.92, 0.88), 0.5, 0.2, 0.4, c, Kind.PLASTIC, {"pattern": 1})
	m["badge"] = m["chrome"]

	# Glass and lamps
	m["glass"] = _glass(app.glass_tint, c["glass_dirt"], false)
	m["glass_ws"] = m["glass"] # windshield; the build context swaps in a cracked copy when damaged
	m["glass_dark"] = _glass(Color(0.05, 0.06, 0.06, 0.85), c["glass_dirt"], false)
	m["lamp_clear"] = _lamp(Color(0.9, 0.91, 0.92), Color(0.75, 0.76, 0.78), 0.0, c)
	m["lamp_red"] = _lamp(Color(0.85, 0.04, 0.03), Color(0.4, 0.02, 0.02), 0.0, c)
	m["lamp_red_inner"] = _surface(Color(0.32, 0.015, 0.015), 0.35, 0.3, 0.5, {}, Kind.PLASTIC, {"pattern": 2})
	# Clear outer lens over the reflector: mostly transparent, glossy.
	m["lamp_lens"] = _glass(Color(0.85, 0.88, 0.9, 0.05), c["glass_dirt"], false)
	m["lamp_lens_red"] = _glass(Color(0.62, 0.012, 0.01, 0.5), c["glass_dirt"], false)
	(m["lamp_lens_red"] as ShaderMaterial).set_shader_parameter("pigment", 1.0)
	m["lamp_amber"] = _lamp(Color(1.0, 0.5, 0.05), Color(0.45, 0.2, 0.0), 0.0, c)
	m["lamp_reflector"] = _surface(Color(0.62, 0.63, 0.65), 0.22, 1.0, 0.6, {}, Kind.CHROME, {"pattern": 2})

	m["lamp_housing"] = _surface(Color(0.62, 0.63, 0.65), 0.28, 0.85, 0.5, {}, Kind.PLASTIC)
	m["lamp_bowl"] = _surface(Color(0.82, 0.83, 0.85), 0.1, 1.0, 0.7, {}, Kind.CHROME)
	m["lamp_projector"] = _surface(Color(0.05, 0.06, 0.08), 0.03, 0.2, 1.0, {}, Kind.PLASTIC)
	m["void"] = _surface(Color(0.008, 0.008, 0.009), 0.9, 0.0, 0.1, {}, Kind.PLASTIC)
	m["cladding"] = _surface(Color(0.20, 0.205, 0.21), 0.62, 0.0, 0.3, c, Kind.PLASTIC)

	# Interior
	var up: Color = app.upholstery_color
	var leather: bool = app.seat_trim == 2
	var up_kind: int = Kind.LEATHER if leather else Kind.FABRIC
	var up_rough: float = [0.92, 0.97, 0.5][app.seat_trim]
	m["upholstery"] = _surface(up, up_rough, 0.0, 0.32 if leather else 0.12, interior_c, up_kind, {"pattern": 0 if leather else 3})
	m["upholstery_insert"] = _surface(up.darkened(0.06 if leather else 0.12), up_rough, 0.0, 0.3 if leather else 0.12, interior_c, up_kind, {"pattern": 10 if leather else (11 if app.seat_trim == 1 else 4)})
	m["vinyl"] = _surface(app.interior_primary, 0.62, 0.0, 0.3, interior_c, Kind.LEATHER)
	m["leather"] = _surface(up, 0.55, 0.0, 0.35, interior_c, Kind.LEATHER)
	var lower: Color = app.interior_primary.lerp(app.interior_secondary, app.interior_two_tone)
	m["interior_plastic"] = _surface(lower, 0.72, 0.0, 0.25, interior_c, Kind.PLASTIC, {"pattern": 5})
	m["interior_plastic_light"] = _surface(app.interior_secondary, 0.7, 0.0, 0.25, interior_c, Kind.PLASTIC, {"pattern": 5})
	m["interior_trim_dark"] = _surface(app.interior_primary.darkened(0.45), 0.6, 0.0, 0.3, interior_c, Kind.PLASTIC)
	# Roof lining stays a pale neutral whatever the cabin colour.
	var lining: Color = app.interior_secondary.lerp(Color(0.6, 0.59, 0.56), 0.7).lightened(0.15)
	m["headliner"] = _surface(lining, 0.95, 0.0, 0.1, interior_c, Kind.FABRIC, {"pattern": 6})
	m["carpet"] = _surface(app.carpet_color, 1.0, 0.0, 0.05, interior_c, Kind.CARPET, {"pattern": 7})
	m["gauge_face"] = _surface(Color(0.02, 0.02, 0.025), 0.85, 0.0, 0.15, {}, Kind.PLASTIC)
	# Dial markings are backlit: unshaded, so they read in the dash's shadow.
	m["gauge_mark"] = _backlit(Color(0.9, 0.9, 0.84))
	m["gauge_mark_red"] = _backlit(Color(0.95, 0.18, 0.1))
	m["gauge_needle"] = _lamp(Color(1.0, 0.35, 0.1), Color(0.6, 0.15, 0.0), 0.0, {})
	m["display"] = _lamp(Color(0.05, 0.12, 0.10), Color(0.05, 0.25, 0.18), 0.0, {})
	m["seatbelt"] = _surface(Color(0.06, 0.06, 0.07), 0.8, 0.0, 0.2, interior_c, Kind.FABRIC, {"pattern": 9})
	m["mirror_glass"] = _surface(Color(0.75, 0.78, 0.8), 0.05, 1.0, 0.6, {}, Kind.CHROME)
	m["foam"] = _surface(Color(0.72, 0.6, 0.32), 0.95, 0.0, 0.1, interior_c, Kind.FABRIC)
	m["box_panel"] = _surface(Color(0.88, 0.88, 0.86), 0.45, 0.0, 0.4, c, Kind.PAINT)
	m["box_door"] = _surface(Color(0.78, 0.79, 0.8), 0.4, 0.6, 0.4, c, Kind.METAL)
	return m


static func _glass(tint: Color, dirt: float, _frit: bool) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = GLASS_SHADER
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("dirt", dirt)
	return mat


static func _backlit(c: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = c
	return mat


static func _lamp(lens: Color, inner: Color, emission: float, cond: Dictionary) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = LIGHT_SHADER
	mat.set_shader_parameter("lens_color", lens)
	mat.set_shader_parameter("inner_color", inner)
	mat.set_shader_parameter("emission_strength", emission)
	mat.set_shader_parameter("dirt", cond.get("dirt", 0.0) * 0.6)
	return mat
