shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Per-building ShaderMaterial: facade color + physical size (meters) + roof tint.
uniform vec4 wall_color : source_color = vec4(0.62, 0.60, 0.58, 1.0);
uniform vec4 roof_color : source_color = vec4(0.16, 0.17, 0.2, 1.0);
uniform vec2 facade_size = vec2(14.0, 20.0);
uniform float lit_ratio = 0.34;

varying vec3 world_normal;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(world_normal);
	// Top face: flat tar roof with subtle gravel noise.
	if (n.y > 0.55) {
		float grain = hash21(floor(FRAGCOORD.xy * 0.5));
		ALBEDO = roof_color.rgb * (0.86 + grain * 0.22);
		ROUGHNESS = 0.94;
		SPECULAR = 0.15;
	} else {
		// Each box face spans UV 0..1; convert to real-world cells.
		vec2 cells = max(facade_size / vec2(2.35, 3.05), vec2(1.0));
		vec2 offs = vec2(step(0.0, n.x) * 5.13 + step(0.0, n.z) * 11.7, 0.0);
		vec2 g = UV * cells + offs;
		vec2 id = floor(g);
		vec2 f = fract(g);

		// Window openings with a small sill.
		float wx = smoothstep(0.14, 0.21, f.x) * smoothstep(0.86, 0.79, f.x);
		float wy = smoothstep(0.22, 0.29, f.y) * smoothstep(0.83, 0.76, f.y);
		float window = wx * wy;

		// Ground floor: wide shop fronts instead of regular windows.
		float shop_row = step(id.y + 0.5, 1.0);
		float shop_x = smoothstep(0.05, 0.09, f.x) * smoothstep(0.95, 0.91, f.x);
		float shop_y = smoothstep(0.18, 0.25, f.y) * smoothstep(0.78, 0.72, f.y);
		float shop = shop_x * shop_y * shop_row;
		window = mix(window, shop * 0.92, shop_row);

		// Wall shading: slightly darker toward the base and with floor ledges.
		float ledge = smoothstep(0.0, 0.08, f.y) * smoothstep(0.14, 0.06, f.y);
		vec3 wall = wall_color.rgb * (0.90 + 0.10 * UV.y);
		wall *= 1.0 - 0.16 * ledge;
		// Vertical pilasters on building corners.
		float corner = 1.0 - smoothstep(0.012, 0.03, min(UV.x, 1.0 - UV.x));
		wall *= 1.0 - 0.12 * corner;

		float face_seed = dot(n, vec3(3.1, 0.0, 7.7));
		float rnd = hash21(id + face_seed);
		float lit = step(1.0 - lit_ratio, rnd);
		float warm = hash21(id * 1.9 + face_seed + 4.0);
		vec3 glass_dark = vec3(0.055, 0.085, 0.135);
		vec3 light_a = vec3(1.0, 0.78, 0.46);
		vec3 light_b = vec3(0.68, 0.86, 1.0);
		vec3 neon = mix(light_a, light_b, step(0.74, warm));

		// Soft vertical gradient inside each pane.
		float pane = 0.72 + 0.28 * f.y;
		vec3 glass = mix(glass_dark, neon * pane, lit);
		// Occasional colored shop signs.
		vec3 sign_col = mix(vec3(0.95, 0.32, 0.25), vec3(0.25, 0.85, 0.72), step(0.5, warm));
		vec3 shop_base = mix(vec3(0.07, 0.09, 0.12), sign_col * 0.9, lit * 0.35);

		float is_ground = step(id.y + 0.5, 1.0);
		vec3 surface = mix(wall, glass, window);
		surface = mix(surface, mix(shop_base, glass, shop), is_ground * shop);
		ALBEDO = surface;

		float is_window = mix(window, shop, is_ground);
		ROUGHNESS = mix(0.84, 0.16, is_window);
		SPECULAR = mix(0.28, 0.72, is_window);
		METALLIC = 0.0;
		EMISSION = mix(vec3(0.0), mix(neon, sign_col, is_ground * 0.35) * 1.35, is_window * lit);
	}
}
