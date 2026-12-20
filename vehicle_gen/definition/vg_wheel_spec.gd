@tool
class_name VGWheelSpec
extends Resource
## Tire, rim and brake configuration. Tire size uses the familiar
## width / aspect / rim-diameter notation (e.g. 225/55 R17).

enum RimDesign { FIVE_SPOKE, SPLIT_SPOKE, MULTI_SPOKE, MESH, STEEL_HUBCAP, STEEL_PLAIN, TURBINE }
enum TreadPattern { TOURING, DIRECTIONAL, BLOCK_OFFROAD, RIB }

@export_range(135, 395, 5, "suffix:mm") var tire_width_mm: int = 225
@export_range(25, 90, 5, "suffix:%") var aspect_ratio: int = 55
@export_range(12, 24, 1, "suffix:in") var rim_diameter_in: int = 17
@export var rim_design: RimDesign = RimDesign.FIVE_SPOKE
@export_range(3, 12, 1) var spoke_count: int = 5
@export_range(0.0, 0.08, 0.001, "suffix:m") var rim_dish_depth: float = 0.035
@export var tread_pattern: TreadPattern = TreadPattern.TOURING
@export_range(4, 10, 1) var lug_count: int = 5
## Dual rear wheels (two wheels per side on the rear axle; track_rear is
## measured between the centers of each dual pair).
@export var dual_rear: bool = false
@export var brake_disc: bool = true
@export var caliper: bool = true
@export var caliper_color: Color = Color(0.12, 0.12, 0.13)
## Clearance between tire and the wheel-arch edge.
@export_range(0.01, 0.15, 0.005, "suffix:m") var arch_gap: float = 0.045


func tire_width() -> float:
	return tire_width_mm / 1000.0


func rim_radius() -> float:
	return rim_diameter_in * 0.0254 * 0.5


func sidewall_height() -> float:
	return tire_width() * aspect_ratio / 100.0


func tire_radius() -> float:
	return rim_radius() + sidewall_height()
