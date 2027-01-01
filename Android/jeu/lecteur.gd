class_name Lecteur
extends Feuille
## Commandes de la descente revécue. Toutes les tailles sont en points (dp).
const RATES := [0.5,1.0,2.0,4.0]
var game: Revoir
var header := HBoxContainer.new()
var panel := PanelContainer.new()
var list := BoxContainer.new()
var bar := HSlider.new()
var left := Label.new()
var start: Button
var pace: Button
var stop: Button
var problem := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var look := Theme.new()
	look.default_font = Ecran.bold()
	look.default_font_size = 15
	theme = look
	add_child(header)
	panel.add_theme_stylebox_override("panel",Ecran.flat(Color(Ecran.INK,0.92),20,16,10))
	add_child(panel)
	list.add_theme_constant_override("separation",4)
	bar.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.add_child(list)
	bar.custom_minimum_size.y = 40
	bar.step = 0.01
	bar.focus_mode = FOCUS_NONE
	bar.accessibility_name = Ecran.T("Descente")
	var rail := Ecran.flat(Color(1,1,1,0.25),3,0,3)
	var done := Ecran.flat(Ecran.LIME,3,0,3)
	bar.add_theme_stylebox_override("slider",rail)
	for name in ["grabber_area","grabber_area_highlight"]: bar.add_theme_stylebox_override(name,done)
	bar.value_changed.connect(func(v): if absf(v-game.time) > 0.005: game.seek(v))
	list.add_child(bar)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation",20)
	pace = Ecran.button("×1",func():
		game.rate = RATES[(RATES.find(game.rate)+1)%RATES.size()]
		refresh())
	pace.custom_minimum_size.x = 84
	row.add_child(pace)
	start = Ecran.button("",func(): game.play(not game.playing),true,46)
	start.custom_minimum_size.x = 68
	start.draw.connect(func(): Icone.draw(start,"pause" if game.playing else "play",(start.size-Vector2(24,24))/2,24,Ecran.INK))
	row.add_child(start)
	left.custom_minimum_size.x = 84
	left.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(left)
	list.add_child(row)
	stop = Ecran.button(Ecran.T("Annuler"),func(): game.quit())
	add_child(stop)
	resized.connect(arrange)
	refresh()

func waiting(on: bool) -> void: if on: game.play(false)

func refresh() -> void:
	for c in header.get_children(): header.remove_child(c); c.queue_free()
	var open: bool = game.prepared and not game.failed and game.progress < 0
	header.visible = game.progress < 0
	panel.visible = open
	stop.visible = game.progress >= 0
	header.add_child(Ecran.icon("close",Ecran.T("Fermer"),game.quit))
	var gap := Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	gap.mouse_filter = MOUSE_FILTER_IGNORE
	header.add_child(gap)
	if open:
		bar.max_value = game.info.duration
		header.add_child(Ecran.icon("settings",Ecran.T("Réglages du jeu"),settings))
		header.add_child(Ecran.icon("film",Ecran.T("Créer la vidéo"),movie))
	pace.text = "×"+(str(game.rate) if game.rate < 1 else str(int(game.rate)))
	if game.game.order.lang != "en": pace.text = pace.text.replace(".",",")
	pace.accessibility_name = Ecran.T("Rythme des descentes")+" "+pace.text
	start.accessibility_name = Ecran.T("Pause") if game.playing else Ecran.T("Lecture")
	start.queue_redraw()
	arrange()
	if problem:
		problem = false
		open_sheet(Ecran.T("Création impossible. Vérifiez le stockage."))

func arrange() -> void:
	measure()
	header.position = safe.position+Vector2(6,0)
	header.size = Vector2(safe.size.x-12,46)
	# En paysage, une seule ligne laisse voir les skis.
	list.vertical = size.y > size.x
	panel.size = Vector2(minf(520 if list.vertical else 760,safe.size.x-16),0)
	panel.position = Vector2(safe.get_center().x-panel.size.x/2,safe.end.y-panel.get_combined_minimum_size().y-4)
	stop.position = Vector2(safe.get_center().x-70,size.y/2+70)
	stop.size = Vector2(140,44)
	queue_redraw()

func write(at: Vector2, value: String, font_size: int, color := Color.WHITE, room := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Ecran.bold(),at,value,align,room,font_size,color)
func wide(value: String, font_size: int) -> float: return Ecran.bold().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
func middle(y: float, value: String, font_size: int, color := Color.WHITE) -> void:
	draw_multiline_string(Ecran.bold(),Vector2(safe.position.x+24,y),value,HORIZONTAL_ALIGNMENT_CENTER,safe.size.x-48,font_size,-1,color)

