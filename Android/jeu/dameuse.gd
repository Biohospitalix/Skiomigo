class_name Dameuse
extends Node3D
## Mode dameuse : conduite, caméra et décor au mètre. La simulation et les maillages sont en Java (Groomer).
# Ordre des valeurs renvoyées par Groomer.step.
enum V {X,Y,Z,QX,QY,QZ,QW,EYE_X,EYE_Y,EYE_Z,AIM_X,AIM_Y,AIM_Z,SPEED,GRADE,WORKING,FRESH,GROUP,SHARE,HECTARES,NOTICE,HIT,HEADING}
var game: Jeu
var ski: Object
var decor := Decor.new()
var engin := Engin.new()
var camera := Camera3D.new()
var tiles := Node3D.new()
var ribbons := Node3D.new()
var nodes := {}
var ground: ShaderMaterial
var snow := Decor.shader("piste")
var velvet := Decor.shader("damage")
var pupitre := Pupitre.new()
var state := PackedFloat64Array()
var groups := []
var total := 0.0
var lever := 0.0
var steer := 0.0
var tiller := true
var prepared := false
var failed := false
var ready_to_drive := false
var paused := false
var hole := Vector3(0,0,-1)
var beep := 0.0
var cheer := 0.0
var finished := ""
var bumps := false
var worst := 0.0
var auto := false

func _ready() -> void:
	ski = game.ski
	bumps = game.order.groom.scene == "bumps"
	decor.sky = "evening" if bumps else "clear"
	add_child(decor)
	decor.apply(decor.sky)
	# L'ombre de l'engin, vue de plus loin que celle du skieur.
	decor.sun.directional_shadow_max_distance = 70
	for node in [engin,tiles,ribbons,camera]: add_child(node)
	engin.visible = false
	camera.near = 0.5; camera.far = 30500; camera.fov = 58
	ground = trou(Decor.shader("neige"),"void fragment() {","	if (max(abs(world.x-hole.x),abs(world.z-hole.y)) < hole.z) discard;")
	snow.set_shader_parameter("bosses",bumps)
	# Loin de l'engin, la neige intacte est dessinée plus haut : relever le ruban.
	velvet = trou(velvet,"void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;",
		"	VERTEX.y += lift*smoothstep(-9.0,1.0,max(abs(world.x-hole.x),abs(world.z-hole.y))-hole.z);")
	if not Decor.velvet: Decor.velvet = Decor.corduroy()
	velvet.set_shader_parameter("velours",Decor.velvet)
	velvet.set_shader_parameter("lift",0.75 if bumps else 0.95)
	var layer := CanvasLayer.new()
	add_child(layer)
	pupitre.game = self
	layer.add_child(pupitre)
	ski.awake(true)
	if game.test.has("mesure"): RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	ski.groom()

## Même ombrage, avec le carré où les carreaux au mètre prennent le relais.
static func trou(look: ShaderMaterial, after: String, line: String) -> ShaderMaterial:
	var made := Shader.new()
	made.code = look.shader.code.replace(after,after+"\n"+line+"\n").replace("varying vec3 world;","varying vec3 world;\nuniform vec3 hole = vec3(0.0,0.0,-1.0);\nuniform float lift = 0.0;")
	var out := ShaderMaterial.new()
	out.shader = made
	return out

