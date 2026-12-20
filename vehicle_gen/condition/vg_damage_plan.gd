class_name VGDamagePlan
extends RefCounted
## Physical damage and missing parts for worn vehicles (spec 9.3 / 10).
##
## Decided once per build from the dedicated "condition" random stream, one
## keyed draw per item, so:
##   * changing the condition never changes the vehicle's identity (shape,
##     components, paint come from other streams), and
##   * adding a new damage item never reshuffles the existing ones.
## Generators only read the plan; they never roll their own damage dice.

## Probability of each item per condition level [NEW, USED, NEGLECTED, ABANDONED].
const ODDS: Dictionary = {
	"missing_antenna": [0.0, 0.15, 0.45, 0.8],
	"missing_front_plate": [0.0, 0.05, 0.3, 0.7],
	"missing_mirror": [0.0, 0.0, 0.15, 0.6],
	"broken_headlight": [0.0, 0.0, 0.2, 0.6],
	"broken_taillight": [0.0, 0.0, 0.15, 0.5],
	"missing_hubcap": [0.0, 0.08, 0.25, 0.55], # per wheel
	"flat_tire": [0.0, 0.0, 0.25, 0.75],
	"missing_wiper": [0.0, 0.0, 0.2, 0.6],
	"cracked_windshield": [0.0, 0.05, 0.35, 0.8],
	"broken_side_window": [0.0, 0.0, 0.05, 0.45],
	"torn_seat": [0.0, 0.05, 0.4, 0.85],
}

var level: int = 0
var missing_antenna: bool = false
var missing_front_plate: bool = false
var missing_mirror: float = 0.0 # side (+1 right / -1 left), 0 = none
var broken_headlight: float = 0.0
var broken_taillight: float = 0.0
var missing_hubcaps: Array[int] = [] # wheel indices FL, FR, RL, RR
var flat_tire: int = -1
var missing_wipers: int = 0 # 0..2, removed from the passenger side first
var cracked_windshield: bool = false
var crack_center: Vector2 = Vector2.ZERO # (lateral, height fraction) on the windshield
var broken_side_window: float = 0.0 # side of the front door window
var torn_seat: bool = false


static func create(def: VehicleDefinition, rng: VGRng) -> VGDamagePlan:
	var p: VGDamagePlan = VGDamagePlan.new()
	p.level = clampi(int(def.appearance.condition), 0, 3)
	if p.level == 0:
		return p
	p.missing_antenna = p._roll(rng, "missing_antenna")
	p.missing_front_plate = p._roll(rng, "missing_front_plate")
	p.missing_mirror = p._side(rng, "missing_mirror")
	p.broken_headlight = p._side(rng, "broken_headlight")
	p.broken_taillight = p._side(rng, "broken_taillight")
	if def.wheels.rim_design == VGWheelSpec.RimDesign.STEEL_HUBCAP:
		for w: int in range(4):
			if p._roll(rng, "missing_hubcap", str(w)):
				p.missing_hubcaps.append(w)
	if p._roll(rng, "flat_tire"):
		p.flat_tire = rng.keyed("condition", "flat_tire_which").randi_range(0, 3)
	if p._roll(rng, "missing_wiper"):
		p.missing_wipers = rng.keyed("condition", "missing_wiper_count").randi_range(1, 2)
	p.cracked_windshield = p._roll(rng, "cracked_windshield")
	if p.cracked_windshield:
		var r: RandomNumberGenerator = rng.keyed("condition", "crack_center")
		p.crack_center = Vector2(r.randf_range(-0.55, 0.55), r.randf_range(0.25, 0.75))
	p.broken_side_window = p._side(rng, "broken_side_window")
	p.torn_seat = p._roll(rng, "torn_seat")
	return p


func _roll(rng: VGRng, item: String, sub: String = "") -> bool:
	var odds: Array = ODDS[item]
	return rng.keyed("condition", item + sub).randf() < float(odds[level])


func _side(rng: VGRng, item: String) -> float:
	if not _roll(rng, item):
		return 0.0
	return 1.0 if rng.keyed("condition", item + "_side").randf() < 0.5 else -1.0


func is_damaged() -> bool:
	return missing_antenna or missing_front_plate or missing_mirror != 0.0 or broken_headlight != 0.0 \
		or broken_taillight != 0.0 or not missing_hubcaps.is_empty() or flat_tire >= 0 or missing_wipers > 0 \
		or cracked_windshield or broken_side_window != 0.0 or torn_seat


func describe() -> Dictionary:
	return {
		"level": level, "missing_antenna": missing_antenna, "missing_front_plate": missing_front_plate,
		"missing_mirror": missing_mirror, "broken_headlight": broken_headlight, "broken_taillight": broken_taillight,
		"missing_hubcaps": missing_hubcaps, "flat_tire": flat_tire, "missing_wipers": missing_wipers,
		"cracked_windshield": cracked_windshield, "broken_side_window": broken_side_window, "torn_seat": torn_seat,
	}
