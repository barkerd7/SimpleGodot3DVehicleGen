@tool
class_name VGVariationRule
extends Resource
## One controlled variation applied to a resolved definition.
##
## target is a property path from the VehicleDefinition, e.g.
## "dimensions:length", "body:roof_width", "appearance:paint_color",
## "wheels:rim_design". Archetype identity lives in properties that have no
## rule; configuration is the definition's chosen values; variation is what
## these rules change; condition is separate (appearance:condition).

enum Mode { RANGE_ADD, RANGE_SCALE, CHOICE, COLOR_JITTER }

@export var target: String = ""
@export var mode: Mode = Mode.RANGE_ADD
@export var min_value: float = 0.0
@export var max_value: float = 0.0
## Options for CHOICE mode (any Variant). Weights optional, same length.
@export var choices: Array = []
@export var weights: PackedFloat32Array = PackedFloat32Array()
## Random stream name; rules sharing a stream are still independent per rule
## because each rule draws from a keyed generator (stream + target).
@export var stream: String = "variation"
