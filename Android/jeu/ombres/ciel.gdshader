// Ciel calculé à partir du rayon de vue. Portage de SkiSky.skyShader.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
uniform vec3 solar;
uniform float mode;
varying vec3 view;
void vertex() {
	view = VERTEX;
	POSITION = PROJECTION_MATRIX*VIEW_MATRIX*vec4(CAMERA_POSITION_WORLD+VERTEX,1.0);
	// Toujours derrière le relief : Godot inverse la profondeur, le lointain vaut 0.
	POSITION.z = 0.0000001*POSITION.w;
}
void fragment() {
	vec3 ray = normalize(view);
	float h = max(0.0,ray.y), sep = length(ray-solar);
	float dusk = float(mode > 0.5 && mode < 1.5), storm = float(mode > 1.5);
	vec3 low = mix(vec3(0.85,0.875,0.94),vec3(1.0,0.36,0.145),dusk);
	vec3 high = mix(vec3(0.015,0.196,0.60),vec3(0.085,0.065,0.27),dusk);
	vec3 sky = mix(low,high,1.0-exp(-h*10.0));
	sky = mix(sky,mix(vec3(0.66,0.74,0.86),vec3(0.19,0.27,0.39),smoothstep(0.0,0.4,h)),storm);
	vec3 gold = mix(vec3(1.0,0.79,0.42),vec3(1.0,0.44,0.12),dusk);
	sky += (1.0-storm)*gold*(0.24*exp(-6.0*sep)+0.64*exp(-32.0*sep));
	vec2 q = ray.xz/(h+0.085)*1.46+vec2(mod(TIME,3600.0)*0.024,2.4);
	float total = 0.0, weight = 0.54;
	for (int j = 0; j < 4; ++j) {
		vec2 cell = floor(q), f = fract(q);
		f = f*f*(3.0-2.0*f);
		vec4 hash = fract(vec4(cell.x,cell.x+1.0,cell.x,cell.x+1.0)*0.1031+vec4(cell.y,cell.y,cell.y+1.0,cell.y+1.0)*0.11369);
		hash = fract((hash*hash*34.17+hash)*hash*17.32);
		vec2 rows = mix(hash.xz,hash.yw,f.x);
		total += weight*mix(rows.x,rows.y,f.y);
		weight *= 0.5;
		q = vec2(1.69*q.x+1.22*q.y,1.69*q.y-1.22*q.x)+3.7;
	}
	float clouds = smoothstep(0.49-0.24*storm,0.64-0.17*storm,total);
	clouds *= smoothstep(0.03,0.13,h)*mix(smoothstep(0.03,0.24,sep),1.0,storm);
	vec3 shade = mix(vec3(0.55,0.69,0.89),vec3(0.53,0.29,0.42),dusk);
	vec3 lit = mix(vec3(1.0,0.98,0.92),vec3(1.0,0.62,0.33),dusk);
	vec3 cloud = mix(lit,shade,smoothstep(0.55,0.79,total));
	sky = mix(sky,mix(cloud,vec3(0.84,0.86,0.91)-total*0.5,storm),clouds*0.86);
	sky += (1.0-storm)*vec3(1.0,0.93,0.78)*(1.0-smoothstep(0.019,0.021,sep));
	ALBEDO = sky;
}
