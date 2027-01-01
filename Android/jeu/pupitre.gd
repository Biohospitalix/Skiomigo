class_name Pupitre
extends Feuille
## Commandes et affichage de la dameuse. Toutes les tailles sont en points (dp). Portage de GroomView.
const KNOB := 58.0
var game: Dameuse
var header := HBoxContainer.new()
var wheel := Rect2()
var stick := Rect2()
var blade := Rect2()
## Doigt qui tient chaque commande, -1 si libre.
var turning := -1
var pulling := -1

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var look := Theme.new()
	look.default_font = Ecran.bold()
	look.default_font_size = 15
	theme = look
	add_child(header)
	resized.connect(arrange)
	refresh()

func arrange() -> void:
	measure()
	header.position = safe.position+Vector2(6,0)
	header.size = Vector2(safe.size.x-12,46)
	stick = Rect2(safe.end.x-14-74,safe.end.y-12-190,74,190)
	wheel = Rect2(safe.position.x+14,safe.end.y-12-96,172,96)
	blade = Rect2(stick.position.x-78,safe.end.y-18-54,66,54)
	release()
	queue_redraw()

func refresh() -> void:
	for c in header.get_children(): header.remove_child(c); c.queue_free()
	header.add_child(Ecran.icon("close",Ecran.T("Fermer"),game.quit))
	var title := Ecran.label(game.game.order.groom.get("name",""),16)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.size_flags_vertical = SIZE_SHRINK_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(title)
	if game.ready_to_drive:
		header.add_child(Ecran.icon("settings",Ecran.T("Réglages du jeu"),settings))
		header.add_child(Ecran.icon("map",Ecran.T("Plan"),choose))
	arrange()

func release() -> void:
	turning = -1; pulling = -1
	if game: game.steer = 0

# Conduite : chaque pouce garde sa commande tant qu'il reste posé.
func _unhandled_input(event: InputEvent) -> void:
	if not game.ready_to_drive or sheet: return
	if event is InputEventScreenTouch:
		if event.pressed:
			if wheel.grow(10).has_point(event.position): turning = event.index; turn(event.position.x)
			elif stick.grow(8).has_point(event.position): pulling = event.index; pull(event.position.y)
			elif blade.grow(6).has_point(event.position): game.tiller = not game.tiller
		elif event.index == turning: turning = -1; game.steer = 0
		elif event.index == pulling: pulling = -1
	elif event is InputEventScreenDrag:
		if event.index == turning: turn(event.position.x)
		elif event.index == pulling: pull(event.position.y)
	queue_redraw()

func turn(x: float) -> void: game.steer = clampf((x-wheel.get_center().x)/(wheel.size.x/2-34),-1,1)
## Le levier reste où on le laisse, avec un cran au point mort.
func pull(y: float) -> void:
	var d := stick.position.y+stick.size.y*0.68-y
	var v := clampf(d/(travel(true) if d > 0 else travel(false)),-1,1)
	game.lever = 0.0 if absf(v) < 0.12 else v
func travel(up: bool) -> float: return stick.size.y*(0.68 if up else 0.32)-KNOB/2-6

func pill(rect: Rect2, color := Color(Ecran.INK,0.66), radius := 20.0) -> void: draw_style_box(Ecran.flat(color,radius),rect)
func text(at: Vector2, value: String, font_size: int, color := Color.WHITE, room := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Ecran.bold(),at,value,align,room,font_size,color)
func wide(value: String, font_size: int) -> float: return Ecran.bold().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
func middle(y: float, value: String, font_size: int, color: Color, fill: Color) -> void:
	var w := minf(wide(value,font_size)+28,safe.size.x-24)
	pill(Rect2(safe.get_center().x-w/2,y,w,font_size*1.3+14),fill,16)
	text(Vector2(safe.get_center().x-w/2+6,y+8+font_size),value,font_size,color,w-12,HORIZONTAL_ALIGNMENT_CENTER)

