// Sillons : le numéro de coupe (UV.x) efface doucement les plus anciens.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 lumiere = vec3(0.9);
uniform float serie = 0.0;
void fragment() {
	ALBEDO = COLOR.rgb*COLOR.rgb*lumiere*lumiere;
	ALPHA = COLOR.a*clamp((UV.x-serie+130.0)/30.0,0.0,1.0);
}
