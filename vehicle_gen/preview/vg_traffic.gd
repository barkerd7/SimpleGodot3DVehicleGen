class_name VGTraffic
extends Node3D
## Running traffic for the preview app: a straight multi-lane road (up to 26 lanes each way) on which
## freshly generated vehicles drive past without end.
##
## Vehicles are built on worker threads (VehicleBuilder is safe to run on
## several threads: its only shared state, the wheel-mesh and material
## caches, is mutex-guarded), so the frame rate stays steady however many
## vehicles go by. The main thread only queues jobs, moves vehicles and adds
## finished ones to the road. Every vehicle is new (archetype and seed drawn
## from a counter) and is freed when it leaves the road, so memory stays flat
## over thousands of vehicles. When the builders fall behind, cheap variants of
## recent builds (shared meshes, new paint and proportions) and, as a last
## resort, vehicles that have left the road keep the lanes full.

signal stats_changed(text: String)

const LANE_W: float = 3.6
const CARS_ONLY_EXCLUDE: Array[String] = ["box_truck", "pickup", "van", "suv", "fullsize_suv", "compact_suv"]

# Settings (apply() rebuilds the road; the rest take effect on the next spawn).
var lanes_per_dir: int = 2
var two_way: bool = true
var speed_kmh: float = 70.0
var gap_m: float = 12.0
## Spawn rate limit, vehicles per minute across all lanes. RATE_UNLIMITED (the
## slider maximum) means no limit: lanes fill as fast as gaps and builders allow.
var spawn_per_min: float = 600.0
const RATE_UNLIMITED: float = 20000.0
var _tokens: float = 0.0
var _lane_cursor: int = 0
var variation: float = 1.0
var class_mode: int = 0 # 0 all classes, 1 cars only, 2 the template definition
var lod: int = 1
var interiors: bool = false
var recycle: bool = true
## Vehicle shadows. Off by default: on wide roads with hundreds of vehicles the
## shadow pass roughly doubles the rendering cost.
var shadows: bool = false
## Cheap variants: each newly built vehicle is kept as a template, and up to
## this many variants of it (new paint, slightly different proportions and
## ride height) fill the lanes whenever no new build is waiting. Variants
## share the template's meshes and materials, so they cost almost nothing to
## make and draw faster than unique vehicles. 0 = every vehicle is a new build.
var variants_per_build: int = 8
const MAX_TEMPLATES: int = 64
const PAINTS: Array[Color] = [Color(0.55, 0.06, 0.07), Color(0.08, 0.12, 0.25), Color(0.6, 0.62, 0.64), Color(0.05, 0.05, 0.055), Color(0.9, 0.9, 0.88), Color(0.2, 0.28, 0.22), Color(0.42, 0.44, 0.47), Color(0.55, 0.45, 0.3), Color(0.9, 0.9, 0.88), Color(0.05, 0.05, 0.055), Color(0.6, 0.62, 0.64), Color(0.12, 0.3, 0.55), Color(0.75, 0.55, 0.1), Color(0.3, 0.05, 0.1)]
var thread_count: int = 4
var road_length: float = 260.0
var template: VehicleDefinition # used by class_mode 2

var running: bool = false
var generated: int = 0
var recycled_spawns: int = 0
var variant_spawns: int = 0

var _threads: Array[Thread] = []
var _mutex: Mutex = Mutex.new()
var _sem: Semaphore = Semaphore.new()
var _jobs: Array = [] # [VehicleDefinition, seed]
var _done: Array[Node3D] = []
var _in_flight: int = 0
var _gen: int = 0 # bumped by stop(); workers of an older generation exit
var _draining: Array[Thread] = []
var _pending_start: int = -1
var _quit_when_drained: bool = false

var _ready_pool: Array[Node3D] = [] # built, waiting for a gap in a lane
var _recycle_pool: Array[Node3D] = [] # left the road, may go round again
var _templates: Array[Dictionary] = [] # {node (hidden copy, not in the tree), left}
var _tpl_cursor: int = 0
var _lanes: Array[Dictionary] = [] # {x, dir, speed, last}
var _cars: Array[Node3D] = []
var _road: Node3D
var _defs: Dictionary = {}
var _ids: Array[String] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _seed_counter: int = 1
var _stat_t: float = 0.0
var _rate_hist: Array[float] = [] # spawn timestamps (s) for the rate readout
var _clock: float = 0.0


