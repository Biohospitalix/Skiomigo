class_name Skieur
extends Node3D
## Corps articulé, skis et neige soulevée. Portage de SkiRider.
const INK := Color(0.035,0.088,0.17)
const WEAVE := Color(0.16,0.32,0.44)
const SCARF := Color(0.07,0.15,0.24)
const OUTFITS := {alpine = [Color(1,0.235,0.035),Color(0.05,0.17,0.29),Color(0.84,0.98,0.21)],
	telemark = [Color(0.07,0.46,0.33),Color(0.36,0.25,0.17),Color(1,0.76,0.2)],
	monoski = [Color(0.95,0.1,0.5),Color(0.03,0.5,0.62),Color(1,0.9,0.1)],
	snowboard = [Color(0.42,0.2,0.78),Color(0.2,0.21,0.25),Color(0.2,0.92,0.85)]}
var style: String
var ghost: bool
var single: bool
var body: ShaderMaterial
var torso: MeshInstance3D
var head: MeshInstance3D
var deck := MeshInstance3D.new()
var limbs := []
var contact = null
var last_axis = null
var previous_age := 1.0
var cloud: GPUParticles3D
var clods: GPUParticles3D
var drift := Node3D.new()

static func turnX(a: float) -> Quaternion: return Quaternion(Vector3(1,0,0),a)
static func turnY(a: float) -> Quaternion: return Quaternion(Vector3(0,1,0),a)
static func turnZ(a: float) -> Quaternion: return Quaternion(Vector3(0,0,1),a)

func part(moule: Moule, parent: Node3D, supple := false) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = moule.mesh()
	out.material_override = body.duplicate() if supple else body
	out.layers = 4
	if ghost: out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(out)
	return out

func rod(color: Color, a: float, b: float, cuff := []) -> MeshInstance3D:
	var m := Moule.new()
	if a < 0.02:
		m.sculpt([Vector3(a,-0.5,a),Vector3(b,0.5,b)],color,8)
	else:
		m.sculpt([Vector3(0.002,-0.535,0.002),Vector3(a*0.88,-0.49,a*0.92),Vector3(a,-0.415,a*1.04),Vector3(a*0.95,-0.35,a),
			Vector3(a*1.01,-0.31,a*1.01),Vector3((a+b)*0.46,-0.16,(a+b)*0.5),Vector3(b*0.94,0.12,b*1.01),Vector3(b,0.32,b*1.04),
			Vector3(b*0.95,0.415,b),Vector3(b*0.68,0.52,b*0.72),Vector3(0.002,0.57,0.002)],color,16)
		if not cuff.is_empty():
			m.cylinder(a*1.018,0.096,Vector3(0,-0.43,0),INK,Basis.IDENTITY,1.04)
			m.cylinder(a*1.027,0.026,Vector3(0,-0.375,0),cuff[0])
	return part(m,self)

