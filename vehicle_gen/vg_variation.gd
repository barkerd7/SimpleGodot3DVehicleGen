class_name VGVariation
extends RefCounted
## Applies a definition's variation rules deterministically.
##
## Each rule draws from rng.keyed(rule.stream, rule.target), so a rule's
## outcome depends only on (seed, stream, target): adding, removing or
## reordering other rules never changes it (spec 10.1).


static func resolve(src: VehicleDefinition, rng: VGRng) -> VehicleDefinition:
	src.ensure_complete()
	var d: VehicleDefinition = src.duplicate(true) as VehicleDefinition
	d.ensure_complete()
	# Stage 2-3: the design language shapes the archetype before the jitter.
	VGDesignResolver.apply_shape(d)
	VGDesignTheme.apply_shape(d, rng)
	var intensity: float = d.generation.variation_intensity
	if intensity > 0.0:
		for rule: VGVariationRule in d.variation_rules:
			if rule == null or rule.target == "":
				continue
			apply_rule(d, rule, rng, intensity)
	# Stage 4: component choices that must agree with the design family.
	VGDesignResolver.apply_components(d, rng)
	VGDesignTheme.apply_components(d, rng)
	# The resolved values now carry the language; clear it so a resolved
	# definition (exports, configs) is never styled twice.
	d.design = null
	d.generation.design_themes = false
	return d


static func apply_rule(d: VehicleDefinition, rule: VGVariationRule, rng: VGRng, intensity: float) -> void:
	var parts: PackedStringArray = rule.target.split(":")
	if parts.size() != 2:
		push_warning("VGVariation: bad target '%s' (expected 'sub:property')" % rule.target)
		return
	var holder: Resource = d.get(parts[0]) as Resource
	if holder == null:
		push_warning("VGVariation: unknown sub-resource '%s'" % parts[0])
		return
	var prop: String = parts[1]
	if not (prop in holder):
		push_warning("VGVariation: unknown property '%s'" % rule.target)
		return
	var r: RandomNumberGenerator = rng.keyed(rule.stream, rule.target)
	var cur: Variant = holder.get(prop)
	match rule.mode:
		VGVariationRule.Mode.RANGE_ADD:
			var delta: float = r.randf_range(rule.min_value, rule.max_value) * intensity
			if cur is int:
				holder.set(prop, int(round(float(cur) + delta)))
			else:
				holder.set(prop, float(cur) + delta)
		VGVariationRule.Mode.RANGE_SCALE:
			var f: float = 1.0 + r.randf_range(rule.min_value, rule.max_value) * intensity
			holder.set(prop, float(cur) * f)
		VGVariationRule.Mode.CHOICE:
			if rule.choices.is_empty():
				return
			holder.set(prop, rule.choices[_weighted_index(r, rule.choices.size(), rule.weights)])
		VGVariationRule.Mode.COLOR_JITTER:
			if cur is Color:
				var c: Color = cur
				var h: float = fposmod(c.h + r.randf_range(-rule.max_value, rule.max_value) * intensity * 0.1, 1.0)
				var s: float = clampf(c.s + r.randf_range(-rule.max_value, rule.max_value) * intensity * 0.2, 0.0, 1.0)
				var v: float = clampf(c.v + r.randf_range(-rule.max_value, rule.max_value) * intensity * 0.2, 0.0, 1.0)
				holder.set(prop, Color.from_hsv(h, s, v, c.a))


static func _weighted_index(r: RandomNumberGenerator, n: int, weights: PackedFloat32Array) -> int:
	if weights.size() != n:
		return r.randi_range(0, n - 1)
	var total: float = 0.0
	for w: float in weights:
		total += maxf(w, 0.0)
	var x: float = r.randf() * total
	for k: int in range(n):
		x -= maxf(weights[k], 0.0)
		if x <= 0.0:
			return k
	return n - 1
