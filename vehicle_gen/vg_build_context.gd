class_name VGBuildContext
extends RefCounted
## Everything a component generator needs, computed once per build:
## the resolved definition, analytic body shape, random streams, materials
## and derived layout (wheel positions, cabin envelope, seating).

var def: VehicleDefinition
var shape: VGBodyShape
var rng: VGRng
var fascia: VGFasciaLayout # nose and tail, shared by the body cuts and the parts
var materials: Dictionary
var lod: int = 0
var detail: float = 1.0
var interior_detail: float = 1.0

# --- Derived layout (vehicle frame: X right, Y up, -Z forward)
var wheel_positions: Array[Vector3] = [] # FL, FR, RL, RR wheel centers
## Inner rear wheels of a dual-rear-wheel axle (RL inner, RR inner); empty otherwise.
var inner_wheel_positions: Array[Vector3] = []
var floor_y: float = 0.0
var cabin_front_s: float = 0.0 # firewall / dash base station
var cabin_rear_s: float = 0.0 # rear bulkhead / seat back station
var driver_x: float = 0.0
var passenger_x: float = 0.0
var front_seat_s: float = 0.0 # H-point station of front seats
var rear_seat_s: float = 0.0
var h_point_z: float = 0.0 # seat H-point height (vehicle frame)
var stats: Dictionary = {}
var damage: VGDamagePlan # broken / missing parts for worn conditions


func _init(definition: VehicleDefinition, rng_streams: VGRng) -> void:
	def = definition
	rng = rng_streams
	lod = def.generation.lod
	detail = def.generation.geometry_detail * (1.0 if lod == 0 else (0.6 if lod == 1 else 0.35))
	interior_detail = def.generation.interior_detail * (1.0 if lod == 0 else (0.5 if lod == 1 else 0.25))
	shape = VGBodyShape.new(def.dimensions, def.body, def.wheels, detail, def.surface)
	fascia = VGFasciaLayout.new(shape, def.exterior)
	if shape.crowned != null and not VGFasciaGenerator.has_bar(def.exterior):
		shape.bumper_top = PackedFloat32Array([fascia.f_bump, 0.0 if shape.is_chassis_cab else fascia.r_bump])
	materials = VGMaterialLibrary.get_materials(def.appearance, def.wheels)
	_layout()
	damage = VGDamagePlan.create(def, rng)
	if damage.cracked_windshield:
		# Per-vehicle windshield material (the shared library one stays clean).
		materials = materials.duplicate()
		var ws: ShaderMaterial = (materials["glass"] as ShaderMaterial).duplicate() as ShaderMaterial
		var s: float = lerpf(shape.s_ws0, shape.s_ws1, damage.crack_center.y)
		var tp: Vector3 = shape.top_point(s, damage.crack_center.x * shape.half_w * 0.6)["pos"]
		ws.set_shader_parameter("crack_center", Vector3(tp.x, tp.y, s_to_z(s)))
		ws.set_shader_parameter("crack_radius", 0.38)
		materials["glass_ws"] = ws


func s_to_z(s: float) -> float:
	return s - shape.L * 0.5


func _layout() -> void:
	var d: VGDimensions = def.dimensions
	var r: float = def.wheels.tire_radius()
	wheel_positions.clear()
	inner_wheel_positions.clear()
	var dual_off: float = def.wheels.tire_width() * 0.5 + 0.012 if def.wheels.dual_rear else 0.0
	for axle: int in range(2):
		var s: float = shape.front_axle_s() if axle == 0 else shape.rear_axle_s()
		var tr: float = d.track_front if axle == 0 else d.track_rear
		for side: float in [-1.0, 1.0]:
			var off: float = dual_off if axle == 1 else 0.0
			# Crowned body: keep the tire just inside the wheel-arch lip.
			if shape.crowned != null and not (axle == 1 and (shape.is_chassis_cab or def.wheels.dual_rear)):
				var lip: float = shape.crowned.side_x(s, r * 1.9) + shape.surf.lip_height
				off = minf(0.0, lip - 0.010 - def.wheels.tire_width() * 0.5 - tr * 0.5)
			wheel_positions.append(Vector3(side * (tr * 0.5 + off), r, s_to_z(s)))
			if axle == 1 and def.wheels.dual_rear:
				inner_wheel_positions.append(Vector3(side * (tr * 0.5 - off), r, s_to_z(s)))
	floor_y = shape.c_lo.eval(shape.front_axle_s() + d.wheelbase * 0.5) + 0.10
	cabin_front_s = shape.s_cowl - 0.05
	cabin_rear_s = shape.s_roof_rear + 0.05 if def.body.architecture == VGBodyProfile.Architecture.THREE_BOX else shape.s_roof_rear
	var lhd: bool = def.interior.left_hand_drive
	var seat_x: float = shape.half_w * 0.46
	driver_x = -seat_x if lhd else seat_x
	passenger_x = -driver_x
	# Front seat H-point: roughly under the B-pillar, slightly ahead.
	# Driver H-point: far enough behind the cowl for legs and pedals, and
	# just behind the windshield header so the head sits under the roof.
	front_seat_s = maxf(shape.s_roof_front + 0.12, shape.s_cowl + 0.9)
	h_point_z = floor_y + def.interior.seat_height
	rear_seat_s = minf(front_seat_s + 0.92, cabin_rear_s - 0.28)
