extends RefCounted
## Firewood for props.gd: logs of many sizes and shapes, made from a seed. Some are knobbly
## rounds, the rest are split from bigger rounds: halves, thirds and quarters, bark on the
## outside and pale wood where they were split. Each is one mesh (vertex colours say bark or
## wood) with a convex collision shape, so pieces don't roll like perfect cylinders. Every log
## shares one shader; how much it's burning, charred and gone to ash are per-instance uniforms
## (set_burn), so a pile of logs costs a draw call each and no extra materials.
##
## A spec (spec(seed)): kind ("round", "half", "third", "quarter"), length, poly (the cross
## section, centred on its centroid), bark (per edge, 1 = bark), pith (the tree's centre, for
## the end grain's rings), taper, vol (in "standard logs": a 10 cm x 42 cm round is 1).

const SEGS := 4   # rings along the length

const SHADER := """
shader_type spatial;
instance uniform float burning = 0.0;
instance uniform float charred = 0.0;
instance uniform float ashen = 0.0;
instance uniform float seed = 0.0;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
varying vec3 lpos;
void vertex() {
	lpos = VERTEX;
}
void fragment() {
	float bark = COLOR.r;
	float endg = COLOR.g;
	vec2 rel = UV;                       // from the pith, across the log
	float r = length(rel);
	float n = texture(noise_tex, vec2(lpos.z * 0.9 + seed, atan(rel.y, rel.x) * 0.35)).r;
	float ridge = texture(noise_tex, vec2(lpos.z * 0.5 + seed * 3.0, atan(rel.y, rel.x) * 1.6)).r;
	vec3 barkc = mix(vec3(0.13, 0.09, 0.06), vec3(0.34, 0.25, 0.17), n) * (0.6 + 0.7 * ridge);
	float rings = 0.5 + 0.5 * sin(r * 240.0 + n * 7.0);
	vec3 endc = mix(vec3(0.6, 0.45, 0.28), vec3(0.8, 0.65, 0.45), rings);
	float grain = 0.5 + 0.5 * sin(r * 200.0 + n * 9.0 + lpos.z * 6.0);
	vec3 splitc = mix(vec3(0.62, 0.47, 0.3), vec3(0.82, 0.68, 0.49), grain * 0.6 + n * 0.4);
	vec3 c = mix(mix(splitc, endc, endg), barkc, bark);
	// Char creeps in patchily, the bark first.
	float ch = smoothstep(n * 0.5, n * 0.5 + 0.35, charred * (1.25 + 0.25 * bark));
	c = mix(c, vec3(0.03, 0.025, 0.022), ch);
	// Ash: a pale grey coat as it burns out.
	c = mix(c, vec3(0.5, 0.48, 0.46), ashen * smoothstep(0.25, 0.75, ridge * 0.5 + n * 0.5));
	ALBEDO = c;
	ROUGHNESS = 0.92;
	// Glowing cracks while it burns, more as it chars.
	float cracks = texture(noise_tex, vec2(lpos.z * 2.1 + TIME * 0.03 + seed, atan(rel.y, rel.x) * 1.1 - TIME * 0.02)).r;
	float pulse = 0.65 + 0.35 * sin(TIME * (2.0 + n * 3.0) + n * 30.0 + seed * 7.0);
	float glow = smoothstep(mix(0.82, 0.5, charred), 0.95, cracks) * pulse * burning * (1.0 - 0.5 * ashen);
	EMISSION = mix(vec3(1.0, 0.28, 0.03), vec3(1.0, 0.55, 0.12), glow) * glow * (2.0 + 2.5 * charred);
}
"""

static var _mat: ShaderMaterial