func _draw() -> void:
	if not game.ready_to_drive:
		draw_rect(Rect2(Vector2.ZERO,size),Ecran.INK)
		middle(size.y/2,Ecran.T("Pas de piste à damer ici.") if game.failed else Ecran.T("Préparation de la dameuse"),16,Color.WHITE,Color(1,1,1,0.1))
		return
	veil(safe.position.y+50,0.66)
	var s := game.state
	# Piste sous la fraise et part damée.
	var bar := Rect2(safe.position+Vector2(12,54),Vector2(safe.size.x-24,40))
	pill(bar)
	var area := decimal("%.2f ha" % s[Dameuse.V.HECTARES])
	var right := bar.end.x-14-wide(area,14)
	text(Vector2(right,bar.position.y+25),area,14,Color(1,1,1,0.85))
	var at := int(s[Dameuse.V.GROUP])
	if at >= 0:
		var group: Dictionary = game.groups[at]
		dot(bar.position+Vector2(21,20),group.difficulty)
		var share := "%d %%" % roundi(s[Dameuse.V.SHARE]*100)
		right -= 10+wide("100 %",15)
		text(Vector2(right,bar.position.y+25),share,15)
		var name: String = title(group)
		var left := bar.position.x+36
		var room := minf(wide(name,15)+2,right-left-70)
		var line := TextLine.new()
		line.add_string(name,Ecran.bold(),15)
		line.width = room
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.draw(get_canvas_item(),Vector2(left,bar.position.y+20-line.get_size().y/2))
		var track := Rect2(left+room+10,bar.position.y+18,right-left-room-20,4)
		draw_rect(track,Color(1,1,1,0.25))
		draw_rect(Rect2(track.position,Vector2(track.size.x*clampf(s[Dameuse.V.SHARE],0,1),4)),Ecran.LIME)
	else: text(bar.position+Vector2(14,25),Ecran.T("Hors piste"),15)
	var notice := int(s[Dameuse.V.NOTICE])
	if game.finished: middle(bar.end.y+10,game.finished,17,Ecran.INK,Ecran.LIME)
	elif notice > 0: middle(bar.end.y+8,[Ecran.T("Trop vite : la neige reste grossière"),Ecran.T("Trop raide : les chenilles patinent"),Ecran.T("Hors piste : rien ne compte ici")][notice-1],13,Ecran.ORANGE,Color(Ecran.INK,0.72))
	# Volant.
	var rim := Ecran.flat(Color(Ecran.INK,0.55),48)
	rim.set_border_width_all(1); rim.border_color = Color(1,1,1,0.25)
	draw_style_box(rim,wheel)
	var c := wheel.get_center()
	Icone.draw(self,"less",Vector2(wheel.position.x+10,c.y-11),22,Color(1,1,1,0.7))
	Icone.draw(self,"more",Vector2(wheel.end.x-32,c.y-11),22,Color(1,1,1,0.7))
	var knob := c+Vector2(game.steer*(wheel.size.x/2-34),0)
	draw_circle(knob,31,Ecran.LIME,true,-1,true)
	Icone.draw(self,"left",knob-Vector2(20,9),18,Ecran.INK)
	Icone.draw(self,"right",knob-Vector2(-2,9),18,Ecran.INK)
	# Levier d'avance.
	rim.set_corner_radius_all(37)
	draw_style_box(rim,stick)
	var zero := stick.position.y+stick.size.y*0.68
	c.x = stick.get_center().x
	draw_rect(Rect2(c.x-17,zero-1,34,2),Color(1,1,1,0.5))
	Icone.draw(self,"schuss",Vector2(c.x-9,stick.position.y+6),18,Color(1,1,1,0.6))
	var v := game.lever
	var ball := Vector2(c.x,zero-v*travel(v > 0))
	draw_circle(ball,KNOB/2,Ecran.ORANGE if v < 0 else Ecran.LIME,true,-1,true)
	text(ball+Vector2(-29,6),Ecran.T("AR") if v < 0 else "0" if v == 0 else Ecran.T("AV"),16,Ecran.INK,KNOB,HORIZONTAL_ALIGNMENT_CENTER)
	# Fraise, vitesse et pente.
	pill(blade,Ecran.LIME if game.tiller else Color(Ecran.INK,0.6),16)
	var ink := Ecran.INK if game.tiller else Color.WHITE
	Icone.draw(self,"lower" if game.tiller else "raise",Vector2(blade.get_center().x-11,blade.position.y+7),22,ink)
	text(Vector2(blade.position.x,blade.end.y-9),Ecran.T("Fraise"),11,ink,blade.size.x,HORIZONTAL_ALIGNMENT_CENTER)
	var gauge := Rect2(blade.position.x-6,blade.position.y-58,78,48)
	pill(gauge,Color(Ecran.INK,0.6),12)
	text(gauge.position+Vector2(0,20),"%d km/h" % roundi(absf(s[Dameuse.V.SPEED])*3.6),15,Color.WHITE,78,HORIZONTAL_ALIGNMENT_CENTER)
	text(gauge.position+Vector2(0,39),"%d %%" % roundi(absf(s[Dameuse.V.GRADE])*100),13,Color(1,1,1,0.85),78,HORIZONTAL_ALIGNMENT_CENTER)