func _init(kind := "alpine", rival := false) -> void:
	style = kind
	ghost = rival
	single = kind in ["monoski","snowboard"]
	body = Decor.shader("fantome" if rival else "skieur")
	var shell: Color = Color(0.2,0.72,1) if rival else OUTFITS[kind][0]
	var pant: Color = OUTFITS[kind][1]
	var trim: Color = OUTFITS[kind][2]
	var m := Moule.new()
	m.sculpt([Vector3(0.08,-0.086,0.093),Vector3(0.18,-0.038,0.158),Vector3(0.201,0.032,0.165),Vector3(0.175,0.127,0.134),Vector3(0.01,0.15,0.01)],pant,20)
	m.sculpt([Vector3(0.16,0.06,0.12),Vector3(0.207,0.094,0.16),Vector3(0.196,0.14,0.146),Vector3(0.205,0.164,0.156),Vector3(0.192,0.194,0.15),
		Vector3(0.214,0.31,0.17),Vector3(0.245,0.421,0.166),Vector3(0.23,0.48,0.145),Vector3(0.151,0.545,0.125),Vector3(0.02,0.56,0.02)],shell,20)
	m.box(Vector3(0.395,0.07,0.322),Vector3(0,0.085,0),INK,0.033)
	m.sculpt([Vector3(0.10,0.433,0.08),Vector3(0.163,0.48,0.138),Vector3(0.17,0.53,0.162),Vector3(0.125,0.575,0.13)],shell,20,Transform3D(Basis.IDENTITY,Vector3(0,0,0.042)))
	m.box(Vector3(0.285,0.419,0.155),Vector3(0,0.313,0.19),INK,0.075)
	m.box(Vector3(0.245,0.226,0.08),Vector3(0,0.28,0.24),pant,0.035)
	m.box(Vector3(0.18,0.033,0.015),Vector3(0,0.34,0.282),trim,0.006)
	m.box(Vector3(0.112,0.022,0.014),Vector3(0,0.411,0.266),WEAVE,0.006)
	var h := Moule.new()
	for s: float in [-1.0,1.0]:
		m.box(Vector3(0.037,0.30,0.058),Vector3(s*0.127,0.32,-0.119),INK,0.018)
		m.box(Vector3(0.05,0.068,0.06),Vector3(s*0.127,0.29,-0.137),trim,0.012)
		m.box(Vector3(0.024,0.21,0.018),Vector3(s*0.094,0.27,0.272),WEAVE,0.007)
		m.box(Vector3(0.033,0.044,0.022),Vector3(s*0.094,0.23,0.284),INK,0.008)
		m.box(Vector3(0.028,0.066,0.047),Vector3(s*0.13,0.335,0.23),trim,0.009)
		h.box(Vector3(0.063,0.112,0.114),Vector3(s*0.138,-0.062,0.018),SCARF,0.029)
		h.box(Vector3(0.018,0.017,0.125),Vector3(s*0.051,0.158,0),pant,0.008)
	h.box(Vector3(0.086,0.048,0.026),Vector3(0,-0.015,0.182),pant,0.01)
	h.sphere(Vector3(0.156,0.1726,0.181),Vector3.ZERO,INK)
	h.cylinder(0.16,0.048,Vector3(0,-0.016,0),trim,Basis.IDENTITY,1.155)
	h.sphere(Vector3(0.162,0.0648,0.1426),Vector3(0,-0.022,-0.084),Color(0.025,0.31,0.46,0))
	h.box(Vector3(0.22,0.16,0.23),Vector3(0,-0.114,-0.016),SCARF,0.069)
	torso = part(m,self)
	head = part(h,torso)
	head.position = Vector3(0,0.69,-0.05)
	if single:
		var d := Moule.new()
		var wide := 0.33 if style == "monoski" else 0.27
		var long := 1.5 if style == "monoski" else 1.16
		var middle := -0.12 if style == "monoski" else 0.0
		d.box(Vector3(wide,0.03,long),Vector3(0,0.035,middle),INK,0.014,Basis.IDENTITY,14)
		d.box(Vector3(wide*0.93,0.008,long*0.96),Vector3(0,0.052,middle),shell,0.003,Basis.IDENTITY,14)
		d.box(Vector3(wide*0.2,0.01,long*0.94),Vector3(0,0.054,middle),trim,0.003,Basis.IDENTITY,14)
		for end: float in [-1.0,1.0]:
			var length := 0.1 if style == "monoski" and end > 0 else 0.24
			var up := length > 0.2
			d.cylinder(wide/2,0.03,Vector3(0,0.07 if up else 0.035,middle+end*(long/2+length*0.12)),trim,Basis(Vector3(1,0,0),-end*0.3 if up else 0.0),length/wide*2)
		deck = part(d,self,true)
	else: add_child(deck)
	for s: float in [-1.0,1.0]: limb(s,shell,pant,trim)
	add_child(drift)
	if not ghost:
		cloud = Poudre.make(150,1.15,0.34,Color(0.84,0.91,1,0.42),true)
		clods = Poudre.make(440,0.7,0.019,Color(0.9,0.94,1,0.85))
		for system in [cloud,clods]:
			var p: ParticleProcessMaterial = system.process_material
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			system.emitting = false
			drift.add_child(system)
		var c: ParticleProcessMaterial = cloud.process_material
		c.emission_sphere_radius = 0.35; c.spread = 70; c.direction = Vector3(0,1,0.2); c.gravity = Vector3(0,-0.9,0)
		c.initial_velocity_min = 0.5; c.initial_velocity_max = 2.5; c.damping_min = 1.2; c.damping_max = 1.8
		var k: ParticleProcessMaterial = clods.process_material
		k.emission_sphere_radius = 0.22; k.spread = 42; k.gravity = Vector3(0,-9,0)
		k.initial_velocity_min = 1.4; k.initial_velocity_max = 4.8
		# Lumière réfléchie par la neige sur les volumes du skieur.
		var bounce := DirectionalLight3D.new()
		bounce.light_cull_mask = 4
		bounce.light_energy = 0.36
		bounce.light_specular = 0.2
		bounce.light_color = Color(0.87,0.94,1)
		bounce.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		bounce.quaternion = Quaternion(Vector3(0,0,1),Vector3(-0.76,0.38,0.52).normalized())
		add_child(bounce)