## The shape of log number `seed`: always the same for the same seed.
static func spec(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 13
	var roll := rng.randf()
	var kind := "round"
	for k: Array in [[0.3, "round"], [0.42, "half"], [0.55, "quarter"], [0.63, "third"], [0.82, "wedge"], [1.0, "slab"]]:
		if roll < k[0]:
			kind = k[1]
			break
	var length := rng.randf_range(0.34, 0.48)
	var r := 0.0
	var arc := TAU
	var r_in := 0.0   # slabs: where the inner split face is, from the pith
	match kind:
		"round":
			r = rng.randf_range(0.038, 0.06)
		"half":
			r = rng.randf_range(0.055, 0.07)
			arc = PI
		"third":
			r = rng.randf_range(0.065, 0.08)
			arc = TAU / 3.0
		"quarter":
			r = rng.randf_range(0.07, 0.09)
			arc = PI / 2.0
		"wedge":
			# Split from a 30-40 cm round, right to the middle.
			r = rng.randf_range(0.15, 0.2)
			arc = deg_to_rad(rng.randf_range(42.0, 60.0))
		"slab":
			# From the outside of a 30-40 cm round, the heart split off.
			r = rng.randf_range(0.15, 0.2)
			arc = deg_to_rad(rng.randf_range(50.0, 72.0))
			r_in = r * rng.randf_range(0.3, 0.5)
	# Cross section: an arc of bark (bumpy), closed by split faces through the pith (or, for a
	# slab, short of it).
	var poly := PackedVector2Array()
	var bark := PackedByteArray()
	var start := rng.randf() * TAU
	var n := 12 if kind == "round" else maxi(int(arc / TAU * 14.0) + 2, 4)
	var bump := rng.randf_range(0.04, 0.09)
	if kind == "round":
		for i in n:
			var a := start + TAU * i / n
			poly.append(Vector2(cos(a), sin(a)) * r * (1.0 + rng.randf_range(-bump, bump)))
			bark.append(1)
	else:
		if kind != "half" and kind != "slab":
			poly.append(Vector2.ZERO)   # the pith: two split faces meet here
			bark.append(0)
		for i in n + 1:
			var a := start + arc * i / n
			var k := 1.0 if i == 0 or i == n else 1.0 + rng.randf_range(-bump, bump)
			poly.append(Vector2(cos(a), sin(a)) * r * k)
			bark.append(1 if i < n else 0)   # the edge after the last arc point closes the split
		if kind == "slab":
			# The inner face, back across from the arc's end to its start.
			poly.append(Vector2(cos(start + arc), sin(start + arc)) * r_in)
			bark.append(0)
			poly.append(Vector2(cos(start), sin(start)) * r_in)
			bark.append(0)
	var c := _centroid(poly)
	for i in poly.size():
		poly[i] -= c
	return {"kind": kind, "length": length, "poly": poly, "bark": bark, "pith": -c,
		"taper": rng.randf_range(0.0, 0.14), "bend": rng.randf_range(-0.012, 0.012),
		"vol": absf(_area(poly)) * length / (PI * 0.05 * 0.05 * 0.42), "seed": rng.randf() * 10.0}


## The cross section at t (0..1 along the log): tapered and slightly bent.
static func _ring(s: Dictionary, t: float) -> PackedVector2Array:
	var k := 1.0 - float(s["taper"]) * t
	var off := Vector2(float(s["bend"]) * sin(PI * t), 0.0)
	var out := PackedVector2Array()
	for p: Vector2 in s["poly"]:
		out.append(p * k + off)
	return out


static func mesh(s: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length: float = s["length"]
	var poly: PackedVector2Array = s["poly"]
	var bark: PackedByteArray = s["bark"]
	var pith: Vector2 = s["pith"]
	var m := poly.size()
	var rings: Array[PackedVector2Array] = []
	for j in SEGS + 1:
		rings.append(_ring(s, float(j) / SEGS))
	for i in m:
		var i2 := (i + 1) % m
		var is_bark := bark[i] == 1
		var col := Color(1.0 if is_bark else 0.0, 0.0, 0.0)
		for j in SEGS:
			var z0 := -length / 2.0 + length * j / SEGS
			var z1 := -length / 2.0 + length * (j + 1) / SEGS
			var a0: Vector2 = rings[j][i]
			var b0: Vector2 = rings[j][i2]
			var a1: Vector2 = rings[j + 1][i]
			var b1: Vector2 = rings[j + 1][i2]
			var edge := b0 - a0
			var flat_n := Vector3(edge.y, -edge.x, 0.0).normalized()
			if flat_n.dot(Vector3(a0.x + b0.x, a0.y + b0.y, 0.0)) < 0.0:
				flat_n = -flat_n
			var verts := [Vector3(a0.x, a0.y, z0), Vector3(b0.x, b0.y, z0), Vector3(b1.x, b1.y, z1), Vector3(a1.x, a1.y, z1)]
			var pts2 := [a0, b0, b1, a1]
			var norms: Array[Vector3] = []
			for q: Vector2 in pts2:
				norms.append(Vector3(q.x - pith.x, q.y - pith.y, 0.0).normalized() if is_bark else flat_n)
			_quad(st, verts, norms, pts2, pith, col, flat_n)
	# End caps: end grain, fanned from the centroid.
	for e: float in [-1.0, 1.0]:
		var ring: PackedVector2Array = rings[0] if e < 0.0 else rings[SEGS]
		var z := e * length / 2.0
		var nrm := Vector3(0, 0, e)
		var centre := Vector2.ZERO
		for q: Vector2 in ring:
			centre += q
		centre /= ring.size()
		for i in m:
			var p0: Vector2 = ring[i]
			var p1: Vector2 = ring[(i + 1) % m]
			_tri(st, [Vector3(centre.x, centre.y, z), Vector3(p0.x, p0.y, z), Vector3(p1.x, p1.y, z)],
				[nrm, nrm, nrm], [centre, p0, p1], pith, Color(0, 1, 0), nrm)
	return st.commit()


static func _quad(st: SurfaceTool, v: Array, n: Array[Vector3], uv: Array, pith: Vector2, col: Color, face: Vector3) -> void:
	_tri(st, [v[0], v[1], v[2]], [n[0], n[1], n[2]], [uv[0], uv[1], uv[2]], pith, col, face)
	_tri(st, [v[0], v[2], v[3]], [n[0], n[2], n[3]], [uv[0], uv[2], uv[3]], pith, col, face)


## One triangle, wound so it faces `face` (Godot's front faces are clockwise).
static func _tri(st: SurfaceTool, v: Array, n: Array, uv: Array, pith: Vector2, col: Color, face: Vector3) -> void:
	var order := [0, 1, 2]
	if ((v[1] as Vector3) - v[0]).cross((v[2] as Vector3) - v[0]).dot(face) > 0.0:
		order = [0, 2, 1]
	for k: int in order:
		st.set_color(col)
		st.set_normal(n[k])
		st.set_uv((uv[k] as Vector2) - pith)
		st.add_vertex(v[k])


static func shape(s: Dictionary) -> ConvexPolygonShape3D:
	var pts := PackedVector3Array()
	var length: float = s["length"]
	for j: int in [0, SEGS / 2, SEGS]:
		var z := -length / 2.0 + length * j / SEGS
		for q: Vector2 in _ring(s, float(j) / SEGS):
			pts.append(Vector3(q.x, q.y, z))
	var cs := ConvexPolygonShape3D.new()
	cs.points = pts
	return cs


## How it lies on a rack (its length across the rails): split pieces on a split face, rounds
## any way up. The origin of the result is where it touches the rails.
static func rest(s: Dictionary) -> Transform3D:
	var poly: PackedVector2Array = s["poly"]
	var bark: PackedByteArray = s["bark"]
	var roll := 0.0
	for i in poly.size():
		if bark[i] == 0:
			var e := poly[(i + 1) % poly.size()] - poly[i]
			var out := Vector2(e.y, -e.x).normalized()
			if out.dot(poly[i] + poly[(i + 1) % poly.size()]) < 0.0:
				out = -out
			roll = -PI / 2.0 - out.angle()   # turn that face's outward normal to straight down
			break
	var b := Basis(Vector3(0, 0, 1), roll)
	var low := INF
	for q: Vector2 in poly:
		low = minf(low, (b * Vector3(q.x, q.y, 0)).y)
	return Transform3D(b, Vector3(0, -low, 0))


## The box it fills lying as rest() lays it: x across, y up from what it rests on, z along.
static func bounds(s: Dictionary) -> AABB:
	var t := rest(s)
	var half: float = float(s["length"]) / 2.0
	var box := AABB(t * Vector3(0, 0, -half), Vector3.ZERO)
	for q: Vector2 in s["poly"]:
		for z: float in [-half, half]:
			box = box.expand(t * Vector3(q.x, q.y, z))
	return box


## How far its surface reaches from its middle line, at most.
static func radius(s: Dictionary) -> float:
	var r := 0.0
	for q: Vector2 in s["poly"]:
		r = maxf(r, q.length())
	return r


static func material() -> ShaderMaterial:
	if _mat:
		return _mat
	var noise := NoiseTexture2D.new()
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 3
	noise.noise = fn
	noise.seamless = true
	noise.width = 128
	noise.height = 128
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("noise_tex", noise)
	return _mat


## Shows how far along a log is: burning 0..1 (glowing), charred 0..1, ashen 0..1.
static func set_burn(mi: GeometryInstance3D, burning: float, charred: float, ashen: float) -> void:
	mi.set_instance_shader_parameter("burning", burning)
	mi.set_instance_shader_parameter("charred", charred)
	mi.set_instance_shader_parameter("ashen", ashen)


static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return a / 2.0


static func _centroid(p: PackedVector2Array) -> Vector2:
	var a := _area(p)
	var c := Vector2.ZERO
	for i in p.size():
		var q := p[(i + 1) % p.size()]
		c += (p[i] + q) * p[i].cross(q)
	return c / (6.0 * a)