func dot(at: Vector2, difficulty: String) -> void:
	draw_circle(at,7,Color(1,1,1,0.8),true,-1,true)
	draw_circle(at,6,Decor.GRADES.get(difficulty,Decor.GRADES.other),true,-1,true)
func decimal(value: String) -> String: return value if game.game.order.lang == "en" else value.replace(".",",")
static func title(group: Dictionary) -> String: return group.name if group.name else Ecran.T("Piste sans nom")

func waiting(on: bool) -> void: game.hold(on)

func settings() -> void:
	var list := open_sheet(Ecran.T("Réglages du jeu"))
	var c := CheckButton.new()
	c.text = Ecran.T("Son")
	c.button_pressed = game.game.option("sound",true)
	c.custom_minimum_size.y = 44
	c.focus_mode = FOCUS_NONE
	c.toggled.connect(func(on):
		game.game.saved.set_value("jeu","sound",on)
		game.game.saved.save("user://jeu/reglages.cfg"))
	list.add_child(c)
	list.add_child(Ecran.button(Ecran.T("Recommencer le domaine"),confirm))

func confirm() -> void:
	var list := open_sheet(Ecran.T("Recommencer le domaine ?"))
	list.add_child(Ecran.label(Ecran.T("Toute la neige damée ici redevient intacte."),14,Color.WHITE,true))
	var row := Ecran.flow()
	row.add_child(Ecran.button(Ecran.T("Annuler"),close_sheet))
	row.add_child(Ecran.button(Ecran.T("Recommencer"),func(): game.restart(); close_sheet(),true))
	list.add_child(row)

## Plan du domaine et liste des pistes, pour rejoindre l'une d'elles.
func choose() -> void:
	game.learn_groups()
	var tall := safe.size.y-12
	var list := open_sheet(Ecran.T("Rejoindre une piste"),tall)
	var map := Domaine.new()
	map.game = game
	map.custom_minimum_size.y = tall*(0.42 if size.y > size.x else 0.3)
	list.add_child(map)
	var picked := VBoxContainer.new()
	list.add_child(picked)
	map.chosen.connect(func(group):
		for c in picked.get_children(): c.queue_free()
		if group >= 0: picked.add_child(row(group,true)))
	var head := HBoxContainer.new()
	var name := Ecran.label(Ecran.T("Pistes"),15)
	name.size_flags_horizontal = SIZE_EXPAND_FILL
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.add_child(name)
	head.add_child(Ecran.label(decimal("%.1f %%" % (game.total*100)),15,Ecran.LIME))
	list.add_child(head)
	var roll := ScrollContainer.new()
	roll.size_flags_vertical = SIZE_EXPAND_FILL
	roll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation",6)
	roll.add_child(rows)
	list.add_child(roll)
	var order := []
	for i in game.groups.size(): if game.groups[i].name: order.append(i)
	order.sort_custom(func(a,b): return game.groups[a].name.naturalnocasecmp_to(game.groups[b].name) < 0)
	for i in order: rows.add_child(row(i,false))

func row(i: int, lit: bool) -> Button:
	var group: Dictionary = game.groups[i]
	var b := Ecran.button("",func(): game.join(i); close_sheet(),false,52)
	Ecran.dress(b,lit,14)
	b.mouse_filter = MOUSE_FILTER_PASS
	b.accessibility_name = title(group)
	var ink := Ecran.INK if lit else Color.WHITE
	b.draw.connect(func():
		b.draw_circle(Vector2(20,26),7,Color(1,1,1,0.8),true,-1,true)
		b.draw_circle(Vector2(20,26),6,Decor.GRADES.get(group.difficulty,Decor.GRADES.other),true,-1,true)
		var room := b.size.x-120
		b.draw_string(Ecran.bold(),Vector2(38,23),title(group),HORIZONTAL_ALIGNMENT_LEFT,room,15,ink)
		b.draw_string(Ecran.bold(),Vector2(38,42),"%d m" % roundi(group.length),HORIZONTAL_ALIGNMENT_LEFT,room,13,Color(ink,0.7))
		b.draw_string(Ecran.bold(),Vector2(b.size.x-82,32),"%d %%" % roundi(group.share*100),HORIZONTAL_ALIGNMENT_RIGHT,46,14,ink)
		Icone.draw(b,"more",Vector2(b.size.x-32,15),22,ink))
	return b
