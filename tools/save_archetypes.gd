extends SceneTree
## Writes every built-in archetype to res://definitions/archetypes/<id>.tres.

func _init() -> void:
	VGArchetypes.save_all()
	for id: String in VGArchetypes.ids():
		print("saved ", id, " exists=", FileAccess.file_exists("res://definitions/archetypes/%s.tres" % id))
	quit(0)
