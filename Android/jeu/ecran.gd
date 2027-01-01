class_name Ecran
extends Control
## Commandes et textes du jeu. Toutes les tailles sont en points (dp).
const INK := Color(0,0.145,0.09)
const PINE := Color(0,0.22,0.12)
const LIME := Color(0.885,0.99,0.19)
const ORANGE := Color(1,0.62,0.04)
const MEDALS := [["Médaille d’or",Color(1,0.8,0.2),1.04,0.95],["Médaille d’argent",Color(0.82,0.87,0.93),1.14,0.72],["Médaille de bronze",Color(0.87,0.56,0.33),1.32,0.45]]
const AVATARS := ["alpine","telemark","monoski","snowboard"]
static var words := {}
static var heavy: Font
var game: Jeu
var hud := Tableau.new()
var header := HBoxContainer.new()
var panel := PanelContainer.new()
var scroll := ScrollContainer.new()
## Les boutons restent visibles quand le reste du panneau défile.
var footer := VBoxContainer.new()
var content := VBoxContainer.new()
var message := Label.new()
var sheet: Control
var safe := Rect2()
var card := PanelContainer.new()
var card_step := -2
var card_state := PackedFloat64Array()

static func modes() -> Array: return [["arrows",T("Deux flèches"),"swap"],["slide",T("1 pouce"),"thumb"],["stick",T("Joystick"),"stick"],["tilt",T("Inclinaison"),"phone"],["lanes",T("Arcade"),"branch"]]
static func faster(mode: String) -> String:
	return T("Accélérer : tenez +, le skieur passe en schuss complet.") if mode == "stick" else T("Accélérer : ne freinez pas et tournez doucement, le skieur file en schuss.")
static func skidding(mode: String) -> String:
	match mode:
		"arrows": return T("Tenez une flèche, puis posez l’autre pouce : les skis partent en travers.")
		"stick": return T("Tournez et appuyez sur − : les skis partent en travers.")
		"tilt": return T("Penchez le téléphone et touchez l’écran : les skis partent en travers.")
	return T("Tournez et glissez vers le bas : les skis partent en travers.")
static func braking(mode: String) -> String:
	match mode:
		"arrows": return T("Posez les deux pouces en même temps.")
		"stick": return T("Tout droit, appuyez sur −.")
		"tilt": return T("Tout droit, touchez l’écran.")
	return T("Tout droit, glissez vers le bas.")
static func T(text: String) -> String: return words.get(text,text)
static func F(text: String, values: Array) -> String:
	for i in values.size():
		var mark := "%"+str(i+1)+"$lld"
		if text.contains(mark): text = text.replace(mark,str(values[i])); continue
		var at := text.find("%lld")
		if at >= 0: text = text.substr(0,at)+str(values[i])+text.substr(at+4)
	return text
static func bold() -> Font:
	if not heavy:
		var base := SystemFont.new()
		base.font_names = PackedStringArray(["Roboto","sans-serif"])
		base.font_weight = 800
		var fixed := FontVariation.new()
		fixed.base_font = base
		fixed.opentype_features = {"tnum": 1}
		heavy = fixed
	return heavy
static func time(t: float) -> String:
	var n := roundi(t*100)
	return "%d:%02d.%02d" % [n/6000,n/100%60,n%100]
static func gap(t: float) -> String: return ("−" if t < 0 else "+")+"%.2f" % absf(t)
static func event_title(event: String) -> String:
	match event:
		"free": return T("Ski libre")
		"slalom": return T("Slalom")
		"superg": return T("Super-G")
		"downhill": return T("Course de descente")
	return T("Géant")
static func snow_title(snow: String) -> String:
	match snow:
		"powder": return T("Poudreuse")
		"moguls": return T("Bosses")
	return T("Damée")
static func avatar_title(style: String) -> String:
	match style:
		"telemark": return T("Télémark")
		"monoski": return T("Monoski")
		"snowboard": return T("Surf")
	return T("Alpin")
static func medal_title(i: int) -> String: return [T("Médaille d’or"),T("Médaille d’argent"),T("Médaille de bronze")][i]
static func threshold(points: float, i: int) -> int: return int(points*MEDALS[i][3]/10)*10

