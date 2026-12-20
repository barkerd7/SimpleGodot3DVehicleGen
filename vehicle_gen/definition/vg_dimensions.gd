@tool
class_name VGDimensions
extends Resource
## Overall package dimensions in meters. Everything else (body profile
## stations, cabin, components) is expressed relative to these, so changing a
## dimension reshapes the whole vehicle coherently.

@export_range(2.0, 14.0, 0.01, "suffix:m") var length: float = 4.85
@export_range(1.2, 2.8, 0.01, "suffix:m") var width: float = 1.84
@export_range(0.9, 4.0, 0.01, "suffix:m") var height: float = 1.45
@export_range(1.5, 8.0, 0.01, "suffix:m") var wheelbase: float = 2.80
@export_range(0.3, 3.0, 0.01, "suffix:m") var front_overhang: float = 0.95
@export_range(1.0, 2.4, 0.01, "suffix:m") var track_front: float = 1.58
@export_range(1.0, 2.4, 0.01, "suffix:m") var track_rear: float = 1.57
@export_range(0.08, 0.5, 0.005, "suffix:m") var ground_clearance: float = 0.145


func rear_overhang() -> float:
	return length - front_overhang - wheelbase


func front_axle_s() -> float:
	return front_overhang


func rear_axle_s() -> float:
	return front_overhang + wheelbase


func validate() -> PackedStringArray:
	var e: PackedStringArray = PackedStringArray()
	if rear_overhang() < 0.2:
		e.append("rear overhang %.2f m is too short (length - front_overhang - wheelbase)" % rear_overhang())
	if track_front > width or track_rear > width:
		e.append("track wider than body")
	return e
