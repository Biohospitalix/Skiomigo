class_name Jeu
extends Node3D
## Boucle de jeu, caméra et commandes. La simulation, le décor et le son sont en Java (Game.Ski).
# Ordre des valeurs renvoyées par Game.Ski.advance.
enum V {DISTANCE,LANE,STEER,LATERAL,GLIDE,GRADE,LOAD,TUCK,BRAKE,ELAPSED,PASSED,SCORE,HIT,PLAYING,AIRBORNE,LIFT,ATTITUDE,RISE,IMPACT,TOP,
	FALLING,SIDE,STRADDLED,FALLS,JUMPS,POINTS,TOTAL,LAND_TIME,LAND_AIR,LAND_LENGTH,LAND_POINTS,LAND_BOOSTED,LAND_CLEAN,SPEED,FINISHED,
	HEADING,SKID,SPIN,FLIP,BUMPED,LAND_SPINS,LAND_FLIPS,CAPPED,TRAINING,ARCADE,SWAY,HOVER,SWELL}
const LENS := 55.0
const GAINS := {soft = 0.75, normal = 1.0, direct = 1.3}
var ski: Object
var order := {}
var course := {}
var index := 0
var state := PackedFloat64Array()
var reference := PackedFloat64Array([0,0])
var ready_to_play := false
var failed := false
var countdown := -1
var tick := 0.0
var best := 0.0
var record_broken := false
var ghost := {}
var splits := PackedFloat64Array()
var saved := ConfigFile.new()
var auto := false
var test := {}
var spent := 0
var sharp := 1.0
var second := 0.0
var slow := 0

var decor := Decor.new()
var tracks := Traces.new()
var camera := Camera3D.new()
var skier: Skieur
var rival: Skieur
var pose := Pose.new()
var rival_pose := Pose.new()
var ecran := Ecran.new()
var last_distance := -1.0
var last_time := 0.0
var heading := Vector3(0,0,-1)
var incline := 0.0
var lean := 0.0
var near := 0.0
var portrait := 1.0
var side := 0.0
var flying := false
# Tutoriel en cours, et dernier état des commandes reçu de Java.
var lesson := false
var hands := PackedFloat64Array([0,0,0])
var calm := false
var dameuse: Dameuse
var revoir: Revoir

func _ready() -> void:
	get_tree().quit_on_go_back = false
	ski = Engine.get_singleton("Ski")
	var density := DisplayServer.screen_get_dpi()/160.0
	get_window().content_scale_factor = density
	# Deux pixels par point suffisent, comme sur iPhone.
	sharp = minf(1,2/density)
	DirAccess.make_dir_recursive_absolute("user://jeu/fantomes")
	saved.load("user://jeu/reglages.cfg")
	sharp = minf(sharp,saved.get_value("jeu","sharp",sharp))
	get_viewport().scaling_3d_scale = sharp
	order = JSON.parse_string(ski.order())
	test = order.essai if order.get("essai") is Dictionary else {}
	if order.get("lang","fr") != "fr": Ecran.words = JSON.parse_string(ski.texts(order.lang))
	if order.has("groom"):
		# Mode dameuse : une autre boucle, le même décor.
		dameuse = Dameuse.new()
		dameuse.game = self
		set_process(false)
		set_process_unhandled_input(false)
		add_child(dameuse)
		return
	add_child(decor)
	add_child(tracks)
	camera.near = 0.5
	camera.far = 30500
	add_child(camera)
	if order.has("relive"):
		# Descente revécue : même décor, même skieur et même caméra, sans commandes.
		revoir = Revoir.new()
		revoir.game = self
		set_process(false)
		set_process_unhandled_input(false)
		decor.sky = option("sky","clear")
		add_child(revoir)
		return
	var layer := CanvasLayer.new()
	add_child(layer)
	ecran.game = self
	layer.add_child(ecran)
	decor.sky = option("sky","clear")
	if test.has("sky"): decor.sky = test.sky
	if test.has("mesure"): RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	if order.runs.is_empty(): failed = true; ecran.refresh(); return
	index = order.runs.size()-1 if order.get("latest",false) else 0
	load_course()

