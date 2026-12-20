class_name VGShowcase
extends Node3D
## The showcase film: three hand-approved vehicles from every class, cut to
## its music track (one shot per beat). Play scenes/showcase/vehicle_showcase.tscn (F6)
## to watch it live, or run tools/render_showcase.sh to make the video.
##
## Timeline, in beats (4 beats = one bar):
##   intro   4          title over four quick cars
##   class   7 each     car 1: 2 shots, car 2: 2 shots, car 3: 2 shots,
##                      then all three together
##   finale  6          crane shot over the whole cast
## 101 beats = 75.8 s, the length of the track. For another track set BPM
## (measure it: 0.04 BPM of error is 30 ms of drift by the end) and the beats.

const BPM: float = 79.966
const BEAT: float = 60.0 / BPM
const INTRO_BEATS: int = 4
const CLASS_BEATS: int = 7
const FINALE_BEATS: int = 6
const CAST_DIR: String = "res://definitions/showcase/"
const PER_CLASS: int = 3

## Backdrop per class, cycled.
const BACKDROPS: Array[Color] = [
	Color(0.36, 0.43, 0.50), Color(0.55, 0.40, 0.31), Color(0.33, 0.44, 0.41), Color(0.52, 0.47, 0.39), Color(0.42, 0.37, 0.48),
]
## Second look at each car: [car 1, car 2, car 3], rotated per class.
const SECOND_SHOTS: Array[Array] = [
	["rear_34", "side", "dashboard"], ["elevated", "rear_34_r", "wheel"], ["nose", "dashboard", "rear_34"], ["side", "wheel", "rear_34_r"],
]

var cast: Array[Dictionary] = [] # {node, ctx, cls, def}
var classes: PackedStringArray
var time: float = 0.0
var _frame: int = 0
var _ready_to_play: bool = false
var _shot_id: int = -1

var cam: Camera3D
var cabin_light: OmniLight3D
var env: Environment
var sun: DirectionalLight3D
var floor_mat: ShaderMaterial
var ui_class: Label
var ui_detail: Label
var ui_count: Label
var ui_title: Control
var ui_loading: Label


func _ready() -> void:
	classes = VGArchetypes.ids()
	_build_stage()
	_build_ui()
	var movie: bool = OS.has_feature("movie")
	for cls: String in classes:
		for k: int in range(1, PER_CLASS + 1):
			if not movie:
				ui_loading.text = "Building %d / %d" % [cast.size() + 1, classes.size() * PER_CLASS]
				await get_tree().process_frame
			_add_car(cls, "%s%s_%d.tres" % [CAST_DIR, cls, k])
	ui_loading.visible = false
	_ready_to_play = true
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("stills="): # stills=<dir>: one image from the middle of every beat
			_stills(a.substr(7))
			return


func total_beats() -> int:
	return INTRO_BEATS + classes.size() * CLASS_BEATS + FINALE_BEATS


func _process(delta: float) -> void:
	if not _ready_to_play:
		return
	if OS.has_feature("movie"):
		time = float(_frame) / float(_movie_fps())
		_frame += 1
	else:
		time += minf(delta, 0.1)
	if time >= float(total_beats()) * BEAT - 1e-5:
		if OS.has_feature("movie"):
			get_tree().quit()
			return
		time = 0.0
	_show_at(time)


func _movie_fps() -> int:
	return int(ProjectSettings.get_setting("editor/movie_writer/fps", 60))


func _stills(dir: String) -> void:
	set_process(false)
	var out: String = VGShotRenderer.out_dir(dir)
	for b: int in range(total_beats()):
		_show_at((float(b) + 0.5) * BEAT)
		for k: int in range(3):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(out.path_join("beat_%03d.jpg" % b), 0.9)
	get_tree().quit()


# ======================================================== timeline

