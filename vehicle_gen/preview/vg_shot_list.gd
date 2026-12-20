class_name VGShotList
extends RefCounted
## Standard camera positions (spec 17.2), derived from vehicle dimensions so
## every archetype is framed consistently. Each shot: {pos, target, fov, wire}.

const EXTERIOR: PackedStringArray = ["front_34", "rear_34", "front", "rear", "side", "elevated_34", "wheel_close", "top"]
const INTERIOR: PackedStringArray = ["driver", "passenger", "dashboard", "steering", "door_panel", "rear_cabin", "cargo"]
const TECHNICAL: PackedStringArray = ["wireframe_side", "wireframe_34"]


static func all_names() -> PackedStringArray:
	var a: PackedStringArray = EXTERIOR.duplicate()
	a.append_array(INTERIOR)
	a.append_array(TECHNICAL)
	return a


static func get_shot(shot_name: String, ctx: VGBuildContext) -> Dictionary:
	var L: float = ctx.shape.L
	var W: float = ctx.shape.W
	var H: float = ctx.shape.H
	var c: Vector3 = Vector3(0, H * 0.45, 0)
	var dist: float = maxf(L, H * 2.5) * 1.25
	var fov: float = 35.0
	var wire: bool = false
	var pos: Vector3
	var tgt: Vector3 = c
	# Eye point: ~0.62 m above the H-point, slightly ahead of it (head in front of the headrest).
	var eye_h: float = ctx.h_point_z + 0.58
	var driver: Vector3 = Vector3(ctx.driver_x, eye_h, ctx.s_to_z(ctx.front_seat_s - 0.08))
	match shot_name:
		"front_34":
			pos = c + Vector3(dist * 0.55, H * 0.35, -dist * 0.75)
		"rear_34":
			pos = c + Vector3(-dist * 0.55, H * 0.4, dist * 0.75)
		"front":
			pos = c + Vector3(0, H * 0.1, -dist)
		"rear":
			pos = c + Vector3(0, H * 0.15, dist)
		"side":
			pos = c + Vector3(dist * 1.05, 0.0, 0)
			fov = 32.0
		"elevated_34":
			# High front three-quarter (design-review view: hood, shoulders, roof).
			pos = c + Vector3(dist * 0.55, H * 0.4 + dist * 0.26, -dist * 0.66)
		"top":
			pos = Vector3(0, dist * 1.4, 0.01)
			tgt = Vector3.ZERO
		"wheel_close":
			var wp: Vector3 = ctx.wheel_positions[1]
			pos = wp + Vector3(1.1, 0.25, -0.75)
			tgt = wp
			fov = 30.0
		"driver":
			pos = driver
			tgt = driver + Vector3(0, -0.12, -1.0)
			fov = 70.0
		"passenger":
			pos = Vector3(ctx.passenger_x, eye_h, ctx.s_to_z(ctx.front_seat_s - 0.08))
			tgt = pos + Vector3(-signf(ctx.passenger_x) * 0.45, -0.25, -1.0)
			fov = 70.0
		"dashboard":
			pos = Vector3(0, eye_h - 0.02, ctx.s_to_z(ctx.front_seat_s - 0.05))
			tgt = Vector3(0, eye_h - 0.3, ctx.s_to_z(ctx.cabin_front_s + 0.2))
			fov = 68.0
		"steering":
			pos = driver + Vector3(0.0, -0.05, -0.05)
			tgt = driver + Vector3(0, -0.28, -0.7)
			fov = 48.0
		"door_panel":
			pos = Vector3(ctx.passenger_x * 0.3, eye_h - 0.05, ctx.s_to_z(ctx.front_seat_s - 0.05))
			tgt = Vector3(ctx.driver_x * 2.2, eye_h - 0.45, ctx.s_to_z(ctx.front_seat_s - 0.25))
			fov = 65.0
		"rear_cabin":
			pos = Vector3(ctx.passenger_x * 0.5, eye_h + 0.08, ctx.s_to_z(ctx.front_seat_s - 0.35))
			tgt = Vector3(0, eye_h - 0.35, ctx.s_to_z(ctx.rear_seat_s + 0.3))
			fov = 75.0
		"cargo":
			pos = Vector3(0.0, H + 0.6, ctx.s_to_z(L + 0.4))
			tgt = Vector3(0, H * 0.5, ctx.s_to_z(ctx.cabin_rear_s + 0.3))
			fov = 50.0
		"wireframe_side":
			pos = c + Vector3(dist * 1.05, 0.0, 0)
			fov = 32.0
			wire = true
		"wireframe_34":
			pos = c + Vector3(dist * 0.55, H * 0.35, -dist * 0.75)
			wire = true
		_:
			pos = c + Vector3(dist, H, dist)
	return {"pos": pos, "target": tgt, "fov": fov, "wire": wire, "interior": INTERIOR.has(shot_name)}
