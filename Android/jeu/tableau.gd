class_name Tableau
extends Control
## Affichage pendant la descente, dessiné d'un seul bloc.
var ecran: Ecran

func pill(rect: Rect2, alpha := 0.72, radius := 16.0) -> void: draw_style_box(Ecran.flat(Color(Ecran.INK,alpha),radius),rect)
func text(at: Vector2, value: String, size: int, color := Color.WHITE) -> float:
	draw_string(Ecran.bold(),at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)
	return width(value,size)
func width(value: String, size: int) -> float: return Ecran.bold().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
func capsule(center: Vector2, w: float, h: float, color: Color) -> void:
	w = maxf(w,h)
	draw_style_box(Ecran.flat(color,h/2),Rect2(center-Vector2(w,h)/2,Vector2(w,h)))

func _draw() -> void:
	var g := ecran.game
	var safe := ecran.safe
	# Voile sous la barre du haut, lisible sur une neige en plein soleil.
	var dark := Color(Ecran.INK,0.72)
	draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),Vector2(size.x,safe.position.y+46),Vector2(0,safe.position.y+46)]),PackedColorArray([dark,dark,Color(dark,0),Color(dark,0)]))
	if not g.ready_to_play or g.state.is_empty(): return
	var s := g.state
	var active := g.playing() or g.countdown >= 0
	var top := safe.position.y+46
	draw_rect(Rect2(safe.position.x,top,safe.size.x,4),Color(1,1,1,0.25))
	draw_rect(Rect2(safe.position.x,top,safe.size.x*clampf(s[Jeu.V.DISTANCE]/g.course.length,0,1),4),Ecran.LIME)
	if s[Jeu.V.DISTANCE] > 0 or active:
		score(g,s,safe.position+Vector2(8,58))
		if safe.size.x >= 320 and safe.size.y >= 400: inset(g,s,Vector2(safe.end.x-8-104*PLAN,top+12))
	if active: pads(g,s,safe)
	if g.playing():
		panel(g,s,safe)
		# Les messages restent sous le chrono : rien ne couvre la piste.
		var at := safe.position+Vector2(8,58+68)
		if s[Jeu.V.FALLING] >= 0: shout(at,Ecran.T("Dans la porte !") if s[Jeu.V.STRADDLED] > 0 else Ecran.T("Chute !"))
		elif s[Jeu.V.BUMPED] >= 0 and s[Jeu.V.ELAPSED]-s[Jeu.V.BUMPED] < 1.4: shout(at,Ecran.T("Piquet touché !"))
		elif s[Jeu.V.LAND_POINTS] > 0 and s[Jeu.V.ELAPSED]-s[Jeu.V.LAND_TIME] < 1.6: landing(s,at)
	if g.countdown >= 0:
		var word := str(g.countdown) if g.countdown > 0 else Ecran.T("Partez !")
		var big := 120 if g.countdown > 0 else 64
		var at := Vector2(size.x/2-width(word,big)/2,size.y/2+big*0.35)
		draw_string_outline(Ecran.bold(),at,word,HORIZONTAL_ALIGNMENT_LEFT,-1,big,14,Color(Ecran.INK,0.6))
		text(at,word,big,Color.WHITE if g.countdown > 0 else Ecran.LIME)

