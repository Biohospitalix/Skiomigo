// Meilleure descente, en bleu translucide.
shader_type spatial;
render_mode cull_back, diffuse_lambert, shadows_disabled, depth_draw_always;
uniform float bow = 0.0;
uniform float flap = 0.0;
uniform float force = 0.4;
void fragment() {
	ALBEDO = mix(pow(COLOR.rgb,vec3(2.2)),vec3(0.03,0.48,1.0),0.6);
	ROUGHNESS = 0.7;
	ALPHA = force;
}