func limb(s: float, shell: Color, pant: Color, trim: Color) -> void:
	var leather := pant if style == "snowboard" else trim if style == "telemark" else Color.WHITE
	var l := {sign = s}
	var k := Moule.new()
	k.box(Vector3(0.112,0.036,1.71),Vector3(0,0.038,-0.105),INK,0.015,Basis.IDENTITY,14)
	k.box(Vector3(0.116,0.037,0.205),Vector3(0,0.065,-1.035),INK,0.016,Basis(Vector3(1,0,0),0.3))
	k.box(Vector3(0.114,0.035,0.22),Vector3(0,0.049,0.621),trim,0.015)
	k.box(Vector3(0.114,0.014,0.04),Vector3(0,0.061,0.46),Color.WHITE,0.005)
	k.box(Vector3(0.14,0.036,0.086),Vector3(0,0.102,0.205),WEAVE,0.008)
	l.ski = part(k,self,true)
	l.ski.visible = not single
	var b := Moule.new()
	b.box(Vector3(0.135,0.08,0.48),Vector3(0,0.071,0),INK,0.03)
	b.box(Vector3(0.144,0.185,0.335),Vector3(0,0.17,-0.03),leather,0.06)
	b.box(Vector3(0.16,0.16,0.19),Vector3(0,0.26,0),leather,0.04,Basis(Vector3(1,0,0),-0.23))
	b.box(Vector3(0.17,0.042,0.198),Vector3(0,0.273,0),shell,0.016)
	for y: float in [0.205,0.278]:
		b.box(Vector3(0.162,0.02,0.205),Vector3(0,y,-0.026),INK,0.008)
		b.box(Vector3(0.022,0.031,0.068),Vector3(s*0.079,y,-0.035),trim,0.007)
	l.boot = part(b,self)
	l.shin = rod(pant,0.076,0.091)
	l.thigh = rod(pant,0.094,0.111)
	var n := Moule.new()
	n.sphere(Vector3.ONE*0.095,Vector3.ZERO,pant)
	l.knee = part(n,self)
	l.sleeve = rod(shell,0.076,0.094,[trim])
	l.forearm = rod(shell,0.062,0.077,[trim])
	var g := Moule.new()
	g.sphere(Vector3(0.0724,0.094,0.0824),Vector3.ZERO,INK)
	g.sphere(Vector3.ONE*0.039,Vector3(-s*0.056,0.011,-0.036),pant)
	g.box(Vector3(0.113,0.024,0.135),Vector3(0,0.018,0),pant,0.012)
	l.hand = part(g,self)
	l.pole = rod(INK,0.009,0.013)
	var d := Moule.new()
	d.sphere(Vector3(0.046,0.0124,0.046),Vector3.ZERO,INK,6,12)
	l.basket = part(d,self)
	l.pole.visible = style != "snowboard"
	l.basket.visible = style != "snowboard"
	if not ghost:
		var ball := SphereMesh.new()
		ball.radius = 1; ball.height = 2; ball.radial_segments = 20; ball.rings = 24
		l.berm = MeshInstance3D.new()
		l.berm.mesh = ball
		l.berm.material_override = Decor.shader("motte")
		l.berm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l.berm.visible = false
		add_child(l.berm)
		l.powder = Poudre.make(230,0.5,0.085,Color(0.8,0.88,0.98,0.72),true)
		var p: ParticleProcessMaterial = l.powder.process_material
		p.direction = Vector3(0.74*s,0.62,0.44); p.spread = 24; p.gravity = Vector3(0,-5.5,0); p.damping_min = 1; p.damping_max = 1.6
		l.powder.emitting = false
		l.powder.position = Vector3(s*0.1 if single else 0.0,0.065,0.45)
		(deck if single else l.ski).add_child(l.powder)
	limbs.append(l)