func score(g: Jeu, s: PackedFloat64Array, at: Vector2) -> void:
	var jumping := g.jumping()
	var main := Ecran.F(Ecran.T("%lld pts"),[int(s[Jeu.V.POINTS])]) if jumping else Ecran.time(s[Jeu.V.TOTAL])
	var parts := []
	if g.course.event != "free":
		parts.append(["flag",Color.WHITE])
		parts.append([str(int(s[Jeu.V.SCORE]))+"/"+str(g.course.gates.size()),Color.WHITE,1])
		if s[Jeu.V.HIT] > 0: parts.append(["check",Ecran.LIME])
		elif s[Jeu.V.HIT] < 0: parts.append(["−50" if jumping else "+3 s",Ecran.ORANGE,1])
	if jumping: parts.append([Ecran.time(s[Jeu.V.ELAPSED]),Color.WHITE,1])
	elif not g.ghost.is_empty() and g.splits.size() > 0 and g.splits.size() <= g.ghost.splits.size():
		var d: float = g.splits[-1]-g.ghost.splits[g.splits.size()-1]
		parts.append([Ecran.gap(d),Ecran.LIME if d <= 0 else Ecran.ORANGE,1])
	var second := 0.0
	for p in parts: second += (width(p[0],13) if p.size() > 2 else 15.0)+6
	pill(Rect2(at,Vector2(maxf(width(main,20)+50,second+24),62 if parts else 42)))
	Icone.draw(self,"jump" if jumping else "clock",at+Vector2(12,10),20,Ecran.LIME)
	text(at+Vector2(38,28),main,20)
	var x := at.x+12
	for p in parts:
		if p.size() > 2: x += text(Vector2(x,at.y+50),p[0],13,p[1])+6
		else: Icone.draw(self,p[0],Vector2(x,at.y+38),15,p[1]); x += 21

## Plan du domaine autour de la piste, dessiné une seule fois par Java, nord en haut.
func inset(g: Jeu, s: PackedFloat64Array, at: Vector2) -> void:
	if not g.plan: return
	var area := Rect2(at,Vector2(104,132)*PLAN)
	draw_texture_rect(g.plan,area,false)
	# Les axes du décor partent du départ de la piste : est en +X, nord en -Z.
	var p: Vector3 = g.decor.frame(s[Jeu.V.DISTANCE])[0]
	var m: PackedFloat64Array = g.plan_place
	var spot := at+Vector2(52+(p.x-m[0])*m[2],66-(-p.z-m[1])*m[2])*PLAN
	draw_circle(spot,5.8,Ecran.INK,true,-1,true)
	draw_circle(spot,4.2,Ecran.LIME,true,-1,true)

const PLAN := 0.84
const PAD := 96.0

## Une touche translucide, reflet de ce que le moteur reçoit.
func tile(area: Rect2, kind: String, active: bool, strength := 1.0, tint := Ecran.LIME) -> void:
	draw_style_box(Ecran.flat(Color(Ecran.INK,0.42),24),area)
	if active: draw_style_box(Ecran.flat(Color(tint,0.55+0.45*minf(1,strength)),24),area)
	rim(area,24)
	Icone.draw(self,kind,area.get_center()-Vector2(18,18),36,Ecran.INK if active else Color.WHITE)

func rim(area: Rect2, radius: float) -> void:
	var box := Ecran.flat(Color(1,1,1,0),radius)
	box.border_color = Color(1,1,1,0.35)
	box.set_border_width_all(2)
	draw_style_box(box,area)

## Le curseur montre l'angle demandé aux skis.
func gauge(area: Rect2, kind: String, steer: float, tint: Color) -> void:
	draw_style_box(Ecran.flat(Color(Ecran.INK,0.42),26),area)
	rim(area,26)
	var c := area.get_center()
	Icone.draw(self,"less",Vector2(area.position.x+10,c.y-9),18,Color.WHITE)
	Icone.draw(self,"more",Vector2(area.end.x-28,c.y-9),18,Color.WHITE)
	c.x += (area.size.x/2-24)*clampf(steer,-1,1)
	draw_circle(c,20,tint,true,-1,true)
	Icone.draw(self,kind,c-Vector2(10,10),20,Ecran.INK)

