extends Node3D
## Vehicle authoring environment (spec 5.2 / 12): pick an archetype, edit
## dimensions, body profile, components, materials and condition, set seeds,
## regenerate, inspect from any angle (orbit / free fly / standard views),
## toggle wireframe, cutaway and lighting, compare variations, save/load
## configurations and export assets.
##
## Controls: LMB drag orbit, RMB drag pan, wheel zoom, F toggles free-fly
## (WASD/QE, hold RMB to look), 1-7 standard views, G regenerate, R random seed.

const CONFIG_DIR: String = "res://generated/configs/"
const EXPORT_DIR: String = "res://generated/exports/"

var def: VehicleDefinition
var seed_value: int = 1
var vehicle: Node3D
var ctx: VGBuildContext
var report: Dictionary = {}
var compare_root: Node3D
var traffic: VGTraffic

var cam: Camera3D
var orbit_target: Vector3 = Vector3(0, 0.6, 0)
var orbit_yaw: float = 0.7
var orbit_pitch: float = 0.25
var orbit_dist: float = 7.5
var free_fly: bool = false
var cabin_light: OmniLight3D
var studio: Node3D

var ui: Dictionary = {}
var info: Label
var _building: bool = false


func _ready() -> void:
	studio = VGStudio.create(self)
	cam = Camera3D.new()
	cam.name = "Camera"
	cam.near = 0.02
	cam.fov = 40.0
	add_child(cam)
	cam.make_current()
	traffic = VGTraffic.new()
	traffic.name = "Traffic"
	traffic.thread_count = clampi(OS.get_processor_count() - 2, 1, 6)
	add_child(traffic)
	def = VGArchetypes.load_or_create("sedan")
	_build_ui()
	_sync_ui_from_def(true)
	regenerate()
	set_view("front_34")
	# Automation hook: `-- autoshot=<png> [view=<shot>] [compare=9] [compare_mode=1] [compare_variation=x]` renders
	# the app once and quits (used by tests and documentation captures).
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("autoshot"):
		if args.has("view"):
			set_view(args["view"])
		if args.has("compare_mode"):
			compare_mode = int(args["compare_mode"])
		if args.has("compare_variation"):
			compare_variation = float(args["compare_variation"])
		if args.has("compare"):
			compare_variations(int(args["compare"]))
		if args.has("traffic"):
			for kv2: String in String(args["traffic"]).split(";", false):
				var p: PackedStringArray = kv2.split(":")
				traffic.set(p[0], str_to_var(p[1]))
			start_traffic()
		await get_tree().create_timer(float(args.get("wait", "2.0"))).timeout
		await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path(args["autoshot"]) if String(args["autoshot"]).begins_with("res://") else args["autoshot"])
		get_tree().quit()


# ======================================================== generation

func regenerate() -> void:
	if _building:
		return
	if traffic != null and traffic.running:
		# Edits feed the traffic ("Current type" classes) instead of the
		# single vehicle; Stop traffic or G returns to editing.
		traffic.template = def.duplicate(true) as VehicleDefinition
		return
	_building = true
	_clear_compare()
	if vehicle != null:
		vehicle.queue_free()
	var result: Dictionary = VehicleBuilder.build_with_report(def, seed_value)
	vehicle = result["node"]
	ctx = result["context"]
	report = result["report"]
	add_child(vehicle)
	if cabin_light != null:
		cabin_light.queue_free()
	cabin_light = VGStudio.add_cabin_light(self, ctx)
	cabin_light.visible = ui["cabin_light"].button_pressed
	_apply_view_toggles()
	_update_info()
	_building = false


func _update_info() -> void:
	var parts: PackedStringArray = PackedStringArray()
	for k: String in (report["parts"] as Dictionary).keys():
		parts.append("%s %d" % [k, report["parts"][k]["tris"]])
	info.text = "%s  seed %d  |  %d tris  |  %.0f ms\n%s" % [def.display_name, seed_value, report.get("total_tris", 0), report.get("build_ms", 0.0), "  ".join(parts)]


func _apply_view_toggles() -> void:
	if vehicle == null:
		return
	get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if ui["wire"].button_pressed else Viewport.DEBUG_DRAW_DISABLED
	var cut: bool = ui["cutaway"].button_pressed
	for n: String in ["Body", "Exterior"]:
		var c: Node3D = vehicle.get_node_or_null(n) as Node3D
		if c != null:
			c.visible = not cut


## Default classes for "9 classes" mode: one of each body family, skipping
## the box truck (it would dwarf the grid). "Shuffle" draws 9 at random.
const COMPARE_CLASSES: Array[String] = ["compact_sedan", "sedan", "hatchback", "wagon", "coupe", "sports_car", "compact_suv", "pickup", "van"]

var compare_mode: int = 0 # 0 = seeds of the current type, 1 = different classes
var compare_variation: float = 1.0
var compare_classes: Array[String] = COMPARE_CLASSES.duplicate()


