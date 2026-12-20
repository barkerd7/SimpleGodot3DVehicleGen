class_name VGRng
extends RefCounted
## Deterministic, stream-separated randomness.
##
## Every subsystem asks for its own named stream ("body", "wheels",
## "paint", ...). A stream's seed is a stable hash of the base seed, the
## generator version and the stream name, so adding draws to one subsystem
## never shifts the numbers another subsystem receives (spec 10.1).

## Geometry version: bump when generated geometry changes (cache keys, metadata).
const GENERATOR_VERSION: int = 9
## Random stream salt. Frozen so a seed keeps drawing the same numbers across
## geometry versions (the overhaul must compare the same vehicles).
const STREAM_VERSION: int = 2

var base_seed: int = 0
var _streams: Dictionary = {}


## salt: distinguishes archetypes, so seed N of a pickup and seed N of a
## sedan are unrelated vehicles (not the same paint and wheels).
var salt: String = ""


func _init(seed_value: int = 0, salt_text: String = "") -> void:
	base_seed = seed_value
	salt = salt_text


static func stable_hash(parts: Array) -> int:
	# FNV-1a 64-bit over the string form of the parts: stable across runs and
	# platforms, unlike hash() on Variants which is not guaranteed stable.
	var h: int = -3750763034362895579 # 0xcbf29ce484222325 as signed 64-bit
	for p: Variant in parts:
		var bytes: PackedByteArray = str(p).to_utf8_buffer()
		for b: int in bytes:
			h = h ^ b
			h = h * 1099511628211
		h = h ^ 0x1f
		h = h * 1099511628211
	# SplitMix64 finalizer: full avalanche so consecutive seeds decorrelate.
	h = (h ^ ((h >> 30) & 0x3FFFFFFFF)) * -4658895280553007687
	h = (h ^ ((h >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685
	h = h ^ ((h >> 31) & 0x1FFFFFFFF)
	return h


func stream(stream_name: String) -> RandomNumberGenerator:
	if _streams.has(stream_name):
		return _streams[stream_name]
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = stable_hash([STREAM_VERSION, base_seed, salt, stream_name])
	r.state = r.seed
	_streams[stream_name] = r
	return r


## Fresh generator for a stream, independent of how much the shared stream
## has already been consumed. Use for "one value per key" lookups.
func keyed(stream_name: String, key: String) -> RandomNumberGenerator:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = stable_hash([STREAM_VERSION, base_seed, salt, stream_name, key])
	r.state = r.seed
	return r
