class_name Domaine
extends Control
## Plan des pistes du domaine : glisser, écarter deux doigts, toucher une piste.
signal chosen(group: int)
var game: Dameuse
var lines := []
var center := Vector2.ZERO
var scale_ := 0.1
var picked := -1
var fingers := {}
var moved := 0.0

func _ready() -> void:
	clip_contents = true
	var flat: PackedFloat32Array = game.ski.groom_lines()
	var i := 0
	while i < flat.size():
		var n := int(flat[i+1])
		lines.append([int(flat[i]),flat.slice(i+2,i+2+2*n).to_byte_array().to_vector2_array()])
		i += 2+2*n
	center = Vector2(game.state[Dameuse.V.X],game.state[Dameuse.V.Z])
	scale_ = 360/3200.0

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			if fingers.is_empty(): moved = 0
			fingers[event.index] = event.position
		else:
			fingers.erase(event.index)
			if fingers.is_empty() and moved < 10:
				var at: Vector2 = (event.position-size/2)/scale_+center
				picked = game.ski.groom_nearest(at.x,at.y)
				chosen.emit(picked)
				queue_redraw()
		accept_event()
	elif event is InputEventScreenDrag:
		var old: Vector2 = fingers.get(event.index,event.position)
		if fingers.size() == 2:
			for other in fingers: if other != event.index:
				var was: float = old.distance_to(fingers[other])
				if was > 1: scale_ = clampf(scale_*event.position.distance_to(fingers[other])/was,0.015,1.5)
			center -= (event.position-old)/scale_/2
			moved = 100
		else:
			center -= (event.position-old)/scale_
			moved += event.position.distance_to(old)
		fingers[event.index] = event.position
		queue_redraw()
		accept_event()

func _draw() -> void:
	draw_style_box(Ecran.flat(Color(0.93,0.96,0.99),14),Rect2(Vector2.ZERO,size))
	draw_set_transform(size/2-center*scale_,0,Vector2.ONE*scale_)
	for pass_ in 2:
		for l in lines:
			if (l[0] == picked) != (pass_ == 1): continue
			if pass_ == 1: draw_polyline(l[1],Ecran.INK,8/scale_,true)
			draw_polyline(l[1],Decor.GRADES.get(game.groups[l[0]].difficulty,Decor.GRADES.other),(5 if pass_ == 1 else 2.5)/scale_,true)
	draw_set_transform(Vector2.ZERO)
	# L'engin, tourné vers son cap.
	var at := (Vector2(game.state[Dameuse.V.X],game.state[Dameuse.V.Z])-center)*scale_+size/2
	var h := game.state[Dameuse.V.HEADING]
	var way := Vector2(sin(h),-cos(h))
	draw_circle(at,11,Color.WHITE,true,-1,true)
	draw_circle(at,9,Ecran.INK,true,-1,true)
	draw_colored_polygon(PackedVector2Array([at+way*7,at-way*4+way.orthogonal()*5,at-way*4-way.orthogonal()*5]),Ecran.LIME)
