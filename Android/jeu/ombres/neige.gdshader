// Versant : érosion, glace, parois et nature réelle du sol. Portage de SkiSky.snowShader.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;
varying vec3 world;
varying vec3 up;
// Forêt, sol nu, eau, puis ville au-dessus de 0,5 ou glacier en dessous.
varying vec4 soil;
uniform vec3 cliff = vec3(0.23,0.27,0.35);
void vertex() {
	world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	up = NORMAL;
	soil = CUSTOM0;
}
void fragment() {
	vec3 n = normalize(up), p = world;
	vec2 q = p.xz*0.015+p.y*vec2(0.004,-0.002);
	// Les octaves plus fines que le pixel s'effacent au loin.
	float footprint = max(length(dFdx(q)),length(dFdy(q)));
	float relief = 0.0, fissure = 0.0, amplitude = 0.55;
	for (int j = 0; j < 5; ++j) {
		float w = amplitude*(1.0-smoothstep(0.26,0.94,footprint));
		if (w <= 0.0) break;
		vec2 cell = floor(q), f = fract(q);
		f = f*f*(3.0-2.0*f);
		vec4 h = fract(vec4(cell.x,cell.x+1.0,cell.x,cell.x+1.0)*0.1031+vec4(cell.y,cell.y,cell.y+1.0,cell.y+1.0)*0.11369);
		h = fract((h*h*34.17+h)*h*17.32);
		vec2 rows = mix(h.xz,h.yw,f.x);
		float v = mix(rows.x,rows.y,f.y)-0.5;
		relief += w*v;
		fissure += w*(0.39-abs(v)*2.0);
		q = vec2(1.71*q.x+1.16*q.y,1.71*q.y-1.16*q.x)+v*0.68+3.7;
		amplitude *= 0.57;
		footprint *= 2.07;
	}
	float slope = 1.0-abs(n.y);
	float rugged = smoothstep(0.016,0.13,slope);
	float strata = sin(p.y*0.38+p.x*0.074+13.0*relief)*0.019;
	float stone = smoothstep(0.115,0.295,slope+rugged*(relief*0.32+fissure*0.23+strata));
	vec3 ice = mix(vec3(0.95,0.972,1.0),vec3(0.57,0.72,0.94),smoothstep(0.02,0.31,slope));
	ice *= 1.0-rugged*(fissure*0.41+relief*0.23);
	vec3 rock = cliff*(1.0-0.85*fissure+0.4*relief)+strata;
	float ledge = 0.0;
	float wall = smoothstep(0.16,0.42,slope);
	float step_xz = length(dFdx(p.xz))+length(dFdy(p.xz));
	float pace = max(length(vec2(dFdx(p.y),dFdy(p.y))),step_xz);
	if (wall > 0.0) {
		// Parois : barres horizontales et couloirs, lus dans le plan de la face.
		vec2 face = n.xz*n.xz;
		face /= max(0.0001,face.x+face.y);
		float crack = 0.0, size = 0.5, zoom = 1.0;
		vec2 along = vec2(p.z,p.x)*0.021;
		float high = p.y*0.0085;
		for (int j = 0; j < 3; ++j) {
			float fine = 1.0-smoothstep(12.0,45.0,pace*zoom*0.5);
			if (fine <= 0.0) break;
			vec2 rows;
			for (int k = 0; k < 2; ++k) {
				vec2 u = vec2(k == 0 ? along.x : along.y,high+3.1*float(k));
				vec2 c = floor(u), f = fract(u);
				f = f*f*(3.0-2.0*f);
				vec4 h = fract(sin(vec4(c.x,c.x+1.0,c.x,c.x+1.0)*12.99+vec4(c.y,c.y,c.y+1.0,c.y+1.0)*78.23)*43758.5);
				vec2 m = mix(h.xz,h.yw,f.x);
				rows[k] = mix(m.x,m.y,f.y)-0.5;
			}
			crack += size*dot(rows,face)*fine;
			along = along*2.3+5.2; high = high*2.3+1.7; size *= 0.62; zoom *= 2.3;
		}
		// Bancs d'épaisseur inégale, interrompus par les couloirs.
		float level = (p.y+70.0*crack+16.0*relief)*0.019, bars = 0.0;
		for (int j = 0; j < 2; ++j) {
			float c = floor(level), f = fract(level);
			vec2 h = fract(sin(vec2(c,c+1.0)*127.1)*43758.5);
			bars += (j == 0 ? 1.2 : 0.8)*(mix(h.x,h.y,f*f*(3.0-2.0*f))-0.5);
			level = level*3.1+9.0;
		}
		bars *= (1.0-smoothstep(8.0,30.0,pace))*smoothstep(-0.35,0.25,crack+0.1);
		rock *= mix(1.0,1.0+0.95*crack+0.26*bars,wall);
		// La neige tient sur les vires, moins sur les murs verticaux.
		ledge = smoothstep(0.22,0.62,bars*0.55+crack*0.9)*wall*(1.0-smoothstep(0.45,0.72,slope));
	}
	float town = max(0.0,soil.a*2.0-1.008), glacier = max(0.0,1.0-soil.a*2.0);
	stone *= 1.0-0.85*glacier;
	vec3 color = mix(ice,rock,stone*0.93*(1.0-0.8*ledge));
	// Vallées basses : prés d'hiver, la neige ne reste que par plaques.
	float bare = smoothstep(0.25,0.75,soil.g+0.55*relief)*(1.0-0.7*stone);
	color = mix(color,vec3(0.27,0.29,0.17)*(1.0+0.9*relief),bare*0.85);
	// Villes : toits et rues mêlés à la neige.
	vec2 lot = floor(p.xz/19.0);
	float roof = fract(sin(dot(lot,vec2(12.99,78.23)))*43758.5);
	roof = mix(roof,0.5,smoothstep(0.3,1.0,max(length(dFdx(p.xz)),length(dFdy(p.xz)))/19.0));
	color = mix(color,mix(vec3(0.25,0.22,0.21),vec3(0.78,0.78,0.8),roof),0.62*town);
	color = mix(color,vec3(0.075,0.16,0.25),smoothstep(0.35,0.65,soil.b));
	// Versants boisés : une cime par maille, sombre et poudrée de neige, avec
	// l'ombre entre les arbres. Près de la caméra, les vrais sapins sont dessinés.
	vec2 g = vec2(p.x+0.35*p.y,p.z-0.35*p.y)/8.5;
	float mesh = max(length(dFdx(g)),length(dFdy(g)));
	if (soil.r > 0.01) {
		vec2 id = floor(g);
		vec2 h = fract(sin(vec2(dot(id,vec2(12.99,78.23)),dot(id,vec2(39.35,11.13))))*43758.5);
		float crown = 1.0-smoothstep(0.1,0.62,length(fract(g)-0.3-0.4*h));
		float detail = 1.0-smoothstep(0.35,1.2,mesh);
		float tone = mix(0.45,crown*(0.55+0.6*h.x),detail);
		float frost = detail*smoothstep(0.75,1.0,crown)*step(0.45,h.y);
		float dense = smoothstep(0.24,0.62,soil.r+relief*0.75+0.2*(h.y-0.5)*detail)*(1.0-0.7*stone);
		vec3 fir = mix(vec3(0.012,0.035,0.045),vec3(0.05,0.105,0.09),tone)*(1.0+0.5*relief);
		fir = mix(fir,vec3(0.5,0.58,0.66),0.03+0.26*frost*(1.0-bare));
		color = mix(color,fir,dense*mix(0.3,0.96,smoothstep(70.0,380.0,length(VERTEX))));
	}
	ALBEDO = clamp(color,0.0,1.0);
	ROUGHNESS = 1.0;
}
