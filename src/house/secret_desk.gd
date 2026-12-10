extends RefCounted
## The secret room's reception desk (mansion._secret_room builds it, on Kit.VIS_SECRET): all
## glass, so the guest standing inside its curve (secret_room.GUEST_POS) shows through it. A
## curved counter round her: part of a ring about CENTRE, from INNER to OUTER, starting at the
## wine cellar's middle rack (secret_cellar.gd; its end cut square, short of the bottles' necks)
## and sweeping out into the room and round to an open end (rounded) to the north-west, the way
## in for her. The walk from the bookshelf door along the library to the stair tower stays
## about 3.2 m wide.
## - a thick top (TOP_Y high), bevelled all round, and a band under its edge (an apron);
## - three legs along the curve, each two crescent-shaped blades of thick glass crossing in an X,
##   flaring at the floor and the top (side by side, a little apart);
## - in each gap between the legs, a two-fluted spiral column: an oval cross-section with two
##   lobes, twisting up between a flared foot and head.
## The glass is clear on its faces, brighter at a glancing look (a Fresnel rim) and green on the
## cut edges of the top, apron and blades (as thick glass shows), lit by the room's lamp.
##
## The guest touches it (guest_poser.gd's desk contact, through shape()): her hands come down flat
## on the top instead of through it, her elbows and breasts rest on it, and her hips stay off its
## edge.
##
## Cost: one mesh in one see-through material (one draw call, about 9,000 triangles; looking
## through it is a few layers of faint glass), colliders and tops to stand on along the curve.

const Kit := preload("res://src/core/kit.gd")

## The ring it's part of (x, z), its inner and outer radii, and where it starts and ends: the
## angle from CENTRE's south (+z) toward the west (-x), the start at the rack, the end at its
## free end's middle (a half-round cap goes past it).
const CENTRE := Vector2(-15.0, -13.1)
const INNER := 1.45
const OUTER := 2.1
const START := -0.1431   # -8.2 degrees: its outer corner 1 cm off the rack's front
const END := 2.1817      # 125 degrees
const TOP_Y := 1.0
## The top: thick, with a bevel.
const TOP_T := 0.03
const BEVEL := 0.008
## The apron under the top: in from its edge, high, thick.
const APRON_IN := 0.07
const APRON_H := 0.07
const APRON_T := 0.014
## The X legs: along the curve at these angles, each this wide; its blades' thickness and the gap
## between them.
const LEGS := [0.17, 0.98, 1.78]
const LEG_W := 0.9
const BLADE_T := 0.03
const BLADE_GAP := 0.014
## A blade's middle line: (along, up) as shares of LEG_W and its height, a cubic curve from its
## foot up to the top's far side [p0, c1, c2, p1], bowed like a crescent; its width (m) at its
## middle and at its ends (it flares at the floor and the top).
const BLADE_MID := [Vector2(-0.4, 0.0), Vector2(-0.3, 0.45), Vector2(0.02, 0.76), Vector2(0.4, 1.0)]
const BLADE_W := 0.05
const BLADE_W_END := 0.15
const END_RUN := 0.15
## The spiral columns: radius, how lobed (0 round), how much wider at foot and head, turns.
const SPIRAL_R := 0.055
const LOBES := 0.32
const FLARE := 0.45
const TURNS := 0.75

## The rail on the floor under the legs, tying them together: along the curve's middle, this
## wide and high (the legs and columns stand in it, SINK deep), bevelled.
const RAIL_W := 0.42
const RAIL_H := 0.03
const RAIL_BEVEL := 0.006
const SINK := 0.005

const SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