func option(key: String, fallback: Variant) -> Variant:
	return test[key] if test.has(key) else saved.get_value("jeu",key,fallback)

func choose(key: String, value: Variant) -> void:
	test.erase(key)
	saved.set_value("jeu",key,value)
	saved.save("user://jeu/reglages.cfg")
	match key:
		"sky": decor.apply(value)
		"event","snow": load_course()
		"controls": if not playing() and not finished() and state.size() > 0 and state[V.DISTANCE] == 0: fresh()
		"training": if state.size() > 0 and state[V.DISTANCE] == 0: fresh()
		"avatar": mount(); fresh()
		"goal": load_record()
		"sound","music": if playing(): ski.sound(option("sound",true),option("music",true))
	ecran.refresh()

func playing() -> bool: return state.size() > 0 and state[V.PLAYING] > 0
func finished() -> bool: return state.size() > 0 and state[V.FINISHED] > 0
func jumping() -> bool: return option("goal","time") == "jumps" and course.get("jumps",0) > 0
func steering() -> String:
	var mode: String = option("controls","arrows")
	return "arrows" if mode == "tilt" and not has_sensor() else mode
func has_sensor() -> bool: return Input.get_gravity().length() > 1
func ranked() -> bool: return state[V.TRAINING] == 0 and state[V.ARCADE] == 0
## Les commandes lisent les doigts en Java, à l'image suivante.
func handle() -> void: ski.handle(steering(),GAINS[option("steering","normal")],ecran.safe.size.x)

func load_course() -> void:
	ready_to_play = false
	failed = false
	countdown = -1
	tracks.clear()
	ski.stage(index,option("event","giant"),option("snow","groomed"))
	course = JSON.parse_string(ski.course())
	if course.is_empty(): failed = true
	else: fresh()
	ecran.refresh()

func fresh() -> void:
	handle()
	ski.prepare(option("avatar","alpine"),option("training",false) or lesson,steering() == "lanes")
	ski.teach(lesson)
	state = ski.advance(0.0,true)
	reference = PackedFloat64Array([0,0])
	splits = PackedFloat64Array()
	last_distance = -1
	load_record()

func record_key(style: String) -> String:
	return course.key+("" if style == "alpine" else "."+style)+(".jumps" if jumping() else "")+(".training" if state[V.TRAINING] > 0 else ".arcade" if state[V.ARCADE] > 0 else "")

func load_record() -> void:
	var key := record_key(option("avatar","alpine"))
	best = saved.get_value("records",key,0.0)
	record_broken = false
	ghost = {}
	var path := "user://jeu/fantomes/"+key+".json"
	if not jumping() and FileAccess.file_exists(path):
		var found = JSON.parse_string(FileAccess.get_file_as_string(path))
		if found is Dictionary: ghost = found

func keep() -> void:
	var key := record_key(option("avatar","alpine"))
	# Le mode a pu changer pendant une pause : relire le bon record.
	best = saved.get_value("records",key,0.0)
	if jumping():
		if state[V.POINTS] <= best or state[V.POINTS] <= 0: return
		best = state[V.POINTS]
	else:
		if best > 0 and state[V.TOTAL] >= best: return
		best = state[V.TOTAL]
		# Le fantôme affiché à l'arrivée reste le précédent, pour montrer l'écart.
		var file := FileAccess.open("user://jeu/fantomes/"+key+".json",FileAccess.WRITE)
		if file: file.store_string(JSON.stringify({time = best, splits = Array(splits), trace = Array(ski.trace())}))
	record_broken = true
	saved.set_value("records",key,best)
	saved.save("user://jeu/reglages.cfg")

func mount() -> void:
	if skier: skier.queue_free()
	if rival: rival.queue_free()
	var style: String = option("avatar","alpine")
	skier = Skieur.new(style)
	rival = Skieur.new(style,true)
	rival.visible = false
	add_child(skier)
	add_child(rival)
	last_distance = -1

## Descente depuis le départ. La toute première passe par le tutoriel.
func start() -> void:
	lesson = not option("learned",false) and test.is_empty()
	restart()

func learn() -> void:
	lesson = true
	restart()