func told(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT: hold(true); if ski: ski.groom_save()
		NOTIFICATION_APPLICATION_FOCUS_IN: hold(pupitre.sheet != null)
		NOTIFICATION_WM_GO_BACK_REQUEST: if not pupitre.back(): quit()

func quit() -> void:
	ski.sound(false,false)
	ski.leave()

func hold(on: bool) -> void:
	paused = on
	steer = 0
	pupitre.release()
	sound()

func sound() -> void:
	if ready_to_drive: ski.sound(not paused and game.option("sound",true),false)

func learn_groups() -> void:
	var found: Dictionary = JSON.parse_string(ski.groom_groups())
	groups = found.groups
	total = found.total

func join(group: int) -> void:
	ski.groom_join(group)
	lever = 0; steer = 0
	pupitre.queue_redraw()

func restart() -> void: ski.groom_restart()

func _process(delta: float) -> void:
	if failed: return
	if not prepared:
		var phase: int = ski.phase()
		if phase == 2: failed = true; pupitre.refresh()
		if phase != 1: return
		prepared = true
		learn_groups()
		auto = game.test.get("auto",false)
		if game.test.has("run"):
			restart()
			for i in groups.size(): if groups[i].name == game.test.run: join(i); break
	Engine.max_fps = 30 if game.calm or paused else 60
	if paused: return
	var dt := minf(0.1,delta)
	var wide := get_viewport().get_visible_rect().size.aspect() > 1
	state = ski.groom_step(dt,lever if ready_to_drive else 0.0,steer,tiller,wide,auto and ready_to_drive)
	draw_news()
	if not ready_to_drive:
		ready_to_drive = nodes.size() > 0 and decor.holder.get_child_count() > 0
		if not ready_to_drive: return
		engin.visible = true
		camera.make_current()
		sound()
		pupitre.refresh()
		print("SKI prêt dameuse ",Time.get_ticks_msec()," ms")
	else: game.adapt(delta)
	worst = maxf(worst,delta)
	var place := Vector3(state[V.X],state[V.Y],state[V.Z])
	engin.transform = Transform3D(Basis(Quaternion(state[V.QX],state[V.QY],state[V.QZ],state[V.QW]).normalized()),place)
	engin.update(state[V.SPEED],lever,tiller,state[V.WORKING] > 0,state[V.FRESH],dt)
	camera.look_at_from_position(Vector3(state[V.EYE_X],state[V.EYE_Y],state[V.EYE_Z]),Vector3(state[V.AIM_X],state[V.AIM_Y],state[V.AIM_Z]),Vector3.UP)
	decor.flakes.position = place
	# Signal de recul, puis fin de piste.
	beep += dt
	if state[V.SPEED] < -0.3 and beep > 0.9: beep = 0; ski.chime(1180.0)
	var done: String = ski.groom_finished()
	if done != "-":
		var name := done.substr(1)
		finished = Ecran.T("Piste terminée !") if name.is_empty() else Ecran.T("%@ est prête !").replace("%@",name)
		cheer = 4
		ski.chime(1320.0)
	cheer -= dt
	if cheer <= 0: finished = ""
	pupitre.queue_redraw()
	for strip in ribbons.get_children(): strip.visible = strip.get_meta("at").distance_squared_to(place) < 1690000
	if game.test.get("mesure",false) and Engine.get_process_frames()%120 == 0:
		print("SKI ",Engine.get_frames_per_second()," images/s, pire ",snappedf(worst*1000,1)," ms, appels ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),", triangles ",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),", calcul ",snappedf(Performance.get_monitor(Performance.TIME_PROCESS)*1000,0.1)," ms, piste ",snappedf(state[V.SHARE]*100,0.1)," %, ",ribbons.get_child_count()," rubans")
		worst = 0

func draw_news() -> void:
	for line: String in ski.groom_news():
		var f := line.split(" ")
		match f[0]:
			"clear":
				for strip in ribbons.get_children(): ribbons.remove_child(strip); strip.queue_free()
				for key in nodes.keys(): if key.begins_with("strip"): nodes.erase(key)
			"sector":
				decor.build(ski,{length = 1.0, rock = Array(ski.groom_rock()), ground = ground},"","novice")
				decor.apply(decor.sky)
				decor.sun.light_energy = decor.ridge.light_energy*(0.35+0.65*decor.sunlight(0))
			"drop":
				var old: Node = nodes.get("tile "+f[1]+" "+f[2])
				if old: old.queue_free(); nodes.erase("tile "+f[1]+" "+f[2])
			"hole":
				hole = Vector3(float(f[1]),float(f[2]),float(f[3]))
				for look in [ground,velvet]: look.set_shader_parameter("hole",hole)
			"tile","strip":
				var mesh := Decor.read(func(part): return ski.groom_mesh(line,part))
				if not mesh: continue
				var tile := f[0] == "tile"
				mesh.surface_set_material(0,snow if tile else velvet)
				var node: MeshInstance3D = nodes.get(line)
				if not node:
					node = MeshInstance3D.new()
					node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					if tile: node.position = Vector3(int(f[1])*32,0,int(f[2])*32)
					(tiles if tile else ribbons).add_child(node)
					nodes[line] = node
				node.mesh = mesh
				node.set_meta("at",mesh.get_aabb().get_center())
