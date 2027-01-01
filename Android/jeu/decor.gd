class_name Decor
extends Node3D
## Piste, versant, lumières et ciel. Les maillages arrivent prêts de Java.
const GRADES := {novice = Color(0,0.61,0.26), easy = Color(0.01,0.32,0.86), intermediate = Color(0.9,0.025,0.07),
	advanced = Color(0.07,0.07,0.07), other = Color(0.42,0.42,0.42)}
const SKIES := ["clear","evening","snow"]
var centers: PackedVector3Array
var rights: PackedVector3Array
var exposure: PackedFloat32Array
var length := 1.0
var sun := DirectionalLight3D.new()
var ridge := DirectionalLight3D.new()
var world := Environment.new()
var dome: ShaderMaterial
var flakes: GPUParticles3D
var sky := "clear"
var holder := Node3D.new()

func _ready() -> void:
	add_child(holder)
	world.background_mode = Environment.BG_COLOR
	world.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	world.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	world.tonemap_exposure = 1.12
	world.adjustment_enabled = true
	world.adjustment_saturation = 1.12
	world.adjustment_contrast = 1.03
	world.fog_enabled = true
	world.fog_mode = Environment.FOG_MODE_DEPTH
	world.fog_density = 1.0
	world.fog_sky_affect = 0.0
	world.fog_light_energy = 1.0
	var node := WorldEnvironment.new()
	node.environment = world
	add_child(node)
	# Le versant garde sa lumière propre quand le skieur entre dans une ombre portée.
	ridge.light_cull_mask = 2
	sun.light_cull_mask = 5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 46
	sun.directional_shadow_fade_start = 0.75
	sun.shadow_opacity = 0.69
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 0.8
	sun.shadow_blur = 1.2
	for light in [ridge,sun]:
		light.light_specular = 0.6
		light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		add_child(light)
	var ball := SphereMesh.new()
	ball.radius = 50; ball.height = 100; ball.radial_segments = 32; ball.rings = 16
	dome = shader("ciel")
	var shell := MeshInstance3D.new()
	shell.mesh = ball
	shell.material_override = dome
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.extra_cull_margin = 16384
	shell.custom_aabb = AABB(Vector3.ONE*-20000,Vector3.ONE*40000)
	add_child(shell)
	flakes = Poudre.make(800,2.4,0.034,Color(1,1,1,0.8))
	var fall: ParticleProcessMaterial = flakes.process_material
	fall.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	fall.emission_box_extents = Vector3(10,4.5,10.5)
	fall.direction = Vector3(0.26,-1,0.07)
	fall.spread = 14
	fall.initial_velocity_min = 2.6; fall.initial_velocity_max = 3.8
	fall.gravity = Vector3.ZERO
	flakes.emitting = false
	add_child(flakes)

static func shader(name: String) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = load("res://ombres/"+name+".gdshader")
	return out

