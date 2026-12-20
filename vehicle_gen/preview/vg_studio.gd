class_name VGStudio
extends RefCounted
## Consistent inspection environment shared by the interactive preview, the
## screenshot tools and regression renders: neutral sky, key + fill lights,
## turntable floor. Same lighting everywhere keeps screenshots comparable.

## Soft inspection light inside the cabin (interior shots / preview toggle).
static func add_cabin_light(parent: Node, ctx: VGBuildContext) -> OmniLight3D:
	var l: OmniLight3D = OmniLight3D.new()
	l.name = "CabinLight"
	l.light_energy = 0.9
	l.light_color = Color(1.0, 0.96, 0.9)
	l.omni_range = 2.6
	l.shadow_enabled = false
	l.position = Vector3(0, ctx.floor_y + 0.85, ctx.s_to_z((ctx.front_seat_s + ctx.rear_seat_s) * 0.5 - 0.2))
	l.visible = false
	parent.add_child(l)
	return l


static func create(parent: Node, lighting: String = "studio") -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Studio"
	parent.add_child(root)

	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ShaderMaterial = ShaderMaterial.new()
	sky_mat.shader = preload("res://vehicle_gen/preview/vg_studio_sky.gdshader")
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.5
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 0.6
	env.ssao_intensity = 1.6
	env.glow_enabled = false
	if lighting == "dusk":
		sky_mat.set_shader_parameter("top_color", Color(0.1, 0.12, 0.24))
		sky_mat.set_shader_parameter("wall_color", Color(0.7, 0.42, 0.28))
		sky_mat.set_shader_parameter("light_power", 0.5)
		env.ambient_light_energy = 0.5
	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	root.add_child(we)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "KeyLight"
	sun.light_energy = 1.1 if lighting != "dusk" else 0.6
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	sun.rotation_degrees = Vector3(-48, -35, 0)
	root.add_child(sun)

	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.name = "FillLight"
	fill.light_energy = 0.35
	fill.light_color = Color(0.8, 0.86, 1.0)
	fill.rotation_degrees = Vector3(-20, 150, 0)
	root.add_child(fill)

	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	floor_mi.name = "Floor"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(300, 300)
	floor_mi.mesh = pm
	var fm: StandardMaterial3D = StandardMaterial3D.new()
	fm.albedo_color = Color(0.20, 0.20, 0.205)
	fm.roughness = 0.9
	floor_mi.material_override = fm
	root.add_child(floor_mi)
	return root
