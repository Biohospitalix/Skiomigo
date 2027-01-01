class_name Revoir
extends Node
## Descente enregistrée, rejouée par l'avatar du jeu, puis filmée si on le demande. Portage de ReliveView et ReliveFilm.
const FPS := 30
const FRAME := Vector2i(1080,1920)
const OUTRO := 75
var game: Jeu
var ski: Object
var lecteur := Lecteur.new()
var info := {}
var index := 0
var time := 0.0
var rate := 1.0
var playing := false
var prepared := false
var failed := false
## Avancement du film, -1 hors tournage.
var progress := -1.0
var stopped := false
var films := []
var worst := 0.0

func _ready() -> void:
	ski = game.ski
	var layer := CanvasLayer.new()
	add_child(layer)
	lecteur.game = self
	layer.add_child(lecteur)
	if filming(): progress = 0; lecteur.refresh(); ski.awake(true)
	ski.relive(0)

## Film demandé par le résumé de la journée : on tourne, puis on rend la main.
func filming() -> bool: return game.order.relive.film

func told(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT: if progress < 0: play(false)
		NOTIFICATION_WM_GO_BACK_REQUEST: if not lecteur.back(): quit()

func quit() -> void:
	# Un film en cours s'arrête entre deux images, puis l'écran se ferme ou revient.
	if progress >= 0 and prepared: stopped = true; return
	ski.sound(false,false)
	ski.leave()

func play(on: bool) -> void:
	if not prepared: return
	if on and time >= info.duration: time = 0
	playing = on
	ski.sound(on and game.option("sound",true),game.option("music",true))
	ski.awake(on)
	lecteur.refresh()

func seek(value: float) -> void: time = value; show(0)

func choose(key: String, value: Variant) -> void:
	game.test.erase(key)
	game.saved.set_value("jeu",key,value)
	game.saved.save("user://jeu/reglages.cfg")
	match key:
		"sky": game.decor.apply(value)
		"avatar": game.mount()
		"sound","music": ski.sound(playing and game.option("sound",true),game.option("music",true))
	show(0)

func show(delta: float) -> void:
	game.state = ski.relive_step(time,playing or progress >= 0)
	game.follow(delta)
	lecteur.queue_redraw()

func raise() -> void:
	game.course = JSON.parse_string(ski.course())
	info = JSON.parse_string(ski.relive_info())
	game.raise(info.title,info.difficulty)
	game.portrait = 0
	game.last_distance = -1

func _process(delta: float) -> void:
	if failed: return
	if not prepared:
		var phase: int = ski.phase()
		if phase == 2:
			if filming(): prepared = true; shoot(); return
			failed = true; lecteur.refresh()
		if phase != 1: return
		prepared = true
		raise()
		print("SKI prêt revivre ",Time.get_ticks_msec()," ms, ",snappedf(info.duration,0.1)," s, ",info.stretches)
		if filming(): shoot(); return
		time = info.duration*float(game.test.get("progress",0))
		if game.test.has("rate"): rate = game.test.rate
		lecteur.refresh()
		play(true)
		if game.test.has("film"): film(game.test.film == "whole")
		return
	if progress >= 0: return
	Engine.max_fps = 60 if playing and not game.calm else 30
	if not playing: return
	game.adapt(delta)
	worst = maxf(worst,delta)
	time = minf(info.duration,time+minf(0.25,delta)*rate)
	show(delta)
	if time >= info.duration: play(false)
	if game.test.get("mesure",false) and Engine.get_process_frames()%120 == 0:
		print("SKI ",Engine.get_frames_per_second()," images/s, pire ",snappedf(worst*1000,1)," ms, vitesse ",snappedf(game.state[Jeu.V.SPEED]*3.6,0.1))
		worst = 0

## Le passage le plus rapide ou la descente entière, puis retour au Journal avec la vidéo.
func film(whole: bool) -> void:
	play(false)
	progress = 0
	stopped = false
	lecteur.refresh()
	ski.awake(true)
	# Une longue descente est accélérée pour tenir en 90 secondes.
	var pace := maxf(1,info.duration/90) if whole else 1.0
	var made: bool = await turn(0,info.duration/pace if whole else 20.0,pace,0.0 if whole else -1.0,true)
	if made:
		ski.film_give(JSON.stringify({movie = true}))
		ski.leave()
		return
	progress = -1
	ski.awake(false)
	lecteur.problem = not stopped
	show(0)
	lecteur.refresh()

## Tous les extraits du résumé, l'un après l'autre. Une trace trop courte est passée.
func shoot() -> void:
	var clips: Array = game.order.relive.clips
	for i in clips.size():
		index = i
		if i > 0:
			ski.relive(i)
			while ski.phase() == 0: await get_tree().process_frame
			if ski.phase() == 1: raise()
		if stopped: break
		if ski.phase() == 1: await turn(i,clips[i].seconds,1.0,-1.0,false)
		if stopped: break
	if not stopped: ski.film_give(JSON.stringify({films = films}))
	ski.leave()

func turn(number: int, seconds: float, pace: float, start: float, outro: bool) -> bool:
	var span := minf(info.duration,seconds*pace)
	seconds = span/pace
	if seconds <= 1.5: return false
	var from: float = minf(ski.relive_highlight(span) if start < 0 else start,info.duration-span)
	if not ski.film_open(number,FRAME.x,FRAME.y,FPS): return false
	var studio := SubViewport.new()
	studio.size = FRAME
	studio.world_3d = get_viewport().world_3d
	studio.msaa_3d = Viewport.MSAA_2X
	studio.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(studio)
	game.camera.reparent(studio)
	game.camera.make_current()
	var poster := Bandeau.new()
	poster.game = self
	studio.add_child(poster)
	get_viewport().disable_3d = true
	Engine.max_fps = 0
	# Deux secondes d'élan pour que la caméra, la posture et les traces soient en place.
	game.last_distance = -1
	for step in range(-60,0):
		time = from+float(step)/FPS*pace
		if time >= 0: show(1.0/FPS)
	var count := int(seconds*FPS)
	var good := true
	var began := Time.get_ticks_usec()
	var last := began
	for step in count+(OUTRO if outro else 0):
		poster.ending = maxf(0,float(step-count)/OUTRO)
		if step < count: time = from+float(step)/FPS*pace; show(1.0/FPS)
		poster.queue_redraw()
		await RenderingServer.frame_post_draw
		if stopped: good = false; break
		var image := studio.get_texture().get_image()
		if image.get_format() != Image.FORMAT_RGBA8: image.convert(Image.FORMAT_RGBA8)
		if not ski.film_add(image.get_data()): good = false; break
		# La neige en suspension avance au rythme du film, pas à celui du tournage.
		var now := Time.get_ticks_usec()
		Engine.time_scale = clampf(1e6/FPS/maxf(1,now-last),0.05,2)
		last = now
		var whole: float = game.order.relive.clips.size() if filming() else 1
		progress = ((number if filming() else 0)+float(step)/(count+(OUTRO if outro else 0)))/whole
		lecteur.queue_redraw()
	Engine.time_scale = 1
	if not ski.film_close(good): good = false
	print("SKI film ",good," ",count," images, ",(Time.get_ticks_usec()-began)/1000000.0," s")
	get_viewport().disable_3d = false
	game.camera.reparent(game)
	game.camera.make_current()
	studio.queue_free()
	if good: films.append({file = number, start = ski.relive_moment(from), seconds = seconds})
	return good