func _show_at(t: float) -> void:
	var beat_f: float = t / BEAT + 1e-4
	var beat: int = int(beat_f)
	var u: float = beat_f - float(beat) # 0..1 inside the beat
	if beat < INTRO_BEATS:
		# Four body types in four colours, so the title already shows the range.
		var pick: int = [10 * PER_CLASS + 1, 6 * PER_CLASS, 11 * PER_CLASS + 2, 2 * PER_CLASS + 2][beat]
		_single(pick, ["front_34", "front_34_r", "front_34", "front_34_r"][beat], u, beat)
		ui_title.visible = true
		_labels("", "", "")
		return
	ui_title.visible = false
	var rel: int = beat - INTRO_BEATS
	var ci: int = rel / CLASS_BEATS
	if ci >= classes.size():
		_finale((beat_f - float(INTRO_BEATS + classes.size() * CLASS_BEATS)) / float(FINALE_BEATS))
		return
	var b: int = rel % CLASS_BEATS
	if b >= PER_CLASS * 2:
		_trio(ci, (float(b - PER_CLASS * 2) + u) / float(CLASS_BEATS - PER_CLASS * 2))
		return
	var car: int = b / 2
	var shot: String = "front_34" if (car + ci) % 2 == 0 else "front_34_r"
	if b % 2 == 1:
		shot = String(SECOND_SHOTS[ci % SECOND_SHOTS.size()][car])
	_single(ci * PER_CLASS + car, shot, u, ci)


func _single(idx: int, shot: String, u: float, backdrop: int) -> void:
	_cut(idx * 100 + shot.hash() % 97, func() -> void:
		for k: int in range(cast.size()):
			var n: Node3D = cast[k]["node"]
			n.visible = k == idx
			n.transform = Transform3D.IDENTITY
		_set_backdrop(backdrop, 30.0, 14.0))
	var ctx: VGBuildContext = cast[idx]["ctx"]
	_frame_shot(shot, ctx, u)
	var d: VehicleDefinition = cast[idx]["def"]
	_labels(d.display_name, "Seed %d  ·  %s styling" % [d.generation.random_seed, VGShowcaseQC.family_of(d)], "%d / %d" % [idx / PER_CLASS + 1, classes.size()])


## Slow drift with a quick settle at the start, so each beat lands like a photo.
func _frame_shot(shot: String, ctx: VGBuildContext, u: float) -> void:
	var L: float = ctx.shape.L
	var H: float = ctx.shape.H
	var W: float = ctx.shape.W
	var settle: float = 1.0 + 0.05 * pow(1.0 - u, 4.0)
	var drift: float = (u - 0.5) * 3.0 # degrees
	cabin_light.visible = false
	if shot == "dashboard":
		var sh: Dictionary = VGShotList.get_shot("dashboard", ctx)
		cabin_light.visible = true
		cabin_light.position = Vector3(0, ctx.floor_y + 0.85, ctx.s_to_z((ctx.front_seat_s + ctx.rear_seat_s) * 0.5 - 0.2))
		var p0: Vector3 = sh["pos"]
		_aim(p0 + Vector3(0.05 * (u - 0.5), 0, -0.04 * u), sh["target"], float(sh["fov"]) * settle)
		return
	if shot == "wheel":
		var wp: Vector3 = ctx.wheel_positions[1]
		var off: Vector3 = Vector3(1.9, 0.35, -1.35).rotated(Vector3.UP, deg_to_rad(drift))
		_aim(wp + off, wp + Vector3(0, 0.08, 0.12), 34.0 * settle)
		return
	# Angle around the car (0 = straight ahead of it, 90 = its right side), eye height, fit.
	var yaw: float = 38.0
	var lift: float = 0.62
	var fit: float = 1.0
	match shot:
		"front_34_r": yaw = -38.0
		"rear_34": yaw = 144.0
		"rear_34_r": yaw = -144.0
		"side": yaw = 90.0; lift = 0.5; fit = 1.03
		"nose": yaw = 14.0; lift = 0.5; fit = 1.0
		"elevated": yaw = 48.0; lift = 2.1
	yaw += drift * signf(yaw)
	var fov: float = 26.0
	var a: float = deg_to_rad(yaw)
	var dir: Vector3 = Vector3(sin(a), 0, -cos(a))
	# Projected width and height decide the distance, so a box truck and a
	# hatchback fill the frame equally.
	var span: float = absf(cos(a)) * W + absf(sin(a)) * L
	var half_v: float = tan(deg_to_rad(fov * 0.5))
	var near_edge: float = (absf(sin(a)) * W + absf(cos(a)) * L) * 0.5
	var dist: float = maxf(span * 0.5 / (half_v * 16.0 / 9.0 * 0.74), H * 0.5 / (half_v * 0.62)) * fit + near_edge * 0.75
	var target: Vector3 = Vector3(0, H * 0.46, 0)
	_aim(target + dir * dist + Vector3(0, H * lift, 0), target, fov * settle)


