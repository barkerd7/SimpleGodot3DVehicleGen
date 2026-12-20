@tool
class_name VGSurfaceDesign
extends Resource
## Surface-design regions of the body shell (overhaul section 3).
##
## The body is still one lofted surface (VGBodyShape), but its cross-section
## is no longer the same everywhere. Each side region has its own section
## shape, blended smoothly into its neighbours:
##
##   front fascia | front fender | doors | rear quarter | rear fascia
##
## The region boundaries come from the body itself (the wheel arches and the
## door line), so they move with the proportions. Fascia regions take the
## fender / quarter values here; their own volumes are the fascia system's.
##
## The crown regions (hood, roof, deck) have their own controls below.
## Every value is in metres or a 0..1 fraction; nothing is in raw rows.

## Calm, crowned body surface (VGCrownedSection).
## Off = the older layered surface. The door values below then describe the whole
## side, and the fender / quarter values, swells and flare offsets are not used.
@export var crowned: bool = false

@export_group("Crowned surface")
## How far the side has come in at the front and rear axle, seen from above (m).
@export_range(0.0, 0.06, 0.001, "suffix:m") var plan_drop_front: float = 0.026
@export_range(0.0, 0.06, 0.001, "suffix:m") var plan_drop_rear: float = 0.013
## Widest station between the front (0) and rear (1) axle.
@export_range(0.3, 0.9, 0.01) var widest_station: float = 0.6
## Outward bow of the side glass (m).
@export_range(0.0, 0.04, 0.001, "suffix:m") var glass_bow: float = 0.016
## Arch of each side-view run over its chord (m).
@export_range(0.0, 0.06, 0.001, "suffix:m") var hood_arch: float = 0.016
@export_range(0.0, 0.06, 0.001, "suffix:m") var windshield_arch: float = 0.018
@export_range(0.0, 0.08, 0.001, "suffix:m") var roof_arch: float = 0.022
@export_range(0.0, 0.06, 0.001, "suffix:m") var backlight_arch: float = 0.012
@export_range(0.0, 0.06, 0.001, "suffix:m") var deck_arch: float = 0.006
@export_range(0.0, 0.06, 0.001, "suffix:m") var belt_arch: float = 0.010
## Curvature across the car: how far the outer edges sit behind the centre at
## the nose and windshield base, and ahead of it at the tail and rear glass (m).
@export_range(0.0, 0.25, 0.005, "suffix:m") var nose_sweep: float = 0.14
@export_range(0.0, 0.2, 0.005, "suffix:m") var tail_sweep: float = 0.07
@export_range(0.0, 0.2, 0.005, "suffix:m") var windshield_sweep: float = 0.12
@export_range(0.0, 0.2, 0.005, "suffix:m") var backlight_sweep: float = 0.09
## Wheel-arch lip ring: width on the fender and how far it stands out (m).
@export_range(0.01, 0.12, 0.001, "suffix:m") var lip_width: float = 0.028
@export_range(0.0, 0.05, 0.001, "suffix:m") var lip_height: float = 0.006

@export_group("Side section by region")
## Inset of the body bottom from the widest point (how far the rocker tucks under).
@export_range(0.0, 0.12, 0.002, "suffix:m") var fender_rocker_tuck: float = 0.06
@export_range(0.0, 0.12, 0.002, "suffix:m") var door_rocker_tuck: float = 0.06
@export_range(0.0, 0.12, 0.002, "suffix:m") var quarter_rocker_tuck: float = 0.06
## Inset of the beltline from the widest point (tumble-in of the upper flank).
@export_range(0.0, 0.12, 0.002, "suffix:m") var fender_belt_tuck: float = 0.035
@export_range(0.0, 0.12, 0.002, "suffix:m") var door_belt_tuck: float = 0.035
@export_range(0.0, 0.12, 0.002, "suffix:m") var quarter_belt_tuck: float = 0.035
## Height of the widest point between bottom (0) and beltline (1).
@export_range(0.1, 0.9, 0.01) var fender_max_width_position: float = 0.52
@export_range(0.1, 0.9, 0.01) var door_max_width_position: float = 0.52
@export_range(0.1, 0.9, 0.01) var quarter_max_width_position: float = 0.52
## Flank fullness: 0 = a soft even bow, 1 = a flat flank that turns in
## tightly near the rocker and the belt (taut, "pressed" panels).
@export_range(0.0, 1.0, 0.01) var fender_flatness: float = 0.0
@export_range(0.0, 1.0, 0.01) var door_flatness: float = 0.0
@export_range(0.0, 1.0, 0.01) var quarter_flatness: float = 0.0