## Builds a 3x3 grid. Mode 0: the current definition (with your edits) at
## seeds seed..seed+8. Mode 1: nine different classes at the current seed.
## Both use the Compare panel's own variation amount, so the grid can be
## pushed wilder or calmer without touching the vehicle being edited.
func compare_variations(count: int = 9) -> void:
	stop_traffic(false)
	_clear_compare()
	if vehicle != null:
		vehicle.visible = false
	compare_root = Node3D.new()
	compare_root.name = "Compare"
	add_child(compare_root)
	var defs: Array[VehicleDefinition] = []
	var seeds: Array[int] = []
	for k: int in range(count):
		var d: VehicleDefinition
		if compare_mode == 1:
			d = VGArchetypes.load_or_create(compare_classes[k % compare_classes.size()]).duplicate(true) as VehicleDefinition
			seeds.append(seed_value)
		else:
			d = def.duplicate(true) as VehicleDefinition
			seeds.append(seed_value + k)
		d.ensure_complete()
		d.generation.variation_intensity = compare_variation
		defs.append(d)
	var cols: int = int(ceil(sqrt(float(count))))
	var dx: float = 0.0
	var dz: float = 0.0
	for d2: VehicleDefinition in defs:
		dx = maxf(dx, d2.dimensions.width + 1.4)
		dz = maxf(dz, d2.dimensions.length + 1.6)
	for k2: int in range(count):
		var v: Node3D = VehicleBuilder.build(defs[k2], seeds[k2])
		v.position = Vector3((float(k2 % cols) - (cols - 1) * 0.5) * dx, 0, (float(k2 / cols) - (cols - 1) * 0.5) * dz)
		compare_root.add_child(v)
		var tag: Label3D = Label3D.new()
		tag.text = defs[k2].display_name if compare_mode == 1 else "seed %d" % seeds[k2]
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.font_size = 26
		tag.fixed_size = true
		tag.pixel_size = 0.0005
		tag.outline_size = 10
		tag.no_depth_test = true
		tag.position = v.position + Vector3(0, defs[k2].dimensions.height + 0.9, 0)
		compare_root.add_child(tag)
	_frame_grid(cols * dx, (count + cols - 1) / cols * dz)
	if compare_mode == 1:
		info.text = "Comparing 9 classes at seed %d, variation %.2f (G to return)" % [seed_value, compare_variation]
	else:
		info.text = "Comparing seeds %d..%d, variation %.2f (G to return)" % [seed_value, seed_value + count - 1, compare_variation]


func _in_compare() -> bool:
	return compare_root != null


## Next 9: the following seeds (both modes).
func compare_next() -> void:
	seed_value += 9 if compare_mode == 0 else 1
	(ui["seed"] as SpinBox).set_value_no_signal(seed_value)
	compare_variations(9)


func compare_shuffle_classes() -> void:
	var all: Array[String] = []
	for id: String in VGArchetypes.ids():
		all.append(id)
	all.shuffle()
	compare_classes = all.slice(0, 9)
	compare_mode = 1
	(ui["compare_mode"] as OptionButton).select(1)
	compare_variations(9)


func _clear_compare() -> void:
	if compare_root != null:
		compare_root.queue_free()
		compare_root = null
	if vehicle != null:
		vehicle.visible = true


# ======================================================== camera

