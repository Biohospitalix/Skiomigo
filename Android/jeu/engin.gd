class_name Engin
extends Node3D
## Dameuse dessinée : chenilles, cabine, lame et fraise. Aucune marque. Portage de GroomModel.
const RED := Color(0.86,0.07,0.06)
const DARK := Color(0.06,0.07,0.09)
const STEEL := Color(0.55,0.58,0.62)
# COLOR.a = 0 : brillant.
const GLASS := Color(0.07,0.14,0.2,0)
const BLACK := Color(0.025,0.025,0.03)
const TAIL := 4.5
var blade := Node3D.new()
var tail := Node3D.new()
var roll := MeshInstance3D.new()
var lamp := MeshInstance3D.new()
var belt := StandardMaterial3D.new()
var plume: GPUParticles3D
var exhaust: GPUParticles3D
var travel := 0.0
var drop := 1.0
var clock := 0.0
var paint := Decor.shader("skieur")

static func turn_x(a: float) -> Basis: return Basis(Vector3.RIGHT,a)

func show_mesh(shape: Mesh, look: Material, on: Node3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = shape
	if look: node.material_override = look
	on.add_child(node)
	return node

static func tube(m: Moule, a: Vector3, b: Vector3, radius: float, color: Color) -> void:
	var way := (b-a).normalized()
	var side := way.cross(Vector3.RIGHT if absf(way.x) < 0.9 else Vector3.UP).normalized()
	m.cylinder(radius,a.distance_to(b),(a+b)/2,color,Basis(side.cross(way),way,-side).orthonormalized())

## Profil extrudé en travers de l'engin. Points (avant, haut), dans le sens horaire vu de gauche.
static func slab(m: Moule, outline: Array, width: float, color: Color) -> void:
	var middle := Vector2.ZERO
	for p: Vector2 in outline: middle += p/outline.size()
	for i in outline.size():
		var a: Vector2 = outline[i]
		var b: Vector2 = outline[(i+1)%outline.size()]
		var out := Vector2(b.y-a.y,a.x-b.x).normalized()
		if out.dot((a+b)/2-middle) < 0: out = -out
		var n := Vector3(0,out.y,-out.x)
		face(m,[Vector3(-width/2,a.y,-a.x),Vector3(width/2,a.y,-a.x),Vector3(width/2,b.y,-b.x),Vector3(-width/2,b.y,-b.x)],n,color)
		for side: float in [-1.0,1.0]:
			face(m,[Vector3(side*width/2,middle.y,-middle.x),Vector3(side*width/2,a.y,-a.x),Vector3(side*width/2,b.y,-b.x)],Vector3(side,0,0),color)

## Face plane, orientée d'après sa normale : Godot voit le sens horaire.
static func face(m: Moule, list: Array, n: Vector3, color: Color) -> void:
	var s := m.points.size()
	for p: Vector3 in list: m.vertex(p,n,color)
	var front: bool = (list[1]-list[0]).cross(list[2]-list[0]).dot(n) < 0
	for i in range(1,list.size()-1): m.faces.append_array([s,s+i,s+i+1] if front else [s,s+i+1,s+i])

func _ready() -> void:
	var m := Moule.new()
	# Châssis, moteur et plateau.
	m.box(Vector3(2.1,0.55,5.2),Vector3(0,0.95,0.1),DARK,0.04)
	slab(m,[Vector2(2.55,1.2),Vector2(2.35,1.85),Vector2(1.2,2.0),Vector2(-0.2,1.95),Vector2(-0.2,1.2)],2.5,RED)
	m.box(Vector3(2.7,0.16,2.9),Vector3(0,1.3,1.75),DARK,0.04)
	m.box(Vector3(2.3,0.75,1.5),Vector3(0,1.72,1.35),RED,0.12)
	for x: float in [-0.7,0.0,0.7]: m.box(Vector3(0.5,0.5,0.05),Vector3(x,1.75,2.13),BLACK,0.01)
	# Cabine avancée, vitres sur tout le tour.
	slab(m,[Vector2(1.95,1.9),Vector2(1.45,3.25),Vector2(-0.25,3.3),Vector2(-0.55,2.6),Vector2(-0.5,1.9)],2.25,GLASS)
	m.box(Vector3(2.34,0.14,1.9),Vector3(0,3.33,-0.58),RED,0.06)
	for x: float in [-1.13,1.13]:
		tube(m,Vector3(x,1.9,-1.98),Vector3(x,3.28,-1.46),0.055,RED)
		tube(m,Vector3(x,1.9,0.5),Vector3(x,3.3,0.24),0.065,RED)
		tube(m,Vector3(x,1.9,-0.62),Vector3(x,3.3,-0.62),0.04,RED)
		# Rétroviseurs.
		tube(m,Vector3(x,2.9,-1.55),Vector3(x*1.4,2.95,-1.75),0.025,BLACK)
		m.box(Vector3(0.24,0.42,0.06),Vector3(x*1.45,2.85,-1.77),BLACK,0.02)
	m.box(Vector3(2.3,0.62,0.06),Vector3(0,1.62,-2.5),RED,0.02)
	tube(m,Vector3(-0.95,1.9,0.75),Vector3(-0.95,3.05,0.75),0.08,STEEL)
	# Galets et garde-boue.
	for x: float in [-1.62,1.62]:
		for k in 6:
			for s: float in [-0.45,0.45]: tube(m,Vector3(x+s-0.1,0.42,-2.15+k*0.86),Vector3(x+s+0.1,0.42,-2.15+k*0.86),0.38,BLACK)
		m.box(Vector3(1.15,0.1,4.9),Vector3(x,1.24,0),RED,0.04)
	show_mesh(m.mesh(),paint,self)
	# Rampe de phares et gyrophare.
	var lights := Moule.new()
	for k in 6: lights.box(Vector3(0.26,0.15,0.1),Vector3(-0.95+k*0.38,3.47,-1.42),Color.WHITE,0.03)
	for x: float in [-0.9,0.9]: lights.box(Vector3(0.32,0.2,0.08),Vector3(x,1.72,-2.56),Color.WHITE,0.03)
	show_mesh(lights.mesh(),Decor.plain(Color(1,0.95,0.78),true),self)
	var dome := CylinderMesh.new()
	dome.top_radius = 0.12; dome.bottom_radius = 0.12; dome.height = 0.2; dome.radial_segments = 16
	lamp.mesh = dome
	lamp.material_override = Decor.plain(Color(1,0.45,0.02),true)
	lamp.position = Vector3(0.75,3.5,0.15)
	add_child(lamp)
	tracks()
	front()
	rear()

## Bande à barrettes qui défile.
func tracks() -> void:
	var image := Image.create(64,64,false,Image.FORMAT_RGB8)
	for y in 64: for x in 64: image.set_pixel(x,y,Color.from_hsv(0,0,0.62 if y >= 8 and y < 21 else 0.34 if y >= 21 and y < 26 else 0.07))
	image.generate_mipmaps()
	belt.albedo_texture = ImageTexture.create_from_image(image)
	belt.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	belt.cull_mode = BaseMaterial3D.CULL_DISABLED
	belt.roughness = 0.6
	# Tour de la bande : plat dessous, relevé aux deux bouts.
	var loop := [Vector2(-2.2,0),Vector2(2.1,0),Vector2(2.55,0.14),Vector2(2.85,0.45),Vector2(2.85,0.8),Vector2(2.6,1.06),Vector2(2.2,1.16),Vector2(0,1.1),Vector2(-2.3,1.16),Vector2(-2.7,1.04),Vector2(-2.9,0.75),Vector2(-2.85,0.42),Vector2(-2.6,0.14),Vector2(-2.2,0)]
	var shape := SurfaceTool.new()
	shape.begin(Mesh.PRIMITIVE_TRIANGLES)
	for x: float in [-1.62,1.62]:
		var along := 0.0
		for i in range(1,loop.size()):
			var a: Vector2 = loop[i-1]
			var b: Vector2 = loop[i]
			var l := a.distance_to(b)
			var corner := func(p: Vector2, v: float, s: float):
				shape.set_normal(Vector3(0,-(b.x-a.x)/l,(b.y-a.y)/l))
				shape.set_uv(Vector2(s,v/0.3))
				shape.add_vertex(Vector3(x+s,p.y,p.x))
			for c in [[a,along,-0.62],[a,along,0.62],[b,along+l,-0.62],[a,along,0.62],[b,along+l,0.62],[b,along+l,-0.62]]: corner.call(c[0],c[1],c[2])
			along += l
	show_mesh(shape.commit(),belt,self)

## Lame cintrée à deux ailes, et neige roulée devant elle.
func front() -> void:
	blade.position = Vector3(0,0,-3.35)
	add_child(blade)
	var m := Moule.new()
	for ends in [[Vector3(-1.5,0,0),Vector3(1.5,0,0)],[Vector3(1.5,0,0),Vector3(2.75,0,-0.55)],[Vector3(-2.75,0,-0.55),Vector3(-1.5,0,0)]]:
		var d: Vector3 = ends[1]-ends[0]
		var middle: Vector3 = (ends[0]+ends[1])/2
		var turn := Basis(Vector3.UP,-atan2(d.z,d.x))
		for r in [[0.2,-0.1,-0.35],[0.6,0.02,0.0],[1.0,-0.08,0.4]]:
			m.box(Vector3(d.length()+0.06,0.46,0.07),middle+Vector3(0,r[0],r[1]),RED,0.02,turn*turn_x(r[2]))
		m.box(Vector3(d.length(),0.1,0.1),middle+Vector3(0,0.02,-0.18),STEEL,0.01,turn)
	for x: float in [-0.6,0.6]: tube(m,Vector3(x,0.5,0.05),Vector3(x,0.85,1.1),0.09,DARK)
	show_mesh(m.mesh(),paint,blade)
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.5; capsule.height = 5.2; capsule.radial_segments = 24; capsule.rings = 12
	# Mottes : rides croisées le long du rouleau.
	var arrays := capsule.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in points.size():
		var p := points[i]
		points[i] = p+normals[i]*sin(p.y*5)*sin(p.x*9+1.3)*cos(p.z*8)*0.1
	arrays[Mesh.ARRAY_VERTEX] = points
	var lumps := ArrayMesh.new()
	lumps.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	roll.mesh = lumps
	roll.material_override = Decor.plain(Color(0.94,0.97,1))
	roll.position = Vector3(0,0.25,-0.5)
	roll.rotation.z = PI/2
	blade.add_child(roll)

## Fraise et peigne souple qui dessine le velours.
func rear() -> void:
	tail.position = Vector3(0,0,TAIL)
	add_child(tail)
	var m := Moule.new()
	for x: float in [-0.55,0.55]: tube(m,Vector3(x,0.62,-0.2),Vector3(x,0.95,-1.85),0.1,DARK)
	m.box(Vector3(5.5,0.42,0.75),Vector3(0,0.48,-0.05),RED,0.14)
	m.box(Vector3(5.55,0.1,0.5),Vector3(0,0.74,-0.05),DARK,0.04)
	for i in 14: m.box(Vector3(0.37,0.035,0.85),Vector3(-2.6+i*0.4,0.14,0.62),BLACK,0.01,turn_x(0.13))
	show_mesh(m.mesh(),paint,tail)
	plume = Poudre.make(260,0.6,0.09,Color(1,1,1,0.24))
	var dust: ParticleProcessMaterial = plume.process_material
	dust.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(2.6,0.05,0.15)
	dust.direction = Vector3(0,0.5,1)
	dust.spread = 32
	dust.initial_velocity_min = 1.3; dust.initial_velocity_max = 1.9
	dust.gravity = Vector3.ZERO
	plume.position = Vector3(0,0.35,0.5)
	tail.add_child(plume)
	exhaust = Poudre.make(42,1.3,0.17,Color(0.25,0.25,0.25,0.13))
	var smoke: ParticleProcessMaterial = exhaust.process_material
	smoke.direction = Vector3(0,1,0.25)
	smoke.spread = 8
	smoke.initial_velocity_min = 1.1; smoke.initial_velocity_max = 1.5
	smoke.gravity = Vector3.ZERO
	exhaust.position = Vector3(-0.95,3.1,0.75)
	add_child(exhaust)

func update(speed: float, lever: float, lowered: bool, working: bool, fresh: float, dt: float) -> void:
	travel += speed*dt
	# Une barrette tous les 30 cm. Le bas de la bande reste collé à la neige.
	belt.uv1_offset.y = fposmod(travel/0.3,1)
	drop += ((1.0 if lowered else 0.0)-drop)*(1-exp(-5*dt))
	tail.rotation.x = -(1-drop)*0.2
	tail.position.y = (1-drop)*0.55
	blade.position.y = (1-drop)*0.5
	var push := minf(1,fresh*1.5) if working else 0.0
	roll.visible = push > 0.06
	roll.scale = Vector3(0.25+0.75*push,1,0.25+0.75*push)
	Poudre.rate(plume,(70+speed*55)/433.0 if working else 0.0)
	Poudre.rate(exhaust,(6+absf(lever)*26)/32.0)
	clock = fposmod(clock+dt,0.64)
	lamp.transparency = 0.75*(clock/0.32 if clock < 0.32 else maxf(0,1-(clock-0.32)/0.12))
