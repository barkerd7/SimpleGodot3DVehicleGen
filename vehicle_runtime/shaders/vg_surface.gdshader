shader_type spatial;
// Shared opaque surface shader for every non-glass vehicle material.
// Late-PS2 look: per-pixel lighting with restrained specular, no expensive
// screen-space tricks. Surface detail and condition are procedural (object
// space), so no texture memory is needed and every vehicle stays consistent.
//
// surface_kind: 0 paint, 1 plastic, 2 metal, 3 rubber, 4 fabric, 5 leather,
//               6 carpet, 7 chrome, 8 tire
// pattern:      0 none, 1 license plate, 2 lamp reflector, 3 cloth weave,
//               4 cloth insert ribs, 5 plastic grain, 6 headliner, 7 carpet,
//               8 gauge face, 9 belt webbing
// COLOR.r (vertex color) = dirt exposure mask written by generators.

render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.5;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
uniform int surface_kind = 1;
uniform int pattern = 0;
uniform float clearcoat : hint_range(0.0, 1.0) = 0.0;
uniform float flake : hint_range(0.0, 1.0) = 0.0;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
uniform float wear : hint_range(0.0, 1.0) = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform float rust : hint_range(0.0, 1.0) = 0.0;
// Per-instance paint colour (set with set_instance_shader_parameter, no new
// material): traffic variants reuse one built vehicle's meshes and materials
// in another colour. Alpha 0 = use the material's own paint.
instance uniform vec4 paint_override : source_color = vec4(0.0, 0.0, 0.0, 0.0);

// Tires: outer radius and tread (0 touring, 1 directional, 2 off-road, 3 rib).
uniform float tire_r = 0.0;
uniform int tread_kind = 0;

varying vec3 obj_pos;
varying vec3 obj_nrm;

// 5 x 7 dot letters, 0-9 then A-Z without I, O and Q: rows 1-4 and rows 5-7.
const int GLYPH_TOP[33] = int[33](476789, 143492, 476194, 1017986, 72018, 1033153, 205342, 1016900, 476718, 476719, 476735, 1001022, 476688, 936497, 1032734, 1032734, 476695, 575039, 231490, 576152, 541200, 585397, 575285, 1001022, 1001022, 508430, 1020036, 575025, 575025, 575029, 574788, 575018, 1016900);
const int GLYPH_LOW[33] = int[33](26158, 4238, 4383, 1582, 31810, 1582, 17966, 8456, 17966, 1100, 17969, 17982, 16942, 18012, 16927, 16912, 17967, 17969, 2636, 21073, 16927, 17969, 20017, 16912, 21073, 1086, 4228, 17966, 17732, 22186, 10801, 4228, 8735);

// Plate number "AB 1234". The digits ride in the whole part of UV.x and the
// letters in that of UV.y (VGExteriorGenerator.plate_face), so every vehicle has
// its own number while sharing one material.
float plate_ink(vec2 uv2) {
	int digits = int(floor(uv2.x));
	int letters = int(floor(uv2.y));
	vec2 uv = fract(uv2);
	if (uv.x < 0.025 || uv.x > 0.975 || uv.y < 0.05 || uv.y > 0.95) {
		return 1.0;
	}
	float cell = (uv.x - 0.06) / 0.88 * 7.0;
	int slot = int(floor(cell));
	vec2 dot_pos = vec2((fract(cell) - 0.11) / 0.78 * 5.0, (uv.y - 0.2) / 0.6 * 7.0);
	if (cell < 0.0 || slot > 6 || slot == 2 || dot_pos.x < 0.0 || dot_pos.x >= 5.0 || dot_pos.y < 0.0 || dot_pos.y >= 7.0) {
		return 0.0;
	}
	int g = 0;
	if (slot == 0) { g = 10 + (letters / 23) % 23; }
	else if (slot == 1) { g = 10 + letters % 23; }
	else if (slot == 3) { g = (digits / 1000) % 10; }
	else if (slot == 4) { g = (digits / 100) % 10; }
	else if (slot == 5) { g = (digits / 10) % 10; }
	else { g = digits % 10; }
	int row = int(dot_pos.y);
	int bit = 4 - int(dot_pos.x);
	int bits = row < 4 ? GLYPH_TOP[g] >> ((3 - row) * 5) : GLYPH_LOW[g] >> ((6 - row) * 5);
	return float((bits >> bit) & 1);
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1, 0, 0));
	float n010 = hash13(i + vec3(0, 1, 0));
	float n110 = hash13(i + vec3(1, 1, 0));
	float n001 = hash13(i + vec3(0, 0, 1));
	float n101 = hash13(i + vec3(1, 0, 1));
	float n011 = hash13(i + vec3(0, 1, 1));
	float n111 = hash13(i + vec3(1, 1, 1));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
			   mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;
}