## Passer le tutoriel relance une vraie descente, à pleine vitesse.
func skip() -> void:
	learned()
	lesson = false
	restart()

func learned() -> void:
	if saved.get_value("jeu","learned",false): return
	saved.set_value("jeu","learned",true)
	saved.save("user://jeu/reglages.cfg")

func restart() -> void:
	ski.restart()
	fresh()
	resume()

func resume() -> void:
	countdown = 3
	tick = 0.62
	handle()
	ski.level(true)
	if option("sound",true): ski.sound(true,option("music",true)); ski.chime(660.0)
	ski.awake(true)
	ecran.refresh()

func pause() -> void:
	var was := playing() or countdown >= 0
	countdown = -1
	ski.play(false)
	ski.sound(false,false)
	ski.awake(false)
	if state.size() > 0: state[V.PLAYING] = 0
	if was: ecran.refresh()

func select(next: int) -> void:
	index = next
	lesson = false
	load_course()

func _notification(what: int) -> void:
	if dameuse: dameuse.told(what); return
	if revoir: revoir.told(what); return
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT: if ski: pause()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if ecran.back(): return
			if playing() or countdown >= 0: pause()
			else: ski.leave()

func _unhandled_input(event: InputEvent) -> void:
	if not (playing() or countdown >= 0): return
	if event is InputEventScreenTouch:
		var at: Vector2 = event.position-ecran.safe.position
		ski.touch(0 if event.pressed else 3 if event.canceled else 2,event.index,float(at.x),float(at.y))
	elif event is InputEventScreenDrag:
		var at: Vector2 = event.position-ecran.safe.position
		ski.touch(1,event.index,float(at.x),float(at.y))

## Deux secondes de suite sous 50 images/s : réduire la définition de la 3D, puis le lissage.
func adapt(delta: float) -> void:
	second += delta
	if second < 1: return
	second = 0
	# 30 images/s quand l'appareil chauffe ou économise sa batterie. La physique ne change pas.
	calm = ski.calm()
	if calm: slow = 0; return
	slow = slow+1 if Engine.get_frames_per_second() < 50 else 0
	if slow < 2: return
	slow = 0
	if sharp > 0.5:
		sharp = maxf(0.5,sharp*0.85)
		get_viewport().scaling_3d_scale = sharp
		saved.set_value("jeu","sharp",sharp)
	else: get_viewport().msaa_3d = Viewport.MSAA_DISABLED

var plan: ImageTexture
var plan_place: PackedFloat64Array