func _process(delta: float) -> void:
	if free_fly:
		var b: Basis = cam.global_transform.basis
		var mv: Vector3 = Vector3.ZERO
		if Input.is_key_pressed(KEY_W): mv -= b.z
		if Input.is_key_pressed(KEY_S): mv += b.z
		if Input.is_key_pressed(KEY_A): mv -= b.x
		if Input.is_key_pressed(KEY_D): mv += b.x
		if Input.is_key_pressed(KEY_E): mv += Vector3.UP
		if Input.is_key_pressed(KEY_Q): mv -= Vector3.UP
		var speed: float = 4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.2
		cam.global_position += mv * speed * delta
	else:
		var off: Vector3 = Vector3(cos(orbit_pitch) * sin(orbit_yaw), sin(orbit_pitch), cos(orbit_pitch) * cos(orbit_yaw)) * orbit_dist
		cam.global_position = orbit_target + off
		cam.look_at(orbit_target, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if free_fly and (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
			cam.rotate_y(-mm.relative.x * 0.004)
			cam.rotate_object_local(Vector3.RIGHT, -mm.relative.y * 0.004)
		elif (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			orbit_yaw -= mm.relative.x * 0.008
			orbit_pitch = clampf(orbit_pitch + mm.relative.y * 0.006, -0.2, 1.5)
		elif (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0 or (mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
			var b: Basis = cam.global_transform.basis
			orbit_target += (-b.x * mm.relative.x + b.y * mm.relative.y) * 0.002 * orbit_dist
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_dist = maxf(0.3, orbit_dist * 0.9)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_dist = minf(80.0, orbit_dist * 1.1)
	elif event is InputEventKey and event.pressed and not event.echo:
		var k: Key = (event as InputEventKey).keycode
		match k:
			KEY_F:
				free_fly = not free_fly
			KEY_G:
				back_to_editing()
			KEY_R:
				_random_seed()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7:
				var names: Array[String] = ["front_34", "side", "rear_34", "front", "top", "driver", "rear_cabin"]
				set_view(names[int(k) - int(KEY_1)])


func set_view(shot_name: String) -> void:
	if ctx == null:
		return
	var shot: Dictionary = VGShotList.get_shot(shot_name, ctx)
	var pos: Vector3 = shot["pos"]
	var tgt: Vector3 = shot["target"]
	cam.fov = shot["fov"]
	if shot["interior"]:
		free_fly = true
		cam.global_position = pos
		cam.look_at(tgt, Vector3.UP)
		ui["cabin_light"].button_pressed = true
		cabin_light.visible = true
		return
	free_fly = false
	orbit_target = tgt
	var off: Vector3 = pos - tgt
	orbit_dist = off.length()
	orbit_pitch = asin(clampf(off.y / orbit_dist, -1.0, 1.0))
	orbit_yaw = atan2(off.x, off.z)


# ======================================================== UI

## Numeric parameters: [id, label, step, kind, span]. Ranges follow the
## archetype: "mul" spans value * [lo, hi], "add" spans value +- span, "abs" is
## a fixed [lo, hi]. The ranges keep every slider position a plausible car;
## the typed field accepts values beyond them (still kept valid by
## VGConstraints).
const SLIDERS: Array = [
	["generation.variation_intensity", "Variation", 0.05, "abs", [0.0, 2.0]],
	["dimensions.length", "Length (m)", 0.01, "mul", [0.85, 1.2]],
	["dimensions.width", "Width (m)", 0.01, "mul", [0.9, 1.12]],
	["dimensions.height", "Height (m)", 0.01, "mul", [0.9, 1.2]],
	["dimensions.wheelbase", "Wheelbase (m)", 0.01, "mul", [0.85, 1.15]],
	["dimensions.front_overhang", "Front overhang", 0.01, "mul", [0.8, 1.25]],
	["body.cowl", "Cowl", 0.005, "add", 0.06],
	["body.roof_front", "Roof front", 0.005, "add", 0.06],
	["body.roof_rear", "Roof rear", 0.005, "add", 0.06],
	["body.deck_front", "Deck front", 0.005, "add", 0.06],
	["body.beltline_height", "Beltline", 0.005, "add", 0.06],
	["body.roof_width", "Roof width", 0.005, "add", 0.08],
	["body.hood_front_height", "Hood front", 0.005, "add", 0.06],
	["wheels.rim_diameter_in", "Rim size (in)", 1.0, "add", 3.0],
]

const PANEL_W: float = 440.0

var _syncing: bool = false
var _sliders: Dictionary = {} # id -> {"slider", "spin", "spec"}
var _dragging: String = ""
var _regen_timer: Timer
var _pending_slider: Dictionary = {} # id -> value, applied by _slider_timer
var _slider_timer: Timer
var _compare_timer: Timer
var status: Label
var panel: PanelContainer
var derived: Label


func _build_ui() -> void:
	_regen_timer = Timer.new()
	_regen_timer.one_shot = true
	_regen_timer.wait_time = 0.12
	_regen_timer.timeout.connect(regenerate)
	add_child(_regen_timer)
	_slider_timer = Timer.new()
	_slider_timer.one_shot = true
	_slider_timer.wait_time = 0.2
	_slider_timer.timeout.connect(_flush_pending_sliders)
	add_child(_slider_timer)
	_compare_timer = Timer.new()
	_compare_timer.one_shot = true
	_compare_timer.wait_time = 0.25
	_compare_timer.timeout.connect(compare_variations.bind(9))
	add_child(_compare_timer)

	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(PANEL_W, 0)
	layer.add_child(panel)
	_fit_panel()
	get_viewport().size_changed.connect(_fit_panel)
	var outer: VBoxContainer = VBoxContainer.new()
	panel.add_child(outer)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var root_v: VBoxContainer = VBoxContainer.new()
	root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(root_v)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(PANEL_W - 24, 0)
	status.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	outer.add_child(status)

	var v: VBoxContainer = _section(root_v, "Vehicle")
	var arch: OptionButton = OptionButton.new()
	for id: String in VGArchetypes.ids():
		arch.add_item(VGArchetypes.load_or_create(id).display_name)
	arch.item_selected.connect(func(i: int) -> void:
		def = VGArchetypes.load_or_create(VGArchetypes.ids()[i])
		_sync_ui_from_def(true)
		_set_status("")
		regenerate())
	_row(v, "Archetype", arch)
	ui["archetype"] = arch
	var seed_box: SpinBox = SpinBox.new()
	seed_box.max_value = 999999
	seed_box.value_changed.connect(func(x: float) -> void:
		seed_value = int(x)
		_request_regen())
	var hb: HBoxContainer = HBoxContainer.new()
	seed_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(seed_box)
	_button(hb, "◀", func() -> void: seed_box.value = maxf(0, seed_box.value - 1))
	_button(hb, "▶", func() -> void: seed_box.value += 1)
	_button(hb, "Random", _random_seed)
	_row(v, "Seed", hb)
	ui["seed"] = seed_box
	_slider(v, SLIDERS[0])
	ui["lod"] = _option(v, "LOD", ["LOD0 (high)", "LOD1", "LOD2"], func(i: int) -> void: def.generation.lod = i)

	v = _section(root_v, "Dimensions")
	for k: int in range(1, 6):
		_slider(v, SLIDERS[k])
	derived = Label.new()
	derived.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	v.add_child(derived)

	v = _section(root_v, "Body profile")
	for k2: int in range(6, 13):
		_slider(v, SLIDERS[k2])

	v = _section(root_v, "Components")
	ui["rim_design"] = _option(v, "Rims", VGWheelSpec.RimDesign.keys(), func(i: int) -> void: def.wheels.rim_design = i)
	_slider(v, SLIDERS[13])
	ui["headlight_style"] = _option(v, "Headlights", VGExteriorSpec.HeadlightStyle.keys(), func(i: int) -> void: def.exterior.headlight_style = i)
	ui["taillight_style"] = _option(v, "Taillights", VGExteriorSpec.TaillightStyle.keys(), func(i: int) -> void: def.exterior.taillight_style = i)
	ui["grille_style"] = _option(v, "Grille", VGExteriorSpec.GrilleStyle.keys(), func(i: int) -> void: def.exterior.grille_style = i)
	ui["bumper_style"] = _option(v, "Bumpers", VGExteriorSpec.BumperStyle.keys(), func(i: int) -> void: def.exterior.bumper_style = i)
	ui["dashboard_type"] = _option(v, "Dashboard", VGInteriorSpec.DashboardType.keys(), func(i: int) -> void: def.interior.dashboard_type = i)
	ui["front_seat_style"] = _option(v, "Front seats", VGInteriorSpec.SeatStyle.keys(), func(i: int) -> void: def.interior.front_seat_style = i)
	ui["transmission"] = _option(v, "Transmission", VGInteriorSpec.Transmission.keys(), func(i: int) -> void: def.interior.transmission = i)

	v = _section(root_v, "Materials & condition")
	ui["paint"] = _color(v, "Paint", func(c: Color) -> void: def.appearance.paint_color = c)
	ui["paint_finish"] = _option(v, "Finish", VGAppearance.PaintFinish.keys(), func(i: int) -> void: def.appearance.paint_finish = i)
	ui["upholstery"] = _color(v, "Upholstery", func(c: Color) -> void: def.appearance.upholstery_color = c)
	ui["interior_primary"] = _color(v, "Interior", func(c: Color) -> void: def.appearance.interior_primary = c)
	ui["rim_color"] = _color(v, "Rim color", func(c: Color) -> void: def.appearance.rim_color = c)
	ui["condition"] = _option(v, "Condition", VGAppearance.Condition.keys(), func(i: int) -> void: def.appearance.condition = i)

	v = _section(root_v, "View")
	ui["wire"] = _check(v, "Wireframe", func(_b: bool) -> void: _apply_view_toggles())
	ui["cutaway"] = _check(v, "Cutaway (hide body)", func(_b: bool) -> void: _apply_view_toggles())
	ui["cabin_light"] = _check(v, "Cabin light", func(b: bool) -> void:
		if cabin_light: cabin_light.visible = b)
	var views: HFlowContainer = HFlowContainer.new()
	for n: String in ["front_34", "side", "rear_34", "front", "rear", "top", "wheel_close", "driver", "dashboard", "rear_cabin"]:
		_button(views, n.replace("_", " "), set_view.bind(n))
	v.add_child(views)

	v = _section(root_v, "Traffic")
	var tbt: HFlowContainer = HFlowContainer.new()
	v.add_child(tbt)
	var start_b: Button = Button.new()
	start_b.text = "Start traffic"
	start_b.pressed.connect(func() -> void:
		if traffic.running:
			back_to_editing()
		else:
			start_traffic())
	tbt.add_child(start_b)
	ui["traffic_start"] = start_b
	_plain_slider(v, "Lanes each way", 1, 100, 1, traffic.lanes_per_dir, func(x: float) -> void:
		traffic.lanes_per_dir = int(x)
		traffic.apply(), true)
	ui["traffic_two_way"] = _check(v, "Two-way road", func(b: bool) -> void:
		traffic.two_way = b
		traffic.apply())
	(ui["traffic_two_way"] as CheckBox).set_pressed_no_signal(traffic.two_way)
	ui["traffic_classes"] = _option(v, "Classes", ["All classes", "Cars only", "Current type (with edits)"], func(i: int) -> void:
		traffic.class_mode = i
		traffic.template = def.duplicate(true) as VehicleDefinition
		traffic.reset_class_bag())
	_plain_slider(v, "Variation", 0.0, 2.0, 0.05, traffic.variation, func(x: float) -> void: traffic.variation = x)
	_plain_slider(v, "Speed (km/h)", 10, 300, 5, traffic.speed_kmh, func(x: float) -> void:
		traffic.speed_kmh = x
		traffic.apply(), true)
	var rate_s: HSlider = _plain_slider(v, "Vehicles / min", 10, VGTraffic.RATE_UNLIMITED, 10, traffic.spawn_per_min, func(x: float) -> void:
		traffic.spawn_per_min = x, true)
	rate_s.exp_edit = true # fine control at low rates, still reaches the top
	rate_s.tooltip_text = "Vehicles sent onto the road per minute. At 20,000 or more there is no limit. How many can be newly built is set by Build threads; when they fall behind, variants and reuse fill the gaps."
	var var_s: HSlider = _plain_slider(v, "Variants per build", 0, 50, 1, traffic.variants_per_build, func(x: float) -> void: traffic.variants_per_build = int(x), true)
	var_s.tooltip_text = "Each new build also makes this many cheap variants (new paint, slightly different proportions and ride height) that share its meshes. They fill the lanes when building falls behind and draw faster. 0 = every vehicle is a new build."
	_plain_slider(v, "Road length (m)", 60, 3000, 10, traffic.road_length, func(x: float) -> void:
		traffic.road_length = x
		traffic.apply(), true)
	_plain_slider(v, "Gap (m)", 0.5, 100, 0.5, traffic.gap_m, func(x: float) -> void: traffic.gap_m = x)
	ui["traffic_lod"] = _option(v, "Detail", ["LOD0 (high)", "LOD1 (medium)", "LOD2 (fastest)"], func(i: int) -> void: traffic.lod = i)
	(ui["traffic_lod"] as OptionButton).select(traffic.lod)
	var cores: int = OS.get_processor_count()
	_plain_slider(v, "Build threads", 1, maxi(64, cores), 1, traffic.thread_count, func(x: float) -> void: traffic.thread_count = int(x), true)
	ui["traffic_shadows"] = _check(v, "Vehicle shadows (slower on wide roads)", func(b: bool) -> void: traffic.shadows = b)
	ui["traffic_interiors"] = _check(v, "Build interiors (slower)", func(b: bool) -> void: traffic.interiors = b)
	ui["traffic_recycle"] = _check(v, "Reuse vehicles when building falls behind", func(b: bool) -> void: traffic.recycle = b)
	(ui["traffic_recycle"] as CheckBox).set_pressed_no_signal(traffic.recycle)
	var tstat: Label = Label.new()
	tstat.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tstat.custom_minimum_size = Vector2(PANEL_W - 30, 0)
	tstat.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	tstat.text = "Builds vehicles on background threads; lanes, gap and speed apply live. Threads apply on the next start."
	v.add_child(tstat)
	traffic.stats_changed.connect(func(t: String) -> void:
		tstat.text = t
		info.text = "Traffic · " + t + "\n(G or Stop traffic to return to editing)")

	v = _section(root_v, "Compare 9")
	var cm: OptionButton = OptionButton.new()
	cm.add_item("9 seeds of this type")
	cm.add_item("9 different classes")
	cm.item_selected.connect(func(i: int) -> void:
		compare_mode = i
		if _in_compare():
			compare_variations(9))
	_row(v, "Show", cm)
	ui["compare_mode"] = cm
	var cv: HSlider = HSlider.new()
	cv.min_value = 0.0
	cv.max_value = 2.0
	cv.step = 0.05
	cv.value = compare_variation
	cv.scrollable = false
	cv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cv_lab: Label = Label.new()
	cv_lab.custom_minimum_size = Vector2(44, 0)
	cv_lab.text = "%.2f" % compare_variation
	var cv_drag: Array[bool] = [false]
	cv.drag_started.connect(func() -> void: cv_drag[0] = true)
	cv.drag_ended.connect(func(_c: bool) -> void:
		cv_drag[0] = false
		if _in_compare():
			compare_variations(9))
	cv.value_changed.connect(func(x: float) -> void:
		compare_variation = x
		cv_lab.text = "%.2f" % x
		if not cv_drag[0] and _in_compare():
			_compare_timer.start())
	var cvh: HBoxContainer = HBoxContainer.new()
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cvh.add_child(cv)
	cvh.add_child(cv_lab)
	_row(v, "Variation", cvh)
	ui["compare_variation"] = cv
	var cbt: HFlowContainer = HFlowContainer.new()
	v.add_child(cbt)
	_button(cbt, "Compare 9", compare_variations.bind(9))
	_button(cbt, "Next 9", compare_next)
	_button(cbt, "Shuffle classes", compare_shuffle_classes)
	_button(cbt, "Back to editing", back_to_editing)

	v = _section(root_v, "Actions")
	var actions: HFlowContainer = HFlowContainer.new()
	v.add_child(actions)
	_button(actions, "Regenerate", regenerate)
	_button(actions, "Save config", save_config)
	_button(actions, "Load config", load_config)
	_button(actions, "Export", export_current)
	_button(actions, "Screenshot", screenshot)
	_button(actions, "Reset archetype", func() -> void:
		def = VGArchetypes.create(String(def.archetype_id))
		_sync_ui_from_def(true)
		_set_status("Reset to the %s archetype." % String(def.archetype_id))
		regenerate())

	info = Label.new()
	info.position = Vector2(PANEL_W + 20, 8)
	info.add_theme_color_override("font_color", Color(1, 1, 1))
	info.add_theme_color_override("font_shadow_color", Color(0, 0, 0))
	layer.add_child(info)
	var help: Label = Label.new()
	help.text = "LMB orbit · RMB pan · wheel zoom · F free-fly (WASD QE) · 1-7 views · G regenerate · R random seed"
	help.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	help.add_theme_color_override("font_shadow_color", Color(0, 0, 0))
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	help.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	help.position -= Vector2(10, 8)
	layer.add_child(help)


## Panel spans the window height (it used to be a fixed 860 px tall).
func _fit_panel() -> void:
	var vs: Vector2 = get_viewport().get_visible_rect().size
	panel.position = Vector2(8, 8)
	panel.size = Vector2(PANEL_W, vs.y - 16)


## Collapsible section; returns the container to add rows to.
func _section(parent: Control, text: String) -> VBoxContainer:
	var head: Button = Button.new()
	head.text = "▾ " + text
	head.flat = true
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.add_theme_color_override("font_color", Color(1.0, 0.8, 0.4))
	head.add_theme_color_override("font_hover_color", Color(1.0, 0.9, 0.6))
	parent.add_child(head)
	var body: VBoxContainer = VBoxContainer.new()
	parent.add_child(body)
	head.pressed.connect(func() -> void:
		body.visible = not body.visible
		head.text = ("▾ " if body.visible else "▸ ") + text)
	return body


func _row(parent: Control, label: String, ctl: Control) -> void:
	var h: HBoxContainer = HBoxContainer.new()
	var l: Label = Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(118, 0)
	l.clip_text = true
	h.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctl)
	parent.add_child(h)


## Slider + typed value + reset. Dragging previews the number and applies on
## release; clicks, arrow keys and typed values apply right away. Every value
## goes through VGConstraints so dependent values follow and impossible
## combinations are limited instead of producing a broken vehicle.
func _slider(parent: Control, spec: Array) -> void:
	var id: String = spec[0]
	var step: float = spec[2]
	var s: HSlider = HSlider.new()
	s.step = step
	s.scrollable = false # wheel over the panel scrolls it, never edits values
	s.custom_minimum_size = Vector2(120, 0)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sp: SpinBox = SpinBox.new()
	sp.step = step
	sp.custom_minimum_size = Vector2(82, 0)
	sp.select_all_on_focus = true
	sp.update_on_text_changed = false
	sp.allow_greater = true
	sp.allow_lesser = true
	var rst: Button = Button.new()
	rst.text = "↺"
	rst.flat = true
	rst.tooltip_text = "Reset to the archetype value"
	s.drag_started.connect(func() -> void: _dragging = id)
	s.drag_ended.connect(func(_changed: bool) -> void:
		_dragging = ""
		_commit(id, s.value))
	s.value_changed.connect(func(x: float) -> void:
		if _syncing:
			return
		sp.set_value_no_signal(x)
		if _dragging != id:
			_pending_slider[id] = x
			_slider_timer.start())
	sp.value_changed.connect(func(x: float) -> void:
		if not _syncing:
			_commit(id, x))
	rst.pressed.connect(func() -> void:
		var arch: VehicleDefinition = VGArchetypes.load_or_create(String(def.archetype_id))
		_commit(id, VGConstraints.get_value(arch, id)))
	var h: HBoxContainer = HBoxContainer.new()
	h.add_child(s)
	h.add_child(sp)
	h.add_child(rst)
	_row(parent, spec[1], h)
	_sliders[id] = {"slider": s, "spin": sp, "spec": spec, "reset": rst}


func _flush_pending_sliders() -> void:
	var p: Dictionary = _pending_slider
	_pending_slider = {}
	for id: String in p.keys():
		_commit(id, p[id])


## Applies one numeric edit through the constraint solver, reports what else
## moved (or why the value was limited) and schedules a rebuild.
func _commit(id: String, value: float) -> void:
	var before: Dictionary = {}
	for k: String in _sliders.keys():
		before[k] = VGConstraints.get_value(def, k)
	var res: Dictionary = VGConstraints.apply(def, id, value)
	var moved: PackedStringArray = PackedStringArray()
	for k2: String in _sliders.keys():
		var now: float = VGConstraints.get_value(def, k2)
		if k2 != id and absf(now - float(before[k2])) > 0.0001:
			moved.append("%s %s → %s" % [_sliders[k2]["spec"][1], _fmt(k2, before[k2]), _fmt(k2, now)])
	var msg: String = res["note"]
	if not moved.is_empty():
		msg += ("\n" if msg != "" else "") + "Also adjusted: " + ", ".join(moved)
	_set_status(msg)
	_sync_ui_from_def()
	_request_regen()


func _fmt(id: String, x: float) -> String:
	return ("%.0f" % x) if float(_sliders[id]["spec"][2]) >= 1.0 else ("%.2f" % x)


func _set_status(text: String) -> void:
	status.text = text
	status.visible = text != ""


func _request_regen() -> void:
	_regen_timer.start()


func _option(parent: Control, label: String, items: Array, apply: Callable) -> OptionButton:
	var o: OptionButton = OptionButton.new()
	o.clip_text = true
	for it: Variant in items:
		var t: String = str(it)
		o.add_item(t.capitalize() if t == t.to_upper() else t)
	o.item_selected.connect(func(i: int) -> void:
		if not _syncing:
			apply.call(i)
			_request_regen())
	_row(parent, label, o)
	return o


func _color(parent: Control, label: String, apply: Callable) -> ColorPickerButton:
	var c: ColorPickerButton = ColorPickerButton.new()
	c.custom_minimum_size = Vector2(60, 24)
	c.color_changed.connect(func(col: Color) -> void:
		if not _syncing:
			apply.call(col)
			_request_regen())
	_row(parent, label, c)
	return c


func _check(parent: Control, label: String, apply: Callable) -> CheckBox:
	var c: CheckBox = CheckBox.new()
	c.text = label
	c.toggled.connect(apply)
	parent.add_child(c)
	return c


func _button(parent: Control, label: String, fn: Callable) -> void:
	var b: Button = Button.new()
	b.text = label
	b.pressed.connect(fn)
	parent.add_child(b)


## Pushes def into the widgets without triggering edits. new_ranges re-centres
## the relative slider ranges on the current values (archetype change, load).
func _sync_ui_from_def(new_ranges: bool = false) -> void:
	_syncing = true
	def.ensure_complete()
	var ids: PackedStringArray = VGArchetypes.ids()
	(ui["archetype"] as OptionButton).select(maxi(0, ids.find(String(def.archetype_id))))
	(ui["seed"] as SpinBox).set_value_no_signal(seed_value)
	(ui["lod"] as OptionButton).select(def.generation.lod)
	for id: String in _sliders.keys():
		var e: Dictionary = _sliders[id]
		var spec: Array = e["spec"]
		var val: float = VGConstraints.get_value(def, id)
		var s: HSlider = e["slider"]
		var sp: SpinBox = e["spin"]
		if new_ranges or s.max_value <= s.min_value:
			var rng: Vector2 = slider_range(spec, def)
			for r: Range in [s, sp]:
				r.min_value = rng.x
				r.max_value = rng.y
		s.set_value_no_signal(val)
		sp.set_value_no_signal(val)
		var why: String = _locked_reason(id)
		s.editable = why == ""
		sp.editable = why == ""
		(e["reset"] as Button).disabled = why != ""
		s.tooltip_text = why
		sp.tooltip_text = why
	derived.text = "Rear overhang %.2f m · track %.2f / %.2f m · tire Ø %.2f m" % [def.dimensions.rear_overhang(), def.dimensions.track_front, def.dimensions.track_rear, def.wheels.tire_radius() * 2.0]
	(ui["rim_design"] as OptionButton).select(def.wheels.rim_design)
	(ui["headlight_style"] as OptionButton).select(def.exterior.headlight_style)
	(ui["taillight_style"] as OptionButton).select(def.exterior.taillight_style)
	(ui["grille_style"] as OptionButton).select(def.exterior.grille_style)
	(ui["bumper_style"] as OptionButton).select(def.exterior.bumper_style)
	(ui["dashboard_type"] as OptionButton).select(def.interior.dashboard_type)
	(ui["front_seat_style"] as OptionButton).select(def.interior.front_seat_style)
	(ui["transmission"] as OptionButton).select(def.interior.transmission)
	(ui["paint"] as ColorPickerButton).color = def.appearance.paint_color
	(ui["paint_finish"] as OptionButton).select(def.appearance.paint_finish)
	(ui["upholstery"] as ColorPickerButton).color = def.appearance.upholstery_color
	(ui["interior_primary"] as ColorPickerButton).color = def.appearance.interior_primary
	(ui["rim_color"] as ColorPickerButton).color = def.appearance.rim_color
	(ui["condition"] as OptionButton).select(def.appearance.condition)
	_syncing = false
	var errs: PackedStringArray = def.validate()
	if not errs.is_empty():
		_set_status("Definition is invalid: " + "; ".join(errs))


func _random_seed() -> void:
	seed_value = randi_range(1, 999999)
	(ui["seed"] as SpinBox).set_value_no_signal(seed_value)
	regenerate()


# ======================================================== persistence

func save_config() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CONFIG_DIR))
	var d: VehicleDefinition = def.duplicate(true) as VehicleDefinition
	d.generation.random_seed = seed_value
	var path: String = CONFIG_DIR + "%s_%d.tres" % [String(def.archetype_id), seed_value]
	var err: int = ResourceSaver.save(d, path)
	info.text = "Saved %s (%s)" % [path, "ok" if err == OK else "error %d" % err]


func load_config() -> void:
	var dlg: FileDialog = FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.access = FileDialog.ACCESS_RESOURCES
	dlg.current_dir = CONFIG_DIR
	dlg.filters = PackedStringArray(["*.tres ; Vehicle definitions"])
	dlg.file_selected.connect(func(p: String) -> void:
		var d: VehicleDefinition = ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_IGNORE) as VehicleDefinition
		if d != null:
			def = d
			seed_value = d.generation.random_seed
			_sync_ui_from_def(true)
			regenerate()
		dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 500))


