class_name Feuille
extends Control
## Zone utile de l'écran et feuille de réglages, communes à la dameuse et à la descente revécue.
var safe := Rect2()
var sheet: Control

## Appelé quand la feuille s'ouvre ou se ferme.
func waiting(_on: bool) -> void: pass

## Voile dégradé sous la barre du haut.
func veil(tall: float, dark: float) -> void:
	var a := Color(Ecran.INK,dark)
	var b := Color(Ecran.INK,0)
	draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),Vector2(size.x,tall),Vector2(0,tall)]),PackedColorArray([a,a,b,b]))

func measure() -> void:
	var scale := get_window().content_scale_factor
	var area := Rect2(DisplayServer.get_display_safe_area())
	var full := Vector2(get_window().size)
	safe = Rect2(area.position/scale,area.size/scale) if area.size.x > 0 and area.size.x <= full.x else Rect2(Vector2.ZERO,size)
	safe.size.y = minf(safe.size.y,size.y-safe.position.y-(20 if size.y > size.x else 12))

func back() -> bool:
	if not sheet: return false
	close_sheet()
	return true
func close_sheet() -> void:
	if sheet: sheet.queue_free()
	sheet = null
	waiting(false)

## Feuille au-dessus du jeu, fermée par la croix ou le retour Android. La partie attend.
func open_sheet(name: String, tall := 0.0) -> VBoxContainer:
	if sheet: sheet.queue_free()
	waiting(true)
	var cover := ColorRect.new()
	cover.color = Color(0,0,0,0.55)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel",Ecran.flat(Ecran.INK,22,16,12))
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation",10)
	box.add_child(list)
	cover.add_child(box)
	add_child(cover)
	sheet = cover
	var top := HBoxContainer.new()
	var label := Ecran.label(name,18)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	top.add_child(label)
	top.add_child(Ecran.icon("close",Ecran.T("Fermer"),close_sheet))
	list.add_child(top)
	var fit := func():
		if not is_instance_valid(box): return
		var w := minf(510,safe.size.x-16)
		box.size = Vector2(w,maxf(tall,0))
		box.size.x = w
		box.position = Vector2(safe.position.x+(safe.size.x-w)/2,safe.end.y-box.size.y-8)
	list.minimum_size_changed.connect(func(): fit.call_deferred())
	cover.resized.connect(func(): fit.call_deferred())
	fit.call_deferred()
	return list
