class_name Pose
## Posture du skieur. Portage de SkiPose, repère des skis en mètres, -Z vers les spatules.
const REACH := 0.19
const CLEARANCE := -0.032
const BITE := 0.006
const TOE := Vector3(0,0.05,-0.2)
const CUFF := Vector3(0,0.158,-0.025)
var style := "alpine"
var turn := 0.0
var lead := 0.0
var compression := 0.32
var anticipation := 0.0
var counter := 0.0
var tuck := 0.0
var pole_side := 0.0
var pole_age := 1.0
var slip := 0.0
var previous := 0.0
var acceleration := 0.0
var last_arc := 0.0
var straight := 0.0
var extension := 0.0

func update(dt: float, speed: float, steering: float, lateral: float, bend: float, terrain: float, distance: float, crouch := 0.0) -> void:
	if dt <= 0: return
	var response := 1-exp(-15*dt)
	var change := (lateral-previous)/dt
	previous = lateral
	acceleration += (clampf(change*0.68,-1,1)-acceleration)*response
	var desired := clampf(0.68*acceleration+0.33*lateral+steering*0.44+bend,-1,1)
	anticipation += (clampf(steering*1.35+bend+acceleration*0.45,-1,1)-anticipation)*response
	counter += (atan2(lateral*9,maxf(6,speed))-counter)*(1-exp(-14*dt))
	tuck += (crouch-tuck)*(1-exp(-6*dt))
	pole_age += dt
	straight = straight+dt if absf(desired) < 0.085 else 0.0
	if straight > 0.65: last_arc = 0
	var intent := 0.68*anticipation+0.32*desired
	if style != "snowboard" and absf(intent) > 0.17 and tuck < 0.4 and pole_age > 0.62 and intent*last_arc <= 0:
		last_arc = 1.0 if intent > 0 else -1.0
		pole_side = last_arc
		pole_age = 0
	var old := turn
	turn += (desired-turn)*(1-exp(-8*dt))
	slip += (clampf((turn-old)/dt*0.075,-0.17,0.17)-slip)*(1-exp(-9*dt))
	lead += (tanh(turn*3.2)-lead)*(1-exp(-7*dt))
	var unloading := maxf(0,absf(old)-absf(turn))/dt
	extension += (minf(1,unloading*0.38)-extension)*response
	var flex := 0.22+speed*0.013+absf(turn)*0.43+clampf(terrain,-0.15,0.3)+tuck*0.5
	var bumps := 0.026*sin(distance*0.44)+0.015*sin(distance*0.93)
	compression += (clampf(flex+bumps-extension*0.23,0,1)-compression)*response

func edge() -> float: return turn*(0.58 if style == "telemark" else 0.72)

static func chop(d: float, x: float) -> float:
	return 0.0085*sin(d*1.9+x*5)+0.0055*sin(d*4.3-x*9+1)+0.003*sin(d*8.9+x*17)

static func absorb(side: Dictionary, height: float) -> void:
	var out: Vector3 = side.knee-(side.ankle+side.hip)/2
	side.ski += Vector3(0,height,0)
	side.ankle += Vector3(0,height,0)
	side.knee = joint(side.hip,side.ankle,0.454,0.432,out)

func roll(v: Vector3) -> Vector3:
	var c := cos(edge())
	var s := sin(edge())
	return Vector3(v.x*c+v.y*s,-v.x*s+v.y*c,v.z)

func pelvis() -> Vector3:
	var low := 0.951-compression*0.226-tuck*0.07
	var arc := turn*turn
	match style:
		"telemark": return Vector3(turn*0.36,low-0.06*arc-0.115*absf(lead),0.03)
		"monoski": return Vector3(turn*0.45,low-arc*0.085,0.04+0.11*compression+tuck*0.05)
		"snowboard":
			var heel := maxf(0,-turn)
			var toe := maxf(0,turn)
			return Vector3(0.02-0.47*heel+0.43*toe-0.07*compression,low-0.03-0.17*heel-0.08*toe,0)
	return Vector3(turn*0.53,low-arc*0.055,0.036+0.108*compression+tuck*0.05)

