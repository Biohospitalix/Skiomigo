class_name Icone
## Petits dessins vectoriels dans un carré de 24 points.
static func line(c: CanvasItem, o: Vector2, s: float, points: Array, color: Color, width := 2.2) -> void:
	var p := PackedVector2Array()
	for i in range(0,points.size(),2): p.append(o+Vector2(points[i],points[i+1])*s)
	c.draw_polyline(p,color,width*s,true)
	for q in [p[0],p[-1]]: c.draw_circle(q,width*s/2,color,true,-1,true)

static func fill(c: CanvasItem, o: Vector2, s: float, points: Array, color: Color) -> void:
	var p := PackedVector2Array()
	for i in range(0,points.size(),2): p.append(o+Vector2(points[i],points[i+1])*s)
	c.draw_colored_polygon(p,color)

static func ring(c: CanvasItem, o: Vector2, s: float, x: float, y: float, r: float, color: Color, width := 2.2) -> void:
	c.draw_arc(o+Vector2(x,y)*s,r*s,0,TAU,32,color,width*s,true)

static func dot(c: CanvasItem, o: Vector2, s: float, x: float, y: float, r: float, color: Color) -> void:
	c.draw_circle(o+Vector2(x,y)*s,r*s,color,true,-1,true)

static func draw(c: CanvasItem, kind: String, at: Vector2, size: float, color: Color) -> void:
	var s := size/24
	match kind:
		"close": line(c,at,s,[6,6,18,18],color); line(c,at,s,[18,6,6,18],color)
		"pause":
			for x in [7.0,13.5]: fill(c,at,s,[x,5,x+3.5,5,x+3.5,19,x,19],color)
		"play": fill(c,at,s,[7,4,20,12,7,20],color)
		"film":
			line(c,at,s,[3,6,21,6,21,18,3,18,3,6],color); line(c,at,s,[7.5,6,7.5,18],color,1.6); line(c,at,s,[16.5,6,16.5,18],color,1.6); line(c,at,s,[3,12,7.5,12],color,1.6); line(c,at,s,[16.5,12,21,12],color,1.6)
		"settings":
			for r in [[6,15],[12,8],[18,13]]:
				line(c,at,s,[3.5,r[0],20.5,r[0]],color,1.8)
				dot(c,at,s,r[1],r[0],3,color)
		"replay":
			c.draw_arc(at+Vector2(12,12.5)*s,7.5*s,-PI*0.4,PI*1.25,32,color,2.2*s,true)
			fill(c,at,s,[13.8,0.8,13.8,9.2,8.2,5],color)
		"medal":
			fill(c,at,s,[6,2,10,2,13,9,9.5,10.5],color); fill(c,at,s,[18,2,14,2,11,9,14.5,10.5],color)
			dot(c,at,s,12,15.5,6.2,color); ring(c,at,s,12,15.5,3.6,Color(0,0,0,0.3),1)
		"trophy":
			fill(c,at,s,[7,3,17,3,16,11,13.2,14,10.8,14,8,11],color); fill(c,at,s,[11,13,13,13,13,18,11,18],color)
			fill(c,at,s,[7.5,18,16.5,18,16.5,21,7.5,21],color); line(c,at,s,[7,5,3.6,5,4.6,9,8,10.5],color,1.7); line(c,at,s,[17,5,20.4,5,19.4,9,16,10.5],color,1.7)
		"flag": line(c,at,s,[6,3,6,21],color); fill(c,at,s,[7,4,19,4,16,8.5,19,13,7,13],color)
		"missed": line(c,at,s,[6,3,6,21],color); fill(c,at,s,[7,4,19,4,16,8.5,19,13,7,13],color); line(c,at,s,[3,2,21,20],color,1.8)
		"check": line(c,at,s,[5,12.5,10,17.5,19,7],color,2.8)
		"jump": line(c,at,s,[5,19,18,6],color,2.6); line(c,at,s,[9,5.5,18.5,5.5,18.5,15],color,2.6)
		"up": line(c,at,s,[12,20,12,5],color,2.6); line(c,at,s,[6,11,12,5,18,11],color,2.6)
		"clock": ring(c,at,s,12,13.5,7.6,color); line(c,at,s,[12,13.5,12,9],color); line(c,at,s,[9.5,2.8,14.5,2.8],color)
		"fall": dot(c,at,s,17.5,6,2.5,color); line(c,at,s,[14.5,9,9,13,4,10.5],color,2.8); line(c,at,s,[9,13,13,17,9,20],color,2.6); line(c,at,s,[13,10.5,18,13],color)
		"speed": c.draw_arc(at+Vector2(12,15)*s,8.5*s,PI,TAU,32,color,2.4*s,true); line(c,at,s,[12,15,16.5,9],color); dot(c,at,s,12,15,1.8,color)
		"left": line(c,at,s,[20,12,5,12],color,2.8); line(c,at,s,[11,6,5,12,11,18],color,2.8)
		"right": line(c,at,s,[4,12,19,12],color,2.8); line(c,at,s,[13,6,19,12,13,18],color,2.8)
		"less": line(c,at,s,[15,5,8,12,15,19],color,2.8)
		"more": line(c,at,s,[9,5,16,12,9,19],color,2.8)
		"minus": line(c,at,s,[5,12,19,12],color,3)
		"plus": line(c,at,s,[5,12,19,12],color,3); line(c,at,s,[12,5,12,19],color,3)
		"schuss": line(c,at,s,[6,11,12,5,18,11],color,2.8); line(c,at,s,[6,19,12,13,18,19],color,2.8)
		"brake": ring(c,at,s,12,12,8,color); line(c,at,s,[12,7.5,12,12.5],color); dot(c,at,s,12,16,1.3,color)
		"thumb": dot(c,at,s,12,8,4,color); line(c,at,s,[4,18,20,18],color); line(c,at,s,[7,15,4,18,7,21],color); line(c,at,s,[17,15,20,18,17,21],color)
		"phone": line(c,at,s,[9,4,17,6,14,21,6,19,9,4],color); line(c,at,s,[2.5,8,2.5,15],color,1.6); line(c,at,s,[21.5,9,21.5,16],color,1.6)
		"down": line(c,at,s,[7,10,12,15,17,10],color)
		"swap":
			line(c,at,s,[3,8,20,8],color); line(c,at,s,[16,4,20,8,16,12],color); line(c,at,s,[4,16,21,16],color); line(c,at,s,[8,12,4,16,8,20],color)
		"stick": dot(c,at,s,12,6,4.2,color); line(c,at,s,[12,9,12,17],color,2.6); line(c,at,s,[5,19,19,19],color,3.4)
		"branch": line(c,at,s,[12,21,12,4],color); line(c,at,s,[8.5,7,12,3.5,15.5,7],color); line(c,at,s,[12,16,5,11,5,6],color); line(c,at,s,[12,16,19,11,19,6],color)
		"pad":
			line(c,at,s,[6,8,18,8,21,17,18,18,15,14.5,9,14.5,6,18,3,17,6,8],color); line(c,at,s,[7,11.3,10,11.3],color,1.5); line(c,at,s,[8.5,9.8,8.5,12.8],color,1.5); dot(c,at,s,16,11.3,1.3,color)
		"cap": fill(c,at,s,[12,4,23,9.5,12,15,1,9.5],color); line(c,at,s,[6,13.5,6,17.5,12,20,18,17.5,18,13.5],color); line(c,at,s,[21,10,21,17],color,1.6)
		"wind":
			line(c,at,s,[3,9,15,9,17,7,16,4.5,13.5,4.5],color); line(c,at,s,[3,13,20,13,21.5,15.5,19.5,18,17,17],color); line(c,at,s,[3,17,11,17,12,19,10,21],color)
		"curve": line(c,at,s,[4,20,12,18,16,13,16,5],color,2.6); line(c,at,s,[11,9.5,16,4,21,9.5],color,2.6)
		"spin":
			c.draw_arc(at+Vector2(12,12)*s,7.5*s,-PI*0.9,-PI*0.1,20,color,2.2*s,true); c.draw_arc(at+Vector2(12,12)*s,7.5*s,PI*0.1,PI*0.9,20,color,2.2*s,true)
			fill(c,at,s,[15.5,9.5,23,9.5,19,14],color); fill(c,at,s,[8.5,14.5,1,14.5,5,10],color)
		"map":
			fill(c,at,s,[3,6,9,3.5,9,18,3,20.5],color); fill(c,at,s,[10,3.5,14,5.5,14,20.5,10,18],color); fill(c,at,s,[15,5.5,21,3.5,21,18,15,20.5],color)
		"lower": line(c,at,s,[12,3,12,15],color,2.6); line(c,at,s,[7,10.5,12,15.5,17,10.5],color,2.6); line(c,at,s,[5,20.5,19,20.5],color,2.6)
		"raise": line(c,at,s,[12,9,12,21],color,2.6); line(c,at,s,[7,13.5,12,8.5,17,13.5],color,2.6); line(c,at,s,[5,3.5,19,3.5],color,2.6)
		"groomed":
			for y in [6.0,12.0,18.0]: line(c,at,s,[4,y,20,y],color)
		"powder":
			for k in 3:
				var d := Vector2.from_angle(k*PI/3+PI/2)*9
				line(c,at,s,[12-d.x,12-d.y,12+d.x,12+d.y],color,1.8)
			for k in 6:
				var d := Vector2.from_angle(k*PI/3+PI/2)
				var p := d*6; var a := p+d.rotated(0.8)*3; var b := p+d.rotated(-0.8)*3
				line(c,at,s,[12+a.x,12+a.y,12+p.x,12+p.y,12+b.x,12+b.y],color,1.5)
		"moguls":
			for y in [8.0,16.0]:
				var wave := []
				for k in 17: wave.append_array([3+k*18/16.0,y-2.4*sin(k*TAU/8)])
				line(c,at,s,wave,color)
		"alpine": person(c,at,s,color); line(c,at,s,[2.5,16.5,20.5,22.5],color,2)
			
		"telemark":
			dot(c,at,s,14,4.5,2.4,color); line(c,at,s,[12.5,8,10.5,13],color,3.2); line(c,at,s,[10.5,13,15.5,15,14.5,19.5],color,2.5)
			line(c,at,s,[10.5,13,8,17.5,4,18.5],color,2.5); line(c,at,s,[12.5,8.5,17,11],color); line(c,at,s,[2,20.5,21.5,20.5],color,2)
		"monoski": person(c,at,s,color); line(c,at,s,[2,16.2,21,22.5],color,3.6)
		"snowboard":
			dot(c,at,s,12,4,2.4,color); line(c,at,s,[12,7.5,12,12.5],color,3.2); line(c,at,s,[12,12.5,8,15,7.5,18.5],color,2.5)
			line(c,at,s,[12,12.5,16,15,16.5,18.5],color,2.5); line(c,at,s,[5,10.5,12,8.5,19,7],color); line(c,at,s,[2.5,18.5,5,20.3,19,20.3,21.5,18.5],color,2.8)

static func person(c: CanvasItem, at: Vector2, s: float, color: Color) -> void:
	dot(c,at,s,15,4.5,2.4,color)
	line(c,at,s,[12.8,7.5,9,12],color,3.2)
	line(c,at,s,[9,12,14,13.5,11.5,18.5],color,2.6)
	line(c,at,s,[12.5,8.5,17.5,10.5],color)
	line(c,at,s,[17.5,10.5,9,7],color,1.2)
