shader_type spatial;
// Lamp lens: clear/tinted outer lens over a faceted inner reflector look.
// Uses a cheap parallax-free trick: the "inner" color is mixed by a facet
// pattern and view angle, which reads as depth behind the lens at PS2-era cost.

render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 lens_color : source_color = vec4(0.9, 0.9, 0.95, 1.0);
uniform vec4 inner_color : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform float emission_strength = 0.0;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;

varying vec3 obj_pos;

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	vec3 p = obj_pos;
	// Moulded lens optics: fine upright ribs, gone before they can shimmer.
	float u = (p.x + p.z) * 520.0;
	float facets = mix(0.5 + 0.5 * sin(u), 0.55, smoothstep(0.6, 2.0, fwidth(u)));
	float view = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 inner = inner_color.rgb * (0.75 + 0.3 * facets);
	vec3 col = mix(inner, lens_color.rgb, 0.35 + 0.4 * (1.0 - view));
	col = mix(col, vec3(0.3, 0.27, 0.22), dirt * 0.5);
	ALBEDO = col;
	ROUGHNESS = mix(0.06, 0.5, dirt);
	METALLIC = 0.2;
	SPECULAR = 0.8;
	EMISSION = lens_color.rgb * emission_strength;
}
