// Neige à travailler, au mètre près. CUSTOM0 : part damée, hauteur de la neige, creux ou crête. Portage de SkiSky.pisteShader.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;
uniform bool bosses = false;
varying vec3 world;
varying vec3 state;
void vertex() {
	world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	state = CUSTOM0.rgb;
}
void fragment() {
	vec3 p = world;
	float range = length(VERTEX);
	float rough = 1.0-state.r;
	vec2 q = p.xz+0.5*sin(p.zx*0.31);
	vec2 wave = vec2(cos(q.x*3.1+1.9*sin(q.y*1.3)),cos(q.y*2.3+1.6*sin(q.x*1.7)))*0.06;
	wave += vec2(cos(q.x*0.9+0.7*sin(q.y*0.43)),cos(q.y*0.74-0.8*sin(q.x*0.37)))*(bosses ? 0.03 : 0.13);
	wave += vec2(sin(p.x*11.0+3.0*sin(p.z*4.1)),sin(p.z*9.0+3.0*sin(p.x*5.3)))*(bosses ? 0.07 : 0.02)*(1.0-smoothstep(10.0,40.0,range));
	wave *= rough*(1.0-smoothstep(45.0,140.0,range));
	NORMAL = normalize(NORMAL+(VIEW_MATRIX*vec4(-wave.x,0.0,-wave.y,0.0)).xyz);
	// Creux tassés et bleutés, crêtes blanches.
	float crest = clamp(state.b*0.55+state.g*0.45,0.0,1.0);
	vec3 wild = bosses ? mix(vec3(0.56,0.67,0.88),vec3(1.0),smoothstep(0.25,0.72,crest)) : vec3(0.965,0.982,1.0)*(0.97+0.03*clamp((wave.x+wave.y)*6.0,-1.0,1.0));
	// Bord du passage : petit bourrelet à l'ombre.
	ALBEDO = mix(vec3(0.9,0.935,0.985),wild,rough)*(1.0-0.16*(1.0-abs(2.0*state.r-1.0)));
	// Repli des cellules : sin() perd sa précision sur mobile loin de l'origine.
	vec2 cell = mod(floor(p.xz*26.0),289.0);
	vec2 h = fract(sin(vec2(dot(cell,vec2(12.99,78.23)),dot(cell,vec2(39.35,11.13))))*437.585);
	vec2 inside = fract(p.xz*26.0)-0.25-0.5*h;
	float glint = fract(h.x*9.0+dot(normalize(VERTEX),vec3(7.0,11.0,5.0))*2.0);
	float spark = step(0.94,h.y)*smoothstep(0.7,1.0,glint)*(1.0-smoothstep(0.02,0.16,length(inside)));
	EMISSION = vec3(0.75,0.85,1.0)*spark*(1.0-smoothstep(9.0,30.0,range));
	ROUGHNESS = 1.0;
}
