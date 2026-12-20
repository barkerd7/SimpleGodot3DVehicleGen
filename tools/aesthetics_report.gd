extends SceneTree
## Prints VGAesthetics metrics for every archetype (seed 1, resolved) and any
## range violations over seeds 1..N.
##   godot --headless --path . -s res://tools/aesthetics_report.gd -- seeds=20
func _initialize() -> void:
	var n: int = 20
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("seeds="):
			n = int(a.substr(6))
	for id: String in VGArchetypes.ids():
		var src: VehicleDefinition = VGArchetypes.create(id)
		var mt: Dictionary = VGAesthetics.evaluate(VGVariation.resolve(src, VGRng.new(1)))["metrics"]
		var line: String = "%-14s" % id
		for k: String in mt:
			line += " %s=%.3f" % [k.substr(0, 10), mt[k]]
		print(line)
		for s: int in range(1, n + 1):
			for msg: String in VGAesthetics.evaluate(VGVariation.resolve(src, VGRng.new(s)))["issues"]:
				print("   seed %d: %s" % [s, msg])
	quit()