func _trio(ci: int, u: float) -> void:
	var first: int = ci * PER_CLASS
	var W: float = 0.0
	var L: float = 0.0
	var H: float = 0.0
	for k: int in range(PER_CLASS):
		var c: VGBuildContext = cast[first + k]["ctx"]
		W = maxf(W, c.shape.W)
		L = maxf(L, c.shape.L)
		H = maxf(H, c.shape.H)
	var gap: float = W + 1.0
	_cut(900000 + ci, func() -> void:
		for k: int in range(cast.size()):
			var n: Node3D = cast[k]["node"]
			n.visible = k >= first and k < first + PER_CLASS
			if n.visible:
				n.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(-24.0)), Vector3(float(k - first - 1) * gap * 1.2, 0, float(k - first - 1) * -0.35))
		_set_backdrop(ci, 40.0, 20.0))
	cabin_light.visible = false
	var span: float = gap * 2.5 + L * 0.75 + W
	var dist: float = span * 0.5 / (tan(deg_to_rad(13.0)) * 16.0 / 9.0 * 1.06) + L * 0.15
	var e: float = smoothstep(0.0, 1.0, u)
	var target: Vector3 = Vector3(lerpf(0.5, 0.8, e), H * 0.42, 0)
	_aim(target + Vector3(lerpf(-0.7, 0.7, e), H * 0.7 + 0.9, -dist), target, 26.0 * (1.0 + 0.04 * pow(1.0 - u, 6.0)))
	var d: VehicleDefinition = cast[first]["def"]
	_labels(d.display_name, "Same class, three seeds", "%d / %d" % [ci + 1, classes.size()])


func _finale(u: float) -> void:
	_cut(990000, func() -> void:
		for k: int in range(cast.size()):
			var n: Node3D = cast[k]["node"]
			n.visible = true
			n.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(-20.0)), Vector3((float(k / PER_CLASS) - float(classes.size() - 1) * 0.5) * 4.0, 0, (float(k % PER_CLASS) - 1.0) * 8.4))
		_set_backdrop(0, 95.0, 62.0))
	cabin_light.visible = false
	var e: float = smoothstep(0.0, 1.0, u)
	var target: Vector3 = Vector3(0, 0.4, lerpf(-3.0, 1.0, e))
	_aim(Vector3(lerpf(-13.0, 0.0, e), lerpf(3.6, 17.0, e), lerpf(-22.0, -40.0, e)), target, lerpf(36.0, 38.0, e))
	_labels("%d classes, %d vehicles" % [classes.size(), cast.size()], "Every one generated from a seed", "")


func _cut(id: int, setup: Callable) -> void:
	if id == _shot_id:
		return
	_shot_id = id
	setup.call()


func _aim(pos: Vector3, target: Vector3, fov: float) -> void:
	cam.fov = fov
	cam.look_at_from_position(pos, target, Vector3.UP)


func _labels(cls: String, detail: String, count: String) -> void:
	ui_class.text = cls
	ui_detail.text = detail
	ui_count.text = count


# ======================================================== stage

func _add_car(cls: String, path: String) -> void:
	var def: VehicleDefinition = load(path) as VehicleDefinition
	var r: Dictionary = VehicleBuilder.build_with_report(def, def.generation.random_seed)
	var n: Node3D = r["node"]
	n.visible = false
	add_child(n)
	cast.append({"node": n, "ctx": r["context"], "cls": cls, "def": def})


