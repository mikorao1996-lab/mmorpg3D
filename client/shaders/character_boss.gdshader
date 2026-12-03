shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 body_color : source_color = vec3(0.55, 0.08, 0.06);
uniform vec3 emission_color : source_color = vec3(1.0, 0.28, 0.08);
uniform float emission_speed : hint_range(0.2, 4.0) = 1.4;
uniform float emission_strength : hint_range(0.0, 4.0) = 1.8;
uniform vec3 rim_color : source_color = vec3(1.0, 0.45, 0.1);
uniform float rim_power : hint_range(0.5, 6.0) = 2.2;
uniform float flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float pulse = sin(TIME * emission_speed) * 0.5 + 0.5;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);

	ALBEDO = body_color;
	EMISSION = emission_color * emission_strength * (0.5 + 0.5 * pulse)
		+ rim_color * rim * 0.6
		+ vec3(1.0, 0.42, 0.3) * flash * 1.5;
	ROUGHNESS = 0.45;
	METALLIC = 0.15;
	SPECULAR = 0.55;
}