static func plain(color: Color, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded: m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func frame(distance: float) -> Array:
	var pos := clampf(distance/length,0,1)*(centers.size()-1)
	var i := mini(centers.size()-2,int(pos))
	return [centers[i].lerp(centers[i+1],pos-i),rights[i].lerp(rights[i+1],pos-i)]

func lane(distance: float, offset: float) -> Vector3:
	var f := frame(distance)
	return f[0]+f[1]*offset*9

func sunlight(distance: float) -> float:
	var n := exposure.size()/2
	var t := clampf(distance/length,0,1)*(n-1)
	var i := mini(int(t),n-2)
	var k := 1 if sky == "evening" else 0
	return lerpf(exposure[2*i+k],exposure[2*i+2+k],t-i)

func apply(mode: String) -> void:
	sky = mode
	var dusk := mode == "evening"
	var storm := mode == "snow"
	var haze := Color(0.985,0.778,0.724) if dusk else Color(0.795,0.857,0.935) if storm else Color(0.73,0.855,0.99)
	world.background_color = haze
	world.fog_light_color = haze
	world.fog_depth_begin = 95.0 if storm else 185.0
	world.fog_depth_end = 1360.0 if storm else 22100.0
	# Air sec d'un jour de beau temps : le voile ne gagne que les lointains.
	world.fog_depth_curve = 1.0 if storm else 1.35
	var az := deg_to_rad(223.0 if dusk else 146.0)
	var el := deg_to_rad(7.0 if dusk else 10.0)
	var direction := Vector3(sin(az)*cos(el),sin(el),-cos(az)*cos(el))
	sun.quaternion = Quaternion(Vector3(0,0,1),direction)
	ridge.quaternion = sun.quaternion
	ridge.light_energy = 0.11 if storm else 1.12 if dusk else 0.88
	sun.light_color = Color(1,0.68,0.4) if dusk else Color(1,0.945,0.824)
	ridge.light_color = sun.light_color
	sun.shadow_enabled = not storm
	world.ambient_light_energy = 0.805 if storm else 0.585 if dusk else 0.54
	world.ambient_light_color = Color(0.785,0.78,1) if dusk else Color(0.78,0.89,1)
	dome.set_shader_parameter("solar",direction)
	dome.set_shader_parameter("mode",1.0 if dusk else 2.0 if storm else 0.0)
	flakes.emitting = storm
	flakes.visible = storm

static func corduroy() -> ImageTexture:
	var n := 512
	var pixels := PackedByteArray()
	pixels.resize(n*n*3)
	var random := RandomNumberGenerator.new()
	random.seed = 123
	for y in n:
		var v := TAU*y/n
		for x in n:
			var u := TAU*x/n
			var grain := random.randf()-0.5
			var value := 231+10*sin(64*u+0.22*sin(v*2)+0.13*grain)+19*grain+3*sin(3*u+sin(2*v))+2*cos(5*v-4*u)
			if x < 4: value -= 12
			var i := (y*n+x)*3
			pixels[i] = clampi(int(value)-8,0,255); pixels[i+1] = clampi(int(value)+3,0,255); pixels[i+2] = clampi(int(value)+17,0,255)
	var image := Image.create_from_data(n,n,false,Image.FORMAT_RGB8,pixels)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

static func net() -> ImageTexture:
	var image := Image.create(128,128,false,Image.FORMAT_RGBA8)
	image.fill(Color(1,0.24,0.06,0.22))
	for y in 128:
		for x in 128:
			for d in [posmod(x-y,16),posmod(x+y,16)]:
				if d < 2 or d > 14: image.set_pixel(x,y,Color(1,0.2,0.05,0.95))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

static var velvet: ImageTexture
static var fence: ImageTexture

## Maillage préparé par Java. `part` : 0 points, 1 normales, 2 texture, 3 faces, 4 nature du sol.
static func read(part: Callable) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var points: PackedVector3Array = part.call(0).to_vector3_array()
	if points.is_empty(): return null
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = part.call(1).to_vector3_array()
	var uv: PackedVector2Array = part.call(2).to_vector2_array()
	if uv.size() == points.size(): arrays[Mesh.ARRAY_TEX_UV] = uv
	var faces: PackedInt32Array = part.call(3).to_int32_array()
	if not faces.is_empty(): arrays[Mesh.ARRAY_INDEX] = faces
	var flags := 0
	var soil: PackedByteArray = part.call(4)
	if soil.size() == 4*points.size():
		arrays[Mesh.ARRAY_CUSTOM0] = soil
		flags = Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},flags)
	return mesh

func build(ski: Object, course: Dictionary, title: String, difficulty: String) -> void:
	var old := holder
	holder = Node3D.new()
	add_child(holder)
	# Retiré à la fin : la dameuse change de secteur sans image vide.
	old.queue_free()
	length = course.length
	centers = ski.axis(false).to_vector3_array()
	rights = ski.axis(true).to_vector3_array()
	exposure = ski.exposure()
	if not velvet: velvet = corduroy(); fence = net()
	var ground: ShaderMaterial = course.get("ground",null) if course.has("ground") else shader("neige")
	ground.set_shader_parameter("cliff",Vector3(course.rock[0],course.rock[1],course.rock[2]))
	var groomed := shader("damage")
	groomed.set_shader_parameter("velours",velvet)
	if course.get("powder",false):
		groomed.set_shader_parameter("texture_velours",false)
		groomed.set_shader_parameter("profonde",true)
		groomed.set_shader_parameter("teinte",Color(0.93,0.965,1))
	if course.get("snow","") == "moguls": groomed = shader("bosses")
	var kicker := shader("damage")
	kicker.set_shader_parameter("texture_velours",false)
	kicker.set_shader_parameter("teinte",Color(0.9,0.95,1))
	var mesh_net := plain(Color.WHITE)
	mesh_net.albedo_texture = fence
	mesh_net.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_net.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var ink: Color = GRADES.get(difficulty,GRADES.other)
	var looks := {ramps = kicker, shoulder = ground, nets = mesh_net, dye = plain(Color(0,0.3,1,0.62),true),
		edge = plain(Color(0.79,0.87,0.97)), bank = plain(Color(0.94,0.975,1)), orange = plain(Color(1,0.34,0)),
		red = plain(Color(0.95,0.035,0.14)), blue = plain(Color(0,0.48,1)), white = plain(Color.WHITE), dark = plain(Color(0.03,0.07,0.14)),
		markers = plain(ink), steel = plain(Color(0.333,0.333,0.333)), light = plain(Color(0.66,0.7,0.74)), cabins = plain(Color(1,0.23,0.19)),
		timber = plain(Color(0.39,0.24,0.17)), roofs = plain(Color.WHITE), windows = plain(Color(0.98,0.73,0.36)), eaves = plain(Color(0.23,0.12,0.095))}
	for name in ski.meshes():
		var mesh := read(func(part): return ski.mesh(name,part))
		if not mesh: continue
		var land: bool = name.begins_with("terrain") or name == "shoulder"
		mesh.surface_set_material(0,ground if land else groomed if name.begins_with("groomed") else looks[name])
		var node := MeshInstance3D.new()
		node.mesh = mesh
		if land: node.layers = 2
		if land or name in ["dye","nets"] or name.begins_with("groomed"): node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(node)
	plant(ski)
	if not course.has("ground"): discs(title,ink); apply(sky)