static func flat(color: Color, radius := 22.0, x := 12.0, y := 8.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(int(radius))
	s.corner_detail = 12
	s.content_margin_left = x; s.content_margin_right = x; s.content_margin_top = y; s.content_margin_bottom = y
	return s

static func label(text: String, size := 14, color := Color.WHITE, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",color)
	if wrap: l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

static func button(text: String, action: Callable, chosen := false, tall := 44.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(44,tall)
	b.focus_mode = Control.FOCUS_NONE
	dress(b,chosen,tall/2)
	b.pressed.connect(action)
	return b

static func dress(b: Button, chosen: bool, radius: float) -> void:
	var fill := LIME if chosen else Color(1,1,1,0.13)
	for state in ["normal","hover","disabled"]: b.add_theme_stylebox_override(state,flat(fill,radius,14,6))
	b.add_theme_stylebox_override("pressed",flat(fill.darkened(0.2),radius,14,6))
	for state in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color"]: b.add_theme_color_override(state,INK if chosen else Color.WHITE)
	b.add_theme_font_size_override("font_size",15)

## Bouton dessiné, avec son nom pour TalkBack.
static func icon(kind: String, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.flat = true
	b.custom_minimum_size = Vector2(44,44)
	b.focus_mode = Control.FOCUS_NONE
	b.accessibility_name = title
	b.pressed.connect(action)
	second(b,action)
	b.draw.connect(func(): Icone.draw(b,kind,(b.size-Vector2(22,22))/2,22,Color.WHITE))
	return b

## Un pouce tient déjà une flèche : Godot n'envoie la souris émulée que pour le premier doigt.
static func second(b: Button, action: Callable) -> void:
	b.gui_input.connect(func(event): if event is InputEventScreenTouch and event.index > 0 and not event.pressed and not event.canceled: action.call())

## Ligne d'icône et texte.
static func tag(kind: String, text: String, color := Color.WHITE, size := 14) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",4)
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(size+4,size+4)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.draw.connect(func(): Icone.draw(mark,kind,Vector2.ZERO,size+4,color))
	row.add_child(mark)
	row.add_child(label(text,size,color))
	return row

static func flow(gap_x := 8) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation",gap_x)
	row.add_theme_constant_override("v_separation",6)
	return row

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var look := Theme.new()
	look.default_font = bold()
	look.default_font_size = 15
	theme = look
	hud.ecran = self
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(hud)
	add_child(header)
	panel.add_theme_stylebox_override("panel",flat(Color(INK,0.95),22,14,14))
	content.add_theme_constant_override("separation",10)
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(content)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",10)
	stack.add_child(scroll)
	stack.add_child(footer)
	panel.add_child(stack)
	add_child(panel)
	card.add_theme_stylebox_override("panel",flat(Color(INK,0.74),16,12,8))
	card.mouse_filter = MOUSE_FILTER_IGNORE
	card.visible = false
	add_child(card)
	card.minimum_size_changed.connect(func(): place_card.call_deferred())
	message.add_theme_font_size_override("font_size",16)
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	message.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(message)
	resized.connect(func():
		if game.playing(): game.pause()
		arrange())
	content.minimum_size_changed.connect(arrange)
	footer.minimum_size_changed.connect(arrange)

## Encoche et barres système, converties en points.
func margins() -> void:
	var scale := get_window().content_scale_factor
	var area := Rect2(DisplayServer.get_display_safe_area())
	var full := Vector2(get_window().size)
	safe = Rect2(area.position/scale,area.size/scale) if area.size.x > 0 and area.size.x <= full.x else Rect2(Vector2.ZERO,size)
	# La barre de gestes est dessinée par-dessus le jeu.
	safe.size.y = minf(safe.size.y,size.y-safe.position.y-(20 if size.y > size.x else 12))

func arrange() -> void:
	margins()
	header.position = safe.position+Vector2(6,0)
	header.size = Vector2(safe.size.x-12,46)
	var wide := minf(510,safe.size.x-16)
	content.custom_minimum_size.x = wide-28
	scroll.visible = content.get_child_count() > 0
	var fixed := 28+footer.get_combined_minimum_size().y+(10 if scroll.visible else 0)
	var tall := minf(content.get_combined_minimum_size().y+fixed,safe.size.y-62)
	scroll.custom_minimum_size = Vector2(wide-28,tall-fixed)
	panel.size = Vector2(wide,tall)
	panel.position = Vector2(safe.position.x+(safe.size.x-wide)/2,safe.end.y-tall-8)
	place_card()

func place_card() -> void:
	var low := size.y < 500
	var wide := minf(460,safe.size.x-(250 if low else 16))
	card.size = Vector2(wide,0)
	card.position = Vector2(safe.position.x+(240.0 if low else (safe.size.x-wide)/2),safe.position.y+(58 if low else 170))

## Consigne du tutoriel : une phrase, son avancement et de quoi passer.
func teach(now: PackedFloat64Array) -> void:
	card.visible = now.size() > 0
	card_state = now
	if now.is_empty(): card_step = -2; return
	if int(now[0]) != card_step: card_step = int(now[0]); fill_card(int(now[2]))
	for bar in card.find_children("*","Control",true,false): if bar.has_meta("bar"): bar.queue_redraw()

func fill_card(count: int) -> void:
	clear(card)
	var mode := game.steering()
	var title := T("Bravo, à vous de jouer !")
	var detail := ""
	match card_step:
		0:
			title = T("Changer de ligne") if mode == "lanes" else T("Virage carvé")
			match mode:
				"arrows": detail = T("Tenez la flèche gauche, puis la droite. La vitesse reste.")
				"tilt": detail = T("Penchez le téléphone à gauche, puis à droite. La vitesse reste.")
				"lanes": detail = T("Balayez à gauche, puis à droite.")
				_: detail = T("Glissez le pouce à gauche, puis à droite. La vitesse reste.")
		1:
			title = T("Virage en schuss")
			detail = T("Gardez + appuyé et tournez doucement : le skieur reste groupé et file.") if mode == "stick" else T("Tournez doucement, sans insister : le skieur reste groupé et file.")
		2: title = T("Virage dérapé"); detail = skidding(mode)
		3: title = T("Freiner"); detail = braking(mode)
		4: title = T("Figure"); detail = T("Prenez un tremplin. Dès que vous volez, appuyez à gauche ou à droite : 360 !")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",10)
	row.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation",3)
	words.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(words)
	for t in [[title,15,LIME],[detail,13,Color.WHITE]]:
		if t[0] == "": continue
		var l := label(t[0],t[1],t[2],true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		words.add_child(l)
	if card_step >= 0:
		var bar := Control.new()
		bar.custom_minimum_size.y = 6
		bar.mouse_filter = MOUSE_FILTER_IGNORE
		bar.set_meta("bar",true)
		bar.draw.connect(func():
			if card_state.is_empty(): return
			var one := (bar.size.x-4*(count-1))/count
			for i in count:
				var share := 1.0 if i < card_state[1] else clampf(card_state[3],0,1) if i == int(card_state[1]) else 0.0
				bar.draw_rect(Rect2(i*(one+4),1,one,4),Color(1,1,1,0.25))
				bar.draw_rect(Rect2(i*(one+4),1,one*share,4),LIME))
		words.add_child(bar)
		var pass_by := button(T("Passer"),game.skip)
		pass_by.size_flags_vertical = SIZE_SHRINK_CENTER
		second(pass_by,game.skip)
		row.add_child(pass_by)
	place_card()

func back() -> bool:
	if not sheet: return false
	close_sheet()
	return true

func close_sheet() -> void:
	if sheet: sheet.queue_free()
	sheet = null

func clear(box: Node) -> void:
	for c in box.get_children(): box.remove_child(c); c.queue_free()

func refresh() -> void:
	if not is_node_ready(): return
	var busy := game.playing() or game.countdown >= 0
	clear(header)
	header.add_child(icon("close",T("Fermer"),func(): game.pause(); game.ski.leave()))
	var middle := VBoxContainer.new()
	middle.size_flags_horizontal = SIZE_EXPAND_FILL
	middle.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_theme_constant_override("separation",-2)
	middle.mouse_filter = MOUSE_FILTER_IGNORE
	header.add_child(middle)
	var runs: Array = game.order.get("runs",[])
	if not runs.is_empty():
		var run: Dictionary = runs[game.index]
		if runs.size() > 1:
			var pick := Button.new()
			pick.flat = true
			pick.text = F(T("Descente %lld/%lld"),[game.index+1,runs.size()])+("" if busy else "  ▾")
			pick.add_theme_font_size_override("font_size",12)
			pick.disabled = busy
			pick.pressed.connect(choose_run)
			middle.add_child(pick)
		var title := label(run.name,16)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var dot := Control.new()
		dot.custom_minimum_size = Vector2(12,12)
		dot.size_flags_vertical = SIZE_SHRINK_CENTER
		dot.draw.connect(func():
			dot.draw_circle(Vector2(6,6),6,Color(1,1,1,0.8),true,-1,true)
			dot.draw_circle(Vector2(6,6),5,Decor.GRADES.get(run.difficulty,Decor.GRADES.other),true,-1,true))
		if run.name != "":
			title.custom_minimum_size.x = minf(safe.size.x-190,bold().get_string_size(run.name,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+2)
			row.add_child(dot); row.add_child(title)
			middle.add_child(row)
	if busy:
		header.add_child(icon("replay",T("Rejouer"),game.start))
		header.add_child(icon("pause",T("Pause"),game.pause))
	else:
		header.add_child(icon("settings",T("Réglages du jeu"),settings))
	message.text = T("Tracé GPS insuffisant") if game.failed else "" if game.ready_to_play else "···"
	panel.visible = not busy and game.ready_to_play
	if panel.visible: controls()
	hud.queue_redraw()
	arrange()

func medals() -> HFlowContainer:
	var row := flow(16)
	for i in 3:
		var text := str(threshold(game.reference[1],i)) if game.jumping() else time(game.reference[0]*MEDALS[i][2])
		var item := tag("medal",text,Color.WHITE,13)
		clear_mark(item,MEDALS[i][1])
		item.accessibility_name = medal_title(i)
		row.add_child(item)
	# Garder la place pendant le calcul pour ne pas faire sauter le panneau.
	row.modulate.a = 1.0 if game.reference[0] > 0 else 0.0
	return row

func clear_mark(row: HBoxContainer, color: Color) -> void:
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(18,18)
	mark.size_flags_vertical = SIZE_SHRINK_CENTER
	mark.draw.connect(func(): Icone.draw(mark,"medal",Vector2.ZERO,18,color))
	var old := row.get_child(0)
	row.remove_child(old); old.queue_free()
	row.add_child(mark); row.move_child(mark,0)

func controls() -> void:
	clear(content)
	var course := game.course
	var done := game.finished()
	var fresh: bool = game.state[Jeu.V.DISTANCE] == 0
	if done: finish()
	elif fresh:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",8)
		for style in AVATARS:
			var chosen: bool = style == game.option("avatar","alpine")
			var b := button("",game.choose.bind("avatar",style),chosen,64)
			dress(b,chosen,14)
			b.size_flags_horizontal = SIZE_EXPAND_FILL
			b.accessibility_name = avatar_title(style)
			var ink := INK if chosen else Color.WHITE
			b.draw.connect(func():
				Icone.draw(b,style,Vector2(b.size.x/2-15,7),30,ink)
				b.draw_string(bold(),Vector2(0,55),avatar_title(style),HORIZONTAL_ALIGNMENT_CENTER,b.size.x,12,ink))
			row.add_child(b)
		content.add_child(row)
		if course.snows.size() > 1:
			var covers := HBoxContainer.new()
			covers.add_theme_constant_override("separation",6)
			for snow in course.snows:
				var chosen: bool = snow == course.snow
				var b := button("",game.choose.bind("snow",snow),chosen,44)
				b.size_flags_horizontal = SIZE_EXPAND_FILL
				b.accessibility_name = snow_title(snow)
				var ink := INK if chosen else Color.WHITE
				b.draw.connect(func():
					var wide := bold().get_string_size(snow_title(snow),HORIZONTAL_ALIGNMENT_LEFT,-1,14).x
					var x := (b.size.x-wide-23)/2
					Icone.draw(b,snow,Vector2(x,13),18,ink)
					b.draw_string(bold(),Vector2(x+23,27),snow_title(snow),HORIZONTAL_ALIGNMENT_LEFT,-1,14,ink))
				covers.add_child(b)
			content.add_child(covers)
		if course.snow == "groomed":
			var events := flow()
			for event in course.events: events.add_child(button(event_title(event),game.choose.bind("event",event),event == course.event))
			content.add_child(events)
		if course.jumps > 0:
			var goals := HBoxContainer.new()
			goals.alignment = BoxContainer.ALIGNMENT_CENTER
			for g in [["time",T("Chrono")],["jumps",T("Sauts")]]:
				var b := button(g[1],game.choose.bind("goal",g[0]),(g[0] == "jumps") == game.jumping())
				b.size_flags_horizontal = SIZE_EXPAND_FILL
				goals.add_child(b)
			content.add_child(goals)
		mode_picker(content,func(): game.ecran.refresh())
		var tip := label(faster(game.steering()),13,LIME,true)
		content.add_child(tip)
		if game.option("training",false): content.add_child(label(T("Entraînement : vitesse limitée, piquets sans chute, hors Top 10."),13,LIME,true))
		content.add_child(label(T("Arrivez en schuss et faites le geste de frein sur la bosse ou le tremplin. Jouez à l’arrêt.") if game.jumping() else
			T("Passez par les creux et tournez sur les crêtes. Trop vite tout droit, les bosses vous renvoient en l’air.") if course.snow == "moguls" else
			T("La neige profonde freine et les skis tournent moins court. Gardez de l’élan.") if course.snow == "powder" else
			T("Aucune porte, choisissez votre ligne. Jouez à l’arrêt.") if course.event == "free" else
			T("Porte manquée : 3 s. Piquet ou fanion touché : chute ! Jouez à l’arrêt."),13,Color.WHITE,true))
		content.add_child(medals())
	if game.best > 0:
		var row := flow()
		row.add_child(tag("trophy",T("Record")+"  "+(F(T("%lld pts"),[int(game.best)]) if game.jumping() else time(game.best)),LIME,15))
		content.add_child(row)
	var actions := flow()
	if fresh and not done:
		var gestures := button("       "+T("Tous les gestes"),guide,false,46)
		gestures.draw.connect(func(): Icone.draw(gestures,"cap" if game.option("training",false) else "pad",Vector2(12,12),22,Color.WHITE))
		actions.add_child(gestures)
	var go := button(T("Rejouer") if done else T("Démarrer") if fresh else T("Reprendre"),game.start if done or fresh else game.resume,true,46)
	go.custom_minimum_size.x = 120
	actions.add_child(go)
	if done and game.index+1 < game.order.runs.size(): actions.add_child(button(T("Descente suivante"),game.select.bind(game.index+1)))
	# Pistes publiques seulement. Une trace GPS personnelle ne quitte pas l'appareil.
	if done and course.named and game.ranked(): actions.add_child(button(T("Top 10"),top10))
	if not done and not fresh: actions.add_child(button(T("Rejouer"),game.restart))
	clear(footer)
	footer.add_child(actions)
	scroll.scroll_vertical = 0

func finish() -> void:
	var s := game.state
	var jumping := game.jumping()
	for i in 3:
		if game.reference[0] <= 0: break
		if (jumping and s[Jeu.V.POINTS] > 0 and s[Jeu.V.POINTS] >= threshold(game.reference[1],i)) or (not jumping and s[Jeu.V.TOTAL] <= game.reference[0]*MEDALS[i][2]):
			var row := flow()
			row.add_child(tag("medal",medal_title(i),MEDALS[i][1],17))
			content.add_child(row)
			break
	content.add_child(label(F(T("%lld pts"),[int(s[Jeu.V.POINTS])]) if jumping else time(s[Jeu.V.TOTAL]),44))
	var row := flow(12)
	if not game.ghost.is_empty() and not jumping:
		var d: float = s[Jeu.V.TOTAL]-game.ghost.time
		row.add_child(label(gap(d),15,LIME if d < 0 else ORANGE))
	var missed := int(s[Jeu.V.PASSED]-s[Jeu.V.SCORE])
	if game.course.event == "free": row.add_child(label(T("Ski libre"),15))
	elif missed == 0: row.add_child(label(T("Sans faute"),15,LIME))
	else: row.add_child(tag("missed",str(missed)+(" × −50" if jumping else " × 3 s"),ORANGE,15))
	if s[Jeu.V.FALLS] > 0: row.add_child(tag("fall",str(int(s[Jeu.V.FALLS])),ORANGE,15))
	if game.course.jumps > 0: row.add_child(tag("jump",str(int(s[Jeu.V.JUMPS])),Color.WHITE,15))
	row.add_child(tag("speed",str(int(s[Jeu.V.TOP]*3.6))+" km/h",Color.WHITE,15))
	content.add_child(row)
	if game.record_broken: content.add_child(label(T("Nouveau record"),17,LIME))
	content.add_child(medals())

## Feuille au-dessus du jeu, fermée par la croix ou le retour Android.
func open_sheet(title: String) -> VBoxContainer:
	close_sheet()
	var cover := ColorRect.new()
	cover.color = Color(0,0,0,0.55)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var wide := minf(510,safe.size.x-16)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel",flat(INK,22,16,12))
	var roll := ScrollContainer.new()
	roll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	roll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = wide-32
	list.add_theme_constant_override("separation",10)
	roll.add_child(list)
	box.add_child(roll)
	cover.add_child(box)
	add_child(cover)
	sheet = cover
	var top := HBoxContainer.new()
	var name := label(title,18)
	name.size_flags_horizontal = SIZE_EXPAND_FILL
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	top.add_child(name)
	top.add_child(icon("close",T("Fermer"),close_sheet))
	list.add_child(top)
	var fit := func():
		if not is_instance_valid(box): return
		var tall := minf(list.get_combined_minimum_size().y+24,safe.size.y-16)
		roll.custom_minimum_size = Vector2(wide-32,tall-24)
		box.size = Vector2(wide,tall)
		box.position = Vector2(safe.position.x+(safe.size.x-wide)/2,safe.end.y-tall-8)
	list.minimum_size_changed.connect(fit)
	fit.call_deferred()
	return list

func choice(list: VBoxContainer, title: String, key: String, current: Variant, values: Array, again: Callable) -> void:
	var name := label(title,14,Color(1,1,1,0.75))
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	list.add_child(name)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation",8)
	row.add_theme_constant_override("v_separation",8)
	for v in values:
		row.add_child(button(v[1],func():
			game.choose(key,v[0])
			again.call(),v[0] == current))
	list.add_child(row)

## Les cinq commandes, du plus simple à l'arcade.
func mode_picker(list: VBoxContainer, done: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",6)
	for m in modes():
		if m[0] == "tilt" and not game.has_sensor(): continue
		var chosen: bool = m[0] == game.steering()
		var b := button("",func(): game.choose("controls",m[0]); done.call(),chosen,56)
		dress(b,chosen,14)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.accessibility_name = m[1]
		var ink := INK if chosen else Color.WHITE
		b.draw.connect(func():
			Icone.draw(b,m[2],Vector2(b.size.x/2-11,7),22,ink)
			var size := 11
			while size > 7 and bold().get_string_size(m[1],HORIZONTAL_ALIGNMENT_LEFT,-1,size).x > b.size.x-6: size -= 1
			b.draw_string(bold(),Vector2(0,47),m[1],HORIZONTAL_ALIGNMENT_CENTER,b.size.x,size,ink))
		row.add_child(b)
	list.add_child(row)

func advice(list: VBoxContainer, kind: String, title: String, detail: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",12)
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(30,30)
	mark.draw.connect(func(): Icone.draw(mark,kind,Vector2(2,0),26,LIME))
	row.add_child(mark)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation",1)
	for t in [[title,16,Color.WHITE],[detail,14,Color(1,1,1,0.85)]]:
		var l := label(t[0],t[1],t[2],true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		words.add_child(l)
	row.add_child(words)
	list.add_child(row)

## Choix de la commande, et ce que chaque geste fait avec elle.
func guide() -> void:
	var list := open_sheet(T("Commandes et gestes"))
	var mode := game.steering()
	mode_picker(list,guide)
	var summary := T("Un pouce de chaque côté de l’écran. Le plus simple pour commencer.")
	var carve := T("Tenez une flèche. La courbe se serre et la vitesse reste.")
	match mode:
		"slide": summary = T("Posez un pouce n’importe où et glissez pour orienter les skis.")
		"stick": summary = T("Pouce gauche pour orienter les skis, pouce droit sur − et +.")
		"tilt": summary = T("Penchez le téléphone pour tourner. Votre tenue au départ sert de repère."); carve = T("Penchez le téléphone et tenez. La courbe se serre et la vitesse reste.")
		"lanes": summary = T("Trois lignes, le skieur y va tout seul. Hors Top 10."); carve = T("Balayez ou touchez un côté.")
	if mode in ["slide","stick"]: carve = T("Glissez le pouce d’un côté et tenez. La courbe se serre et la vitesse reste.")
	list.add_child(label(summary,14,LIME,true))
	advice(list,"speed",T("Aller plus vite"),faster(mode))
	advice(list,"curve",T("Changer de ligne") if mode == "lanes" else T("Virage carvé"),carve)
	if mode != "lanes": advice(list,"wind",T("Virage dérapé"),skidding(mode))
	advice(list,"brake",T("Freiner"),braking(mode))
	advice(list,"jump",T("Sauter plus loin"),T("Arrivez en schuss. Sur un tremplin ou juste avant une bosse, faites le geste de frein : c’est l’appel, il ne ralentit pas."))
	advice(list,"spin",T("Figure"),T("En l’air, appuyez tôt : gauche ou droite pour un 360, geste de frein pour un salto."))
	advice(list,"flag",T("Portes"),T("Passez entre les fanions. En toucher un fait tomber, passer à côté coûte 3 s."))
	list.add_child(button(T("Essayer dans le tutoriel"),func(): close_sheet(); game.learn(),false,48))
	if mode != "lanes": choice(list,T("Sensibilité des virages"),"steering",game.option("steering","normal"),[["soft",T("Douce")],["normal",T("Normale")],["direct",T("Directe")]],guide)
	var coach := toggle(list,T("Entraînement"),"training",false)
	# Descente en cours : l'entraînement vaut pour toute la descente.
	coach.disabled = game.state[Jeu.V.DISTANCE] > 0 and not game.finished()
	list.add_child(label(T("Entraînement : vitesse limitée, piquets sans chute, hors Top 10."),13,Color(1,1,1,0.7),true))

func toggle(list: VBoxContainer, title: String, key: String, fallback: bool) -> CheckButton:
	var c := CheckButton.new()
	c.text = title
	c.button_pressed = game.option(key,fallback)
	c.custom_minimum_size.y = 44
	c.focus_mode = FOCUS_NONE
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.toggled.connect(func(on): game.choose(key,on))
	list.add_child(c)
	return c

func settings() -> void:
	var list := open_sheet(T("Réglages du jeu"))
	choice(list,T("Météo"),"sky",game.decor.sky,[["clear",T("Éclaircies")],["evening",T("Lumière du soir")],["snow",T("Neige")]],settings)
	list.add_child(button(T("Commandes et gestes"),guide))
	toggle(list,T("Son"),"sound",true)
	toggle(list,T("Musique"),"music",true)

func choose_run() -> void:
	var list := open_sheet(game.order.runs[game.index].name)
	for i in game.order.runs.size():
		var name: String = game.order.runs[i].name
		list.add_child(button(F(T("Descente %lld"),[i+1])+(" · "+name if name else ""),func():
			close_sheet()
			game.select(i),i == game.index))

func top10() -> void:
	close_sheet()
	var borne := Borne.new()
	borne.ecran = self
	borne.game = game
	add_child(borne)
	sheet = borne
