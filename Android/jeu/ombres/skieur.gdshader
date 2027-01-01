// Skieur et skis. La semelle se courbe (bow) et la spatule bat (flap). COLOR.a = 0 : brillant.
shader_type spatial;
render_mode cull_back, diffuse_lambert;
uniform float bow = 0.0;
uniform float flap = 0.0;
void vertex() {
	float tip = smoothstep(0.9,1.1,-VERTEX.z)+0.3*smoothstep(0.5,0.7,VERTEX.z);
	NORMAL = normalize(NORMAL-vec3(0.0,0.0,2.0*bow*VERTEX.z*NORMAL.y));
	VERTEX.y += bow*VERTEX.z*VERTEX.z+flap*tip;
}
void fragment() {
	ALBEDO = pow(COLOR.rgb,vec3(2.2));
	ROUGHNESS = mix(0.14,0.62,COLOR.a);
	SPECULAR = mix(0.9,0.22,COLOR.a);
}
