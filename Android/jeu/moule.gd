class_name Moule
## Assemble plusieurs volumes dans un seul maillage coloré, pour limiter les appels de dessin.
var points := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var faces := PackedInt32Array()

func vertex(p: Vector3, n: Vector3, color: Color) -> void:
	points.append(p); normals.append(n); colors.append(color)

## Boîte à arêtes arrondies. `cuts` découpe la longueur pour les semelles souples.
func box(size: Vector3, center: Vector3, color: Color, radius: float, turn := Basis.IDENTITY, cuts := 0) -> void:
	var half := size/2
	var r := minf(radius,minf(half.x,minf(half.y,half.z)))
	var inner := half-Vector3(r,r,r)
	var lines := []
	for axis in 3:
		var list: Array[float] = []
		for k in 4: list.append(-half[axis]+r*(1-cos(k*PI/6)))
		if axis == 2:
			for k in range(1,cuts): list.append(lerpf(-inner.z,inner.z,float(k)/cuts))
		for k in range(3,-1,-1): list.append(half[axis]-r*(1-cos(k*PI/6)))
		lines.append(list)
	for axis in 3:
		var u := (axis+1)%3
		var w := (axis+2)%3
		for side: float in [-1.0,1.0]:
			var start := points.size()
			var wide: int = lines[w].size()
			for a: float in lines[u]:
				for b: float in lines[w]:
					var p := Vector3.ZERO
					p[axis] = half[axis]*side; p[u] = a; p[w] = b
					var core := p.clamp(-inner,inner)
					var n := (p-core).normalized()
					vertex(center+turn*(core+n*r),turn*n,color)
			for i: int in lines[u].size()-1:
				for j in wide-1:
					var a: int = start+i*wide+j
					if side > 0: faces.append_array([a,a+1,a+wide,a+1,a+wide+1,a+wide])
					else: faces.append_array([a,a+wide,a+1,a+1,a+wide,a+wide+1])

## Sections elliptiques le long de Y (x, hauteur, z), normales partagées.
func sculpt(rings: Array, color: Color, segments := 16, place := Transform3D.IDENTITY) -> void:
	var start := points.size()
	for i in rings.size():
		var r: Vector3 = rings[i]
		var d: Vector3 = rings[mini(i+1,rings.size()-1)]-rings[maxi(0,i-1)]
		for j in segments:
			var t := TAU*j/segments
			var x := cos(t)
			var z := sin(t)
			var n := Vector3(x*d.x,d.y,z*d.z).cross(Vector3(-z*r.x,0,x*r.z))
			vertex(place*Vector3(x*r.x,r.y,z*r.z),(place.basis*n).normalized(),color)
			if i > 0:
				var a := start+(i-1)*segments+j
				var b := start+(i-1)*segments+(j+1)%segments
				faces.append_array([a,b,a+segments,b,b+segments,a+segments])

func sphere(radius: Vector3, center: Vector3, color: Color, rings := 12, segments := 18) -> void:
	var start := points.size()
	for i in rings+1:
		var v := PI*i/rings
		for j in segments+1:
			var u := TAU*j/segments
			var n := Vector3(sin(v)*cos(u),-cos(v),sin(v)*sin(u))
			vertex(center+n*radius,(n/radius).normalized(),color)
			if i > 0 and j > 0:
				var a := start+(i-1)*(segments+1)+j-1
				var b := a+segments+1
				faces.append_array([a,a+1,b,a+1,b+1,b])

func cylinder(radius: float, height: float, center: Vector3, color: Color, turn := Basis.IDENTITY, flat := 1.0) -> void:
	var h := height/2
	var e := minf(0.006,h*0.6)
	sculpt([Vector3(0.001,-h,0.001),Vector3(radius-e,-h,(radius-e)*flat),Vector3(radius,-h+e,radius*flat),
		Vector3(radius,h-e,radius*flat),Vector3(radius-e,h,(radius-e)*flat),Vector3(0.001,h,0.001)],color,24,Transform3D(turn,center))

## Étage de sapin à normales inclinées vers le ciel.
func tier(foot: Vector3, height: float, radius: float, turn: float, color: Color, sides := 7) -> void:
	var top := foot+Vector3(0,height,0)
	for i in sides:
		var p := []
		var n := []
		for k in [i,(i+1)%sides]:
			var a: float = turn+k*TAU/sides
			var r := radius*(0.9+0.16*sin(a*3+turn*5))
			p.append(foot+Vector3(cos(a)*r,-radius*0.1*absf(sin(a*2+turn)),sin(a)*r))
			n.append(Vector3(cos(a),0.55,sin(a)).normalized())
		var s := points.size()
		vertex(p[0],n[0],color); vertex(top,(n[0]+n[1]).normalized(),color); vertex(p[1],n[1],color)
		faces.append_array([s,s+2,s+1])

func mesh(material: Material = null) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = faces
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	if material: out.surface_set_material(0,material)
	return out
