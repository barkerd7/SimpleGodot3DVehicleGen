class_name VGCache
extends RefCounted
## Disk cache of generated vehicles (spec 14.2).
##
## Key = hash(generator version, seed, fingerprint of the RESOLVED
## definition). The resolved fingerprint covers archetype, dimensions, body,
## components, materials/appearance, generation settings (incl. LOD) and the
## outcome of every variation rule, so any input change yields a new key and
## stale entries are never reused. Entries are PackedScenes under
## res://generated/cache/ (git-ignored, safe to delete).

const DIR: String = "res://generated/cache/"


static func key_for(def: VehicleDefinition, seed_value: int) -> String:
	def.ensure_complete()
	var resolved: VehicleDefinition = VGVariation.resolve(def, VGRng.new(seed_value, String(def.archetype_id)))
	return "%s_%016x" % [String(def.archetype_id), VGRng.stable_hash([VGRng.GENERATOR_VERSION, seed_value, resolved.fingerprint()]) & 0x7fffffffffffffff]


static func path_for(key: String) -> String:
	return DIR + key + ".scn"


static func has(key: String) -> bool:
	return FileAccess.file_exists(path_for(key))


static func build_cached(def: VehicleDefinition, seed_value: int) -> Node3D:
	var key: String = key_for(def, seed_value)
	var path: String = path_for(key)
	if def.generation.use_cache and FileAccess.file_exists(path):
		var ps: PackedScene = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if ps != null:
			var n: Node3D = ps.instantiate() as Node3D
			if n != null:
				n.set_meta("from_cache", true)
				n.set_meta("cache_key", key)
				return n
	var node: Node3D = VehicleBuilder.build(def, seed_value)
	node.set_meta("cache_key", key)
	if def.generation.use_cache:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
		var packed: PackedScene = PackedScene.new()
		var err: int = packed.pack(node)
		if err == OK:
			err = ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_warning("VGCache: could not write %s (%d)" % [path, err])
	return node


static func clear_disk() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(DIR)
	var d: DirAccess = DirAccess.open(abs_dir)
	if d == null:
		return
	for f: String in d.get_files():
		d.remove(f)


static func stats() -> Dictionary:
	var abs_dir: String = ProjectSettings.globalize_path(DIR)
	var d: DirAccess = DirAccess.open(abs_dir)
	if d == null:
		return {"entries": 0, "bytes": 0}
	var total: int = 0
	var count: int = 0
	for f: String in d.get_files():
		var fa: FileAccess = FileAccess.open(abs_dir.path_join(f), FileAccess.READ)
		if fa != null:
			total += fa.get_length()
			count += 1
	return {"entries": count, "bytes": total}