## Sapins en instances, un MultiMesh par carré de 250 m.
func plant(ski: Object) -> void:
	var fir := Color(0.05,0.27,0.2,1)
	var snow := Color(0.94,0.975,1,0)
	var look := shader("sapin")
	var near := Moule.new()
	near.box(Vector3(0.036,0.3,0.036),Vector3(0,0.15,0),Color(0.39,0.24,0.17,0),0.001)
	for k in 4:
		var r := 0.225-k*0.045
		near.tier(Vector3(0,0.17+k*0.19,0),0.36,r,k*1.3,fir)
		near.tier(Vector3(0,0.32+k*0.19,0),0.222,r*0.62,k*1.3,snow)
	var far := Moule.new()
	far.tier(Vector3.ZERO,0.78,0.23,0,fir,5)
	far.tier(Vector3(0,0.32,0),0.68,0.17,1,fir,5)
	far.tier(Vector3(0,0.41,0),0.33,0.161,1,snow,5)
	far.tier(Vector3(0,0.69,0),0.33,0.098,1,snow,5)
	for distant in [false,true]:
		var mesh := (far if distant else near).mesh(look)
		for i in ski.groves(distant):
			var buffer: PackedFloat32Array = ski.grove(distant,i)
			var wood := MultiMesh.new()
			wood.transform_format = MultiMesh.TRANSFORM_3D
			wood.mesh = mesh
			wood.instance_count = buffer.size()/12
			wood.buffer = buffer
			var node := MultiMeshInstance3D.new()
			node.multimesh = wood
			if distant: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(node)

## Disques numérotés tous les 100 m.
func discs(title: String, ink: Color) -> void:
	var count := ceili(length/100)
	var white := plain(Color.WHITE,true)
	var fill := plain(ink,true)
	var big := SphereMesh.new()
	big.radius = 0.68; big.height = 1.36; big.radial_segments = 32; big.rings = 8
	for i in count:
		var f := frame(i*100.0)
		var uphill: Vector3 = f[1].cross(Vector3.UP)
		var n: Vector3 = (uphill-f[1]*0.49).normalized()
		var disc := Node3D.new()
		disc.position = f[0]+f[1]*1.105*9+Vector3(0,2.13,0)+n*0.12
		disc.rotation.y = atan2(n.x,n.z)
		for look in [[white,1.0,0.0],[fill,0.945,0.012]]:
			var face := MeshInstance3D.new()
			face.mesh = big
			face.scale = Vector3(look[1],look[1],0.008)
			face.position.z = look[2]
			face.material_override = look[0]
			face.visibility_range_end = 700
			disc.add_child(face)
		var texts := [[str(count-i),0.0 if title.is_empty() else -0.13,0.62,1.05]]
		if not title.is_empty(): texts.append([title.to_upper(),0.3,0.17,1.02])
		for t in texts:
			var label := Label3D.new()
			label.text = t[0]
			label.font = Ecran.bold()
			label.font_size = 96
			label.outline_size = 0
			var wide: float = label.font.get_string_size(t[0],HORIZONTAL_ALIGNMENT_LEFT,-1,96).x
			label.pixel_size = minf(t[2]/70.0,t[3]/maxf(1,wide))
			label.position = Vector3(0,t[1],0.026)
			label.double_sided = false
			label.visibility_range_end = 180
			label.modulate = Color.WHITE
			disc.add_child(label)
		holder.add_child(disc)
