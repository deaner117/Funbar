extends RefCounted
## Shared helpers: physics/visual layers, cached materials and meshes, and quick builders for
## boxes, cylinders, spheres and labels.

const LAYER_STRUCTURE := 1   # walls, floors, railings: the player's body collides with these
const LAYER_FURNITURE := 2   # tables, sofas, hoop: balls bounce off these
const LAYER_BALL := 4
const LAYER_UI := 8          # buttons the hand lasers can press
const LAYER_BLOCKER := 16    # invisible: stops the player's body only (e.g. walking into the pool)
const LAYER_STAND := 32      # invisible tops you can land on and stand on (bars, high tables): main's feet ray only

const VIS_INDOOR := 1
const VIS_OUTDOOR := 2       # the sun only lights this visual layer (it has no shadows)
const VIS_ALL := 3
const VIS_BAR_FILL := 4      # the swim-up bartender: only the fill light under her counter lights this
const VIS_SECRET := 8        # the secret room: only its own light lights it (secret_room.isolate_lights)
const VIS_UPPER := 16        # the stair tower and the upstairs hallway: only their own lights light them
## The ground floor's rooms: what stands inside one of them (and nowhere else) at startup trades
## VIS_INDOOR for its room's layer, so only that room's lamps light it (main._room_layers).
const VIS_HALL := 32
const VIS_GAMES := 64
const VIS_GYM := 128
const VIS_LOUNGE := 256
const VIS_ROOMS := VIS_HALL | VIS_GAMES | VIS_GYM | VIS_LOUNGE

## Visual layers given to meshes made by the add_* helpers.
static var vis_layers := VIS_INDOOR
static var _mats := {}
static var _meshes := {}
static var _fonts := {}


static func mat(color: Color, rough := 0.85, metal := 0.0, emission := 0.0) -> StandardMaterial3D:
	var key := "m|%s|%.2f|%.2f|%.2f" % [color.to_html(), rough, metal, emission]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m


## Unshaded (always full brightness): screens, neon, UI.
static func flat(color: Color) -> StandardMaterial3D:
	var key := "f|%s" % color.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m


static func box_mesh(size: Vector3) -> BoxMesh:
	var key := "b|%s" % size
	if not _meshes.has(key):
		var bm := BoxMesh.new()
		bm.size = size
		_meshes[key] = bm
	return _meshes[key]


static func cylinder_mesh(radius: float, height: float, top_radius := -1.0, sides := 24) -> CylinderMesh:
	var top := radius if top_radius < 0.0 else top_radius
	var key := "c|%.3f|%.3f|%.3f|%d" % [radius, height, top, sides]
	if not _meshes.has(key):
		var cm := CylinderMesh.new()
		cm.bottom_radius = radius
		cm.top_radius = top
		cm.height = height
		cm.radial_segments = sides
		cm.rings = 1
		_meshes[key] = cm
	return _meshes[key]


static func sphere_mesh(radius: float, segments := 16) -> SphereMesh:
	var key := "s|%.3f|%d" % [radius, segments]
	if not _meshes.has(key):
		var sm := SphereMesh.new()
		sm.radius = radius
		sm.height = radius * 2.0
		sm.radial_segments = segments
		sm.rings = maxi(segments / 2, 4)
		_meshes[key] = sm
	return _meshes[key]


## Puts a mesh in the scene; with a collision layer it becomes a StaticBody3D with that shape.
static func _place(parent: Node, mesh: Mesh, shape: Shape3D, pos: Vector3, m: Material, layer: int, rot: Vector3) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.layers = vis_layers
	if layer == 0:
		mi.position = pos
		mi.rotation = rot
		parent.add_child(mi)
		return mi
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = pos
	body.rotation = rot
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	body.add_child(mi)
	parent.add_child(body)
	return body


static func add_box(parent: Node, size: Vector3, pos: Vector3, m: Material, layer := 0, rot := Vector3.ZERO) -> Node3D:
	var shape: BoxShape3D = null
	if layer != 0:
		shape = BoxShape3D.new()
		shape.size = size
	return _place(parent, box_mesh(size), shape, pos, m, layer, rot)


## An invisible top you can jump onto and stand on (LAYER_STAND: only main's feet ray sees it):
## a box `size` big centred `top` - size.y / 2 under `top` (its upper face's middle, in the
## parent's space), turned by rot (a sloping board). Pass radius for a disc (size.x unused).
static func add_stand(parent: Node, size: Vector3, top: Vector3, rot := Vector3.ZERO, radius := 0.0) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = LAYER_STAND
	b.collision_mask = 0
	b.rotation = rot
	b.position = top - b.basis * Vector3(0, size.y / 2.0, 0)
	var cs := CollisionShape3D.new()
	if radius > 0.0:
		var c := CylinderShape3D.new()
		c.radius = radius
		c.height = size.y
		cs.shape = c
	else:
		var s := BoxShape3D.new()
		s.size = size
		cs.shape = s
	b.add_child(cs)
	parent.add_child(b)
	return b


static func add_cylinder(parent: Node, radius: float, height: float, pos: Vector3, m: Material, layer := 0, top_radius := -1.0, sides := 24, rot := Vector3.ZERO) -> Node3D:
	var shape: CylinderShape3D = null
	if layer != 0:
		shape = CylinderShape3D.new()
		shape.radius = maxf(radius, top_radius)
		shape.height = height
	return _place(parent, cylinder_mesh(radius, height, top_radius, sides), shape, pos, m, layer, rot)


static func add_sphere(parent: Node, radius: float, pos: Vector3, m: Material, layer := 0, segments := 16) -> Node3D:
	var shape: SphereShape3D = null
	if layer != 0:
		shape = SphereShape3D.new()
		shape.radius = radius
	return _place(parent, sphere_mesh(radius, segments), shape, pos, m, layer, Vector3.ZERO)