func start(first_seed: int) -> void:
	if running:
		stop()
	if not _draining.is_empty():
		_pending_start = first_seed # starts once the old builders are done
		running = false
		return
	_seed_counter = maxi(first_seed, 1)
	_rng.seed = first_seed
	_defs.clear()
	for id: String in VGArchetypes.ids():
		_defs[id] = VGArchetypes.load_or_create(id)
	_build_road()
	running = true
	for k: int in range(maxi(1, thread_count)):
		var th: Thread = Thread.new()
		th.start(_worker.bind(_gen))
		_threads.append(th)


func stop() -> void:
	if not running:
		return
	running = false
	# Never block the main thread on the workers: a build in progress can
	# need the main loop (rendering-server sync), so joining here deadlocks.
	# The workers see the new generation, drop their result and exit; they are
	# joined from _process once finished.
	_mutex.lock()
	_gen += 1
	_jobs.clear()
	_mutex.unlock()
	for th: Thread in _threads:
		_sem.post()
		_draining.append(th)
	_threads.clear()
	_in_flight = 0
	for t: Dictionary in _templates:
		(t["node"] as Node3D).free()
	_templates.clear()
	for n: Node3D in _cars + _ready_pool + _recycle_pool + _done:
		if is_instance_valid(n):
			if n.is_inside_tree():
				n.queue_free()
			else:
				n.free()
	_cars.clear()
	_ready_pool.clear()
	_recycle_pool.clear()
	_done.clear()
	if _road != null:
		_road.queue_free()
		_road = null


## Rebuilds the road and lanes (lane count / direction changed). Vehicles on
## the road are kept for recycling.
func apply() -> void:
	if not running:
		return
	for c: Node3D in _cars:
		_retire(c)
	_cars.clear()
	_build_road()


func _ready() -> void:
	# Closing the window while builders run: stop, let them finish, then quit.
	get_tree().auto_accept_quit = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop()
		_quit_when_drained = true


## True while stopped builders are still finishing their last vehicle.
func is_draining() -> bool:
	return not _draining.is_empty()


func _drain() -> void:
	for i: int in range(_draining.size() - 1, -1, -1):
		if not _draining[i].is_alive():
			_draining[i].wait_to_finish()
			_draining.remove_at(i)
	if _draining.is_empty():
		if _pending_start >= 0:
			var s: int = _pending_start
			_pending_start = -1
			start(s)
		elif _quit_when_drained:
			get_tree().quit()


func _exit_tree() -> void:
	stop()
	for th: Thread in _draining:
		th.wait_to_finish()
	_draining.clear()


# ------------------------------------------------------------ worker side

func _worker(my_gen: int) -> void:
	while true:
		_sem.wait()
		_mutex.lock()
		if _gen != my_gen:
			_mutex.unlock()
			return
		var job: Variant = _jobs.pop_front()
		_mutex.unlock()
		if job == null:
			continue
		var node: Node3D = VehicleBuilder.build(job[0], job[1])
		node.set_meta("length", (job[0] as VehicleDefinition).dimensions.length)
		var wheels: Node = node.get_node_or_null("Wheels")
		if wheels != null:
			for w: Node in wheels.get_children():
				w.set_meta("r", (job[0] as VehicleDefinition).wheels.tire_radius())
		_mutex.lock()
		var stale: bool = _gen != my_gen
		if not stale:
			_done.append(node)
			_in_flight -= 1
		_mutex.unlock()
		if stale:
			node.free()


func _queue_jobs() -> void:
	var want: int = maxi(4, _lanes.size() * 2 + thread_count)
	_mutex.lock()
	var have: int = _in_flight + _ready_pool.size() + _done.size()
	var add: int = want - have
	_mutex.unlock()
	for k: int in range(add):
		var d: VehicleDefinition = _next_def()
		_mutex.lock()
		_jobs.append([d, _seed_counter])
		_in_flight += 1
		_mutex.unlock()
		_seed_counter += 1
		_sem.post()


