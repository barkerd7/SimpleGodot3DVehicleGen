@tool
class_name VGBodyProfile
extends Resource
## Parametric description of the body shell.
##
## The shell is a lofted surface: at each longitudinal station s the half
## cross-section is a chain P0 (rocker) -> P1 (max width) -> P2 (beltline /
## fender top) -> P3 (greenhouse side top or deck edge) -> P4 (centerline
## top). Every point is driven by longitudinal "profile curves" (straight runs
## joined by fillet radii) built from the semantic parameters below.
##
## Longitudinal positions are fractions of overall length measured from the
## front bumper. Heights are fractions of overall height. Widths are fractions
## of overall width. This keeps a profile meaningful when dimensions change.

enum Architecture { THREE_BOX, TWO_BOX, WAGON, PICKUP, VAN, BOX_TRUCK }

@export var architecture: Architecture = Architecture.THREE_BOX
## Cab height as a fraction of overall height (box trucks: the cargo box
## sets the overall height; the cab loft is lower). 1.0 for everything else.
@export_range(0.4, 1.0, 0.01) var cab_height_ratio: float = 1.0
## Cab width as a fraction of the overall width (chassis-cab trucks whose
## cargo body is wider than the cab).
@export_range(0.7, 1.0, 0.01) var cab_width_ratio: float = 1.0

@export_group("Stations (fraction of length)")
## Where the hood's flat top begins behind the rounded nose.
@export_range(0.0, 0.3, 0.005) var hood_start: float = 0.05
## Windshield base (cowl).
@export_range(0.15, 0.6, 0.005) var cowl: float = 0.345
## Windshield top / roof front edge.
@export_range(0.2, 0.7, 0.005) var roof_front: float = 0.495
## Roof rear edge / backlight top.
@export_range(0.4, 0.95, 0.005) var roof_rear: float = 0.725
## Backlight base / trunk lid front edge.
@export_range(0.5, 1.0, 0.005) var deck_front: float = 0.855
## Where the tail's vertical face starts rounding down.
@export_range(0.8, 1.0, 0.005) var deck_end: float = 0.975
## How far behind the windshield centerline the A-pillar corner reaches roof height (m).
@export_range(0.0, 0.4, 0.005, "suffix:m") var a_pillar_lag: float = 0.07
@export_range(0.0, 0.4, 0.005, "suffix:m") var c_pillar_lag: float = 0.08

@export_group("Heights (fraction of height)")
@export_range(0.3, 0.9, 0.005) var nose_height: float = 0.47
@export_range(0.3, 0.9, 0.005) var hood_front_height: float = 0.555
@export_range(0.3, 0.9, 0.005) var cowl_height: float = 0.655
@export_range(0.3, 0.95, 0.005) var beltline_height: float = 0.655
## Beltline rise from cowl to deck (wedge), meters.
@export_range(-0.1, 0.2, 0.005, "suffix:m") var beltline_rise: float = 0.035
@export_range(0.3, 0.95, 0.005) var deck_height: float = 0.70
@export_range(0.3, 0.95, 0.005) var tail_height: float = 0.645
@export_range(0.85, 1.0, 0.005) var roof_side_height: float = 0.975
@export_range(0.05, 0.4, 0.005) var front_bumper_bottom: float = 0.20
@export_range(0.05, 0.4, 0.005) var rear_bumper_bottom: float = 0.235
## Height of maximum body width between rocker and beltline (0..1).
@export_range(0.1, 0.9, 0.01) var max_width_position: float = 0.52

@export_group("Widths (fraction of width)")
@export_range(0.4, 1.0, 0.005) var roof_width: float = 0.70
@export_range(0.5, 1.0, 0.005) var cowl_width: float = 0.86
## Width of the flat front/rear faces relative to the body (plan-view rounding).
@export_range(0.4, 1.0, 0.005) var front_face_width: float = 0.80
@export_range(0.4, 1.0, 0.005) var rear_face_width: float = 0.84

