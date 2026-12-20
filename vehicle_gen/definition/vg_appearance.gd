@tool
class_name VGAppearance
extends Resource
## Paint, trim and material choices, plus surface condition.

enum PaintFinish { SOLID, METALLIC, PEARL, MATTE }
enum Condition { NEW, USED, NEGLECTED, ABANDONED }

@export var paint_color: Color = Color(0.55, 0.06, 0.07)
@export var paint_finish: PaintFinish = PaintFinish.METALLIC
@export var trim_color: Color = Color(0.035, 0.035, 0.04)
@export var bumper_color_matches_paint: bool = true
@export var glass_tint: Color = Color(0.25, 0.32, 0.30, 0.55)
@export var interior_primary: Color = Color(0.27, 0.27, 0.28)
@export var interior_secondary: Color = Color(0.52, 0.50, 0.46)
@export var upholstery_color: Color = Color(0.36, 0.35, 0.33)
## Seat covering: 0 woven cloth, 1 velour, 2 leather.
@export_range(0, 2, 1) var seat_trim: int = 0
## How far the lower dash and door panels take the secondary colour (two-tone cabins).
@export_range(0.0, 1.0, 0.05) var interior_two_tone: float = 0.0
@export var carpet_color: Color = Color(0.14, 0.14, 0.15)
@export var rim_color: Color = Color(0.72, 0.73, 0.75)
@export var condition: Condition = Condition.NEW
## Fine control layered on top of the condition preset (0 = preset value).
@export_range(-1.0, 1.0, 0.01) var condition_bias: float = 0.0