func pads(g: Jeu, s: PackedFloat64Array, safe: Rect2) -> void:
	var held := int(g.hands[0])
	var braking: bool = s[Jeu.V.BRAKE] > 0
	var tint := Ecran.ORANGE if braking else Ecran.LIME
	var low := safe.end.y-10
	match g.steering():
		"arrows":
			tile(Rect2(safe.position.x+10,low-PAD,104,PAD),"left",held & 1 != 0,absf(s[Jeu.V.STEER]),tint)
			tile(Rect2(safe.end.x-114,low-PAD,104,PAD),"right",held & 2 != 0,absf(s[Jeu.V.STEER]),tint)
		"stick":
			gauge(Rect2(safe.position.x+10,low-52,160,52),"swap",g.hands[1],tint)
			# Les deux pédales couvrent 172 points, comme leur zone tactile.
			tile(Rect2(safe.end.x-164,low-PAD,73,PAD),"minus",held & 4 != 0,1.0,Ecran.ORANGE)
			tile(Rect2(safe.end.x-83,low-PAD,73,PAD),"plus",held & 8 != 0)
		"lanes":
			var c := Vector2(safe.get_center().x,low-22)
			capsule(c,202,44,Color(Ecran.INK,0.42))
			Icone.draw(self,"less",c+Vector2(-90,-9),18,Color.WHITE)
			Icone.draw(self,"more",c+Vector2(72,-9),18,Color.WHITE)
			for i in 3: capsule(c+Vector2((i-1)*44,0),34,10,tint if i-1 == int(g.hands[2]) else Color(1,1,1,0.35))
		_: gauge(Rect2(safe.get_center().x-95,low-52,190,52),"phone" if g.steering() == "tilt" else "swap",g.hands[1],tint)

func panel(g: Jeu, s: PackedFloat64Array, safe: Rect2) -> void:
	var y := safe.end.y-PAD-18-38
	var speed := str(int(s[Jeu.V.SPEED]*3.6))
	var w := width(speed,28)
	# Dire pourquoi la vitesse plafonne.
	var cap := Ecran.F(Ecran.T("max %lld"),[47]) if s[Jeu.V.CAPPED] > 0 else ""
	pill(Rect2(safe.position.x+10,y,w+56+(width(cap,12)+5 if cap else 0.0),38))
	text(Vector2(safe.position.x+20,y+29),speed,28)
	text(Vector2(safe.position.x+23+w,y+29),"km/h",12)
	if cap: text(Vector2(safe.position.x+59+w,y+29),cap,12,Ecran.ORANGE)
	var grade := maxf(0,s[Jeu.V.GRADE])
	var share := str(roundi(grade*100))+" %"
	w = width(share,16)
	var x := safe.end.x-10-w-45
	pill(Rect2(x,y,w+45,38))
	# La pente, dessinée avec son angle réel.
	var drop := minf(15,20*maxf(0.03,grade))
	draw_colored_polygon(PackedVector2Array([Vector2(x+10,y+26-drop),Vector2(x+30,y+26),Vector2(x+10,y+26)]),
		Color.WHITE if grade < 0.25 else Ecran.ORANGE if grade < 0.45 else Color(1,0.27,0.23))
	text(Vector2(x+35,y+26),share,16)

func shout(at: Vector2, word: String) -> void:
	pill(Rect2(at,Vector2(width(word,17)+24,34)),0.72,17)
	text(at+Vector2(12,23),word,17,Ecran.ORANGE)

## Points, figures, durée et qualité du dernier saut, sur une ligne.
func landing(s: PackedFloat64Array, at: Vector2) -> void:
	var flips := int(s[Jeu.V.LAND_FLIPS])
	var spins := int(s[Jeu.V.LAND_SPINS])
	var figures := []
	if flips: figures.append("Salto" if flips == 1 else "Salto ×"+str(flips))
	if spins: figures.append(str(spins*360)+"°")
	var parts := [["+"+str(int(s[Jeu.V.LAND_POINTS])),17,Ecran.LIME]]
	if figures: parts.append([" + ".join(figures),17,Color.WHITE])
	parts.append(["%.1f s · %.0f m" % [s[Jeu.V.LAND_AIR],s[Jeu.V.LAND_LENGTH]],12,Color.WHITE])
	var wide := 18.0
	for p in parts: wide += width(p[0],p[1])+6
	var marks := []
	if s[Jeu.V.LAND_BOOSTED] > 0: marks.append(["up",Color.WHITE])
	if s[Jeu.V.LAND_CLEAN] > 0: marks.append(["check",Ecran.LIME])
	pill(Rect2(at,Vector2(wide+marks.size()*20,34)),0.72,17)
	var x := at.x+12
	for p in parts: x += text(Vector2(x,at.y+23),p[0],p[1],p[2])+6
	for m in marks: Icone.draw(self,m[0],Vector2(x,at.y+9),16,m[1]); x += 20
