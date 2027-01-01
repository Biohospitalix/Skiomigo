// Bosses : neige soufflée sur les crêtes, raclée et bleutée dans les creux. Portage de SkiSky.mogulShader.
// UV.x : position entre le creux (0) et la crête (1). UV.y : force des bosses à cet endroit.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;
uniform vec3 teinte : source_color = vec3(0.93,0.965,1.0);
varying vec3 world;
void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
void fragment() {
	vec3 p = world;
	float range = length(VERTEX);
	float scraped = (1.0-smoothstep(0.02,0.42,UV.x))*UV.y;
	float streak = 0.5+0.5*sin(p.x*3.7+2.1*sin(p.z*1.3)+1.7*sin(p.z*3.1));
	vec3 tone = mix(vec3(1.03),vec3(0.52,0.68,0.91),scraped*(0.78+0.22*streak));
	ALBEDO = teinte*mix(tone,vec3(0.93),smoothstep(70.0,260.0,range)*0.5);
	vec2 q = p.xz+0.4*sin(p.zx*0.9);
	vec2 rough = vec2(cos(q.x*5.3+1.9*sin(q.y*2.3)),cos(q.y*4.7+1.6*sin(q.x*2.7)))*0.055*(1.0-smoothstep(14.0,50.0,range));
	NORMAL = normalize(NORMAL+(VIEW_MATRIX*vec4(-rough.x,0.0,-rough.y,0.0)).xyz);
	vec2 cell = mod(floor(p.xz*26.0),289.0);
	vec2 h = fract(sin(vec2(dot(cell,vec2(12.99,78.23)),dot(cell,vec2(39.35,11.13))))*437.585);
	vec2 inside = fract(p.xz*26.0)-0.25-0.5*h;
	float glint = fract(h.x*9.0+dot(normalize(VERTEX),vec3(7.0,11.0,5.0))*2.0);
	float spark = step(0.95,h.y)*smoothstep(0.72,1.0,glint)*(1.0-smoothstep(0.02,0.16,length(inside)));
	EMISSION = vec3(0.75,0.85,1.0)*spark*(1.0-scraped)*(1.0-smoothstep(7.0,26.0,range));
	ROUGHNESS = 1.0;
}
