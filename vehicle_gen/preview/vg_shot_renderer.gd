class_name VGShotRenderer
extends RefCounted
## Renders standard shots of a vehicle inside a windowed SceneTree script
## (tools/regression/batch/inspection bots). One studio + camera per tree;
## swap vehicles with show_vehicle(). All renders use the VGStudio lighting
## so images are comparable run to run.

var tree: SceneTree
var cam: Camera3D
var cabin_light: OmniLight3D
var vehicle: Node3D
var ctx: VGBuildContext


func _init(scene_tree: SceneTree, size: Vector2i = Vector2i(960, 540)) -> void:
	tree = scene_tree
	tree.root.size = size
	VGStudio.create(tree.root)
	cam = Camera3D.new()
	cam.near = 0.02
	tree.root.add_child(cam)
	cam.make_current()


## Builds and shows a vehicle (replacing the previous one). Returns the build result.
func show_vehicle(def: VehicleDefinition, seed_value: int) -> Dictionary:
	clear()
	var r: Dictionary = VehicleBuilder.build_with_report(def, seed_value)
	vehicle = r["node"]
	ctx = r["context"]
	tree.root.add_child(vehicle)
	cabin_light = VGStudio.add_cabin_light(tree.root, ctx)
	return r


func clear() -> void:
	if vehicle != null:
		vehicle.queue_free()
		vehicle = null
	if cabin_light != null:
		cabin_light.queue_free()
		cabin_light = null


## Renders one standard shot (see VGShotList) and returns the image.
func render(shot_name: String, settle_frames: int = 6) -> Image:
	var shot: Dictionary = VGShotList.get_shot(shot_name, ctx)
	cam.fov = shot["fov"]
	cam.global_position = shot["pos"]
	cam.look_at(shot["target"], Vector3.UP)
	tree.root.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if shot["wire"] else Viewport.DEBUG_DRAW_DISABLED
	if cabin_light != null:
		cabin_light.visible = shot["interior"]
	for k: int in range(settle_frames):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	var img: Image = tree.root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


## Grid of images with an optional caption strip per tile (drawn as a dark band;
## captions go into the accompanying report since Image has no text drawing).
static func contact_sheet(images: Array[Image], cols: int, tile: Vector2i = Vector2i(480, 270)) -> Image:
	var rows: int = int(ceil(float(images.size()) / float(cols)))
	var sheet: Image = Image.create(tile.x * cols, tile.y * rows, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.1, 0.1, 0.1))
	for k: int in range(images.size()):
		var im: Image = images[k].duplicate() as Image
		im.convert(Image.FORMAT_RGB8)
		im.resize(tile.x, tile.y, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(im, Rect2i(Vector2i.ZERO, tile), Vector2i((k % cols) * tile.x, (k / cols) * tile.y))
	return sheet


## Image difference: mean absolute channel difference (0..1) and the fraction
## of pixels whose max channel difference exceeds `threshold`.
static func diff(a: Image, b: Image, threshold: float = 0.12) -> Dictionary:
	if a.get_size() != b.get_size():
		return {"mean": 1.0, "changed": 1.0, "size_mismatch": true}
	var w: int = a.get_width()
	var h: int = a.get_height()
	var total: float = 0.0
	var changed: int = 0
	var step: int = 2 # sample every other pixel: plenty for regression detection
	var n: int = 0
	for y: int in range(0, h, step):
		for x: int in range(0, w, step):
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			var d: float = maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b)))
			total += (absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)) / 3.0
			if d > threshold:
				changed += 1
			n += 1
	return {"mean": total / float(n), "changed": float(changed) / float(n)}


static func parse_args() -> Dictionary:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return args


static func out_dir(path: String) -> String:
	var abs_path: String = ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(abs_path)
	return abs_path
