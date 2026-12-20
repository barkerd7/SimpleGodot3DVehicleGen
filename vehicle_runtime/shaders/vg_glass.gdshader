shader_type spatial;
// Automotive glass: tinted, slightly reflective, double sided, with a black
// ceramic "frit" fade near frame edges driven by distance-to-edge in UV-less
// form (vertex color alpha not required). Dirt film for worn conditions.

render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 tint : source_color = vec4(0.25, 0.32, 0.3, 0.55);
// Share of the tint that scatters light. Clear glass barely does; red lenses do.
uniform float pigment : hint_range(0.0, 1.0) = 0.22;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
// Impact crack (worn conditions): radial and ring fractures around a point
// in object space. crack_radius 0 disables it.
uniform vec3 crack_center = vec3(0.0);
uniform float crack_radius = 0.0;

varying vec3 obj_pos;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x), mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
			   mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x), mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	float n = vnoise(obj_pos * 6.0) * 0.6 + vnoise(obj_pos * 23.0) * 0.4;
	float film = dirt * smoothstep(0.3, 0.8, n + dirt * 0.3);
	vec3 col = mix(tint.rgb * pigment, vec3(0.42, 0.38, 0.32), film);
	// Fresnel: glass reflects more at grazing angles.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float crack = 0.0;
	if (crack_radius > 0.0) {
		vec3 v = obj_pos - crack_center;
		float d = length(v);
		float ang = atan(v.y, v.x);
		float wob = vnoise(obj_pos * 40.0) * 0.35;
		// Radial fractures: 11 jagged spokes that thin out with distance.
		float spokes = fract(ang * 11.0 / 6.2831 + wob * 0.6 + vnoise(vec3(d * 9.0, ang, 0.0)) * 0.25);
		float w = 0.04 + 0.05 * clamp(1.0 - d / crack_radius, 0.0, 1.0);
		float radial = smoothstep(1.0 - w, 1.0 - w * 0.3, abs(spokes - 0.5) * 2.0);
		radial *= step(0.012, d) * (1.0 - smoothstep(crack_radius * 0.5, crack_radius, d + wob * 0.15));
		// Concentric rings near the impact.
		float ring = smoothstep(0.465, 0.49, abs(fract(d * 18.0 + wob) - 0.5));
		ring *= 1.0 - smoothstep(0.05, crack_radius * 0.45, d);
		// Crushed star at the impact point.
		float star = 1.0 - smoothstep(0.015, 0.04, d + wob * 0.03);
		crack = clamp(max(max(radial, ring), star), 0.0, 1.0);
	}
	col = mix(col, vec3(0.85, 0.87, 0.88), crack * 0.85);
	ALBEDO = col;
	ROUGHNESS = mix(mix(0.02, 0.6, film), 0.3, crack);
	METALLIC = 0.0;
	SPECULAR = 0.7;
	ALPHA = clamp(tint.a + film * 0.35 + fres * 0.45 + crack * 0.6, 0.0, 0.97);
}