void fragment() {
	vec3 col = albedo.rgb;
	if (surface_kind == 0 && paint_override.a > 0.0) {
		col = paint_override.rgb;
	}
	float rough = roughness;
	float metal = metallic;
	float spec = specular_amount;
	vec3 p = obj_pos;
	vec3 an = abs(obj_nrm);

	// --- Material micro-variation (subtle, keeps large flat areas alive)
	float macro = fbm(p * 3.0);
	if (surface_kind == 0) {
		// Paint: very slight orange-peel tone variation + metallic flake.
		col *= 0.97 + 0.06 * macro;
		if (flake > 0.0) {
			// Flake cells fade out once they shrink below a pixel, so distant
			// paint reads as smooth metallic instead of aliased white noise.
			vec3 fp = p * 900.0;
			float px = length(fwidth(fp));
			float vis = 1.0 - smoothstep(0.35, 0.9, px);
			float fl = hash13(floor(fp));
			rough = mix(rough, rough - 0.08 * step(0.86, fl), flake * vis);
		}
	} else if (surface_kind == 4 || surface_kind == 6) {
		col *= 0.9 + 0.2 * fbm(p * 40.0);
	} else if (surface_kind == 3 || surface_kind == 8) {
		col *= 0.92 + 0.16 * fbm(p * 25.0);
	} else if (surface_kind == 5) {
		float grain = fbm(p * 90.0);
		col *= 0.92 + 0.12 * grain;
		rough = clamp(rough + (grain - 0.5) * 0.15, 0.0, 1.0);
	}

	if (surface_kind == 8 && tire_r > 0.0) {
		// Wheel space: the axle is x.
		float r = length(p.yz);
		float arc = atan(p.z, p.y) * tire_r;
		float pitch = tread_kind == 2 ? 0.052 : 0.030;
		float slant = tread_kind == 1 ? abs(p.x) * 0.9 : p.x * (tread_kind == 2 ? 0.35 : 0.2);
		float shift = tread_kind == 2 && p.x > 0.0 ? 0.5 : 0.0;
		float n = floor(TAU * tire_r / pitch);
		float cell = abs(fract((arc + slant) / (TAU * tire_r) * n + shift) - 0.5) * pitch;
		float aa = max(length(fwidth(p)), 0.0004);
		float width = tread_kind == 2 ? 0.0065 : 0.0028;
		float cut = (1.0 - smoothstep(width - aa, width + aa, cell)) * smoothstep(0.034, 0.028, tire_r - r);
		cut *= tread_kind == 3 ? 0.0 : min(1.0, 0.004 / aa);
		col *= 1.0 - 0.75 * cut;
		// Sidewall: two moulded rings and a band of raised lettering.
		float depth = tire_r - r;
		float ring = smoothstep(0.0016, 0.0006, abs(depth - 0.036)) + smoothstep(0.0016, 0.0006, abs(depth - 0.078));
		col *= 1.0 + 0.5 * clamp(ring, 0.0, 1.0) * min(1.0, 0.003 / aa);
	}

	// --- Patterns
	if (pattern == 3 || pattern == 9) {
		// Cloth weave / webbing: fine crossed threads.
		float w = sin(UV.x * 900.0) * sin(UV.y * 900.0);
		col *= 0.9 + 0.1 * w;
	} else if (pattern == 10) {
		// Perforated leather insert.
		vec2 q = fract(UV * vec2(110.0, 110.0)) - 0.5;
		float hole = 1.0 - smoothstep(0.12, 0.2, length(q));
		float aa = length(fwidth(UV * 110.0));
		col *= 1.0 - 0.35 * hole * (1.0 - smoothstep(0.4, 1.0, aa));
	} else if (pattern == 11) {
		// Velour: soft pile with wide flutes.
		float rib = smoothstep(0.0, 1.0, abs(sin(UV.y * 45.0)));
		col *= 0.8 + 0.2 * rib + 0.06 * vnoise(p * 300.0);
	} else if (pattern == 4) {
		// Seat insert ribs along the seat (UV.y follows the cushion).
		float rib = smoothstep(0.2, 0.8, abs(sin(UV.y * 70.0)));
		col *= 0.82 + 0.18 * rib;
	} else if (pattern == 5) {
		col *= 0.95 + 0.08 * vnoise(p * 160.0);
	} else if (pattern == 6) {
		col *= 0.95 + 0.06 * vnoise(p * 120.0);
	} else if (pattern == 7) {
		col *= 0.75 + 0.35 * vnoise(p * 260.0);
	} else if (pattern == 1) {
		// License plate: border band and the number (see plate_ink).
		col = mix(col, vec3(0.08, 0.1, 0.25), plate_ink(UV));
	} else if (pattern == 2) {
		// Faceted lamp reflector.
		float f = abs(sin(p.x * 160.0)) * abs(sin(p.y * 160.0));
		col *= 0.75 + 0.35 * f;
	} else if (pattern == 8) {
		// Gauge faces: concentric tick ring and numerals hint.
		vec2 c = UV - vec2(0.5);
		float r = length(c);
		float a = atan(c.y, c.x);
		float ticks = step(0.36, r) * step(r, 0.45) * step(0.6, abs(sin(a * 20.0)));
		float ring = step(0.455, r) * step(r, 0.47);
		col = mix(col, vec3(0.85, 0.85, 0.8), clamp(ticks + ring, 0.0, 1.0));
	}

	// --- Condition
	float exposure = COLOR.r;
	float n1 = fbm(p * 4.0 + vec3(3.0));
	float n2 = fbm(p * 11.0 + vec3(7.0));
	// Fade (UV / sun): top-facing surfaces fade first.
	float sun = clamp(obj_nrm.y * 0.7 + 0.3, 0.0, 1.0);
	float fd = fade * sun * (0.6 + 0.4 * n1);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(lum) * 1.25 + 0.04, fd * 0.6);
	rough = mix(rough, 0.85, fd * 0.8);
	// Wear: scuffs and fine scratches, mostly on low and edge areas.
	if (wear > 0.0) {
		// Short scratches: each 6 cm cell may hold one straight scratch with a
		// random direction and length (no long continuous contour lines).
		vec3 cp = p * 16.0;
		vec3 ci = floor(cp);
		vec3 fc = fract(cp) - 0.5;
		vec3 sd = normalize(vec3(hash13(ci), hash13(ci + 11.7), hash13(ci + 23.1)) - 0.5);
		float along = dot(fc, sd);
		float dist = length(fc - sd * along);
		float present = step(1.0 - wear * 0.55, hash13(ci + 5.3));
		float scratch = present * (1.0 - smoothstep(0.006, 0.018, dist)) * step(abs(along), 0.2 + 0.28 * hash13(ci + 2.9));
		float scuff = smoothstep(0.62, 0.75, n2) * wear;
		col = mix(col, col * 1.35 + 0.05, scratch * wear * 0.6);
		col = mix(col, col * 0.75, scuff * 0.5);
		rough = mix(rough, 0.8, scuff);
	}
	// Rust (paint and metal only): blotches concentrated low on the body.
	if (rust > 0.0 && (surface_kind == 0 || surface_kind == 2 || surface_kind == 7 || surface_kind == 1)) {
		// Concentrated low (rockers, arches, door bottoms) and where grime sits;
		// upper panels only get scattered spots at high rust levels.
		float low = 1.0 - smoothstep(0.25, 0.95, p.y);
		float rmask = smoothstep(0.62, 0.86, n1 * 0.75 + n2 * 0.2 + exposure * 0.3 + low * 0.45 * rust + (rust - 0.5) * 0.22);
		rmask *= rust;
		vec3 rust_col = mix(vec3(0.32, 0.12, 0.04), vec3(0.18, 0.07, 0.03), n2);
		col = mix(col, rust_col, rmask);
		rough = mix(rough, 0.95, rmask);
		metal = mix(metal, 0.0, rmask);
	}
	// Dirt: exposure-weighted grime, streaking down sides.
	if (dirt > 0.0) {
		float streak = fbm(vec3(p.x * 8.0, p.y * 1.5, p.z * 8.0));
		float dmask = clamp(exposure * 1.2 + (streak - 0.5) * 0.8 + (dirt - 0.5) * 0.9, 0.0, 1.0);
		dmask = smoothstep(0.25, 0.9, dmask) * dirt;
		// Dust also settles on top-facing surfaces.
		dmask = max(dmask, dirt * 0.45 * smoothstep(0.6, 1.0, obj_nrm.y) * n1);
		vec3 dirt_col = mix(vec3(0.24, 0.2, 0.15), vec3(0.12, 0.1, 0.08), n2);
		col = mix(col, dirt_col, dmask * 0.85);
		rough = mix(rough, 0.95, dmask);
		metal = mix(metal, 0.0, dmask);
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	if (clearcoat > 0.0) {
		CLEARCOAT = clearcoat * (1.0 - dirt * 0.8) * (1.0 - fade * 0.9);
		CLEARCOAT_ROUGHNESS = 0.12 + fade * 0.5;
	}
}