// COLOR.r: a cut edge (green, more solid). COLOR.g: the legs' and columns' glass (as
// thick glass, frosted a little, alike from every side, so the flat blades and the
// round columns look the same). Else clear glass (the top's and the rail's faces), brighter at
// a glancing look.
void fragment() {
	float edge = COLOR.r;
	float body = COLOR.g;
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	vec3 tint = vec3(0.62, 0.82, 0.76);
	ALBEDO = mix(mix(tint * 0.25, tint * 0.5, body), vec3(0.16, 0.36, 0.3), edge);
	ALPHA = mix(mix(0.05 + 0.45 * fres, 0.3 + 0.1 * fres, body), 0.65, edge);
	ROUGHNESS = mix(0.05, 0.3, body);
	EMISSION = tint * (0.05 * fres + 0.03 * edge + 0.06 * body);
}
"""

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _i := PackedInt32Array()


## The way out from CENTRE at angle a (x, z).
static func dir(a: float) -> Vector2:
	return Vector2(-sin(a), cos(a))


## Its shape, for the guest's desk contact (guest_poser.gd).
static func shape() -> Shape:
	return Shape.new()


## Builds it into m (the mansion), as m's _collider makes bodies; returns its glass (the Debug
## page's "Facade, cellar" switch hides it with the cellar's detail).
static func build(m: Node3D) -> MeshInstance3D:
	var d = load("res://src/house/secret_desk.gd").new()
	var under := TOP_Y - TOP_T
	d._slab(_outline(0.0), under, TOP_Y, BEVEL, Color(0, 0, 0))
	d._band(_outline(APRON_IN), under - APRON_H, under - 0.001, APRON_T)
	var mid := (INNER + OUTER) / 2.0
	d._slab(_arc(mid - RAIL_W / 2.0, mid + RAIL_W / 2.0, START + 0.03), 0.002, RAIL_H, RAIL_BEVEL, Color(0, 0, 0))
	for a: float in LEGS:
		for side: float in [-1.0, 1.0]:
			d._blade(a, mid + side * (BLADE_GAP + BLADE_T) / 2.0, side, under - 0.001)
	for k in LEGS.size() - 1:
		var a := (float(LEGS[k]) + float(LEGS[k + 1])) / 2.0
		var p := CENTRE + dir(a) * mid
		d._spiral(Vector3(p.x, RAIL_H - SINK, p.y), under - 0.003 - (RAIL_H - SINK), a)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = d._v
	arr[Mesh.ARRAY_NORMAL] = d._n
	arr[Mesh.ARRAY_COLOR] = d._c
	arr[Mesh.ARRAY_INDEX] = d._i
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var mi := MeshInstance3D.new()
	mi.name = "SecretDesk"
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = Kit.vis_layers
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(mi)
	if OS.is_debug_build():
		print("Secret desk: %d triangles" % (d._i.size() / 3))
	# Walked into, bounced off and stood on: boxes along the curve, and the end's cap.
	var segs := 10
	var step := (END - START) / segs
	for k in segs:
		var a := START + (k + 0.5) * step
		var p := CENTRE + dir(a) * mid
		var size := Vector3(OUTER * step * 1.02, TOP_Y, OUTER - INNER)
		var body := StaticBody3D.new()
		body.collision_layer = Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE
		body.collision_mask = 0
		body.transform = Transform3D(Basis(Vector3.UP, PI - a), Vector3(p.x, TOP_Y / 2.0, p.y))
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		body.add_child(cs)
		m.add_child(body)
		Kit.add_stand(m, Vector3(size.x, 0.04, size.z), Vector3(p.x, TOP_Y, p.y), Vector3(0, PI - a, 0))
	var cap := CENTRE + dir(END) * mid
	m._collider(m, Vector3(0.46, TOP_Y, 0.46), Vector3(cap.x, TOP_Y / 2.0, cap.y), Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE)
	Kit.add_stand(m, Vector3(0, 0.04, 0), Vector3(cap.x, TOP_Y, cap.y), Vector3.ZERO, (OUTER - INNER) / 2.0)
	return mi


## The top's outline (x, z), inset by inset.
static func _outline(inset: float) -> PackedVector2Array:
	return _arc(INNER + inset, OUTER - inset, START + inset / INNER)


## An outline along the curve from ri to ro (x, z): the outer curve from a0 (the rack end, cut
## square) out to END, round a half-round cap and back along the inner curve.
static func _arc(ri: float, ro: float, a0: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := 40
	for k in n + 1:
		out.append(CENTRE + dir(lerpf(a0, END, float(k) / n)) * ro)
	var k_mid := CENTRE + dir(END) * (ri + ro) / 2.0
	var half := (ro - ri) / 2.0
	var t := Vector2(-cos(END), -sin(END))   # (the way along the curve, past its end)
	for k in range(1, 12):
		var s := PI * k / 12.0
		out.append(k_mid + (dir(END) * cos(s) + t * sin(s)) * half)
	for k in n + 1:
		out.append(CENTRE + dir(lerpf(END, a0, float(k) / n)) * ri)
	return out


## The outline's outward normal at each point (smoothed over its neighbours).
static func _normals(o: PackedVector2Array) -> PackedVector2Array:
	var cnt := o.size()
	var area := 0.0
	for k in cnt:
		area += o[k].x * o[(k + 1) % cnt].y - o[(k + 1) % cnt].x * o[k].y
	var sg := 1.0 if area > 0.0 else -1.0
	var out := PackedVector2Array()
	for k in cnt:
		var t := (o[(k + 1) % cnt] - o[(k - 1 + cnt) % cnt]).normalized()
		out.append(Vector2(t.y, -t.x) * sg)
	return out


## A slab of outline o from y0 to y1, its rim bevelled by b (its faces flat, coloured face; its
## sides and bevels a cut edge).
func _slab(o: PackedVector2Array, y0: float, y1: float, b: float, face: Color) -> void:
	var nr := _normals(o)
	var cnt := o.size()
	# Rings bottom up: [inset, y, normal's up].
	var rings := [[b, y0, -1.0], [0.0, y0 + b, 0.0], [0.0, y1 - b, 0.0], [b, y1, 1.0]]
	var base := _v.size()
	for ring: Array in rings:
		for k in cnt:
			var p: Vector2 = o[k] - nr[k] * float(ring[0])
			var up: float = ring[2]
			_v.append(Vector3(p.x, ring[1], p.y))
			_n.append(Vector3(nr[k].x * (1.0 - absf(up) * 0.3), up, nr[k].y * (1.0 - absf(up) * 0.3)).normalized())
			_c.append(Color(1, 0, 0))
	for r in 3:
		for k in cnt:
			var a := base + r * cnt + k
			var b2 := base + r * cnt + (k + 1) % cnt
			_quad(a, b2, b2 + cnt, a + cnt)
	# The faces (the outline's inset ring, triangulated: it curves round, so not a fan).
	var flat := PackedVector2Array()
	for k in cnt:
		flat.append(o[k] - nr[k] * b)
	var tris := Geometry2D.triangulate_polygon(flat)
	for top in [false, true]:
		var first := _v.size()
		for k in cnt:
			_v.append(Vector3(flat[k].x, y1 if top else y0, flat[k].y))
			_n.append(Vector3.UP if top else Vector3.DOWN)
			_c.append(face)
		for t in range(0, tris.size(), 3):
			_tri(first + tris[t], first + tris[t + 1], first + tris[t + 2])


## A thin upright band along outline o (outer face on it, inner face t in), from y0 to y1, with
## its top and bottom edges.
func _band(o: PackedVector2Array, y0: float, y1: float, t: float) -> void:
	var nr := _normals(o)
	var cnt := o.size()
	for side: float in [1.0, -1.0]:
		var base := _v.size()
		for y: float in [y0, y1]:
			for k in cnt:
				var p: Vector2 = o[k] - nr[k] * (0.0 if side > 0.0 else t)
				_v.append(Vector3(p.x, y, p.y))
				_n.append(Vector3(nr[k].x * side, 0.0, nr[k].y * side))
				_c.append(Color(0.15, 0, 0))
		for k in cnt:
			var a := base + k
			var b := base + (k + 1) % cnt
			_quad(a, b, b + cnt, a + cnt)
	for y: float in [y0, y1]:
		var base := _v.size()
		for k in cnt:
			for inset: float in [0.0, t]:
				var p: Vector2 = o[k] - nr[k] * inset
				_v.append(Vector3(p.x, y, p.y))
				_n.append(Vector3.UP if y > y0 else Vector3.DOWN)
				_c.append(Color(1, 0, 0))
		for k in cnt:
			var a := base + 2 * k
			var b := base + 2 * ((k + 1) % cnt)
			_quad(a, b, b + 1, a + 1)


## One crescent blade of an X leg at angle a: upright, square to the way out from CENTRE, at radius
## r, rising to the left (side -1) or right (1) as you face it from outside; up to height h.
func _blade(a: float, r: float, side: float, h: float) -> void:
	var d := dir(a)
	var along := Vector3(-d.y, 0.0, d.x)   # (across the way out, flat)
	var outw := Vector3(d.x, 0.0, d.y)
	var base := Vector3(CENTRE.x, RAIL_H - SINK, CENTRE.y) + outw * r
	var tall := h - base.y
	# Its outline (m, along and up from base): the middle line, each side out by half the width
	# (square to it), up one side and down the other. The line runs on past each end (straight,
	# END_RUN), and the outline is cut off level at the floor and the top: flat feet and flat
	# heads the top sits on (cut square to the line instead, the heads stuck up in a point).
	var n := 24
	var mids := PackedVector2Array()
	for k in n + 1:
		var s := float(k) / n
		var c: Array = BLADE_MID
		var p: Vector2 = (1 - s) * (1 - s) * (1 - s) * c[0] + 3 * (1 - s) * (1 - s) * s * c[1] \
			+ 3 * (1 - s) * s * s * c[2] + s * s * s * c[3]
		mids.append(Vector2(p.x * LEG_W * side, p.y * tall))
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for k in range(-1, n + 2):
		var kk := clampi(k, 0, n)
		var s := float(kk) / n
		var t := (mids[mini(kk + 1, n)] - mids[maxi(kk - 1, 0)]).normalized()
		var at := mids[kk] + t * END_RUN * float(k - kk)
		var w := lerpf(BLADE_W, BLADE_W_END, pow(absf(2.0 * s - 1.0), 4.0)) / 2.0
		left.append(at + Vector2(-t.y, t.x) * w)
		right.append(at - Vector2(-t.y, t.x) * w)
	right.reverse()
	left.append_array(right)
	var level := PackedVector2Array([Vector2(-2, 0), Vector2(2, 0), Vector2(2, tall), Vector2(-2, tall)])
	var cut := Geometry2D.intersect_polygons(left, level)
	if cut.is_empty():
		return
	var out: PackedVector2Array = cut[0]
	var to3 := func(p: Vector2, off: float) -> Vector3:
		return base + along * p.x + Vector3.UP * p.y + outw * off
	# Its two faces.
	var tris := Geometry2D.triangulate_polygon(out)
	for f: float in [-1.0, 1.0]:
		var first := _v.size()
		for p in out:
			_v.append(to3.call(p, f * BLADE_T / 2.0))
			_n.append(outw * f)
			_c.append(Color(0, 1, 0))
		for t in range(0, tris.size(), 3):
			_tri(first + tris[t], first + tris[t + 1], first + tris[t + 2])
	# Its edge all round (green), each side flat.
	var cnt := out.size()
	var cx := 0.0
	for p in out:
		cx += p.x
	var area := 0.0
	for k in cnt:
		area += out[k].x * out[(k + 1) % cnt].y - out[(k + 1) % cnt].x * out[k].y
	for k in cnt:
		var p0: Vector2 = out[k]
		var p1: Vector2 = out[(k + 1) % cnt]
		var e := (p1 - p0)
		if e.length() < 1e-5:
			continue
		var nn := Vector2(e.y, -e.x).normalized() * (1.0 if area > 0.0 else -1.0)
		var n3 := (along * nn.x + Vector3.UP * nn.y).normalized()
		var first := _v.size()
		for q: Vector3 in [to3.call(p0, -BLADE_T / 2.0), to3.call(p1, -BLADE_T / 2.0), to3.call(p1, BLADE_T / 2.0), to3.call(p0, BLADE_T / 2.0)]:
			_v.append(q)
			_n.append(n3)
			_c.append(Color(1, 0, 0))
		_quad(first, first + 1, first + 2, first + 3)


## A two-fluted spiral column standing at at, h high: an oval cross-section with two lobes
## (LOBES), wider at its foot and head (FLARE), turning TURNS times up it; a flat cap each end.
func _spiral(at: Vector3, h: float, a: float) -> void:
	var sides := 32
	var rings := 28
	var per := sides + 1
	var base := _v.size()
	var pt := func(th: float, v: float) -> Vector3:
		var s := 1.0 + FLARE * (2.0 * v - 1.0) * (2.0 * v - 1.0)
		var rr := SPIRAL_R * s * (1.0 + LOBES * cos(2.0 * th))
		var tw := TURNS * TAU * v + a
		return at + Vector3(cos(th + tw) * rr, v * h, sin(th + tw) * rr)
	for k in rings + 1:
		var v := float(k) / rings
		for s in per:
			var th := TAU * s / sides
			var p: Vector3 = pt.call(th, v)
			var du: Vector3 = pt.call(th + 0.01, v) - pt.call(th - 0.01, v)
			var dv: Vector3 = pt.call(th, minf(v + 0.01, 1.0)) - pt.call(th, maxf(v - 0.01, 0.0))
			var nn := du.cross(dv).normalized()
			var flat := Vector3(p.x - at.x, 0.0, p.z - at.z)
			if nn.dot(flat) < 0.0:
				nn = -nn
			_v.append(p)
			_n.append(nn)
			_c.append(Color(0, 1, 0))
	for k in rings:
		for s in sides:
			var p := base + k * per + s
			_quad(p, p + 1, p + per + 1, p + per)
	# Its caps.
	for v: float in [0.0, 1.0]:
		var centre := _v.size()
		_v.append(at + Vector3.UP * v * h)
		_n.append(Vector3.UP if v > 0.5 else Vector3.DOWN)
		_c.append(Color(1, 0, 0))
		for s in per:
			_v.append(pt.call(TAU * s / sides, v))
			_n.append(Vector3.UP if v > 0.5 else Vector3.DOWN)
			_c.append(Color(1, 0, 0))
		for s in sides:
			_tri(centre, centre + 1 + s, centre + 2 + s)


## Two triangles, each turned to face the way its corners' normals do.
func _quad(a: int, b: int, c: int, d: int) -> void:
	_tri(a, b, c)
	_tri(a, c, d)


func _tri(a: int, b: int, c: int) -> void:
	if (_v[b] - _v[a]).cross(_v[c] - _v[a]).length_squared() < 1e-14:
		return
	if (_v[b] - _v[a]).cross(_v[c] - _v[a]).dot(_n[a] + _n[b] + _n[c]) > 0.0:
		_i.append_array([a, c, b])
	else:
		_i.append_array([a, b, c])


## The desk's shape, for the guest's desk contact (guest_poser.gd uses only these; world metres).
class Shape extends RefCounted:
	var top := TOP_Y

	## Whether the flat line from a to b (her feet: x and z only) crosses the desk (sampled every
	## 10 cm over the part of it near the desk).
	func between(a: Vector3, b: Vector3) -> bool:
		var p := Vector2(a.x, a.z)
		var q := Vector2(b.x, b.z)
		var d := q - p
		var l := d.length()
		if l < 0.01:
			return false
		# The part of it within OUTER of CENTRE.
		var u := d / l
		var t := (CENTRE - p).dot(u)
		var h2 := OUTER * OUTER - (p + u * t).distance_squared_to(CENTRE)
		if h2 <= 0.0:
			return false
		var t0 := maxf(t - sqrt(h2), 0.0)
		var t1 := minf(t + sqrt(h2), l)
		var s := t0
		while s <= t1:
			var w := p + u * s
			if inside(Vector3(w.x, 0.0, w.y), 0.0):
				return true
			s += 0.1
		return false

	## Whether p is over the top (with margin m).
	func inside(p: Vector3, m: float) -> bool:
		var q := Vector2(p.x, p.z) - CENTRE
		var r := q.length()
		var a := atan2(-q.x, q.y)
		if r >= INNER - m and r <= OUTER + m and a >= START - m / maxf(r, 0.1) and a <= END:
			return true
		var cap := CENTRE + Vector2(-sin(END), cos(END)) * (INNER + OUTER) / 2.0
		return Vector2(p.x, p.z).distance_to(cap) <= (OUTER - INNER) / 2.0 + m

	## The edge on the side from is on (inside the curve or out), nearest it: [a point on it at
	## the top's height, the way out of the desk across it (flat)].
	func edge_near(from: Vector3) -> Array:
		var q := Vector2(from.x, from.z) - CENTRE
		var a := clampf(atan2(-q.x, q.y), START, END)
		var d := Vector2(-sin(a), cos(a))
		var inner := q.length() < (INNER + OUTER) / 2.0
		var p := CENTRE + d * (INNER if inner else OUTER)
		return [Vector3(p.x, top, p.y), Vector3(-d.x, 0, -d.y) if inner else Vector3(d.x, 0, d.y)]

	## How far (flat, world) to move p so it's gap clear of the desk's edge on the side from is
	## on; zero if it is, or it's over the top, or past the desk's ends, or under it: at the
	## top's height its edge, at the apron's (under the top) the apron, APRON_IN in from it, and
	## below that nothing (legs go under it, as at any desk; its legs and columns are well in).
	func clear(p: Vector3, from: Vector3, gap: float) -> Vector3:
		if p.y > top:
			return Vector3.ZERO
		var inset := 0.0
		if p.y < top - TOP_T:
			if p.y < top - TOP_T - APRON_H:
				return Vector3.ZERO
			inset = APRON_IN
		var q := Vector2(p.x, p.z) - CENTRE
		var a := atan2(-q.x, q.y)
		if a < START or a > END:
			return Vector3.ZERO
		var r := q.length()
		var d := Vector2(-sin(a), cos(a))
		var fq := Vector2(from.x, from.z) - CENTRE
		if fq.length() < (INNER + OUTER) / 2.0:
			if r > INNER + inset - gap and r < OUTER - inset:
				return Vector3(-d.x, 0, -d.y) * (r - (INNER + inset - gap))
		elif r < OUTER - inset + gap and r > INNER + inset:
			return Vector3(d.x, 0, d.y) * (OUTER - inset + gap - r)
		return Vector3.ZERO