func export_current() -> void:
	if vehicle == null:
		return
	var dir: String = EXPORT_DIR + "%s_%d" % [String(def.archetype_id), seed_value]
	var res: Dictionary = VGExporter.export_package(vehicle, def, dir)
	var g: Dictionary = VGExporter.export_gltf(vehicle, dir.path_join("vehicle.glb"))
	info.text = "Exported %s (scene %s, glb %s)" % [dir, "ok" if res.get("ok", false) else "failed", "ok" if g.get("ok", false) else "failed"]


func screenshot() -> void:
	var dir: String = ProjectSettings.globalize_path("res://test_output/preview")
	DirAccess.make_dir_recursive_absolute(dir)
	var img: Image = get_viewport().get_texture().get_image()
	var p: String = dir.path_join("preview_%s_%d_%d.png" % [String(def.archetype_id), seed_value, Time.get_ticks_msec()])
	img.save_png(p)
	info.text = "Saved " + p


## Slider range for spec around d's current value (see SLIDERS). Body station
## spans shrink with the cabin's share of the length, so the short cab of a
## box truck or pickup moves less than a sedan's greenhouse per slider stop.
static func slider_range(spec: Array, d: VehicleDefinition) -> Vector2:
	var val: float = VGConstraints.get_value(d, spec[0])
	match String(spec[3]):
		"mul":
			return Vector2(val * float(spec[4][0]), val * float(spec[4][1]))
		"add":
			var span: float = float(spec[4])
			if String(spec[0]).trim_prefix("body.") in VGConstraints.STATIONS:
				span *= clampf((d.body.roof_rear - d.body.cowl) / 0.38, 0.35, 1.0)
			return Vector2(val - span, val + span)
	return Vector2(float(spec[4][0]), float(spec[4][1]))