func opacity(value: float) -> void: body.set_shader_parameter("force",value); for l in limbs: l.ski.material_override.set_shader_parameter("force",value)

func settle() -> void: contact = null; last_axis = null

static func join(node: Node3D, start: Vector3, end: Vector3) -> void:
	var delta := end-start
	var long := maxf(0.001,delta.length())
	node.transform = Transform3D(Basis(Quaternion(Vector3.UP,delta/long)).scaled_local(Vector3(1,long+0.028,1)),(start+end)*0.5)

static func curve(t: float, a: float, b: float) -> float:
	var u := clampf((t-a)/(b-a),0,1)
	return u*u*(3-2*u)
static func lying(t: float) -> float: return curve(t,0,0.16)*(1-curve(t,0.74,1))

## tumble : {progress, side, speed, ground}, vide debout.
func apply(pose: Pose, moving: bool, brake: float, speed: float, travel := 0.0, tumble := {}, deep := false) -> void:
	var turn := pose.turn
	var limp: float = lying(tumble.progress) if tumble else 0.0
	var loose := 0.0
	if tumble and style in ["alpine","monoski"]: loose = curve(tumble.progress,0.02,0.34)*(1-curve(tumble.progress,0.7,0.95))
	var rise := absf(turn)*Pose.BITE
	var shake := minf(1.5,speed/13) if moving and not tumble else 0.0
	var skid := turnY(-pose.slip*minf(1,speed/8) if moving else 0.0)
	var whole := react(shake,travel,0,absf(turn))
	if single: flex(deck,arch(moving,absf(turn),speed,brake),whole[2])
	torso.position = pose.pelvis()
	var vertical := quaternion.inverse()*Vector3.UP
	var grade := atan2(vertical.z,vertical.y)
	var pitch := 0.31+0.32*pose.compression-0.62*grade*(1-pose.tuck)+0.42*pose.tuck
	if style == "snowboard":
		var heel := maxf(0,-turn)
		var toe := maxf(0,turn)
		var fold := 0.16+0.34*pose.compression+0.42*heel-0.1*toe+0.3*pose.tuck
		var open := -1.12+0.35*pose.counter-0.16*turn
		torso.quaternion = turnX(0.55*grade)*turnZ(-0.30*turn-0.3*vertical.x)*turnY(open)*turnX(-fold)
		head.quaternion = turnX(fold*0.75)*turnY(-open*0.86-0.22*pose.anticipation)
	else:
		var tilt := 0.18 if style == "telemark" else 0.27
		torso.quaternion = turnZ(-tilt*turn-0.45*vertical.x)*turnY(0.78*pose.counter-0.08*turn)*turnX(-pitch*(0.72 if style == "telemark" else 1.0))
		head.quaternion = turnZ(tilt*0.8*turn)*turnY(0.28*pose.counter-0.30*pose.anticipation)*turnX(pitch-0.14+0.30*grade)
	if single:
		deck.quaternion = skid*turnZ(-pose.edge())*turnX(whole[1])
		deck.position = Vector3(0,rise+whole[0],0)
		if loose > 0: free_ski(deck,tumble,1,loose)
	if pose.pole_age < previous_age or pose.pole_age > 0.58: settle()
	for l in limbs:
		var s: float = l.sign
		var shoulder := torso.position+torso.quaternion*Vector3(s*0.215,0.445,0)
		var active := pose.pole_side == s
		if active and previous_age < Pose.REACH and pose.pole_age >= Pose.REACH:
			var aim := pose.side(s,shoulder)
			contact = transform*Vector3(aim.tip.x,-Pose.CLEARANCE,aim.tip.z)
		var planted = null
		if active and contact != null:
			var local: Vector3 = transform.affine_inverse()*contact
			if pose.pole_age-Pose.REACH < 0.065 and local.z < 0.43: planted = local
			else: contact = null
		var side := pose.side(s,shoulder,planted)
		var load := minf(1,maxf(0,-turn*s)+brake*0.75)
		var jolt := whole if single else react(shake,travel,s*0.17,load)
		Pose.absorb(side,jolt[0])
		if not single: flex(l.ski,arch(moving,load*0.8+absf(turn)*0.2,speed,brake),jolt[2])
		if limp > 0: flail(side,s,tumble,limp)
		var tip: Vector3 = side.tip
		if active and planted != null and planted.distance_to(tip) > 0.01: contact = null
		if active and contact != null: last_axis = tip-side.hand
		elif active and last_axis != null and pose.pole_age < 0.58:
			var k := clampf((pose.pole_age-Pose.REACH-0.04)/0.24,0,1)
			tip = side.hand+(last_axis*(1-k)+(tip-side.hand)*k).normalized()*1.22
		l.ski.position = side.ski+Vector3(0,rise,0)
		var carre := skid*turnZ(-pose.edge())*turnX(jolt[1])
		if style == "snowboard":
			l.boot.quaternion = carre*turnY(-1.2 if s < 0 else -1.66)
			l.boot.position = side.ski+Vector3(0,rise,0)
		else:
			l.boot.quaternion = carre*turnX(-side.heel)
			l.boot.position = l.ski.position+carre*Pose.lifted(Vector3.ZERO,side.heel)
		l.ski.quaternion = carre*turnY(s*(0.0 if limp > 0 else brake)*0.24)
		if limp > 0:
			var twist := turnX(limp*(0.5*s+0.5*sin(tumble.progress*19+s)))
			l.boot.quaternion = twist*l.boot.quaternion
			l.boot.position = side.ankle-l.boot.quaternion*Pose.CUFF
			l.ski.quaternion = twist*l.ski.quaternion
			l.ski.position = l.boot.position
			if loose > 0: free_ski(l.ski,tumble,s,loose)
		l.knee.position = side.knee
		join(l.shin,side.ankle,side.knee)
		join(l.thigh,side.knee,side.hip)
		join(l.sleeve,side.elbow,side.shoulder)
		join(l.forearm,side.hand,side.elbow)
		join(l.pole,tip,side.hand)
		var along := Quaternion(Vector3.UP,(side.hand-tip).normalized())
		l.basket.transform = Transform3D(Basis(along),tip+(side.hand-tip)*0.075)
		l.hand.transform = Transform3D(Basis(along),side.hand)
		if ghost: continue
		var pressure := 0.0 if limp > 0 else load
		var force := minf(1.4,speed/15)
		Poudre.rate(l.powder,((190 if deep else 12)*force+430*pressure*force)/460 if moving else 0.0)
		var v := 1.6+3.6*pressure*force
		l.powder.process_material.initial_velocity_min = v*0.6
		l.powder.process_material.initial_velocity_max = v*1.4
		var outward := -1.0 if turn > 0 else 1.0
		var push := (absf(turn) if s > 0 else 0.0) if single else maxf(load,absf(turn)*0.55)
		var heap := maxf(0,push-0.12)*minf(1,speed/9)*(1+absf(pose.slip)*2.5) if moving and limp == 0 else 0.0
		l.berm.visible = heap >= 0.03
		if heap >= 0.03:
			var beat := 1+0.16*sin(travel*3.1+s)+0.1*sin(travel*7.7)
			var half := 0.16 if style == "monoski" else 0.13 if style == "snowboard" else 0.055
			var yaw := skid*Vector3(outward*(half+0.03),0,0.28)
			l.berm.transform = Transform3D(Basis(skid).scaled_local(Vector3(0.045+0.05*heap,(0.022+0.06*heap)*beat,0.42+0.2*heap)),
				Vector3((0.0 if single else side.ski.x)+yaw.x,-Pose.CLEARANCE-0.012,(0.0 if single else side.ski.z)+yaw.z))
	previous_age = pose.pole_age
	if ghost: return
	var force := minf(1.3,speed/14)
	var k: ParticleProcessMaterial = clods.process_material
	if tumble:
		drift.global_transform = tumble.ground
		var energy: float = limp*minf(1.4,0.25+tumble.speed/9)*(1-tumble.progress)
		Poudre.rate(cloud,100*energy/130 if moving else 0.0)
		Poudre.rate(clods,energy if moving else 0.0)
		k.direction = Vector3(0.5*tumble.side,0.8,-0.5)
	else:
		# La neige profonde vole même en ligne droite.
		var pressure := minf(1,absf(turn)+brake*0.8+(0.42 if deep else 0.0))
		drift.transform = Transform3D(Basis.IDENTITY,Vector3(-turn*0.24,0.02,0.25))
		Poudre.rate(cloud,120*maxf(0,pressure-0.22)*force/130 if moving else 0.0)
		Poudre.rate(clods,maxf(0,pressure-0.2)*force if moving else 0.0)
		k.direction = Vector3(-0.8*(-1.0 if turn < 0 else 1.0),0.55,0.5)

