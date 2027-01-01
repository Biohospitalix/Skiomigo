// Sapins : teinte par bosquet, aiguilles proches, givre. COLOR.a = 1 pour le feuillage.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
void fragment() {
	vec3 base = pow(COLOR.rgb,vec3(2.2));
	vec2 stand = mod(floor(world.xz/5.0),289.0);
	float shade = fract(sin(dot(stand,vec2(12.99,78.23)))*437.585);
	float needle = 0.5+0.5*sin(world.y*17.0+4.0*sin(world.x*7.0)+4.0*sin(world.z*6.0));
	float near = 1.0-smoothstep(25.0,90.0,length(VERTEX));
	vec3 fir = base*(0.72+0.62*shade)*(1.0-0.3*needle*near);
	fir = mix(fir,vec3(0.72,0.82,0.93),0.03+0.08*shade);
	ALBEDO = mix(base,fir,step(0.5,COLOR.a));
	// Les étages gardent leur normale vers le ciel des deux côtés.
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	ROUGHNESS = 1.0;
}