func _next_def() -> VehicleDefinition:
	var src: VehicleDefinition
	if class_mode == 2 and template != null:
		src = template
	else:
		if _ids.is_empty():
			for id: String in _defs.keys():
				if class_mode == 1 and id in CARS_ONLY_EXCLUDE:
					continue
				_ids.append(id)
			# Shuffled bag: every class appears once per round, in random order.
			for i: int in range(_ids.size() - 1, 0, -1):
				var j: int = _rng.randi_range(0, i)
				var t: String = _ids[i]
				_ids[i] = _ids[j]
				_ids[j] = t
		src = _defs[_ids.pop_back()]
	var d: VehicleDefinition = src.duplicate(true) as VehicleDefinition
	d.ensure_complete()
	d.generation.variation_intensity = variation
	d.generation.lod = lod
	d.generation.interior = interiors
	d.generation.use_cache = false
	return d


## Class filter changed: start a new shuffled bag.
func reset_class_bag() -> void:
	_ids.clear()


# ------------------------------------------------------------ main thread

func _process(delta: float) -> void:
	if not _draining.is_empty():
		_drain()
	elif _quit_when_drained:
		get_tree().quit()
	if not running:
		return
	_clock += delta
	_mutex.lock()
	var fresh: Array[Node3D] = _done.duplicate()
	_done.clear()
	_mutex.unlock()
	for n: Node3D in fresh:
		_ready_pool.append(n)
		if variants_per_build > 0:
			_templates.append({"node": n.duplicate(), "left": variants_per_build})
			while _templates.size() > MAX_TEMPLATES:
				(_templates.pop_front()["node"] as Node3D).free()
		generated += 1
	_queue_jobs()
	# Move, retire, spawn.
	var half: float = road_length * 0.5
	for i: int in range(_cars.size() - 1, -1, -1):
		var c: Node3D = _cars[i]
		var lane: Dictionary = _lanes[int(c.get_meta("lane"))]
		var v: float = float(lane["speed"])
		c.position.z += float(lane["dir"]) * v * delta
		_spin_wheels(c, v * delta)
		if absf(c.position.z) > half + 6.0:
			_cars.remove_at(i)
			_retire(c)
	var unlimited: bool = spawn_per_min >= RATE_UNLIMITED
	_tokens = minf(_tokens + spawn_per_min / 60.0 * delta, maxf(1.0, float(_lanes.size())))
	# Start at a different lane each frame so no lane is starved when builders
	# or the rate limit only allow a few spawns per frame.
	_lane_cursor = (_lane_cursor + 1) % maxi(1, _lanes.size())
	for n_l: int in range(_lanes.size()):
		var li: int = (_lane_cursor + n_l) % _lanes.size()
		if not unlimited and _tokens < 1.0:
			break
		if _try_spawn(li) and not unlimited:
			_tokens -= 1.0
	_stat_t -= delta
	if _stat_t <= 0.0:
		_stat_t = 0.5
		while not _rate_hist.is_empty() and _clock - _rate_hist[0] > 60.0:
			_rate_hist.pop_front()
		var window: float = minf(_clock, 60.0)
		stats_changed.emit("Generated %d · on road %d · %d/min · waiting %d · building %d%s" % [
			generated, _cars.size(), int(round(float(_rate_hist.size()) * 60.0 / maxf(window, 1.0))),
			_ready_pool.size(), _in_flight, ((" · variants %d" % variant_spawns) if variant_spawns > 0 else "") + ((" · recycled %d" % recycled_spawns) if recycled_spawns > 0 else "")])


