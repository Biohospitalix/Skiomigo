class_name Bandeau
extends Control
## Textes posés sur le film : piste, vitesse, altitude et heure, puis le bilan de la descente.
var game: Revoir
## 0 pendant la descente, puis avancement du bilan.
var ending := 0.0

func _ready() -> void: set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func say(y: float, value: String, font_size: int, color := Color.WHITE) -> void:
	while font_size > 24 and Ecran.bold().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x > 980: font_size -= 2
	draw_string(Ecran.bold(),Vector2(0,y),value,HORIZONTAL_ALIGNMENT_CENTER,1080,font_size,color)

func _draw() -> void:
	var ski := game.ski
	var station: String = game.game.order.relive.name
	if ending > 0:
		draw_rect(Rect2(0,0,1080,1920),Color(Ecran.INK,minf(0.88,ending*5)))
		var ink := Color(1,1,1,clampf(ending*6-0.5,0,1))
		var lime := Color(Ecran.LIME,ink.a)
		say(470,station,104,ink)
		say(570,ski.relive_date(game.time,true),48,ink)
		if game.info.title: say(790,game.info.title,80,lime)
		say(1000,"↓ %d m" % roundi(game.info.drop),124,lime)
		say(1150,"%d m" % roundi(game.info.length),80,ink)
		say(1290,"%d km/h" % roundi(game.info.top*3.6),80,ink)
		var y := 1590
		for credit in ["© OpenStreetMap contributors (ODbL) · OpenSkiData / OpenSkiMap.org","© IGN · © Mapterhorn · © ESA WorldCover"]: say(y,credit,28,ink); y += 42
		say(1800,"Skiomigo",68,lime)
		return
	var dark := Color(Ecran.INK,0.6)
	draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(1080,0),Vector2(1080,320),Vector2(0,320)]),PackedColorArray([dark,dark,Color(dark,0),Color(dark,0)]))
	say(130,station,58)
	var now: PackedFloat64Array = ski.relive_gauges(game.time)
	var name: String = game.info.stretches[int(now[1])].name if now[1] >= 0 else ""
	if name: say(205,name,46,Ecran.LIME)
	draw_style_box(Ecran.flat(Color(Ecran.INK,0.74),44),Rect2(60,1560,500,190))
	var speed := str(roundi(game.game.state[Jeu.V.SPEED]*3.6))
	draw_string(Ecran.bold(),Vector2(100,1706),speed,HORIZONTAL_ALIGNMENT_LEFT,-1,150,Ecran.LIME)
	draw_string(Ecran.bold(),Vector2(120+Ecran.bold().get_string_size(speed,HORIZONTAL_ALIGNMENT_LEFT,-1,150).x,1706),"km/h",HORIZONTAL_ALIGNMENT_LEFT,-1,48)
	draw_style_box(Ecran.flat(Color(Ecran.INK,0.74),36),Rect2(690,1610,330,140))
	draw_string(Ecran.bold(),Vector2(690,1672),"%d m" % roundi(now[0]),HORIZONTAL_ALIGNMENT_CENTER,330,50)
	draw_string(Ecran.bold(),Vector2(690,1728),ski.relive_date(game.time,false),HORIZONTAL_ALIGNMENT_CENTER,330,42)
	draw_string_outline(Ecran.bold(),Vector2(0,1850),"Skiomigo",HORIZONTAL_ALIGNMENT_CENTER,1080,56,14,Color(Ecran.INK,0.6))
	say(1850,"Skiomigo",56,Ecran.LIME)