func _build_stage() -> void:
	# Same studio as the preview app, with a seamless coloured backdrop.
	var studio: Node3D = VGStudio.create(self)
	env = (studio.get_node("WorldEnvironment") as WorldEnvironment).environment
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_energy = 0.5
	sun = studio.get_node("KeyLight")
	sun.light_energy = 1.25
	sun.light_specular = 0.4
	sun.light_angular_distance = 1.5 # soft shadow edge
	sun.shadow_normal_bias = 3.0 # keeps shadow steps off the rounded bumper corners
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	RenderingServer.directional_shadow_atlas_set_size(8192, false)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	get_viewport().msaa_3d = Viewport.MSAA_8X
	# The key light follows the camera side that the film uses (the front).
	sun.rotation_degrees = Vector3(-50, 190, 0)
	(studio.get_node("FillLight") as DirectionalLight3D).rotation_degrees = Vector3(-25, 20, 0)
	(studio.get_node("FillLight") as DirectionalLight3D).light_energy = 0.55
	(studio.get_node("FillLight") as DirectionalLight3D).light_specular = 0.15
	var floor_mi: MeshInstance3D = studio.get_node("Floor")
	(floor_mi.mesh as PlaneMesh).size = Vector2(400, 400)
	var sh: Shader = Shader.new()
	# Lit floor near the car that melts into the flat backdrop colour.
	sh.code = """shader_type spatial;
uniform vec3 tint : source_color;
uniform float r_in = 14.0;
uniform float r_out = 30.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float k = smoothstep(r_in, r_out, length(wp.xz));
	ALBEDO = tint * 0.43 * (1.0 - k);
	EMISSION = tint * k;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}"""
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = sh
	floor_mi.material_override = floor_mat
	cam = Camera3D.new()
	cam.near = 0.03
	cam.far = 500.0
	add_child(cam)
	cam.make_current()
	cabin_light = OmniLight3D.new()
	cabin_light.light_energy = 0.9
	cabin_light.light_color = Color(1.0, 0.96, 0.9)
	cabin_light.omni_range = 2.6
	cabin_light.visible = false
	add_child(cabin_light)


func _set_backdrop(i: int, r_out: float, r_in: float) -> void:
	var c: Color = BACKDROPS[i % BACKDROPS.size()]
	env.background_color = c
	floor_mat.set_shader_parameter("tint", c)
	floor_mat.set_shader_parameter("r_in", r_in)
	floor_mat.set_shader_parameter("r_out", r_out)
	sun.directional_shadow_max_distance = r_out * 1.2


func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	ui_class = _label(root, 46, 700, Control.PRESET_BOTTOM_LEFT, Vector2(64, -146))
	ui_detail = _label(root, 28, 400, Control.PRESET_BOTTOM_LEFT, Vector2(66, -80))
	ui_count = _label(root, 28, 400, Control.PRESET_BOTTOM_RIGHT, Vector2(-266, -80))
	ui_count.custom_minimum_size.x = 200
	ui_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ui_loading = _label(root, 24, 400, Control.PRESET_CENTER, Vector2(-90, -16))
	ui_title = Control.new()
	ui_title.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_title.visible = false
	root.add_child(ui_title)
	var t: Label = _label(ui_title, 72, 700, Control.PRESET_TOP_LEFT, Vector2(64, 52))
	t.text = "Procedural vehicles"
	var s: Label = _label(ui_title, 27, 400, Control.PRESET_TOP_LEFT, Vector2(68, 146))
	s.text = "Generated from code in Godot"


func _label(parent: Control, size: int, weight: int, preset: Control.LayoutPreset, offset: Vector2) -> Label:
	var f: SystemFont = SystemFont.new()
	f.font_names = PackedStringArray(["Segoe UI", "Helvetica Neue", "Arial"])
	f.font_weight = weight
	var l: Label = Label.new()
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
	l.set_anchors_preset(preset)
	l.position = offset
	parent.add_child(l)
	return l