func react(shake: float, travel: float, x: float, load: float) -> Array:
	var k := shake*(1-0.45*load)
	var front := Pose.chop(travel+0.75,x)
	return [k*Pose.chop(travel,x),k*(front-Pose.chop(travel-0.55,x))/1.3,k*(Pose.chop(travel+1.1,x)-front)*1.1]

func arch(moving: bool, load: float, speed: float, brake: float) -> float:
	return 0.006+0.032*load*minf(1,speed/12)+0.014*brake if moving else 0.002

func flex(node: MeshInstance3D, amount: float, flap: float) -> void:
	node.material_override.set_shader_parameter("bow",amount)
	node.material_override.set_shader_parameter("flap",flap)

## Membres relâchés : bras ouverts, jambes désaxées, genoux souples.
func flail(side: Dictionary, s: float, tumble: Dictionary, limp: float) -> void:
	var t: float = tumble.progress*15
	var open := 0.35 if s == tumble.side else 1.0
	var leg: Vector3 = side.ankle+Vector3(s*0.3*open,0.2+0.1*sin(t+s),-s*0.3+0.14*cos(t*0.8))*limp-side.hip
	side.ankle = side.hip+leg*minf(1,0.86/maxf(0.01,leg.length()))
	side.knee = Pose.joint(side.hip,side.ankle,0.454,0.432,Vector3(s*0.35*open,0,-1))
	var long: float = side.tip.distance_to(side.hand)
	var held: Vector3 = (side.tip-side.hand).normalized()
	var wide: Vector3 = side.shoulder+Vector3(s*(0.16+0.36*open),0.16*sin(t*1.1+s*2)+0.06,-0.2+0.16*cos(t+s))
	var arm: Vector3 = side.hand.lerp(wide,limp)-side.shoulder
	side.hand = side.shoulder+arm*minf(1,0.6/maxf(0.01,arm.length()))
	side.elbow = Pose.joint(side.shoulder,side.hand,0.32,0.315,Vector3(s*0.3,-0.7,0.6))
	side.tip = side.hand+(held*(1-limp*0.7)+Vector3(s*0.5*open,0.15*sin(t),0.9)*limp*0.7).normalized()*long

## Ski déchaussé : il saute, pivote et glisse à plat sur la neige.
func free_ski(node: Node3D, tumble: Dictionary, s: float, k: float) -> void:
	var hop := 0.42*sin(PI*minf(1,tumble.progress/0.3))
	var flat := Transform3D(Basis(turnY(s*(1.1+1.5*k))*turnZ(s*5*hop)),Vector3(s*(0.35+0.75*k),0.01+hop,-0.35-s*0.55*k))
	var target: Transform3D = transform.affine_inverse()*tumble.ground*flat
	var blend := minf(1,k*2.2)
	node.quaternion = node.quaternion.slerp(target.basis.get_rotation_quaternion(),blend)
	node.position = node.position.lerp(target.origin,blend)
