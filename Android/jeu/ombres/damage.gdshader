// Neige damée ou profonde : velours, nappes de teinte et cristaux ancrés au monde.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;
uniform sampler2D velours : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 teinte : source_color = vec3(1.0);
uniform bool texture_velours = true;
uniform bool profonde = false;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
void fragment() {
	vec3 p = world;
	float range = length(VERTEX);
	float drift = sin(p.x*0.11+1.7*sin(p.z*0.037))*sin(p.z*0.083-1.3*sin(p.x*0.029));
	vec3 base = texture_velours ? texture(velours,UV).rgb : teinte;
	ALBEDO = base*mix(vec3(0.945,0.965,0.99),vec3(1.015),0.5+0.5*drift);
	if (profonde) {
		// Coussins et petites vagues de vent, sans strie de damage. Portage de SkiSky.powderShader.
		vec2 q = p.xz+0.5*sin(p.zx*0.31);
		vec2 bump = vec2(cos(q.x*0.9+0.7*sin(q.y*0.43)),cos(q.y*0.74-0.8*sin(q.x*0.37)))*0.17;
		bump += vec2(cos(q.x*3.1+1.9*sin(q.y*1.3)),cos(q.y*2.3+1.6*sin(q.x*1.7)))*0.07;
		bump *= 1.0-smoothstep(45.0,160.0,range);
		NORMAL = normalize(NORMAL+(VIEW_MATRIX*vec4(-bump.x,0.0,-bump.y,0.0)).xyz);
		ALBEDO = teinte*mix(vec3(0.9,0.94,0.99),vec3(1.02),0.5+0.5*clamp((bump.x+bump.y)*3.2,-1.0,1.0));
	}
	// Repli des cellules : sin() perd sa précision sur mobile loin de l'origine.
	vec2 cell = mod(floor(p.xz*26.0),289.0);
	vec2 h = fract(sin(vec2(dot(cell,vec2(12.99,78.23)),dot(cell,vec2(39.35,11.13))))*437.585);
	vec2 inside = fract(p.xz*26.0)-0.25-0.5*h;
	float glint = fract(h.x*9.0+dot(normalize(VERTEX),vec3(7.0,11.0,5.0))*2.0);
	float spark = step(profonde ? 0.93 : 0.955,h.y)*smoothstep(profonde ? 0.7 : 0.72,1.0,glint)*(1.0-smoothstep(0.02,0.16,length(inside)));
	EMISSION = vec3(0.75,0.85,1.0)*spark*(1.0-smoothstep(7.0,26.0,range));
	ROUGHNESS = 1.0;
}