## Why a slider is read-only for the current body, or "" when it is editable.
func _locked_reason(id: String) -> String:
	var arch: VGBodyProfile.Architecture = def.body.architecture
	if arch == VGBodyProfile.Architecture.BOX_TRUCK and id in ["body.cowl", "body.roof_front", "body.roof_rear", "body.deck_front"]:
		return "Fixed on the box truck: the cab is sized to fit under the cargo box."
	if id == "body.deck_front" and arch in [VGBodyProfile.Architecture.TWO_BOX, VGBodyProfile.Architecture.WAGON, VGBodyProfile.Architecture.VAN]:
		return "Not used on hatchback, wagon and van bodies (no trunk deck)."
	return ""


## Orbit camera framing a grid of size (w, d) centred at the origin, from a
## 3/4 angle, with the grid centred in the part of the window not covered by
## the panel.
func _frame_grid(w: float, d: float) -> void:
	free_fly = false
	cam.fov = 40.0
	orbit_yaw = PI - 0.6 # front 3/4 (vehicles face -Z)
	orbit_pitch = 0.55
	var radius: float = Vector2(w, d).length() * 0.5
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var free_frac: float = clampf((vs.x - PANEL_W) / vs.x, 0.4, 1.0)
	var half_v: float = deg_to_rad(cam.fov) * 0.5
	var half_h: float = atan(tan(half_v) * vs.x / vs.y * free_frac)
	orbit_dist = radius / sin(minf(half_v, half_h)) * 0.86
	var right: Vector3 = Vector3(cos(orbit_yaw), 0, -sin(orbit_yaw))
	var view_w: float = 2.0 * orbit_dist * tan(half_v) * vs.x / vs.y
	orbit_target = Vector3(0, 0.6, 0) - right * view_w * (PANEL_W / vs.x) * 0.5