@export_group("Plan-view volume")
## How far the front fender stands out from the door plane over the wheel.
@export_range(0.0, 0.06, 0.001, "suffix:m") var front_fender_swell: float = 0.0
## How far the rear quarter (haunch) stands out from the door plane.
@export_range(0.0, 0.06, 0.001, "suffix:m") var rear_haunch_swell: float = 0.0
## Length of the swell along the body, in wheel-arch radii from the axle.
@export_range(1.0, 3.0, 0.05) var swell_length: float = 1.7
## Height of the fullest swell (0 = bottom, 1 = belt).
@export_range(0.1, 0.95, 0.01) var swell_height: float = 0.5
## Fraction of the swell kept at the beltline (1 = the whole flank moves out;
## lower values make a bulge that the shoulder tucks above).
@export_range(0.0, 1.0, 0.01) var swell_at_belt: float = 0.5

@export_group("Shoulder (fender top / deck edge)")
## Sharpness of the corner where the fender side turns onto the fender top
## beside the hood: 0 = a soft quarter-round (melts into the hood), 1 = a
## defined shoulder with a flat top.
@export_range(0.0, 1.0, 0.01) var fender_top_sharpness: float = 0.0
## The same for the rear quarter beside the trunk lid / hatch.
@export_range(0.0, 1.0, 0.01) var deck_shoulder_sharpness: float = 0.0

@export_group("Hood")
## Power dome: broad raised centre of the hood (m).
@export_range(0.0, 0.04, 0.001, "suffix:m") var hood_bulge: float = 0.0
## Hood creases: position as a fraction of the hood half-width (0 = centre).
@export_range(0.1, 0.95, 0.01) var hood_crease_position: float = 0.55
## Step height of the raised centre panel inside the creases (0 = none).
@export_range(0.0, 0.02, 0.0005, "suffix:m") var hood_crease_depth: float = 0.0
@export_range(0.0, 1.0, 0.01) var hood_crease_sharpness: float = 0.6

@export_group("Wheel arches")
## Outline of the wheel opening. CIRCULAR: plain round cut. FLATTENED: a
## wider, lower-crowned ellipse (late-90s Japanese and European cars).
## SQUARED: a squarish superellipse (trucks, boxy SUVs). FLARED: round cut
## with a wide, pronounced flare. AERO: tight, flush opening with no flare.
enum ArchProfile { CIRCULAR, FLATTENED, SQUARED, FLARED, AERO }
@export var arch_profile: ArchProfile = ArchProfile.CIRCULAR
## How far the fender edge rolls inward at the opening (m). 0 = a knife
## edge (the legacy cut).
@export_range(0.0, 0.03, 0.001, "suffix:m") var arch_lip: float = 0.0

@export_group("Character lines")
## Feature lines on the body side. Empty uses the body profile's single
## crease (crease_position / crease_depth) for old definitions.
@export var feature_lines: Array[VGFeatureLine] = []


## Defaults that reproduce a definition authored before surface regions.
static func from_body(b: VGBodyProfile) -> VGSurfaceDesign:
	var s: VGSurfaceDesign = VGSurfaceDesign.new()
	s.fender_rocker_tuck = b.rocker_tuck
	s.door_rocker_tuck = b.rocker_tuck
	s.quarter_rocker_tuck = b.rocker_tuck
	s.fender_belt_tuck = b.belt_tuck
	s.door_belt_tuck = b.belt_tuck
	s.quarter_belt_tuck = b.belt_tuck
	s.fender_max_width_position = b.max_width_position
	s.door_max_width_position = b.max_width_position
	s.quarter_max_width_position = b.max_width_position
	if b.crease_depth > 0.0:
		s.feature_lines = [VGFeatureLine.make(VGFeatureLine.Kind.RIDGE, b.crease_position, b.crease_position, 0.0, 1.0, b.crease_depth, 0.035, 0.0, 0.0)]
	return s


## Largest swell (the door plane sits this far inside the overall width).
func max_swell() -> float:
	return maxf(front_fender_swell, rear_haunch_swell)
