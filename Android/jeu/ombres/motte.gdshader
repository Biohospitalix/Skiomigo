// Bourrelet de neige en mottes, effilé vers l'avant.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert, shadows_disabled;
void vertex() {
	vec3 q = VERTEX;
	float lump = 0.34*sin(q.z*11.0+q.x*7.0)+0.26*sin(q.z*23.0-q.x*13.0+1.7)+0.2*sin(q.x*19.0+q.z*41.0);
	float taper = smoothstep(-1.0,0.7,q.z);
	VERTEX.y *= (0.72+0.5*lump)*(0.25+0.75*taper);
	VERTEX.x *= (0.85+0.45*lump)*(0.35+0.65*taper);
	NORMAL = normalize(NORMAL+vec3(0.55*lump,0.25,0.6*cos(q.z*23.0)));
}
void fragment() { ALBEDO = vec3(0.604,0.73,0.911); ROUGHNESS = 1.0; }
