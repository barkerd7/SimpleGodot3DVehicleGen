@tool
class_name VGVehicleNode
extends Node3D
## Editor-live generated vehicle. Drop into any scene, assign a definition
## and seed; the vehicle regenerates in the editor when they change.
## Generated children are not saved with the scene (they are rebuilt), so
## scenes stay small. Use the exporter to bake a standalone asset.

@export var definition: VehicleDefinition:
	set(v):
		definition = v
		_queue_rebuild()
@export var random_seed: int = 1:
	set(v):
		random_seed = v
		_queue_rebuild()
@export var hide_parts: PackedStringArray = PackedStringArray():
	set(v):
		hide_parts = v
		_apply_visibility()
@export_tool_button("Regenerate") var regenerate_action: Callable = rebuild

var _pending: bool = false
var _vehicle: Node3D = null
var last_report: Dictionary = {}
var last_context: VGBuildContext = null


func _ready() -> void:
	rebuild()


func _queue_rebuild() -> void:
	if not is_inside_tree() or _pending:
		return
	_pending = true
	_deferred_rebuild.call_deferred()


func _deferred_rebuild() -> void:
	_pending = false
	rebuild()


func rebuild() -> void:
	if _vehicle != null and is_instance_valid(_vehicle):
		_vehicle.queue_free()
		remove_child(_vehicle)
	_vehicle = null
	var def: VehicleDefinition = definition
	if def == null:
		def = VGArchetypes.load_or_create("sedan")
	var result: Dictionary = VehicleBuilder.build_with_report(def, random_seed)
	_vehicle = result["node"]
	last_report = result["report"]
	last_context = result["context"]
	add_child(_vehicle) # not owned: never serialized into the scene
	_apply_visibility()


func vehicle() -> Node3D:
	return _vehicle


func _apply_visibility() -> void:
	if _vehicle == null:
		return
	for c: Node in _vehicle.get_children():
		if c is Node3D:
			(c as Node3D).visible = not hide_parts.has(String(c.name))
