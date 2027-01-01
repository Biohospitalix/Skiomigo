class_name Traces
extends Node3D
## Sillons des skis et du corps. Portage de SkiTracks, par petits blocs pour ne pas tout recalculer.
const BLOCK := 10
const LIMIT := 14
# Position en travers, bourrelet, hauteur, couleur, opacité.
const PROFILE := [[-1.0,-1.1,0.0,Color(1,1,1,0)],[-1.0,-0.5,0.014,Color(1,1,1,0.34)],[-1.0,0.0,0.004,Color(0.15,0.27,0.55,0.62)],
	[-0.4,0.0,0.0,Color(0.3,0.45,0.74,0.4)],[0.4,0.0,0.0,Color(0.34,0.5,0.78,0.34)],[1.0,0.0,0.004,Color(0.2,0.33,0.62,0.46)],
	[1.0,0.5,0.014,Color(1,1,1,0.34)],[1.0,1.1,0.0,Color(1,1,1,0)]]
var look := Decor.shader("sillon")
var blocks: Array[MeshInstance3D] = []
var cuts := []
var total := 0
var joined := false
var bodily := false

func clear() -> void:
	for b in blocks: b.queue_free()
	blocks.clear(); cuts.clear(); total = 0; joined = false

func lift() -> void: joined = false

func shade(visibility: float, evening: bool) -> void:
	var level := (0.5 if evening else 0.62)+(0.24 if evening else 0.36)*clampf(visibility,0,1)
	look.set_shader_parameter("lumiere",Vector3(level,level,minf(1,level*1.04)))

func slide(center: Vector3, across: Vector3) -> void:
	if not bodily: joined = false
	var rough := sin(total*2.3)*0.5+sin(total*0.9+1)*0.5
	append({left = center+across*rough*0.07, right = center, across = across, width = 0.36+0.09*rough, depth = 2.6, body = true})

func add(center: Vector3, across: Vector3, spread: float, edge: float) -> void:
	if bodily: joined = false
	append({left = center-across*spread, right = center+across*spread, across = across, width = 0.034+edge, depth = 1+edge*6, body = false})

func append(cut: Dictionary) -> void:
	if joined and not cuts.is_empty():
		var last: Dictionary = cuts[-1]
		if ((last.left+last.right)/2).distance_to((cut.left+cut.right)/2) < 0.3: return
	cut.joined = joined
	cut.serial = total
	total += 1
	joined = true
	bodily = cut.body
	# Le bloc suivant reprend la dernière coupe pour rester raccordé.
	if cuts.size() > BLOCK: cuts = [cuts[-1]]
	if cuts.size() <= 1:
		var node := MeshInstance3D.new()
		node.material_override = look
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		blocks.append(node)
		if blocks.size() > LIMIT: blocks.pop_front().queue_free()
	cuts.append(cut)
	look.set_shader_parameter("serie",float(total))
	draw()

func draw() -> void:
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var faces := PackedInt32Array()
	for side in 2:
		for i in cuts.size():
			var c: Dictionary = cuts[i]
			var p: Vector3 = c.left if side == 0 else c.right
			var fade: float = 1.0 if not c.body else 0.0 if not c.joined else 0.5+0.22*sin(c.serial*1.7)
			for k in PROFILE:
				points.append(p+c.across*(k[0]*c.width+k[1]*0.032*c.depth)+Vector3(0,k[2]*c.depth,0))
				var tint: Color = k[3]
				tint.a *= fade
				colors.append(tint)
				uv.append(Vector2(c.serial,0))
			if i == 0 or not c.joined or (c.body and side == 1): continue
			var b := points.size()-PROFILE.size()
			var a := b-PROFILE.size()
			for k in PROFILE.size()-1: faces.append_array([a+k,a+k+1,b+k,a+k+1,b+k+1,b+k])
	if faces.is_empty(): return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	blocks[-1].mesh = mesh
