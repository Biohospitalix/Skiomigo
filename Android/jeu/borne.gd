class_name Borne
extends ColorRect
## Tableau des dix meilleurs, comme sur une borne. Rien ne part sans validation.
const AMBER := Color(1,0.8,0.1)
const CYAN := Color(0.2,0.95,1)
const PINK := Color(1,0.25,0.6)
const URL := "https://kilomigo.com/skiomigo/scores"
const PLAIN := {"ÀÂÄÁÃÅ": "A", "Ç": "C", "ÉÈÊË": "E", "ÎÏÍÌ": "I", "ÔÖÓÒÕØ": "O", "ÙÛÜÚ": "U", "Ñ": "N", "Ÿ": "Y"}
var ecran: Ecran
var game: Jeu
var list := VBoxContainer.new()
var roll := ScrollContainer.new()
var web := HTTPRequest.new()
var rows := []
var rank := 0
var phase := "loading"
var refused := false
var nickname := ""
var jumps := false
var score := 0
var style := ""
static var digits: Font

static func arcade() -> Font:
	if not digits:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Roboto Mono","Droid Sans Mono","monospace"])
		f.font_weight = 800
		digits = f
	return digits

## Majuscules sans accent, chiffres, espace et tiret.
static func clean(text: String) -> String:
	var out := ""
	for c in text.to_upper():
		for k in PLAIN: if c in k: c = PLAIN[k]
		if (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or (out != "" and c in " -"): out += c
	return out.left(12)

func _ready() -> void:
	color = Color(0.03,0.02,0.1)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	jumps = game.jumping()
	style = game.option("avatar","alpine")
	score = int(game.state[Jeu.V.POINTS]) if jumps else roundi(game.state[Jeu.V.TOTAL]*1000)
	nickname = clean(game.saved.get_value("jeu","nickname",""))
	web.timeout = 8
	web.request_completed.connect(receive)
	add_child(web)
	roll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.add_theme_constant_override("separation",12)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	roll.add_child(list)
	add_child(roll)
	var lines := Control.new()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.mouse_filter = MOUSE_FILTER_IGNORE
	# Lignes de balayage d'un écran cathodique.
	lines.draw.connect(func(): for y in range(0,int(lines.size.y),4): lines.draw_rect(Rect2(0,y,lines.size.x,1.4),Color(0,0,0,0.32)))
	add_child(lines)
	resized.connect(arrange)
	arrange()
	fetch()

func arrange() -> void:
	var s := ecran.safe
	var wide := minf(520,s.size.x-32)
	roll.position = Vector2(s.position.x+(s.size.x-wide)/2,s.position.y)
	roll.size = Vector2(wide,s.size.y)

func line(text: String, size: int, tint: Color, wrap := true) -> Label:
	var l := Ecran.label(text,size,tint,wrap)
	l.add_theme_font_override("font",arcade())
	return l

func value(n: int) -> String: return Ecran.F(Ecran.T("%lld PTS"),[n]) if jumps else Ecran.time(n/1000.0)

func qualifies() -> bool:
	if score <= 0 or rank > 0: return false
	return rows.size() < 10 or (score > rows[-1].value if jumps else score < rows[-1].value)

func fetch() -> void:
	phase = "loading"
	draw_all()
	if web.request(URL+"?run="+String(game.course.key).uri_encode()+"&board="+("jumps" if jumps else "time")) != OK: phase = "offline"; draw_all()

func publish() -> void:
	var name := nickname.rstrip(" -")
	if phase != "ready" or name.length() < 2: return
	phase = "sending"
	game.saved.set_value("jeu","nickname",name)
	game.saved.save("user://jeu/reglages.cfg")
	draw_all()
	var body := {run = game.course.key, board = "jumps" if jumps else "time", nickname = name, style = style, value = score, length = ceili(game.course.length)}
	if web.request(URL,["Content-Type: application/json"],HTTPClient.METHOD_POST,JSON.stringify(body)) != OK: phase = "offline"; draw_all()

func receive(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var reply = JSON.parse_string(body.get_string_from_utf8()) if not body.is_empty() else null
	if reply is Dictionary and code == 200 and reply.get("scores") is Array:
		rows = reply.scores
		if phase == "sending": rank = int(reply.get("rank") if reply.get("rank") != null else 0)
		phase = "ready"
	elif reply is Dictionary and reply.get("error") == "pseudo": refused = true; phase = "ready"
	else: phase = "offline"
	draw_all()

func draw_all() -> void:
	ecran.clear(list)
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_END
	top.add_child(Ecran.icon("close",Ecran.T("Fermer"),ecran.close_sheet))
	list.add_child(top)
	list.add_child(line(Ecran.T("MEILLEURS SKIEURS"),24,PINK))
	list.add_child(line((game.order.runs[game.index].name+" · "+Ecran.event_title(game.course.event)).to_upper(),15,CYAN))
	if phase in ["loading","sending"]: list.add_child(line("· · ·",24,AMBER)); return
	if phase == "offline":
		list.add_child(line(Ecran.T("TABLEAU INDISPONIBLE"),17,AMBER))
		list.add_child(Ecran.label(Ecran.T("Votre record reste enregistré sur cet appareil."),13,Color.WHITE,true))
		list.add_child(Ecran.button(Ecran.T("Réessayer"),fetch))
		return
	# Saisie avant le tableau, sinon le clavier la recouvre.
	if qualifies(): entry()
	for i in 10:
		var row: Dictionary = rows[i] if i < rows.size() else {}
		var tint := AMBER if rank == i+1 else Color(1,1,1,0.3) if row.is_empty() else PINK if i == 0 else CYAN if i < 3 else Color.WHITE
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation",8)
		var place := line(str(i+1),17,tint,false)
		place.custom_minimum_size.x = 26
		place.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var name := line(str(row.get("nickname","···")),17,tint,false)
		name.size_flags_horizontal = SIZE_EXPAND_FILL
		name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name.clip_text = true
		h.add_child(place); h.add_child(name)
		if not row.is_empty(): h.add_child(Ecran.tag(str(row.style),"",tint,17))
		h.add_child(line(value(int(row.value)) if row else "-:--.--",17,tint,false))
		list.add_child(h)
	if rank > 0: list.add_child(line(Ecran.F(Ecran.T("RANG %lld"),[rank]),24,AMBER))

func entry() -> void:
	list.add_child(line(Ecran.T("VOTRE PSEUDO"),18,AMBER))
	list.add_child(line(value(score),22,Color.WHITE))
	var field := LineEdit.new()
	field.text = nickname
	field.placeholder_text = Ecran.T("PSEUDO")
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.max_length = 12
	field.add_theme_font_override("font",arcade())
	field.add_theme_font_size_override("font_size",28)
	field.add_theme_color_override("font_color",CYAN)
	for s in ["normal","focus"]:
		var under := StyleBoxFlat.new()
		under.bg_color = Color.TRANSPARENT
		under.border_color = CYAN
		under.border_width_bottom = 3
		field.add_theme_stylebox_override(s,under)
	field.custom_minimum_size.y = 52
	list.add_child(field)
	if refused: list.add_child(Ecran.label(Ecran.T("Choisissez un autre pseudo."),13,Ecran.ORANGE,true))
	refused = false
	var go := Ecran.button(Ecran.T("PUBLIER"),publish,false,50)
	for s in ["normal","hover","pressed","disabled"]: go.add_theme_stylebox_override(s,Ecran.flat(Color(AMBER,0.4 if s == "disabled" else 1.0),6,26,6))
	for s in ["font_color","font_hover_color","font_pressed_color","font_disabled_color"]: go.add_theme_color_override(s,Color.BLACK)
	go.size_flags_horizontal = SIZE_SHRINK_CENTER
	go.disabled = nickname.rstrip(" -").length() < 2
	field.text_changed.connect(func(new: String):
		nickname = clean(new)
		if nickname != new:
			var at := field.caret_column
			field.text = nickname
			field.caret_column = at
		go.disabled = nickname.rstrip(" -").length() < 2)
	list.add_child(go)
	list.add_child(Ecran.label(Ecran.T("Pseudo, score, discipline et piste seront publics sur kilomigo.com. Évitez votre vrai nom. Aucune position GPS n’est envoyée."),12,Color(1,1,1,0.75),true))
