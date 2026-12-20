extends SceneTree
## Contact sheet of the approved visual-regression references (overhaul
## Phase 7 review set): one row per archetype, one column per exterior view.
##   godot --headless --path . -s res://tools/regression_sheet.gd -- archetypes=compact_sedan,sedan out=res://test_output/regression_set.png
const VIEWS: PackedStringArray = ["front_34", "side", "rear_34", "front", "rear", "elevated_34"]


func _initialize() -> void:
	var args: Dictionary = VGShotRenderer.parse_args()
	var archs: PackedStringArray = String(args.get("archetypes", "compact_sedan,sedan,fullsize_sedan,coupe,hatchback,suv")).split(",")
	var out: String = String(args.get("out", "res://test_output/regression_set.png"))
	var imgs: Array[Image] = []
	for a: String in archs:
		for v: String in VIEWS:
			var p: String = ProjectSettings.globalize_path("res://tests/reference/%s_new_%s.png" % [a, v])
			var im: Image = Image.load_from_file(p)
			if im == null:
				im = Image.create(480, 270, false, Image.FORMAT_RGB8)
			imgs.append(im)
	var sheet: Image = VGShotRenderer.contact_sheet(imgs, VIEWS.size(), Vector2i(320, 180))
	sheet.save_png(ProjectSettings.globalize_path(out))
	print("[sheet] ", out)
	quit()