func _try_spawn(li: int) -> bool:
	var lane: Dictionary = _lanes[li]
	var dir: float = lane["dir"]
	var start_z: float = -dir * road_length * 0.5
	var last_v: Variant = lane["last"]
	var last: Node3D = last_v as Node3D if is_instance_valid(last_v) else null
	var need_len: float = 5.0
	var pick: Node3D = null
	var from_variant: bool = false
	var from_recycle: bool = false
	if not _ready_pool.is_empty():
		pick = _ready_pool[0]
	elif variants_per_build > 0 and not _templates.is_empty():
		from_variant = true
	elif recycle and not _recycle_pool.is_empty():
		pick = _recycle_pool[0]
		from_recycle = true
	if pick == null and not from_variant:
		return false
	if from_variant:
		# Gap check uses the template length (variants differ by a few percent).
		var t: Dictionary = _templates[_tpl_cursor % _templates.size()]
		need_len = float((t["node"] as Node3D).get_meta("length", 5.0)) * 1.06
	else:
		need_len = float(pick.get_meta("length", 5.0))
	if last != null and last.is_inside_tree() and last.visible:
		var travelled: float = (last.position.z - start_z) * dir
		if travelled < float(last.get_meta("length", 5.0)) * 0.5 + gap_m + need_len * 0.5:
			return false
	if from_variant:
		pick = _make_variant()
		variant_spawns += 1
		_rate_hist.append(_clock)
	elif from_recycle:
		_recycle_pool.pop_front()
		recycled_spawns += 1
	else:
		_ready_pool.pop_front()
		_rate_hist.append(_clock)
	pick.set_meta("lane", li)
	pick.position = Vector3(float(lane["x"]), 0.0, start_z)
	pick.rotation = Vector3(0.0, 0.0 if dir < 0.0 else PI, 0.0) # vehicles face -Z
	if pick.get_parent() == null:
		add_child(pick)
	pick.visible = true
	if bool(pick.get_meta("shadows", true)) != shadows:
		pick.set_meta("shadows", shadows)
		for gi: Node in pick.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cars.append(pick)
	lane["last"] = pick
	return true


## A variant of the next template: shares its meshes and materials, with a new
## paint colour (per-instance shader parameter), proportions within a few
## percent (body scaled, wheels moved to match, so wheels stay round) and ride
## height. Scaled by the Variation setting.
func _make_variant() -> Node3D:
	_tpl_cursor = _tpl_cursor % _templates.size()
	var t: Dictionary = _templates[_tpl_cursor]
	var v: Node3D = (t["node"] as Node3D).duplicate()
	t["left"] = int(t["left"]) - 1
	if int(t["left"]) <= 0:
		(t["node"] as Node3D).free()
		_templates.remove_at(_tpl_cursor)
	else:
		_tpl_cursor += 1
	var amt: float = clampf(variation, 0.0, 2.0)
	var sx: float = 1.0 + _rng.randf_range(-0.035, 0.035) * amt
	var sy: float = 1.0 + _rng.randf_range(-0.035, 0.045) * amt
	var sz: float = 1.0 + _rng.randf_range(-0.05, 0.05) * amt
	var lift: float = _rng.randf_range(-0.015, 0.03) * amt
	var paint: Color = PAINTS[_rng.randi_range(0, PAINTS.size() - 1)]
	var j: float = 0.06 * amt
	paint = Color(clampf(paint.r + _rng.randf_range(-j, j), 0.0, 1.0), clampf(paint.g + _rng.randf_range(-j, j), 0.0, 1.0), clampf(paint.b + _rng.randf_range(-j, j), 0.0, 1.0), 1.0)
	for ch: Node in v.get_children():
		var n3: Node3D = ch as Node3D
		if n3 == null:
			continue
		if n3.name == &"Wheels":
			for w: Node in n3.get_children():
				var w3: Node3D = w as Node3D
				w3.position = Vector3(w3.position.x * sx, w3.position.y, w3.position.z * sz)
			continue
		n3.scale = n3.scale * Vector3(sx, sy, sz)
		n3.position = Vector3(n3.position.x * sx, n3.position.y * sy + lift, n3.position.z * sz)
	if amt > 0.0:
		for gi: Node in v.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).set_instance_shader_parameter(&"paint_override", paint)
	v.set_meta("length", float(v.get_meta("length", 5.0)) * sz)
	v.set_meta("variant", true)
	return v