## Triangle hanche-genou-cheville ou épaule-coude-poignet.
static func joint(a: Vector3, b: Vector3, upper: float, lower: float, direction: Vector3) -> Vector3:
	var distance := maxf(0.0001,a.distance_to(b))
	var axis := (b-a)/distance
	var along := (upper*upper-lower*lower+distance*distance)/(2*distance)
	var offset := direction-axis*axis.dot(direction)
	return a+axis*along+offset*(sqrt(maxf(0,upper*upper-along*along))/maxf(0.0001,offset.length()))

static func ease_in(t: float) -> float:
	var u := clampf(t,0,1)
	return u*u*(3-2*u)

static func lifted(v: Vector3, angle: float) -> Vector3:
	var d := v-TOE
	return TOE+Vector3(d.x,d.y*cos(angle)+d.z*sin(angle),d.z*cos(angle)-d.y*sin(angle))

func side(s: float, shoulder: Vector3, planted = null) -> Dictionary:
	if style == "snowboard":
		var foot := roll(Vector3(-0.015,0.165,s*0.27))
		var hips := pelvis()+Vector3(0,0,s*0.105)
		var grip := shoulder+Vector3(0.2-turn*0.1,-0.2+0.06*absf(turn),s*0.36)*(1-tuck)+Vector3(0.24,-0.3,s*0.06)*tuck
		var bent := joint(shoulder,grip,0.32,0.315,Vector3(-0.25,-0.9,s*0.3))
		return {ski = Vector3(0,0,s*0.27), ankle = foot, knee = joint(hips,foot,0.454,0.432,Vector3(1,0.1,s*0.42)), hip = hips,
			shoulder = shoulder, elbow = bent, hand = grip, tip = grip+(grip-bent)*0.3, heel = 0.0}
	var inside := maxf(0,turn*s)
	var heel := 0.0
	var ski := Vector3(s*(0.154+compression*0.056),0,-turn*s*0.096)
	if style == "telemark":
		ski = Vector3(s*(0.105+compression*0.02),0,lead*s*0.29)
		heel = 0.72*maxf(0,lead*s)
	elif style == "monoski": ski = roll(Vector3(s*0.078,0,0))
	var ankle := ski+roll(lifted(CUFF,heel))+Vector3(0,absf(turn)*BITE,0)
	var hip := pelvis()+Vector3(s*0.112,-s*turn*0.032,-s*turn*0.032)
	var inward := -s*0.05 if style == "monoski" else s*0.045
	var knee := joint(hip,ankle,0.454,0.432,Vector3(turn*0.68+inward,0,-1))
	var age := pole_age if s == pole_side else 1.0
	var flick := ease_in(age/REACH)*(1-ease_in((age-REACH)/0.31))
	var reach := ease_in(age/0.145)*(1-ease_in((age-0.145)/0.48))
	var hand := shoulder+Vector3(s*(0.175+inside*0.055+reach*0.035),-0.254+reach*0.11+inside*0.035,-0.345-reach*0.115)
	hand += (shoulder+Vector3(-s*0.06,-0.19,-0.44)-hand)*tuck
	hand.y = minf(hand.y,1.076)
	var lift := maxf(0,hand.y+CLEARANCE)
	var drop := minf(lift,0.735+inside*0.085)*(1-flick)*(1-tuck*0.72)+lift*flick
	var radius := sqrt(maxf(0,1.22*1.22-drop*drop))
	var angle := 0.19+0.12*inside+0.64*flick
	var tip := hand+Vector3(s*radius*sin(angle),-drop,radius*cos(angle))
	if planted != null:
		var corrected: Vector3 = planted+(hand-planted).normalized()*1.22
		if corrected.distance_to(shoulder) < 0.627 and hand.distance_to(corrected) < 0.14:
			tip = planted
			hand = corrected
	return {ski = ski, ankle = ankle, knee = knee, hip = hip, shoulder = shoulder,
		elbow = joint(shoulder,hand,0.32,0.315,Vector3(s*0.42,-0.82,0.64)), hand = hand, tip = tip, heel = heel}
