class_name Poudre
## Petits systèmes de neige partagés par le skieur et la météo.
static var grain: GradientTexture2D

static func make(amount: int, life: float, size: float, color: Color, swell := false) -> GPUParticles3D:
	if not grain:
		var ramp := Gradient.new()
		ramp.offsets = [0.0,0.32,1.0]
		ramp.colors = [Color.WHITE,Color(1,1,1,0.55),Color(1,1,1,0)]
		grain = GradientTexture2D.new()
		grain.gradient = ramp
		grain.fill = GradientTexture2D.FILL_RADIAL
		grain.fill_from = Vector2(0.5,0.5)
		grain.fill_to = Vector2(1,0.5)
		grain.width = 32; grain.height = 32
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.billboard_keep_scale = true
	look.vertex_color_use_as_albedo = true
	look.albedo_texture = grain
	look.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE*size*2
	quad.material = look
	var motion := ParticleProcessMaterial.new()
	motion.color = color
	motion.scale_min = 0.45; motion.scale_max = 1.5
	if swell:
		# La gerbe s'ouvre puis se dissipe au lieu de disparaître d'un coup.
		var grow := Curve.new()
		grow.max_value = 3
		grow.add_point(Vector2(0,0.4)); grow.add_point(Vector2(0.5,1.4)); grow.add_point(Vector2(1,2.5))
		var scale := CurveTexture.new()
		scale.curve = grow
		motion.scale_curve = scale
		var fade := Gradient.new()
		fade.offsets = [0.0,0.11,0.52,1.0]
		fade.colors = [Color(1,1,1,0),Color(1,1,1,0.72),Color(1,1,1,0.34),Color(1,1,1,0)]
		var ramp := GradientTexture1D.new()
		ramp.gradient = fade
		motion.color_ramp = ramp
	var out := GPUParticles3D.new()
	out.amount = amount
	out.lifetime = life
	out.local_coords = false
	out.process_material = motion
	out.draw_pass_1 = quad
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.visibility_aabb = AABB(Vector3(-12,-6,-12),Vector3(24,14,24))
	return out

static func rate(system: GPUParticles3D, share: float) -> void:
	system.amount_ratio = clampf(share,0,1)
	system.emitting = share > 0.01
