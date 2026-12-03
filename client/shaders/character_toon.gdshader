shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 body_color : source_color = vec3(0.25, 0.52, 0.88);
uniform vec3 rim_color : source_color = vec3(0.55, 0.78, 1.0);
uniform float rim_power : hint_range(0.5, 6.0) = 2.8;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.55;
uniform vec3 shadow_color : source_color = vec3(0.08, 0.10, 0.18);
uniform float toon_steps : hint_range(1.0, 8.0) = 3.0;
uniform float ambient_boost : hint_range(0.0, 1.0) = 0.22;
uniform float flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	vec3 rim_light = rim_color * rim * rim_strength;

	ALBEDO = body_color;
	EMISSION = rim_light + vec3(1.0, 0.42, 0.3) * flash * 1.5;
	ROUGHNESS = 0.68;
	METALLIC = 0.0;
	SPECULAR = 0.3;
	SSS_STRENGTH = 0.18;
}

void light() {
	float steps = max(toon_steps, 1.0);
	float diffuse = max(dot(NORMAL, LIGHT), 0.0);
	float light_band = floor(diffuse * steps + 0.5) / steps;
	vec3 shaded_color = mix(shadow_color, ALBEDO, clamp(light_band + ambient_boost, 0.0, 1.0));

	DIFFUSE_LIGHT += shaded_color * LIGHT_COLOR * ATTENUATION;
}