func _retire(c: Node3D) -> void:
	# Keep enough departed vehicles to refill every lane when builders fall
	# behind (wide roads need far more vehicles than can be built in real time).
	if recycle and _recycle_pool.size() < maxi(200, _lanes.size() * 40):
		c.visible = false
		_recycle_pool.append(c)
	else:
		c.queue_free()


func _spin_wheels(c: Node3D, dist: float) -> void:
	var wheels: Node = c.get_node_or_null("Wheels")
	if wheels == null:
		return
	for w: Node in wheels.get_children():
		var mi: Node3D = w as Node3D
		var r: float = maxf(0.25, mi.get_meta("r", 0.33))
		mi.rotate_object_local(Vector3.RIGHT, -dist / r * signf(mi.position.x))


func _build_road() -> void:
	if _road != null:
		_road.queue_free()
	_road = Node3D.new()
	_road.name = "Road"
	add_child(_road)
	_lanes.clear()
	var dirs: Array[float] = [-1.0]
	if two_way:
		dirs.append(1.0)
	var total: int = lanes_per_dir * dirs.size()
	var width: float = total * LANE_W
	# Lanes left to right; with two-way traffic the right half drives toward
	# -Z (away from the default camera) and the left half toward +Z.
	for k: int in range(total):
		var x: float = -width * 0.5 + LANE_W * (k + 0.5)
		var dir: float = 1.0 if (two_way and k < lanes_per_dir) else -1.0
		# Inner (fast) lanes a little quicker than outer ones.
		var from_centre: int = (lanes_per_dir - 1 - k) if dir > 0.0 else (k - (total - lanes_per_dir))
		var spd: float = speed_kmh / 3.6 * (1.0 + 0.1 * float(lanes_per_dir - 1 - from_centre) / maxf(1.0, lanes_per_dir - 1))
		_lanes.append({"x": x, "dir": dir, "speed": spd, "last": null})
	var asphalt: StandardMaterial3D = StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.16, 0.16, 0.17)
	asphalt.roughness = 0.95
	_box(Vector3(width + 1.0, 0.02, road_length + 20.0), Vector3(0, 0.005, 0), asphalt)
	var verge: StandardMaterial3D = StandardMaterial3D.new()
	verge.albedo_color = Color(0.3, 0.36, 0.26)
	verge.roughness = 1.0
	for side: float in [-1.0, 1.0]:
		_box(Vector3(150.0, 0.015, road_length + 20.0), Vector3(side * (width * 0.5 + 0.5 + 75.0), 0.004, 0), verge)
	var white: StandardMaterial3D = StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.92, 0.9)
	var yellow: StandardMaterial3D = StandardMaterial3D.new()
	yellow.albedo_color = Color(0.95, 0.75, 0.15)
	# Edge lines.
	for side2: float in [-1.0, 1.0]:
		_box(Vector3(0.15, 0.03, road_length + 20.0), Vector3(side2 * (width * 0.5 - 0.2), 0.01, 0), white)
	# Lane dividers (dashed) and the centre line (double yellow).
	var dash: BoxMesh = BoxMesh.new()
	dash.size = Vector3(0.13, 0.03, 3.0)
	dash.material = white
	var xs: Array[float] = []
	for k2: int in range(1, total):
		var xd: float = -width * 0.5 + LANE_W * k2
		if two_way and k2 == lanes_per_dir:
			for o: float in [-0.12, 0.12]:
				_box(Vector3(0.1, 0.03, road_length + 20.0), Vector3(xd + o, 0.01, 0), yellow)
		else:
			xs.append(xd)
	if not xs.is_empty():
		var per: int = int(road_length / 12.0)
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = dash
		mm.instance_count = per * xs.size()
		var n: int = 0
		for xd2: float in xs:
			for i: int in range(per):
				mm.set_instance_transform(n, Transform3D(Basis.IDENTITY, Vector3(xd2, 0.01, -road_length * 0.5 + 12.0 * i + 6.0)))
				n += 1
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.multimesh = mm
		_road.add_child(mmi)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var b: BoxMesh = BoxMesh.new()
	b.size = size
	b.material = mat
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = b
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_road.add_child(mi)


func road_width() -> float:
	return lanes_per_dir * (2 if two_way else 1) * LANE_W
