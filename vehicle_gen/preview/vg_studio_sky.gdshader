shader_type sky;
// Photo studio: a long soft light overhead, a strip light along each side, a
// bright horizon wall and a dark floor. Gives paint and chrome clear shapes to
// reflect, so a wavy panel shows up and a clean one reads as clean.

uniform vec3 top_color : source_color = vec3(0.20, 0.22, 0.26);
uniform vec3 wall_color : source_color = vec3(0.60, 0.62, 0.65);
uniform vec3 floor_color : source_color = vec3(0.33, 0.33, 0.335);
uniform float light_power = 2.4;

float soft_box(vec2 p, vec2 half_size, float edge) {
	vec2 d = smoothstep(half_size + edge, half_size - edge, abs(p));
	return d.x * d.y;
}

void sky() {
	vec3 d = EYEDIR;
	vec3 c;
	if (d.y > 0.0) {
		c = mix(wall_color, top_color, smoothstep(0.0, 0.55, d.y));
		// Overhead box, long axis along the car.
		vec2 p = d.xz / max(d.y, 0.02);
		c += vec3(1.0, 0.99, 0.97) * light_power * soft_box(p, vec2(0.75, 2.2), 0.16);
		// Strip lights, left and right.
		vec2 q = vec2(d.z, d.y) / max(abs(d.x), 0.02);
		c += vec3(0.93, 0.96, 1.0) * light_power * 0.42 * soft_box(q - vec2(0.0, 0.62), vec2(1.7, 0.10), 0.06);
	} else {
		c = mix(wall_color * 0.8, floor_color * 0.55, smoothstep(0.0, 0.12, -d.y));
	}
	COLOR = c;
}