func _process(delta: float) -> void:
	if not ski or order.runs.is_empty(): return
	Engine.max_fps = 60 if (playing() or countdown >= 0 or not ready_to_play) and not calm else 30
	if not ready_to_play:
		var phase: int = ski.phase()
		if phase == 1:
			course = JSON.parse_string(ski.course())
			var run: Dictionary = order.runs[index]
			raise(run.name,run.difficulty)
			ready_to_play = true
			print("SKI prêt ",RenderingServer.get_current_rendering_method()," ",Time.get_ticks_msec()," ms")
			if test.has("progress"):
				ski.place(float(test.progress))
				auto = true
				portrait = 0
				ski.play(true)
				state = ski.advance(0.001,true)
				if option("sound",true): ski.sound(true,option("music",true))
			ecran.refresh()
			# Les commandes s'affichent une fois avant la toute première descente.
			if test.get("guide",false) or (test.is_empty() and not saved.get_value("jeu","guided",false)):
				saved.set_value("jeu","guided",true)
				saved.save("user://jeu/reglages.cfg")
				ecran.guide()
		elif phase == 2 and not failed: failed = true; ecran.refresh()
		if not ready_to_play: return
	if reference[0] <= 0:
		reference = ski.medals()
		if reference[0] > 0: ecran.refresh()
	if steering() == "tilt" and (playing() or countdown >= 0):
		var g := Input.get_gravity()
		ski.sense(float(g.x),float(g.y),float(g.z),delta,countdown > 0)
	if countdown >= 0:
		tick -= delta
		if tick <= 0:
			countdown -= 1
			tick = 0.62
			if countdown == 0:
				if option("sound",true): ski.chime(1320.0)
				if steering() == "tilt": ski.level(false)
				ski.play(true)
				state[V.PLAYING] = 1
				tick = 0.5
			elif countdown > 0 and option("sound",true): ski.chime(660.0)
	if playing():
		adapt(delta)
		if auto: ski.pilot(17.0,bool(test.get("fall",false)),str(test.get("trick","")))
		else: handle()
		var passed := state[V.PASSED]
		state = ski.advance(delta,auto)
		if state[V.PASSED] > passed or not playing(): splits = ski.splits()
		if not playing():
			if not auto or test.get("garde",false): keep()
			ski.sound(false,false)
			ski.awake(false)
			ecran.refresh()
	if test.get("mesure",false) and Engine.get_process_frames()%120 == 0:
		print("SKI ",Engine.get_frames_per_second()," images/s, appels ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),", triangles ",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),", calcul ",snappedf(Performance.get_monitor(Performance.TIME_PROCESS)*1000,0.1)," ms, dont pose ",spent/1000.0," ms, 3D ",RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())," / ",RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()))
		spent = 0
	hands = ski.hands()
	if lesson:
		var now: PackedFloat64Array = ski.lesson()
		if now.size() > 0 and (now[0] < 0 or finished()): learned()
		ecran.teach(now if playing() or countdown >= 0 else PackedFloat64Array())
	else: ecran.teach(PackedFloat64Array())
	var began := Time.get_ticks_usec()
	follow(delta)
	if test.get("mesure",false): spent = maxi(spent,Time.get_ticks_usec()-began)
	ecran.hud.queue_redraw()

## Monter le décor préparé par Java, le plan et le skieur.
func raise(title: String, difficulty: String) -> void:
	decor.build(ski,course,title,difficulty)
	var drawing: PackedByteArray = ski.plan()
	plan_place = ski.plan_place()
	plan = null
	if drawing.size() == 312*396*4: plan = ImageTexture.create_from_image(Image.create_from_data(312,396,false,Image.FORMAT_RGBA8,drawing))
	mount()

func place(distance: float, lane: float, lateral: float, speed: float, ahead: Vector3) -> Dictionary:
	var local := decor.lane(distance+0.9,lane)-decor.lane(distance-0.9,lane)
	var across: Vector3 = decor.frame(distance)[1]
	var right := across.normalized() if across.length() > 0.1 else Vector3(-ahead.z,0,ahead.x)
	var slope := right.cross(local)
	var normal := slope.normalized() if slope.y > 0.01 else Vector3.UP
	var forward := normal.cross(right).normalized()
	var turn := Basis(right,normal,-forward).orthonormalized().get_rotation_quaternion()
	return {position = decor.lane(distance,lane)+normal*Pose.CLEARANCE, normal = normal, right = right,
		turn = turn*Skieur.turnY(-atan2(9*lateral,maxf(6,speed)))}

func facing(distance: float) -> Vector3:
	var axis: Vector3 = decor.frame(distance+5)[0]-decor.frame(distance-4)[0]
	return axis.normalized() if axis.length() > 0.1 else Vector3(0,0,-1)

func sample(elapsed: float) -> Dictionary:
	if ghost.is_empty(): return {}
	var trace: Array = ghost.trace
	var n := trace.size()/3
	var at := elapsed/0.2
	if n < 2 or at >= n-1: return {}
	var i := int(at)
	var t := at-i
	var lane: float = trace[3*i+1]
	var next: float = trace[3*i+4]
	return {distance = lerpf(trace[3*i],trace[3*i+3],t), lane = lerpf(lane,next,t), lateral = (next-lane)/0.2, lift = lerpf(trace[3*i+2],trace[3*i+5],t)}

func follow(delta: float) -> void:
	var distance := state[V.DISTANCE]
	var lane := state[V.LANE]
	var glide := state[V.GLIDE]
	var airborne := state[V.AIRBORNE] > 0
	var falling := state[V.FALLING]
	var moving := playing()
	var evening := decor.sky == "evening"
	var ahead := facing(distance)
	var gone := distance-last_distance
	var reset := last_distance < 0 or gone < 0 or gone > 8
	var dt := 0.12 if reset else maxf(0,state[V.ELAPSED]-last_time)
	last_distance = distance
	last_time = state[V.ELAPSED]
	if reset:
		pose = Pose.new(); rival_pose = Pose.new()
		heading = ahead
	pose.style = skier.style
	rival_pose.style = skier.style
	var terrain := 0.3 if falling >= 0 else (0.45 if state[V.RISE] > -2.5 else -0.1) if airborne else (state[V.LOAD]-1/sqrt(1+state[V.GRADE]*state[V.GRADE]))*0.5+((state[V.SWELL]-0.15)*1.1 if course.get("snow","") == "moguls" else 0.0)
	pose.update(dt,glide,state[V.STEER]*0.56,state[V.LATERAL],state[V.SWAY],terrain,distance,state[V.TUCK])
	var toward := heading+(ahead-heading)*(1-exp(-10*dt))
	heading = toward.normalized() if toward.length() > 0.1 else ahead
	var spot := place(distance,lane,state[V.LATERAL],glide,ahead)
	var normal: Vector3 = spot.normal
	var right: Vector3 = spot.right
	# Bosse sous un skieur tombé.
	var bed := Vector3(0,state[V.SWELL],0)
	var sunlight := decor.sunlight(distance)
	decor.sun.light_energy = decor.ridge.light_energy*sunlight
	# En poudreuse, les skis disparaissent sous la surface.
	var deep: bool = course.get("powder",false)
	var sunk := 0.13 if deep and not airborne else 0.0
	skier.position = spot.position+Vector3(0,state[V.LIFT],0)-normal*sunk
	skier.quaternion = spot.turn*Skieur.turnX(state[V.ATTITUDE])
	# Skis en travers de la trajectoire : le dérapage se voit.
	if state[V.SKID] > 0.02: skier.quaternion *= Skieur.turnY(-absf(state[V.SKID]*0.55)*(-1.0 if state[V.HEADING] < 0 else 1.0))
	if state[V.SPIN] != 0 or state[V.FLIP] != 0:
		# Tourner autour du bassin, pas autour des skis.
		var waist := Vector3(0,0.72,0)
		var from := skier.quaternion*waist
		skier.quaternion *= Skieur.turnY(-state[V.SPIN])*Skieur.turnX(state[V.FLIP])
		skier.position += from-skier.quaternion*waist
	var tumble := {}
	if falling >= 0:
		# Une roulade, une glissade sur le flanc, puis on se relève.
		var side := state[V.SIDE]
		var t := falling
		tumble = {progress = t, side = side, speed = glide, ground = Transform3D(Basis(spot.turn),spot.position+bed-normal*Pose.CLEARANCE)}
		var lying := Skieur.lying(t)
		var roll := Skieur.turnZ(-side*1.5*lying)*Skieur.turnX(-TAU*Skieur.curve(t,0.02,0.5))
		var spin := Skieur.turnY(side*(1.1*lying+0.25*sin(t*14)*lying*(1-t)))
		var hop := 0.55*sin(PI*minf(1,t/0.3))+(0.16*sin(PI*minf(1,(t-0.3)/0.16)) if t > 0.3 else 0.0)
		skier.quaternion = spot.turn*spin*roll
		skier.position = spot.position+bed+normal*(0.72-0.51*lying+hop)-skier.quaternion*Vector3(0,0.72,0)
	if flying != airborne: flying = airborne; skier.settle()
	skier.apply(pose,moving and not airborne,maxf(state[V.BRAKE],maxf(state[V.SKID]*1.2,state[V.IMPACT]*1.3)),glide,distance,tumble,deep)
	if reset: tracks.clear()
	tracks.shade(sunlight,evening)
	if airborne: tracks.lift()
	elif gone > 0 and not reset:
		if tumble:
			if Skieur.lying(falling) > 0.5 and falling > 0.24: tracks.slide(spot.position+bed+normal*(0.014-Pose.CLEARANCE),right)
			else: tracks.lift()
		else:
			var spread := 0.1 if skier.style == "snowboard" else 0.13 if skier.style == "monoski" else 0.154+pose.compression*0.056
			tracks.add(skier.position+normal*(0.014+sunk-Pose.CLEARANCE),skier.basis.x,spread,absf(pose.turn)*0.09+maxf(state[V.BRAKE],state[V.SKID]*1.5)*0.16+(0.11 if deep else 0.0))
	var other := sample(state[V.ELAPSED]) if distance > 0 or moving else {}
	rival.visible = not other.is_empty() and other.distance >= distance-1.5
	if rival.visible:
		var speed := maxf(5,glide)
		rival_pose.update(dt,speed,other.lateral*0.3,other.lateral,0,0,other.distance)
		var there := place(other.distance,other.lane,other.lateral,speed,facing(other.distance))
		rival.position = there.position+Vector3(0,other.lift,0)
		rival.quaternion = there.turn
		rival.apply(rival_pose,false,0,0)
		# Le fantôme s'efface au contact pour ne jamais masquer la ligne.
		rival.opacity(clampf((there.position.distance_to(spot.position)-0.8)*0.2,0.06,0.42))
	aim(delta,dt,reset,lane,glide,right,falling)

## La caméra ne suit qu'une partie de la pente, avec retard : l'écart entre l'horizon et la piste reste l'angle réel.
func aim(delta: float, dt: float, reset: bool, lane: float, glide: float, right: Vector3, falling: float) -> void:
	var distance := state[V.DISTANCE]
	var down: Vector3 = decor.frame(distance+15)[0]-decor.frame(distance-3)[0]
	var slope := atan2(-down.y,maxf(0.1,Vector2(down.x,down.z).length()))
	incline = slope if reset else incline+(slope-incline)*(1-exp(-3.2*dt))
	lean += (pose.turn*0.045-lean)*(1-exp(-5*dt))
	var pitch := 0.07+clampf(incline,-0.2,0.75)*0.62
	camera.set_perspective(LENS+minf(9,maxf(0,glide-8)*0.5),camera.near,camera.far)
	# Laisser le skieur se décaler à l'écran avant de le rejoindre.
	side = lane if reset else side+(lane-side)*(1-exp(-4.5*dt))
	var flat := Vector3(heading.x,0,heading.z).normalized()
	near = 0.0 if reset else near+((1.0 if falling >= 0 and falling < 0.8 else 0.0)-near)*(1-exp(-3.5*dt))
	var back := 8.1-3.7*near
	var eye := decor.lane(distance,side*0.88)-heading*back+Vector3(0,2.25,0)
	eye.y = maxf(eye.y,decor.lane(distance-back,side*0.88).y+1.3)+state[V.HOVER]*0.5
	var focus := eye+flat*10-Vector3(0,10*tan(pitch+0.16*near),0)-right*side*1.1
	var up := (Vector3.UP+right*lean).normalized()
	# Du portrait de départ à la poursuite, en un seul mouvement.
	var showcase := not revoir and distance == 0 and not playing() and countdown < 0
	portrait = 1.0 if showcase else maxf(0,portrait-delta/1.3)
	if portrait > 0:
		var k := smoothstep(0,1,portrait)
		var chest := skier.position+Vector3(0,0.9,0)
		var aside := chest+heading*3.6+right*3.6+Vector3(0,0.7,0)
		# Contourner le skieur au lieu de le traverser.
		eye = eye.lerp(aside,k)+right*sin(PI*k)*2.4
		focus = focus.lerp(chest-Vector3(0,0.72,0),k)
		up = up.lerp(Vector3.UP,k)
	if test.get("side",false):
		eye = skier.position-heading*0.68-right*3.15+Vector3(0,1.05,0)
		focus = skier.position+Vector3(0,0.93,0)
		up = Vector3.UP
	# Panorama seul, pour comparer au vrai paysage : cap en degrés depuis le nord.
	if test.has("look"):
		var cap := deg_to_rad(float(test.look))
		eye = decor.frame(distance)[0]+Vector3(0,45,0)
		focus = eye+Vector3(sin(cap),0.06,-cos(cap))*10
		up = Vector3.UP
	if eye.distance_to(focus) > 0.01: camera.look_at_from_position(eye,focus,up)
	decor.flakes.position = decor.frame(distance)[0]+flat*11+Vector3(0,3,0)