# ======================================================== traffic

func start_traffic() -> void:
	_clear_compare()
	if vehicle != null:
		vehicle.visible = false
	if cabin_light != null:
		cabin_light.visible = false
	traffic.template = def.duplicate(true) as VehicleDefinition
	traffic.start(seed_value)
	(ui["traffic_start"] as Button).text = "Stop traffic"
	_frame_grid(traffic.road_width() + 10.0, 42.0)
	orbit_pitch = 0.3
	_set_status("")


## Stops traffic (if running). show_vehicle brings the edited vehicle back.
func stop_traffic(show_vehicle: bool = true) -> void:
	if traffic == null or not traffic.running:
		return
	traffic.stop()
	(ui["traffic_start"] as Button).text = "Start traffic"
	if show_vehicle and vehicle != null:
		vehicle.visible = true


func back_to_editing() -> void:
	stop_traffic(false)
	regenerate()
	set_view("front_34")


## Slider with a value label that applies on every change (cheap settings).
## int_only rounds. Returns the slider.
func _plain_slider(parent: Control, label: String, lo: float, hi: float, step: float, val: float, apply: Callable, int_only: bool = false) -> HSlider:
	var s: HSlider = HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	s.scrollable = false
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Typed values have no upper limit: the slider covers the usual range, the
	# box takes anything above it.
	var sp: SpinBox = SpinBox.new()
	sp.min_value = lo
	sp.max_value = hi
	sp.step = 1.0 if (int_only or step >= 1.0) else step
	sp.allow_greater = true
	sp.custom_minimum_size = Vector2(90, 0)
	sp.select_all_on_focus = true
	sp.value = val
	s.value_changed.connect(func(x: float) -> void:
		sp.set_value_no_signal(x)
		apply.call(x))
	sp.value_changed.connect(func(x: float) -> void:
		s.set_value_no_signal(x)
		apply.call(x))
	var h: HBoxContainer = HBoxContainer.new()
	h.add_child(s)
	h.add_child(sp)
	_row(parent, label, h)
	return s