## A text label about `height` metres tall per line, reading from +Z.
static func label(text: String, height: float, color := Color.WHITE, billboard := false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = height / 64.0
	l.modulate = color
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		l.double_sided = true
	return l


## A font from res://fonts (see CREDITS.md), cached. weight: for a variable font (Cinzel), from
## 400 to 900; spacing: extra pixels between letters (at font size 64). The fonts are imported
## as MSDF, so they stay sharp however big a label is.
static func font(file: String, weight := 0, spacing := 0) -> Font:
	var key := "%s|%d|%d" % [file, weight, spacing]
	if _fonts.has(key):
		return _fonts[key]
	var f: Font = load("res://fonts/" + file)
	if weight > 0 or spacing != 0:
		var fv := FontVariation.new()
		fv.base_font = f
		if weight > 0:
			fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		fv.spacing_glyph = spacing
		fv.spacing_space = spacing * 2
		f = fv
	_fonts[key] = f
	return f


static func add_label(parent: Node, text: String, height: float, pos: Vector3, yaw := 0.0, color := Color.WHITE) -> Label3D:
	var l := label(text, height, color)
	l.position = pos
	l.rotation.y = yaw
	parent.add_child(l)
	return l


static func omni(parent: Node, pos: Vector3, color: Color, energy := 1.0, light_range := 8.0) -> OmniLight3D:
	var o := OmniLight3D.new()
	o.position = pos
	o.light_color = color
	o.light_energy = energy
	o.omni_range = light_range
	o.omni_attenuation = 1.2
	o.shadow_enabled = false
	parent.add_child(o)
	return o


# ---------------------------------------------------------------- rounded shapes, tubes

## A box with rounded edges and corners (radius r): furniture looks far less blocky.
static func rbox_mesh(size: Vector3, radius: float, steps := 2) -> ArrayMesh:
	var key := "rb|%s|%.4f|%d" % [size, radius, steps]
	if _meshes.has(key):
		return _meshes[key]
	var h := size / 2.0
	var r := minf(radius, minf(h.x, minf(h.y, h.z)))
	var inner := h - Vector3(r, r, r)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face in 6:
		var axis := face / 2
		var sgn := 1.0 if face % 2 == 0 else -1.0
		var ua := (axis + 1) % 3
		var va := (axis + 2) % 3
		var us := _bevel_coords(inner[ua], r, steps)
		var vs := _bevel_coords(inner[va], r, steps)
		var pts: Array[Vector3] = []
		var nrm: Array[Vector3] = []
		for j in vs.size():
			for i in us.size():
				var p := Vector3.ZERO
				p[axis] = sgn * h[axis]
				p[ua] = us[i]
				p[va] = vs[j]
				var c := p.clamp(-inner, inner)
				var n := (p - c).normalized()
				pts.append(c + n * r)
				nrm.append(n)
		var w := us.size()
		for j in vs.size() - 1:
			for i in w - 1:
				var a := j * w + i
				_tri(st, pts, nrm, a, a + 1, a + w + 1)
				_tri(st, pts, nrm, a, a + w + 1, a + w)
	var mesh := st.commit()
	_meshes[key] = mesh
	return mesh


## Face-plane coordinates from -(inner + r) to +(inner + r), denser in the rounded bands so
## the bevel's angles come out even.
static func _bevel_coords(inner: float, r: float, steps: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in steps + 1:
		out.append(-inner - r * tan(PI / 4.0 * (1.0 - float(k) / steps)))
	for k in range(0 if inner > 0.0005 else 1, steps + 1):
		out.append(inner + r * tan(PI / 4.0 * float(k) / steps))
	return out


## One triangle, wound clockwise as seen from outside (Godot's front face).
static func _tri(st: SurfaceTool, pts: Array[Vector3], nrm: Array[Vector3], a: int, b: int, c: int) -> void:
	var n := nrm[a] + nrm[b] + nrm[c]
	if (pts[b] - pts[a]).cross(pts[c] - pts[a]).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	for k: int in [a, b, c]:
		st.set_normal(nrm[k])
		st.set_uv(Vector2(pts[k].x + pts[k].z, pts[k].y))
		st.add_vertex(pts[k])


static func add_rbox(parent: Node, size: Vector3, pos: Vector3, m: Material, radius := 0.03, layer := 0, rot := Vector3.ZERO) -> Node3D:
	var shape: BoxShape3D = null
	if layer != 0:
		shape = BoxShape3D.new()
		shape.size = size
	return _place(parent, rbox_mesh(size, radius), shape, pos, m, layer, rot)


static func capsule_mesh(radius: float, height: float, sides := 12) -> CapsuleMesh:
	var key := "cap|%.4f|%.4f|%d" % [radius, height, sides]
	if not _meshes.has(key):
		var cm := CapsuleMesh.new()
		cm.radius = radius
		cm.height = maxf(height, radius * 2.0)
		cm.radial_segments = sides
		cm.rings = 4
		_meshes[key] = cm
	return _meshes[key]


## Thin tubes along polylines (wires, rails), all in one mesh.
static func tube_mesh(paths: Array, radius: float, sides := 5) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for path: PackedVector3Array in paths:
		for k in path.size() - 1:
			var a := path[k]
			var b := path[k + 1]
			var d := (b - a).normalized()
			var up := Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
			var x := d.cross(up).normalized()
			var y := d.cross(x)
			for s in sides:
				var a0 := TAU * s / sides
				var a1 := TAU * (s + 1) / sides
				var n0 := x * cos(a0) + y * sin(a0)
				var n1 := x * cos(a1) + y * sin(a1)
				var pts: Array[Vector3] = [a + n0 * radius, b + n0 * radius, b + n1 * radius, a + n1 * radius]
				var nrm: Array[Vector3] = [n0, n0, n1, n1]
				_tri(st, pts, nrm, 0, 1, 2)
				_tri(st, pts, nrm, 0, 2, 3)
	return st.commit()


## One continuous, smooth tube along a path: corners are rounded off (corner_r before and after
## each), and the rings are carried along the path without twisting, so bends have no seams
## (handrails, pipes). The ends are open: bury them in what they're fixed to.
static func smooth_tube_mesh(path: PackedVector3Array, radius: float, corner_r := 0.15, sides := 12) -> ArrayMesh:
	var pts := round_corners(path, corner_r)
	var n := pts.size()
	var rings: Array = []
	var nx := Vector3.ZERO
	var prev_t := Vector3.ZERO
	for k in n:
		var t := (pts[mini(k + 1, n - 1)] - pts[maxi(k - 1, 0)]).normalized()
		if k == 0:
			nx = t.cross(Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT).normalized()
		else:
			# Parallel transport: turn the last ring's frame by the turn from the last direction.
			var axis := prev_t.cross(t)
			if axis.length() > 0.000001:
				nx = nx.rotated(axis.normalized(), prev_t.angle_to(t))
			nx = (nx - t * nx.dot(t)).normalized()
		prev_t = t
		var ny := t.cross(nx)
		var ring: Array[Vector3] = []
		for s in sides:
			var a := TAU * s / sides
			ring.append(nx * cos(a) + ny * sin(a))
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in n - 1:
		var r0: Array[Vector3] = rings[k]
		var r1: Array[Vector3] = rings[k + 1]
		for s in sides:
			var s1 := (s + 1) % sides
			var p: Array[Vector3] = [pts[k] + r0[s] * radius, pts[k + 1] + r1[s] * radius, pts[k + 1] + r1[s1] * radius, pts[k] + r0[s1] * radius]
			var nrm: Array[Vector3] = [r0[s], r1[s], r1[s1], r0[s1]]
			_tri(st, p, nrm, 0, 1, 2)
			_tri(st, p, nrm, 0, 2, 3)
	return st.commit()


## The path with each corner replaced by a smooth curve from r before it to r after it.
static func round_corners(path: PackedVector3Array, r: float, steps := 8) -> PackedVector3Array:
	if path.size() < 3:
		return path
	var out := PackedVector3Array([path[0]])
	for k in range(1, path.size() - 1):
		var a := path[k - 1]
		var b := path[k]
		var c := path[k + 1]
		var p := b + (a - b).normalized() * minf(r, a.distance_to(b) * 0.5)
		var q := b + (c - b).normalized() * minf(r, b.distance_to(c) * 0.5)
		for i in steps + 1:
			var t := float(i) / steps
			out.append(p.lerp(b, t).lerp(b.lerp(q, t), t))
	out.append(path[path.size() - 1])
	return out


## A solid of revolution round +y: `profile` is (radius, y) points from one end to the other
## (start and finish on the axis for a closed shape). Vases, bottles, turned legs, knobs.
static func lathe_mesh(profile: PackedVector2Array, sides := 24) -> ArrayMesh:
	var key := "lathe|%s|%d" % [profile, sides]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Which way round the outline goes decides which side is "outside".
	var area := 0.0
	for k in profile.size() - 1:
		area += profile[k].x * profile[k + 1].y - profile[k + 1].x * profile[k].y
	var flip := 1.0 if area < 0.0 else -1.0
	# Segment normals, then smooth ones at each point unless the profile turns a sharp corner.
	var seg_n: Array[Vector2] = []
	for k in profile.size() - 1:
		var d := (profile[k + 1] - profile[k]).normalized()
		seg_n.append(Vector2(-d.y, d.x) * flip)
	for k in profile.size() - 1:
		var a := profile[k]
		var b := profile[k + 1]
		if a.distance_to(b) < 0.00001:
			continue
		var na := seg_n[k]
		var nb := seg_n[k]
		if k > 0 and seg_n[k - 1].dot(na) > 0.6:
			na = (seg_n[k - 1] + na).normalized()
		if k < seg_n.size() - 1 and seg_n[k + 1].dot(nb) > 0.6:
			nb = (seg_n[k + 1] + nb).normalized()
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var c0 := Vector3(cos(a0), 0, sin(a0))
			var c1 := Vector3(cos(a1), 0, sin(a1))
			var pts: Array[Vector3] = [c0 * a.x + Vector3(0, a.y, 0), c0 * b.x + Vector3(0, b.y, 0),
				c1 * b.x + Vector3(0, b.y, 0), c1 * a.x + Vector3(0, a.y, 0)]
			var nrm: Array[Vector3] = [(c0 * na.x + Vector3(0, na.y, 0)).normalized(), (c0 * nb.x + Vector3(0, nb.y, 0)).normalized(),
				(c1 * nb.x + Vector3(0, nb.y, 0)).normalized(), (c1 * na.x + Vector3(0, na.y, 0)).normalized()]
			if a.x > 0.00001 or b.x > 0.00001:
				if b.x > 0.00001:
					_tri(st, pts, nrm, 0, 1, 2)
				if a.x > 0.00001:
					_tri(st, pts, nrm, 0, 2, 3)
	var mesh := st.commit()
	_meshes[key] = mesh
	return mesh


## A flat-topped prism: polygon `poly` (x, z; either winding, may be concave) extruded from y0
## up to y1. Side normals are smoothed where neighbouring edges turn by less than smooth_deg,
## so arcs look round and corners stay sharp. Not cached (each one is its own shape).
static func prism_mesh(poly: PackedVector2Array, y0: float, y1: float, smooth_deg := 35.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := poly.size()
	var area := 0.0
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	var sgn := 1.0 if area > 0.0 else -1.0
	var en: Array[Vector3] = []
	for i in n:
		var d := (poly[(i + 1) % n] - poly[i]).normalized()
		en.append(Vector3(d.y, 0, -d.x) * sgn)
	var lim := cos(deg_to_rad(smooth_deg))
	for i in n:
		var j := (i + 1) % n
		var a := poly[i]
		var b := poly[j]
		if a.distance_to(b) < 0.00001:
			continue
		var na := en[i]
		var nb := en[i]
		var before := en[(i - 1 + n) % n]
		if before.dot(na) > lim:
			na = (before + na).normalized()
		if en[j].dot(nb) > lim:
			nb = (en[j] + nb).normalized()
		var pts: Array[Vector3] = [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)]
		var nrm: Array[Vector3] = [na, nb, nb, na]
		_tri(st, pts, nrm, 0, 1, 2)
		_tri(st, pts, nrm, 0, 2, 3)
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		push_warning("prism_mesh: couldn't triangulate the polygon's caps")
	for k in range(0, idx.size(), 3):
		for top: bool in [false, true]:
			var y := y1 if top else y0
			var up := Vector3.UP if top else Vector3.DOWN
			var pts: Array[Vector3] = []
			for m in 3:
				var q := poly[idx[k + m]]
				pts.append(Vector3(q.x, y, q.y))
			var nrm: Array[Vector3] = [up, up, up]
			_tri(st, pts, nrm, 0, 1, 2)
	return st.commit()


## A single flat, upward-facing surface in the shape of poly (x, z) at height y.
static func flat_mesh(poly: PackedVector2Array, y: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx := Geometry2D.triangulate_polygon(poly)
	var up: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP]
	for k in range(0, idx.size(), 3):
		var pts: Array[Vector3] = []
		for m in 3:
			pts.append(Vector3(poly[idx[k + m]].x, y, poly[idx[k + m]].y))
		_tri(st, pts, up, 0, 1, 2)
	return st.commit()


## A prism (see prism_mesh) under parent; with a collision layer it gets a matching collider.
static func add_prism(parent: Node, poly: PackedVector2Array, y0: float, y1: float, m: Material, layer := 0) -> Node3D:
	var mesh := prism_mesh(poly, y0, y1)
	var shape: Shape3D = mesh.create_trimesh_shape() if layer != 0 else null
	return _place(parent, mesh, shape, Vector3.ZERO, m, layer, Vector3.ZERO)


static func add_lathe(parent: Node, profile: PackedVector2Array, pos: Vector3, m: Material, sides := 24, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = lathe_mesh(profile, sides)
	mi.material_override = m
	mi.layers = vis_layers
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## A flat plate (in the xy plane, `thick` deep in z) of cols x rows square cells, each with a
## round hole through it: the Connect Four grid. Centred on the origin.
static func holed_panel_mesh(cols: int, rows: int, cell: float, hole_r: float, thick: float, sides := 24) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := cell / 2.0
	for r in rows:
		for c in cols:
			var ctr := Vector2((c - (cols - 1) / 2.0) * cell, (r - (rows - 1) / 2.0) * cell)
			for s in sides:
				var a0 := TAU * s / sides
				var a1 := TAU * (s + 1) / sides
				var d0 := Vector2(cos(a0), sin(a0))
				var d1 := Vector2(cos(a1), sin(a1))
				var h0 := ctr + d0 * hole_r
				var h1 := ctr + d1 * hole_r
				var b0 := ctr + d0 * (half / maxf(absf(d0.x), absf(d0.y)))
				var b1 := ctr + d1 * (half / maxf(absf(d1.x), absf(d1.y)))
				for face: float in [1.0, -1.0]:
					var z := face * thick / 2.0
					var pts: Array[Vector3] = [Vector3(h0.x, h0.y, z), Vector3(b0.x, b0.y, z), Vector3(b1.x, b1.y, z), Vector3(h1.x, h1.y, z)]
					var n := Vector3(0, 0, face)
					var nrm: Array[Vector3] = [n, n, n, n]
					_tri(st, pts, nrm, 0, 1, 2)
					_tri(st, pts, nrm, 0, 2, 3)
				# The wall of the hole, facing its centre.
				var w: Array[Vector3] = [Vector3(h0.x, h0.y, thick / 2.0), Vector3(h0.x, h0.y, -thick / 2.0),
					Vector3(h1.x, h1.y, -thick / 2.0), Vector3(h1.x, h1.y, thick / 2.0)]
				var wn: Array[Vector3] = [Vector3(-d0.x, -d0.y, 0), Vector3(-d0.x, -d0.y, 0), Vector3(-d1.x, -d1.y, 0), Vector3(-d1.x, -d1.y, 0)]
				_tri(st, w, wn, 0, 1, 2)
				_tri(st, w, wn, 0, 2, 3)
	return st.commit()


## Points of a hanging wire between a and b, sagging `sag` metres in the middle.
static func catenary(a: Vector3, b: Vector3, sag: float, count: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in count + 1:
		var t := float(i) / count
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		out.append(p)
	return out


# ---------------------------------------------------------------- textures

static var _texs := {}


## A soft round blob, white in the middle fading to clear: glows, flames, smoke.
static func soft_texture() -> Texture2D:
	if _texs.has("soft"):
		return _texs["soft"]
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	_texs["soft"] = t
	return t


## Greyscale detail textures that tint a material's colour. Kinds: planks, tiles, pavers,
## grain, bricks, ashlar, perforated (a speaker grille's holes), plaster, carpet, fabric, grass,
## bark; and "marble", in colour (white
## with gold veins, _marble: use it with a white material).
static func tex(kind: String) -> Texture2D:
	if _texs.has(kind):
		return _texs[kind]
	var t: Texture2D
	match kind:
		"planks", "tiles", "pavers", "grain", "bricks", "ashlar", "perforated":
			# Mipmaps, or the patterns shimmer and stair-step in the distance.
			var img := _pattern(kind)
			img.generate_mipmaps()
			t = ImageTexture.create_from_image(img)
		"marble":
			var img := _marble()
			img.generate_mipmaps()
			t = ImageTexture.create_from_image(img)
		_:
			var nt := NoiseTexture2D.new()
			var n := FastNoiseLite.new()
			n.seed = kind.hash() & 0xFFFF
			var lo := 0.78
			match kind:
				"plaster":
					n.frequency = 0.02
					lo = 0.9
				"carpet":
					n.frequency = 0.25
					lo = 0.8
				"fabric":
					n.frequency = 0.35
					lo = 0.85
				"grass":
					n.frequency = 0.05
					n.fractal_octaves = 4
					lo = 0.7
				"bark":
					n.frequency = 0.08
					n.fractal_octaves = 3
					lo = 0.55
			nt.noise = n
			nt.seamless = true
			nt.width = 128
			nt.height = 128
			var g := Gradient.new()
			g.set_color(0, Color(lo, lo, lo))
			g.set_color(1, Color(1, 1, 1))
			nt.color_ramp = g
			t = nt
	_texs[kind] = t
	return t



## A white marble with gold veins (the secret room's floor), in colour (use it with a white
## material): MARBLE_SIZE px a side, seamless (one continuous slab, no joints). Made once (about 1 s on a PC) and kept in MARBLE_CACHE; later runs load that. Change
## MARBLE_CACHE's name when you change how it's made.
## The veins are where a warped noise crosses its middle (natural, branching lines), their width
## measured in pixels from the noise's slope; the main ones from a noise stretched 2:1, so they
## flow one way down the slabs, fading and swelling; finer ones wander between them; soft grey
## clouds and halos round the main veins.
const MARBLE_SIZE := 1024
const MARBLE_CACHE := "user://marble_gold_v2.png"
const MARBLE_BASE := Color("f4f0e8")
const MARBLE_GOLD := Color(0.80, 0.61, 0.25)
const MARBLE_GREY := Color(0.78, 0.76, 0.72)


static func _marble() -> Image:
	if FileAccess.file_exists(MARBLE_CACHE):
		var img := Image.load_from_file(MARBLE_CACHE)
		if img != null and img.get_width() == MARBLE_SIZE:
			img.convert(Image.FORMAT_RGB8)
			return img
	var t0 := Time.get_ticks_msec()
	var img := _marble_make(MARBLE_SIZE)
	img.save_png(MARBLE_CACHE)
	print("Kit: marble made in %d ms" % (Time.get_ticks_msec() - t0))
	return img


## A seamless noise made w x h and enlarged (as floats: smooth in between, where an 8-bit
## image's steps made the veins' edges stripy) to size x size; 0 to 1.
static func _marble_noise(seed: int, freq: float, oct: int, warp: float, w: int, h: int, size: int) -> PackedFloat32Array:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = oct
	if warp > 0.0:
		n.domain_warp_enabled = true
		n.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
		n.domain_warp_amplitude = warp
		n.domain_warp_frequency = freq * 0.7
		n.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_PROGRESSIVE
		n.domain_warp_fractal_octaves = 2
	var img := n.get_seamless_image(w, h, false, false, 0.1, true)
	img.convert(Image.FORMAT_RF)
	img.resize(size, size, Image.INTERPOLATE_CUBIC)
	return img.get_data().to_float32_array()


static func _marble_make(size: int) -> Image:
	var q := size / 4
	var a := _marble_noise(7, 2.0 / q, 5, q * 0.09, q, q / 2, size)   # the main veins (stretched)
	var b := _marble_noise(23, 3.0 / q, 4, q * 0.05, q, q, size)      # the finer veins
	var c := _marble_noise(5, 2.5 / q, 3, 0.0, q, q, size)            # vein widths, clouds
	# Lookups by c (0 to 255): main and fine veins' half-widths (px), the clouds' grey, and how
	# strong the main veins are there (they fade out in places).
	var wa := PackedFloat32Array()
	var wb := PackedFloat32Array()
	var cl := PackedFloat32Array()
	var fa := PackedFloat32Array()
	for i in 256:
		var v := i / 255.0
		wa.append(lerpf(0.3, 3.0, pow(smoothstep(0.25, 0.9, v), 1.4)))
		wb.append(lerpf(0.1, 1.3, smoothstep(0.4, 0.9, v)))
		cl.append(0.22 * smoothstep(0.35, 0.9, v))
		fa.append(lerpf(0.25, 1.0, smoothstep(0.2, 0.6, v)))
	var base := MARBLE_BASE
	var gold := MARBLE_GOLD
	var grey := MARBLE_GREY
	var px := PackedByteArray()
	px.resize(size * size * 3)
	var m := size - 1
	var i := 0
	for y in size:
		var dn := ((y + 1) & m) * size
		var row := y * size
		for x in size:
			var xr := row + ((x + 1) & m)
			var ci := int(c[i] * 255.0)
			# px from the middle of a main vein: the noise's distance from 0.5 over its slope.
			var va := a[i]
			var da := absf(va - 0.5) / (absf(a[dn + x] - va) + absf(a[xr] - va) + 0.0005)
			var w := wa[ci]
			var g := clampf((w - da) / 1.6 + 0.5, 0.0, 1.0) * fa[ci]
			var halo := clampf(1.0 - da / (w * 4.0 + 5.0), 0.0, 1.0) * 0.3
			var vb := b[i]
			var db := absf(vb - 0.5) / (absf(b[dn + x] - vb) + absf(b[xr] - vb) + 0.0005)
			var g2 := clampf((wb[255 - ci] - db) / 1.2 + 0.5, 0.0, 1.0) * 0.6
			var k := maxf(cl[ci], halo)
			var gg := maxf(g, g2)
			px[i * 3] = int(((base.r + (grey.r - base.r) * k) * (1.0 - gg) + gold.r * gg) * 255.0)
			px[i * 3 + 1] = int(((base.g + (grey.g - base.g) * k) * (1.0 - gg) + gold.g * gg) * 255.0)
			px[i * 3 + 2] = int(((base.b + (grey.b - base.b) * k) * (1.0 - gg) + gold.b * gg) * 255.0)
			i += 1
	return Image.create_from_data(size, size, false, Image.FORMAT_RGB8, px)


static func _pattern(kind: String) -> Image:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var n := FastNoiseLite.new()
	n.seed = 11
	n.frequency = 0.05
	var rng := RandomNumberGenerator.new()
	rng.seed = kind.hash()
	match kind:
		"planks":   # 8 boards across, two lengths per row, staggered joints
			var tints := PackedFloat32Array()
			for i in 16:
				tints.append(rng.randf_range(0.78, 1.0))
			for y in size:
				var row := y / 32
				var shift := (row * 37) % 128
				for x in size:
					var col := ((x + shift) % size) / 128
					var v := tints[row * 2 + col] * (0.9 + 0.1 * n.get_noise_2d(x * 0.15, y * 3.0 + row * 50))
					if y % 32 < 1 or (x + shift) % 128 < 1:
						v *= 0.55
					img.set_pixel(x, y, Color(v, v, v))
		"grain":
			for y in size:
				for x in size:
					var v := 0.85 + 0.15 * n.get_noise_2d(x * 0.12, y * 2.5)
					img.set_pixel(x, y, Color(v, v, v))
		"tiles":   # 4 x 4 tiles with grout
			var tints := PackedFloat32Array()
			for i in 16:
				tints.append(rng.randf_range(0.93, 1.0))
			for y in size:
				for x in size:
					var v := tints[(y / 64) * 4 + x / 64] * (0.97 + 0.03 * n.get_noise_2d(x * 2.0, y * 2.0))
					if x % 64 < 2 or y % 64 < 2:
						v = 0.72
					img.set_pixel(x, y, Color(v, v, v))
		"bricks":   # 4 bricks across, 8 courses, alternate courses offset by half a brick
			var tints := PackedFloat32Array()
			for i in 40:
				tints.append(rng.randf_range(0.8, 1.0))
			for y in size:
				var row := y / 32
				var shift := 32 if row % 2 == 1 else 0
				for x in size:
					var col := ((x + shift) % size) / 64
					var v := tints[row * 5 + col] * (0.92 + 0.08 * n.get_noise_2d(x * 1.5, y * 1.5))
					if y % 32 < 3 or (x + shift) % 64 < 3:
						v = 0.72
					img.set_pixel(x, y, Color(v, v, v))
		"ashlar":   # dressed stone blocks, 2 across and 4 courses, thin joints
			var tints := PackedFloat32Array()
			for i in 12:
				tints.append(rng.randf_range(0.9, 1.0))
			for y in size:
				var row := y / 64
				var shift := 64 if row % 2 == 1 else 0
				for x in size:
					var col := ((x + shift) % size) / 128
					var v := tints[row * 3 + col] * (0.95 + 0.05 * n.get_noise_2d(x * 1.2, y * 1.2))
					if y % 64 < 2 or (x + shift) % 128 < 2:
						v = 0.8
					img.set_pixel(x, y, Color(v, v, v))
		"perforated":   # round holes in staggered rows, 16 across (a speaker grille's metal)
			var pitch := 16.0
			var r := 5.2
			for y in size:
				var row := int(y / pitch)
				for x in size:
					var cx := (floorf((x - (pitch / 2.0 if row % 2 == 1 else 0.0)) / pitch) + 0.5) * pitch + (pitch / 2.0 if row % 2 == 1 else 0.0)
					var cy := (row + 0.5) * pitch
					var dist := Vector2(x + 0.5 - cx, y + 0.5 - cy).length()
					var v := lerpf(0.12, 1.0, smoothstep(r - 0.8, r + 0.8, dist)) * (0.96 + 0.04 * n.get_noise_2d(x * 2.0, y * 2.0))
					img.set_pixel(x, y, Color(v, v, v))
		"pavers":   # 3 x 3 stone slabs
			var tints := PackedFloat32Array()
			for i in 9:
				tints.append(rng.randf_range(0.82, 1.0))
			for y in size:
				for x in size:
					var cx := x * 3 / size
					var cy := y * 3 / size
					var v := tints[cy * 3 + cx] * (0.9 + 0.1 * n.get_noise_2d(x * 1.5, y * 1.5))
					if (x * 3) % size < 6 or (y * 3) % size < 6:
						v = 0.6
					img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return img


## A material whose colour is broken up by a detail texture, mapped by position so it tiles
## across any shape (`per_m` repeats per metre). Use world = false for things that move.
static func tmat(color: Color, kind: String, per_m := 1.0, rough := 0.85, metal := 0.0, world := true) -> StandardMaterial3D:
	var key := "t|%s|%s|%.3f|%.2f|%.2f|%s" % [color.to_html(), kind, per_m, rough, metal, world]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = tex(kind)
	m.roughness = rough
	m.metallic = metal
	m.uv1_triplanar = true
	m.uv1_world_triplanar = world
	m.uv1_scale = Vector3.ONE * per_m
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m


## Rects (x, z) covering `rects` minus `hole`: each one it overlaps splits into up to four.
static func cut_rects(rects: Array, hole: Rect2) -> Array:
	var out: Array = []
	for r: Rect2 in rects:
		if not r.intersects(hole):
			out.append(r)
			continue
		var h := r.intersection(hole)
		if h.position.x > r.position.x:
			out.append(Rect2(r.position.x, r.position.y, h.position.x - r.position.x, r.size.y))
		if h.end.x < r.end.x:
			out.append(Rect2(h.end.x, r.position.y, r.end.x - h.end.x, r.size.y))
		if h.position.y > r.position.y:
			out.append(Rect2(h.position.x, r.position.y, h.size.x, h.position.y - r.position.y))
		if h.end.y < r.end.y:
			out.append(Rect2(h.position.x, h.end.y, h.size.x, r.end.y - h.end.y))
	return out


## Many copies of one mesh in a single draw call. colors (optional) tint each copy; the
## material must then use vertex colours (see mm_mat).
static func add_multimesh(parent: Node, mesh: Mesh, transforms: Array[Transform3D], m: Material, colors: Array = []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	mi.layers = vis_layers
	parent.add_child(mi)
	return mi


## A shaded material coloured per MultiMesh instance.
static func mm_mat(rough := 0.85, tex_kind := "", per_m := 1.0) -> StandardMaterial3D:
	var key := "mm|%.2f|%s|%.2f" % [rough, tex_kind, per_m]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	if tex_kind != "":
		m.albedo_texture = tex(tex_kind)
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * per_m
	_mats[key] = m
	return m


## A soft additive halo (brightest facing you, fading at the edges): put it round a bulb to
## make it look like it's glowing. Works on spheres, including MultiMesh copies.
static func halo_mat(color: Color, strength := 0.8) -> ShaderMaterial:
	var key := "halo|%s|%.2f" % [color.to_html(), strength]
	if _mats.has(key):
		return _mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_back, shadows_disabled;
uniform vec4 glow : source_color = vec4(1.0, 0.7, 0.35, 1.0);
uniform float strength = 0.8;
void fragment() {
	float f = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = glow.rgb;
	ALPHA = pow(f, 2.5) * strength;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("glow", color)
	m.set_shader_parameter("strength", strength)
	m.set_meta("halo", true)   # the Debug page's "Glow halos" switch finds them by this
	_mats[key] = m
	return m


## Merges the static meshes under `root` that share a material, visual layers and region into
## one mesh each, so hundreds of draw calls become a few dozen (the Quest is draw-call bound).
## Skips anything under a node in `skip`, transparent and shader materials, and multi-surface
## meshes. region_of(world position) -> String keeps areas apart, so culling still works and
## each mesh stays under the mobile renderer's 8-lights-per-object limit. Merged meshes made
## from nodes in `structure` (hidden in passthrough mode) are appended to it. Collision
## bodies are kept; only their meshes move. Returns how many meshes were merged away.
static func merge_static(root: Node3D, skip: Array, region_of: Callable, structure: Array = []) -> int:
	if zfight:
		collect_faces(root)
	var skip_ids := {}
	for n: Node in skip:
		skip_ids[n.get_instance_id()] = true
	var struct_ids := {}
	for n: Node in structure:
		struct_ids[n.get_instance_id()] = true
	var groups := {}   # key -> [material, layers, is_structure, [MeshInstance3D...]]
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if skip_ids.has(n.get_instance_id()):
			continue
		for c in n.get_children():
			stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() != 1:
			continue
		var m := mi.material_override as StandardMaterial3D
		if m == null or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or not m.uv1_world_triplanar and m.albedo_texture != null:
			continue
		var is_struct := struct_ids.has(mi.get_instance_id()) or struct_ids.has(mi.get_parent().get_instance_id())
		var region: String = region_of.call(mi.global_transform * mi.mesh.get_aabb().get_center())
		var key := "%d|%d|%s|%s" % [m.get_instance_id(), mi.layers, region, is_struct]
		if not groups.has(key):
			groups[key] = [m, mi.layers, is_struct, []]
		groups[key][3].append(mi)
	var merged := 0
	var to_root := root.global_transform.affine_inverse()
	for key: String in groups:
		var g: Array = groups[key]
		var list: Array = g[3]
		if list.size() < 2:
			continue
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var idx := PackedInt32Array()
		for mi: MeshInstance3D in list:
			var arr := mi.mesh.surface_get_arrays(0)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var t := to_root * mi.global_transform
			var nb := t.basis.inverse().transposed()
			var base := verts.size()
			for i in v.size():
				verts.append(t * v[i])
				norms.append((nb * nr[i]).normalized())
			var src_idx: Variant = arr[Mesh.ARRAY_INDEX]
			if src_idx is PackedInt32Array and (src_idx as PackedInt32Array).size() > 0:
				for i: int in src_idx:
					idx.append(base + i)
			else:
				for i in v.size():
					idx.append(base + i)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_INDEX] = idx
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var out := MeshInstance3D.new()
		out.mesh = am
		out.material_override = g[0]
		out.layers = g[1]
		root.add_child(out)
		if g[2]:
			structure.append(out)
		for mi: MeshInstance3D in list:
			mi.get_parent().remove_child(mi)
			mi.queue_free()
		merged += list.size() - 1
	# Drop the meshes merged away, or hiding the structure later touches freed nodes.
	var kept := structure.filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())
	structure.clear()
	structure.append_array(kept)
	return merged


# ---------------------------------------------------------------- z-fighting check

## Run with `-- --zfight` to list flat faces of different materials that sit in the same
## plane and overlap (they flicker, "z-fighting"). Faces are gathered before merging.
static var zfight := "--zfight" in OS.get_cmdline_user_args()
static var _faces: Array = []   # [normal, plane offset, centre, half-axis u, half-axis v, material id, what]
static var _seen := {}
static var _solids: Array = []   # [world -> local transform, local AABB] of opaque boxes


## Gathers the flat faces of boxes, rounded boxes, cylinder caps and labels under root.
static func collect_faces(root: Node) -> void:
	var boxes := {}
	for k: String in _meshes:
		if k.begins_with("rb|") or k.begins_with("b|"):
			boxes[(_meshes[k] as Mesh).get_instance_id()] = true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if _seen.has(n.get_instance_id()) or not (n is VisualInstance3D) or not (n as Node3D).is_visible_in_tree():
			continue
		_seen[n.get_instance_id()] = true
		var faces_axes: Array = []   # local axes whose faces are flat
		var sides := [-1.0, 1.0]
		var mat_id := 0
		var what := ""
		if n is Label3D:
			faces_axes = [2]
			sides = [1.0]   # labels face their local +z
			mat_id = -n.get_instance_id()
			what = "label '%s'" % (n as Label3D).text.left(24).replace("\n", " ")
		elif n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			if mi.mesh is BoxMesh or boxes.has(mi.mesh.get_instance_id()):
				faces_axes = [0, 1, 2]
				var sm := mi.material_override as BaseMaterial3D
				if mi.material_override is ShaderMaterial or sm != null and sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
					_solids.append([mi.global_transform.affine_inverse(), mi.get_aabb(), n.get_instance_id()])
			elif mi.mesh is CylinderMesh:
				faces_axes = [1]
			else:
				continue
			var m := mi.material_override
			mat_id = m.get_instance_id() if m != null else 0
			var col_s := ""
			if m is StandardMaterial3D:
				col_s = (m as StandardMaterial3D).albedo_color.to_html(false)
			what = "%s %s" % [mi.mesh.get_class().trim_suffix("Mesh"), col_s]
		else:
			continue
		var gt: Transform3D = (n as Node3D).global_transform
		var nb := gt.basis.inverse().transposed()
		var ab: AABB = (n as VisualInstance3D).get_aabb()
		for la: int in faces_axes:
			var t1 := (la + 1) % 3
			var t2 := (la + 2) % 3
			for s: float in sides:
				var lc := ab.get_center()
				lc[la] = ab.position[la] if s < 0.0 else ab.end[la]
				if n is Label3D:
					lc[la] = 0.0
				var axis := Vector3.ZERO
				axis[la] = s
				var nrm := (nb * axis).normalized()
				var c := gt * lc
				var hu := Vector3.ZERO
				hu[t1] = ab.size[t1] / 2.0
				var hv := Vector3.ZERO
				hv[t2] = ab.size[t2] / 2.0
				_faces.append([nrm, nrm.dot(c), c, gt.basis * hu, gt.basis * hv, mat_id, what])


## Prints every pair of faces facing the same way, within 1.5 mm of the same plane, that
## overlap by more than 2 x 2 cm and have different materials. Bottoms resting on the floor
## are left out: nobody sees them.
static func report_coplanar() -> int:
	var buckets := {}
	for f: Array in _faces:
		var nrm: Vector3 = f[0]
		if nrm.y < -0.9 and (f[2] as Vector3).y < 0.06:
			continue
		var key := "%d|%d|%d|%d" % [roundi(nrm.x * 20.0), roundi(nrm.y * 20.0), roundi(nrm.z * 20.0), roundi(float(f[1]) / 0.0015)]
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(f)
	var found := 0
	for key: String in buckets:
		var parts := key.split("|")
		var list: Array = buckets[key].duplicate()
		var own: int = list.size()
		var nk := "%s|%s|%s|%d" % [parts[0], parts[1], parts[2], int(parts[3]) + 1]
		if buckets.has(nk):
			list.append_array(buckets[nk])
		for i in own:
			for j in range(i + 1, list.size()):
				var f: Array = list[i]
				var g: Array = list[j]
				if f[5] == g[5] or (f[0] as Vector3).dot(g[0]) < 0.999 or absf(float(f[1]) - float(g[1])) > 0.0015:
					continue
				var ov := _overlap(f, g)
				if ov[0].x * ov[0].y < 0.0004 or _covered(ov[1] + (f[0] as Vector3) * 0.004):
					continue
				found += 1
				print("zfight %s ~ %s  facing %s  overlap %.2fx%.2f m  at %s" % [f[6], g[6], (f[0] as Vector3).snapped(Vector3.ONE * 0.01), ov[0].x, ov[0].y, (ov[1] as Vector3).snapped(Vector3.ONE * 0.01)])
	print("zfight: %d coplanar overlaps" % found)
	return found


## True if p is inside one of the opaque boxes (so a face there can't be seen).
static func _covered(p: Vector3) -> bool:
	for s: Array in _solids:
		if (s[1] as AABB).grow(-0.001).has_point((s[0] as Transform3D) * p):
			return true
	return false


## [size, centre] of the overlap of two coplanar faces, measured in the first face's own axes.
static func _overlap(f: Array, g: Array) -> Array:
	var u: Vector3 = f[3]
	var lu := u.length()
	var v: Vector3 = f[4]
	if lu < 0.0001 or v.length() < 0.0001:
		return [Vector2.ZERO, f[2]]
	var e1 := u / lu
	var e2 := (f[0] as Vector3).cross(e1).normalized()
	var lv := absf(v.dot(e2))
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for su: float in [-1.0, 1.0]:
		for sv: float in [-1.0, 1.0]:
			var p: Vector3 = (g[2] as Vector3) + (g[3] as Vector3) * su + (g[4] as Vector3) * sv - (f[2] as Vector3)
			var q := Vector2(p.dot(e1), p.dot(e2))
			lo = lo.min(q)
			hi = hi.max(q)
	var a := Vector2(maxf(lo.x, -lu), maxf(lo.y, -lv))
	var b := Vector2(minf(hi.x, lu), minf(hi.y, lv))
	var mid := (a + b) / 2.0
	return [(b - a).max(Vector2.ZERO), (f[2] as Vector3) + e1 * mid.x + e2 * mid.y]


## [x, y, z, qx, qy, qz, qw] for sending a transform (scale dropped), rounded to the millimetre.
static func pack_tf(t: Transform3D) -> Array:
	var q := t.basis.get_rotation_quaternion()
	return [snappedf(t.origin.x, 0.001), snappedf(t.origin.y, 0.001), snappedf(t.origin.z, 0.001),
		snappedf(q.x, 0.001), snappedf(q.y, 0.001), snappedf(q.z, 0.001), snappedf(q.w, 0.001)]


static func unpack_tf(a: Variant, fallback := Transform3D.IDENTITY) -> Transform3D:
	if not (a is Array) or a.size() < 7:
		return fallback
	var q := Quaternion(float(a[3]), float(a[4]), float(a[5]), float(a[6]))
	if q.length_squared() < 0.0001:
		q = Quaternion.IDENTITY
	return Transform3D(Basis(q.normalized()), Vector3(float(a[0]), float(a[1]), float(a[2])))


static func pack_v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


static func unpack_v3(a: Variant) -> Vector3:
	if not (a is Array) or a.size() < 3:
		return Vector3.ZERO
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


# ---------------------------------------------------------------- lighting without black squares

## The Quest's GPU runs Godot's mobile light code in 16-bit floats, and its default specular
## (Schlick-GGX) takes normalize(view + light) even for a light behind the surface. Where a light
## is straight behind what you're looking at (the sun behind the facade, a fire behind a
## railing, the pool's light under the water), view + light is all but zero, its length rounds
## to zero, the normalize gives NaN and that patch draws black: a square, since each component
## rounds to zero on its own. Desktop GPUs do it in 32-bit, so it only shows on the headset.
## So every lit material is changed as it enters the tree (main connects on_node_added before
## building anything):
## - built-in materials (StandardMaterial3D, the GLB models'): if they only use the features
##   _std_shader covers (colour or texture, plain or triplanar UVs, vertex colours, alpha,
##   emission), their renderer material is pointed at _std_shader's copy of Godot's own code
##   plus SAFE_LIGHT, so metals keep their gleam. The material object is untouched, so code
##   can still change its colour, roughness and so on; but toggling a feature later (emission,
##   transparency, a texture) makes Godot put its own shader back, so don't (see avatar.gd).
##   The rest (normal maps and such, on the GLB models) just get specular off;
## - our own lit shaders: SAFE_LIGHT below, the same Lambert + GGX done in 32-bit (Godot runs a
##   shader's own light() at high precision) with the normalize guarded, so water keeps its
##   glints. A shader using rim, backlight, clearcoat, anisotropy or SSS (which a custom light()
##   would drop) gets specular_disabled instead. The hot tub water (all emission) asks for
##   specular_disabled itself: through light() its glints came out much brighter than before.
const SAFE_LIGHT := """

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI;
	vec3 hv = VIEW + LIGHT;
	float hl = dot(hv, hv);
	if (ndl > 0.0 && hl > 1e-6) {
		vec3 h = hv * inversesqrt(hl);
		float a = max(ROUGHNESS * ROUGHNESS, 0.002);
		float a2 = a * a;
		float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float ndv = clamp(dot(NORMAL, VIEW), 1e-4, 1.0);
		float dd = ndh * ndh * (a2 - 1.0) + 1.0;
		float d = a2 / (PI * dd * dd);
		float g = 0.5 / max(mix(2.0 * ndl * ndv, ndl + ndv, a), 1e-4);
		vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
		vec3 f = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(LIGHT, h), 0.0, 1.0), 5.0);
		SPECULAR_LIGHT += ndl * d * g * f * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT;
	}
}
"""
## Matte built-in materials (rough, not metal: walls, floors, grass, paving, fabric) light up
## from lamps more cheaply: the diffuse as before, and in place of the GGX highlight (most of
## SAFE_LIGHT's cost, paid per lamp per pixel) a flat sheen, MATTE_SHEEN times Schlick's Fresnel
## for the view, which needs no half vector and so can't hit the black squares either. On a
## rough surface the highlight is a faint broad glow, but it adds about as much light to a dark
## one as its colour does: with no sheen at all, the dark ceilings and green walls came out
## visibly darker; 0.075 matched the screenshots best (0.05 to 0.3 tried). The sun keeps the
## full GGX (it gives the lawn and paving their sheen toward a low sun). Chosen once, when the
## material enters the tree (_std_shader), so a material whose roughness or metallic code
## changes later keeps the lighting it started with.
const MATTE_ROUGH := 0.7
const MATTE_METAL := 0.1
const MATTE_SHEEN := 0.075
const SAFE_LIGHT_MATTE := """

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI;
	if (!LIGHT_IS_DIRECTIONAL) {
		float fv = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float fv2 = fv * fv;
		SPECULAR_LIGHT += ndl * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT * (MATTE_SHEEN * (0.04 + 0.96 * fv2 * fv2 * fv));
	} else if (ndl > 0.0) {
		vec3 hv = VIEW + LIGHT;
		float hl = dot(hv, hv);
		if (hl > 1e-6) {
			vec3 h = hv * inversesqrt(hl);
			float a = max(ROUGHNESS * ROUGHNESS, 0.002);
			float a2 = a * a;
			float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
			float ndv = clamp(dot(NORMAL, VIEW), 1e-4, 1.0);
			float dd = ndh * ndh * (a2 - 1.0) + 1.0;
			float d = a2 / (PI * dd * dd);
			float g = 0.5 / max(mix(2.0 * ndl * ndv, ndl + ndv, a), 1e-4);
			vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
			vec3 f = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(LIGHT, h), 0.0, 1.0), 5.0);
			SPECULAR_LIGHT += ndl * d * g * f * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT;
		}
	}
}
"""
static var _lit_fixed := {}
static var _std_shaders := {}   # feature key -> Shader
static var _std_done := {}      # instance id -> true: the material draws with a _std_shader


static func on_node_added(n: Node) -> void:
	if n is GeometryInstance3D:
		safe_lighting.call_deferred(n)   # once its materials are set


## Makes the lighting of n's materials safe from the black squares (see SAFE_LIGHT).
static func safe_lighting(n: Variant) -> void:   # untyped: a deferred call may find it freed
	if not is_instance_valid(n):
		return
	for m: Material in materials_of(n):
		if not _lit_fixed.has(m.get_instance_id()):
			_lit_fixed[m.get_instance_id()] = true
			if m is BaseMaterial3D:
				var b := m as BaseMaterial3D
				if b.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
					var sh := _std_shader(b)
					if sh != null:
						# get_rid() brings Godot's own shader up to date first, so it won't put
						# it back over ours unless a feature changes.
						RenderingServer.material_set_shader(b.get_rid(), sh.get_rid())
						_std_done[m.get_instance_id()] = true
					else:
						b.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			elif m is ShaderMaterial and (m as ShaderMaterial).shader != null:
				_safe_shader((m as ShaderMaterial).shader)


## Every material a visual draws with: overrides, its mesh's surfaces, and their next passes.
static func materials_of(g: GeometryInstance3D) -> Array[Material]:
	var out: Array[Material] = []
	var meshes: Array[Mesh] = []
	out.append(g.material_override)
	out.append(g.material_overlay)
	if g is MeshInstance3D:
		var mi := g as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			out.append(mi.get_surface_override_material(i))
		meshes.append(mi.mesh)
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null:
		meshes.append((g as MultiMeshInstance3D).multimesh.mesh)
	elif g is GPUParticles3D:
		for i in (g as GPUParticles3D).draw_passes:
			meshes.append((g as GPUParticles3D).get_draw_pass_mesh(i))
	elif g is CPUParticles3D:
		meshes.append((g as CPUParticles3D).mesh)
	for me in meshes:
		if me != null:
			for i in me.get_surface_count():
				out.append(me.surface_get_material(i))
	var all: Array[Material] = []
	for m in out:
		while m != null and not all.has(m):
			all.append(m)
			m = m.next_pass
	return all


## Whether a material can still hit the half-precision normalize (for the test).
static func lighting_unsafe(m: Material) -> bool:
	if m is BaseMaterial3D:
		var b := m as BaseMaterial3D
		return b.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and b.specular_mode == BaseMaterial3D.SPECULAR_SCHLICK_GGX \
				and not _std_done.has(m.get_instance_id())
	if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
		var sh := (m as ShaderMaterial).shader
		var code := sh.code
		if sh.get_mode() != Shader.MODE_SPATIAL or code.contains("void light(") or code.contains("specular_disabled") or code.contains("specular_toon"):
			return false
		var found := RegEx.create_from_string("render_mode([^;]*);").search(code)
		return found == null or not found.get_string(1).contains("unshaded")
	return false


static func _safe_shader(sh: Shader) -> void:
	if not lighting_unsafe_shader(sh):
		return
	var code := sh.code
	if RegEx.create_from_string("\b(RIM|BACKLIGHT|CLEARCOAT|ANISOTROPY|SSS_STRENGTH|SSS_TRANSMITTANCE_[A-Z_]*)\b").search(code) != null:
		var found := RegEx.create_from_string("render_mode([^;]*);").search(code)
		if found != null:
			code = code.replace(found.get_string(), "render_mode" + found.get_string(1) + ", specular_disabled;")
		else:
			code = code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode specular_disabled;")
	else:
		code += SAFE_LIGHT
	sh.code = code


static func lighting_unsafe_shader(sh: Shader) -> bool:
	var m := ShaderMaterial.new()
	m.shader = sh
	return lighting_unsafe(m)


## Godot's StandardMaterial3D shader for the features b uses, with SAFE_LIGHT: the same uniform
## names, so b's properties still drive it. Null if b uses anything this doesn't cover.
static func _std_shader(b: BaseMaterial3D) -> Shader:
	if b is ORMMaterial3D or b.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL \
			or b.specular_mode != BaseMaterial3D.SPECULAR_SCHLICK_GGX or b.blend_mode != BaseMaterial3D.BLEND_MODE_MIX \
			or b.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH or b.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED \
			or b.no_depth_test or b.use_point_size or b.grow or b.proximity_fade_enabled or b.fixed_size \
			or b.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED or b.use_particle_trails \
			or b.albedo_texture_force_srgb or b.albedo_texture_msdf or not b.texture_repeat \
			or b.roughness_texture != null or b.metallic_texture != null or b.emission_texture != null \
			or b.emission_operator != BaseMaterial3D.EMISSION_OP_ADD or b.disable_ambient_light or b.shadow_to_opacity:
		return null
	for f in BaseMaterial3D.FEATURE_MAX:
		if f != BaseMaterial3D.FEATURE_EMISSION and b.get_feature(f):
			return null
	var tex := b.albedo_texture != null
	var tri := tex and b.uv1_triplanar
	var world := tri and b.uv1_world_triplanar
	var vc := b.vertex_color_use_as_albedo
	var vc_srgb := vc and b.vertex_color_is_srgb
	var em := b.emission_enabled
	var tr := b.transparency
	var filters := ["filter_nearest", "filter_linear", "filter_nearest_mipmap", "filter_linear_mipmap",
		"filter_nearest_mipmap_anisotropic", "filter_linear_mipmap_anisotropic"]
	var filt: String = filters[clampi(b.texture_filter, 0, 5)]
	var matte := b.roughness >= MATTE_ROUGH and b.metallic <= MATTE_METAL
	var key := "%s|%s|%s|%s|%s|%s|%d|%d|%d|%s|%s" % [tex, tri, world, vc, vc_srgb, em, tr, b.cull_mode, b.depth_draw_mode, filt, matte]
	if _std_shaders.has(key):
		return _std_shaders[key]
	var rm := "blend_mix, %s, %s" % [["depth_draw_opaque", "depth_draw_always", "depth_draw_never"][b.depth_draw_mode],
		["cull_back", "cull_front", "cull_disabled"][b.cull_mode]]
	if tr == BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
		rm += ", depth_prepass_alpha"
	var c := "shader_type spatial;\nrender_mode %s;\n" % rm
	c += "uniform vec4 albedo : source_color;\n"
	if tex:
		c += "uniform sampler2D texture_albedo : source_color, %s, repeat_enable;\n" % filt
	c += "uniform float roughness : hint_range(0.0, 1.0);\nuniform float metallic : hint_range(0.0, 1.0);\n"
	c += "uniform float specular : hint_range(0.0, 1.0);\nuniform vec3 uv1_scale;\nuniform vec3 uv1_offset;\n"
	if em:
		c += "uniform vec4 emission : source_color;\nuniform float emission_energy;\n"
	if tr == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		c += "uniform float alpha_scissor_threshold;\n"
	if tri:
		c += "uniform float uv1_blend_sharpness;\nvarying vec3 uv1_triplanar_pos;\nvarying vec3 uv1_power_normal;\n"
		c += """vec4 triplanar_texture(sampler2D p_sampler, vec3 p_weights, vec3 p_triplanar_pos) {
	vec4 samp = vec4(0.0);
	samp += texture(p_sampler, p_triplanar_pos.xy) * p_weights.z;
	samp += texture(p_sampler, p_triplanar_pos.xz) * p_weights.y;
	samp += texture(p_sampler, p_triplanar_pos.zy * vec2(-1.0, 1.0)) * p_weights.x;
	return samp;
}
"""
	c += "void vertex() {\n"
	if vc_srgb:
		c += "	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / (1.0 + 0.055)), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));\n"
	if tri:
		if world:
			c += "	uv1_power_normal = pow(abs(MODEL_NORMAL_MATRIX * NORMAL), vec3(uv1_blend_sharpness));\n"
			c += "	uv1_triplanar_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz * uv1_scale + uv1_offset;\n"
		else:
			c += "	uv1_power_normal = pow(abs(NORMAL), vec3(uv1_blend_sharpness));\n"
			c += "	uv1_triplanar_pos = VERTEX * uv1_scale + uv1_offset;\n"
		c += "	uv1_power_normal /= dot(uv1_power_normal, vec3(1.0));\n	uv1_triplanar_pos *= vec3(1.0, -1.0, 1.0);\n"
	else:
		c += "	UV = UV * uv1_scale.xy + uv1_offset.xy;\n"
	c += "}\nvoid fragment() {\n"
	if tri:
		c += "	vec4 albedo_tex = triplanar_texture(texture_albedo, uv1_power_normal, uv1_triplanar_pos);\n"
	elif tex:
		c += "	vec4 albedo_tex = texture(texture_albedo, UV);\n"
	else:
		c += "	vec4 albedo_tex = vec4(1.0);\n"
	if vc:
		c += "	albedo_tex *= COLOR;\n"
	c += "	ALBEDO = albedo.rgb * albedo_tex.rgb;\n	METALLIC = metallic;\n	ROUGHNESS = roughness;\n	SPECULAR = specular;\n"
	if em:
		c += "	EMISSION = emission.rgb * emission_energy;\n"
	if tr != BaseMaterial3D.TRANSPARENCY_DISABLED:
		c += "	ALPHA *= albedo.a * albedo_tex.a;\n"
	if tr == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		c += "	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;\n"
	if OS.get_environment("SAFELIT_DEBUG") != "":
		c += "	ALBEDO = vec3(1.0, 0.0, 1.0);\n"   # shows which materials draw with these
	c += "}\n" + (("const float MATTE_SHEEN = %s;\n" % MATTE_SHEEN) + SAFE_LIGHT_MATTE if matte else SAFE_LIGHT)
	var sh := Shader.new()
	sh.code = c
	_std_shaders[key] = sh
	return sh