func _draw() -> void:
	if game.progress >= 0 or game.failed or not game.prepared:
		draw_rect(Rect2(Vector2.ZERO,size),Ecran.INK)
		var y := size.y/2
		if game.progress >= 0:
			middle(y-70,Ecran.T("Création de la vidéo…"),18)
			middle(y-36,Ecran.T("Gardez Skiomigo ouvert pendant la création des images en 3D."),13,Color(1,1,1,0.75))
			var rail := Rect2(safe.get_center().x-120,y+28,240,6)
			draw_rect(rail,Color(1,1,1,0.25))
			draw_rect(Rect2(rail.position,Vector2(240*clampf(game.progress,0,1),6)),Ecran.LIME)
		elif game.failed:
			middle(y-30,Ecran.T("Cette descente ne peut pas être revécue"),18)
			middle(y+22,Ecran.T("La trace GPS est trop courte ou le relief manque à cet endroit."),14,Color(1,1,1,0.75))
		else: middle(y,Ecran.T("Préparation du décor"),16)
		return
	veil(safe.position.y+64,0.72)
	bar.set_value_no_signal(game.time)
	var rest := int(game.info.duration-game.time)
	left.text = "%d:%02d" % [rest/60,rest%60]
	var now: PackedFloat64Array = game.ski.relive_gauges(game.time)
	if now[1] >= 0:
		var stretch: Dictionary = game.info.stretches[int(now[1])]
		var name: String = stretch.name if stretch.name else Ecran.T("Hors piste")
		var room := minf(wide(name,16)+2,safe.size.x-200)
		var x := safe.get_center().x-room/2
		draw_circle(Vector2(x-12,safe.position.y+23),6,Color(1,1,1,0.85),true,-1,true)
		draw_circle(Vector2(x-12,safe.position.y+23),5,Decor.GRADES.get(stretch.difficulty,Decor.GRADES.other),true,-1,true)
		write(Vector2(x,safe.position.y+29),name,16,Color.WHITE,room)
	# Vitesse à gauche, altitude et heure du GPS à droite.
	var speed := str(roundi(game.game.state[Jeu.V.SPEED]*3.6))
	var y := panel.position.y-10
	var w := wide(speed,52)
	draw_style_box(Ecran.flat(Color(Ecran.INK,0.78),18),Rect2(safe.position.x+14,y-62,w+74,62))
	write(Vector2(safe.position.x+28,y-13),speed,52,Ecran.LIME)
	write(Vector2(safe.position.x+33+w,y-13),"km/h",15)
	var clock: String = game.ski.relive_date(game.time,false)
	w = maxf(wide(clock,15),wide("9999 m",17))+20
	draw_style_box(Ecran.flat(Color(Ecran.INK,0.78),14),Rect2(safe.end.x-14-w,y-56,w,56))
	write(Vector2(safe.end.x-24-w,y-31),"%d m" % roundi(now[0]),17,Color.WHITE,w,HORIZONTAL_ALIGNMENT_RIGHT)
	write(Vector2(safe.end.x-24-w,y-11),clock,15,Color.WHITE,w,HORIZONTAL_ALIGNMENT_RIGHT)

func pick(list: VBoxContainer, title: String, key: String, current: Variant, values: Array) -> void:
	var name := Ecran.label(title,14,Color(1,1,1,0.75))
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	list.add_child(name)
	var row := Ecran.flow()
	row.alignment = FlowContainer.ALIGNMENT_BEGIN
	for v in values: row.add_child(Ecran.button(v[1],func(): game.choose(key,v[0]); settings(),v[0] == current))
	list.add_child(row)

func settings() -> void:
	var list := open_sheet(Ecran.T("Réglages du jeu"))
	pick(list,Ecran.T("Skieur"),"avatar",game.game.option("avatar","alpine"),Ecran.AVATARS.map(func(a): return [a,Ecran.avatar_title(a)]))
	pick(list,Ecran.T("Météo"),"sky",game.game.option("sky","clear"),[["clear",Ecran.T("Éclaircies")],["evening",Ecran.T("Lumière du soir")],["snow",Ecran.T("Neige")]])
	for row in [[Ecran.T("Son"),"sound"],[Ecran.T("Musique"),"music"]]:
		var c := CheckButton.new()
		c.text = row[0]
		c.button_pressed = game.game.option(row[1],true)
		c.disabled = row[1] == "music" and not game.game.option("sound",true)
		c.custom_minimum_size.y = 44
		c.focus_mode = FOCUS_NONE
		c.toggled.connect(func(on): game.choose(row[1],on); settings())
		list.add_child(c)

func movie() -> void:
	var list := open_sheet(Ecran.T("Créer la vidéo"))
	for row in [[Ecran.T("Extrait le plus rapide, 20 s"),false],[Ecran.T("Descente entière"),true]]:
		list.add_child(Ecran.button(row[0],func(): close_sheet(); game.film(row[1]),not row[1]))
	list.add_child(Ecran.label(Ecran.T("Gardez Skiomigo ouvert pendant la création des images en 3D."),13,Color(1,1,1,0.75),true))