@export_group("Shaping (meters)")
@export_range(0.05, 1.0, 0.01, "suffix:m") var front_plan_radius: float = 0.42
@export_range(0.05, 1.0, 0.01, "suffix:m") var rear_plan_radius: float = 0.22
@export_range(0.0, 0.12, 0.002, "suffix:m") var rocker_tuck: float = 0.06
@export_range(0.0, 0.1, 0.002, "suffix:m") var belt_tuck: float = 0.035
## Horizontal inset from fender top to hood/deck edge (shoulder width).
@export_range(0.0, 0.2, 0.002, "suffix:m") var shoulder_inset: float = 0.075
@export_range(0.0, 0.08, 0.002, "suffix:m") var shoulder_height: float = 0.035
@export_range(0.0, 0.1, 0.002, "suffix:m") var hood_crown: float = 0.02
@export_range(0.0, 0.15, 0.002, "suffix:m") var roof_crown: float = 0.022
@export_range(0.0, 0.1, 0.002, "suffix:m") var deck_crown: float = 0.015
@export_range(0.0, 0.4, 0.005, "suffix:m") var nose_radius: float = 0.12
@export_range(0.0, 0.6, 0.005, "suffix:m") var cowl_radius: float = 0.06
@export_range(0.0, 0.6, 0.005, "suffix:m") var roof_front_radius: float = 0.18
@export_range(0.0, 0.6, 0.005, "suffix:m") var roof_rear_radius: float = 0.22
@export_range(0.0, 0.6, 0.005, "suffix:m") var deck_front_radius: float = 0.07
@export_range(0.0, 0.4, 0.005, "suffix:m") var tail_radius: float = 0.10
## Arch radius relative to tire radius.
@export_range(1.0, 1.4, 0.005) var arch_scale: float = 1.05
## Bumper band height above the body bottom at the ends (m).
@export_range(0.05, 0.5, 0.005, "suffix:m") var bumper_height: float = 0.22
## How far bumpers stand proud of the body sides/faces (m).
@export_range(0.0, 0.12, 0.002, "suffix:m") var bumper_protrusion: float = 0.03
## Forward bulge of the front/rear faces (m).
@export_range(0.0, 0.2, 0.002, "suffix:m") var face_bulge: float = 0.03
## Side character line: height as fraction between rocker and beltline, depth (m).
@export_range(0.0, 1.0, 0.01) var crease_position: float = 0.82
@export_range(0.0, 0.03, 0.001, "suffix:m") var crease_depth: float = 0.008
## Outward flare of the fender lip around the wheel arches (m).
@export_range(0.0, 0.06, 0.001, "suffix:m") var arch_flare: float = 0.012

@export_group("Openings")
@export_range(0.03, 0.2, 0.005, "suffix:m") var b_pillar_width: float = 0.10
## Fraction of the cowl->roof_front span where the side glass starts.
@export_range(0.0, 0.9, 0.01) var side_glass_start: float = 0.32
## Gap between rear side glass and the backlight (C-pillar), meters.
@export_range(0.0, 0.6, 0.01, "suffix:m") var c_pillar_width: float = 0.26
## Window frame band width (blackout trim), meters.
@export_range(0.005, 0.06, 0.001, "suffix:m") var glass_frame: float = 0.022
## Fraction along the door where the B-pillar sits (0 = side glass start, 1 = end).
@export_range(0.3, 0.7, 0.01) var b_pillar_position: float = 0.50
## Painted rear pillar left beside the rear glass at the beltline on three-box
## bodies. The window's rear edge leans back to reach it (0 = upright edge).
@export_range(0.0, 0.8, 0.01, "suffix:m") var c_pillar_belt: float = 0.36
## Thin upright bar that splits off a quarter window behind the rear door.
@export var quarter_window: bool = true
## Glass recess depth (m).
@export_range(0.0, 0.03, 0.001, "suffix:m") var glass_inset: float = 0.010
