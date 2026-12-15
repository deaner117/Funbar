extends RefCounted
## The diving tower at the pool's south end and round its south-east corner, over the deep end:
## three springboards, 6 ft (LOW), 20 ft (HIGH) and 40 ft (PEAK_Y) up. The 6 ft deck stands on
## the patio between the pool and its railing; the 20 ft deck over its east half reaches east to
## the patio's edge and runs north along the pool's east side as a walkway (WALK) to the 40 ft
## deck (PEAK), whose board points west over the deep end. Each stands on a concrete pedestal
## that rises slim and sweeps out into the deck (_pedestal), so you see past them. A ladder climbs from the patio to the 6 ft deck, one from
## there to the 20 ft deck, and one from the walkway's north end to the 40 ft deck: you climb
## them hand over hand (main.climb_grab), and let go near the top to step on. The boards are
## springy (Springboards): a jump from one goes higher, a landing bounces, and they flex with a
## boing. All else is static, built into the mansion (merged with it); the ladders are grabbables.
##
##   (from above, north up)   x 4.0      6.0     7.6  8.3   9.8
##                     z 15.1                         +-----+  PEAK (40 ft), board west at z 16.05
##                                 low    20 ft       |     |
##                     z 16.85     board  board       +-L3--+  z 17.0
##                                   |      |         |WALK |  (20 ft)
##                     z 19.15  L1 +-|---L2-|---------+     |
##                                 | DECK  |  TOP (20 ft)   |
##                     z 20.3      +-------+----------------+

const Kit := preload("res://src/core/kit.gd")

const LOW := 1.83          # 6 ft
const HIGH := 6.1          # 20 ft
const PEAK_Y := 12.19      # 40 ft
## The 6 ft deck (x, z): on the patio between the pool (z 19) and its railing (z 21).
const DECK := Rect2(4.0, 19.15, 3.6, 1.15)
## The 20 ft deck (over the 6 ft deck's east half, on to the patio's east edge), and the walkway
## from its east end north along the pool to the 40 ft deck.
const TOP := Rect2(6.0, 19.15, 3.8, 1.15)
const WALK := Rect2(8.3, 17.0, 1.5, 2.15)
## The 40 ft deck, beside the pool's east edge (x 8; its blocker reaches 8.15).
const PEAK := Rect2(8.3, 15.1, 1.5, 1.9)
## The springboards: [the middle of the back end (its top), the way it points, its length].
const BOARDS := [
	[Vector3(4.8, LOW + 0.05, 19.7), Vector3(0, 0, -1), 2.85],
	[Vector3(6.8, HIGH + 0.05, 19.7), Vector3(0, 0, -1), 2.85],
	[Vector3(9.3, PEAK_Y + 0.05, 16.05), Vector3(-1, 0, 0), 3.4]]
const BOARD_W := 0.5
const BOARD_T := 0.045
## The 6 ft board's middle x, far end z and top (the test's).
const BOARD_X := 4.8
const BOARD_END := 16.85
const BOARD_TOP := LOW + 0.05   # (its underside 5 mm over the deck)
## The first two ladders' rails are at z LADDER_Z +- LADDER_HALF, on the west side of what they
## climb; the third's at x PEAK_LADDER_X +- LADDER_HALF, on the 40 ft deck's south side.
const LADDER_Z := 19.7
const LADDER_HALF := 0.28
const PEAK_LADDER_X := 9.05
const RAIL_H := 1.0        # the railings' height over their floor
const OVER := 1.0          # how far the ladders' rails reach over the top, to hold on to


## A ladder you climb by hand: its rails and rungs (world segments) are what you grab.
class Ladder extends Node3D:
	var segs: Array = []      # [a, b] world points: rails and rungs
	var bottom := 0.0
	var top := 0.0            # the floor it climbs to
	var landing := Vector3.ZERO   # where you step off onto it, at the top
	var foot := Vector3.ZERO  # the middle of its rails' line, at the bottom
	var across := Vector3.ZERO    # from the middle to one rail (unit; the other is -across)

	func _init() -> void:
		add_to_group("grabbable")

	func grab_distance(p: Vector3) -> float:
		var best := INF
		for s: Array in segs:
			var a: Vector3 = s[0]
			var b: Vector3 = s[1]
			var t := clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 1e-6), 0.0, 1.0)
			best = minf(best, p.distance_to(a.lerp(b, t)))
		return best

	func on_grab(hand: Node) -> bool:
		var m := _main()
		return m != null and m.climb_grab(hand, self)

	func on_release(hand: Node) -> void:
		var m := _main()
		if m:
			m.climb_release(hand)

	func _main() -> Node:
		var n := get_parent()
		while n and not n.has_method("climb_grab"):
			n = n.get_parent()
		return n


## The three springboards, apart from the merged tower so they can flex: each is a mesh on a
## pivot at its back end. bounce() dips it and lets it spring back (a few wobbles, then it stops
## processing) with a boing. at() says which board, if any, feet at a height stand on.
class Springboards extends Node3D:
	const FLEX := 0.07        # radians the board dips for the biggest bounce
	const RING := 1.3         # how long it wobbles (s)
	var _pivots: Array[Node3D] = []
	var _rest: Array[Basis] = []
	var _t: PackedFloat32Array = []   # time since its bounce (RING or more: still)
	var _k: PackedFloat32Array = []
	var _snd: AudioStreamPlayer3D
	var bounces := 0                  # (the test reads it)

	func add(back: Vector3, dir: Vector3, length: float, m: Material) -> void:
		var pivot := Node3D.new()
		pivot.position = back + dir * 0.2   # the board's back 0.2 m into the deck is held down
		pivot.basis = Basis.looking_at(dir, Vector3.UP)
		add_child(pivot)
		var mi := MeshInstance3D.new()
		mi.mesh = Kit.rbox_mesh(Vector3(BOARD_W, BOARD_T, length), 0.015)
		mi.material_override = m
		mi.position = Vector3(0, -BOARD_T / 2.0, -(length / 2.0 - 0.2))
		mi.layers = Kit.vis_layers
		pivot.add_child(mi)
		_pivots.append(pivot)
		_rest.append(pivot.basis)
		_t.append(RING)
		_k.append(0.0)

	## Board i: its far end (world, on top).
	func tip(i: int) -> Vector3:
		var b: Array = BOARDS[i]
		return (b[0] as Vector3) + (b[1] as Vector3) * float(b[2])

	## The board under p (x, z) for feet at `feet` (on its top), or -1.
	static func at(p: Vector2, feet: float) -> int:
		for i in BOARDS.size():
			var b: Array = BOARDS[i]
			var back: Vector3 = b[0]
			var dir: Vector3 = b[1]
			if absf(feet - back.y) > 0.03:
				continue
			var d := Vector2(p.x - back.x, p.y - back.z)
			var along := d.dot(Vector2(dir.x, dir.z))
			var side := absf(d.dot(Vector2(-dir.z, dir.x)))
			if along >= -0.05 and along <= float(b[2]) + 0.05 and side <= BOARD_W / 2.0 + 0.05:
				return i
		return -1

	## Board i bounces: k 0..1 (a little hop to a big jump).
	func bounce(i: int, k: float) -> void:
		if i < 0 or i >= _pivots.size():
			return
		bounces += 1
		_t[i] = 0.0
		_k[i] = clampf(k, 0.15, 1.0)
		if _snd == null:
			_snd = AudioStreamPlayer3D.new()
			_snd.stream = boing_stream()
			_snd.unit_size = 4.0
			_snd.max_distance = 30.0
			add_child(_snd)
		_snd.global_position = tip(i).lerp(BOARDS[i][0], 0.3)
		_snd.pitch_scale = 1.15 - 0.3 * _k[i] + randf_range(-0.04, 0.04)
		_snd.volume_db = -12.0 + 10.0 * _k[i]
		_snd.play()
		set_process(true)

	func _ready() -> void:
		set_process(false)

	func _process(delta: float) -> void:
		var busy := false
		for i in _pivots.size():
			if _t[i] >= RING:
				continue
			_t[i] += delta
			var t := _t[i]
			var a := 0.0
			if t < RING:
				busy = true
				a = -FLEX * _k[i] * exp(-t * 3.5) * cos(t * TAU * 2.6)
			_pivots[i].basis = _rest[i] * Basis(Vector3.RIGHT, a)
		if not busy:
			set_process(false)

	## A springy "boing": a twangy tone that drops then wobbles back up, with a soft thump under
	## it. Made once, the first time a board bounces.
	static func boing_stream() -> AudioStreamWAV:
		var rate := 22050
		var n := int(rate * 0.55)
		var data := PackedByteArray()
		data.resize(n * 2)
		var ph := 0.0
		var ph2 := 0.0
		for i in n:
			var t := float(i) / rate
			var f := 150.0 + 170.0 * exp(-t * 9.0) + 28.0 * sin(t * TAU * 13.0) * exp(-t * 3.0)
			ph += TAU * f / rate
			ph2 += TAU * f * 2.01 / rate
			var env := minf(t * 300.0, 1.0) * exp(-t * 6.5)
			var v := (sin(ph) + 0.35 * sin(ph2)) * env * 0.55
			v += sin(TAU * 70.0 * t) * exp(-t * 30.0) * 0.5   # the thump
			data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS
		w.mix_rate = rate
		w.data = data
		return w


## Builds the tower into root (the mansion, outdoors). Returns [its three ladders, bottom
## first; the Springboards node (keep it out of the merge: its boards move)].
static func build(root: Node3D) -> Array:
	var concrete := Kit.tmat(Color("ebe6dc"), "plaster", 1.2, 0.9)
	var deck_mat := Kit.tmat(Color("5b8fb0"), "pavers", 2.5, 0.85)
	var board_mat := Kit.tmat(Color("2f7dc4"), "plaster", 6.0, 0.6)
	var steel := Kit.mat(Color(0.97, 0.97, 0.98), 0.2, 0.95)
	# The decks: a concrete slab each with a blue non-slip top, on legs.
	_slab(root, DECK, LOW, 0.16, concrete, deck_mat)
	_slab(root, TOP, HIGH, 0.17, concrete, deck_mat)
	_slab(root, WALK, HIGH, 0.17, concrete, deck_mat)
	_slab(root, PEAK, PEAK_Y, 0.17, concrete, deck_mat)
	# Nobody walks under the 6 ft deck (they'd be in it to the neck; its pedestal flares out under it).
	_box_col(root, Vector3(DECK.size.x, LOW - 0.17, DECK.size.y), Vector3(DECK.get_center().x, (LOW - 0.17) / 2.0, DECK.get_center().y), Kit.LAYER_STRUCTURE)
	# The pedestals: one under each deck (two under the 20 ft, its deck and its walkway), a
	# slim concrete column that sweeps out into the deck's underside, mostly toward the pool:
	# [its foot (x, z middle, half sizes), the deck it holds up, its top, where along its height
	# the sweep starts (0..1)].
	for pd: Array in [
			[Rect2(5.0, 19.72, 1.2, 0.56), DECK, LOW - 0.16, 0.0],
			[Rect2(7.72, 19.72, 0.5, 0.56), TOP, HIGH - 0.17, 0.25],
			[Rect2(9.23, 17.45, 0.44, 0.6), Rect2(WALK.position.x, WALK.position.y, WALK.size.x, 1.65), HIGH - 0.17, 0.2],
			[Rect2(9.23, 15.75, 0.44, 0.6), PEAK, PEAK_Y - 0.17, 0.35]]:
		var foot: Rect2 = pd[0]
		var deck: Rect2 = (pd[1] as Rect2).grow(-0.03)
		var mi := MeshInstance3D.new()
		mi.mesh = _pedestal(foot, deck, pd[2] + 0.03, pd[3])
		mi.material_override = concrete
		mi.layers = Kit.vis_layers
		root.add_child(mi)
		# Its column, solid to walk into (above head height it only sweeps out overhead).
		var ch := minf(2.3, pd[2])
		_box_col(root, Vector3(foot.size.x, ch, foot.size.y), Vector3(foot.get_center().x, ch / 2.0, foot.get_center().y), Kit.LAYER_STRUCTURE)
	# Each deck's height on its slab's front, facing the pool (the 40 ft deck's faces west).
	var sign := Color("2f7dc4")
	Kit.add_label(root, "6 FT", 0.12, Vector3(6.75, LOW - 0.085, DECK.position.y - 0.006), PI, sign)
	Kit.add_label(root, "20 FT", 0.12, Vector3(7.8, HIGH - 0.09, TOP.position.y - 0.006), PI, sign)
	Kit.add_label(root, "40 FT", 0.12, Vector3(PEAK.position.x - 0.006, PEAK_Y - 0.09, 15.45), -PI / 2.0, sign)
	# The springboards: each from its deck out over the water, with an invisible top to stand on.
	var boards := Springboards.new()
	boards.name = "Springboards"
	root.add_child(boards)
	for b: Array in BOARDS:
		var back: Vector3 = b[0]
		var dir: Vector3 = b[1]
		var length: float = b[2]
		boards.add(back, dir, length, board_mat)
		var mid := back + dir * (length / 2.0)
		var size := Vector3(BOARD_W, 0.04, length) if absf(dir.z) > 0.5 else Vector3(length, 0.04, BOARD_W)
		Kit.add_stand(root, size, mid)
	# Railings, open at the ladders and where the boards go out: the 6 ft deck's west side, back
	# and east side; the 20 ft deck's west side, back, east end and its front east of the board,
	# the walkway's sides and its north end round the third ladder; the 40 ft deck's back
	# (east), ends and its front either side of the board.
	var rails: Array = []
	var gap := LADDER_HALF + 0.02
	_railing(root, rails, LOW, [
		[Vector3(DECK.position.x, 0, DECK.position.y + 0.1), Vector3(DECK.position.x, 0, LADDER_Z - gap)],
		[Vector3(DECK.position.x, 0, LADDER_Z + gap), Vector3(DECK.position.x, 0, DECK.end.y)],
		[Vector3(DECK.position.x, 0, DECK.end.y), Vector3(DECK.end.x, 0, DECK.end.y)],
		[Vector3(DECK.end.x, 0, DECK.position.y + 0.1), Vector3(DECK.end.x, 0, DECK.end.y)]])
	_railing(root, rails, HIGH, [
		[Vector3(TOP.position.x, 0, TOP.position.y + 0.1), Vector3(TOP.position.x, 0, LADDER_Z - gap)],
		[Vector3(TOP.position.x, 0, LADDER_Z + gap), Vector3(TOP.position.x, 0, TOP.end.y)],
		[Vector3(TOP.position.x, 0, TOP.end.y), Vector3(TOP.end.x, 0, TOP.end.y)],
		[Vector3(TOP.end.x, 0, TOP.end.y), Vector3(TOP.end.x, 0, WALK.position.y)],
		[Vector3(7.35, 0, TOP.position.y), Vector3(WALK.position.x, 0, TOP.position.y)],
		[Vector3(WALK.position.x, 0, TOP.position.y), Vector3(WALK.position.x, 0, WALK.position.y)],
		[Vector3(WALK.position.x, 0, WALK.position.y), Vector3(PEAK_LADDER_X - gap, 0, WALK.position.y)],
		[Vector3(PEAK_LADDER_X + gap, 0, WALK.position.y), Vector3(WALK.end.x, 0, WALK.position.y)]])
	var bz: float = (BOARDS[2][0] as Vector3).z
	_railing(root, rails, PEAK_Y, [
		[Vector3(PEAK.end.x, 0, PEAK.position.y), Vector3(PEAK.end.x, 0, PEAK.end.y)],
		[Vector3(PEAK.position.x, 0, PEAK.position.y), Vector3(PEAK.end.x, 0, PEAK.position.y)],
		[Vector3(PEAK.position.x, 0, PEAK.end.y), Vector3(PEAK_LADDER_X - gap, 0, PEAK.end.y)],
		[Vector3(PEAK_LADDER_X + gap, 0, PEAK.end.y), Vector3(PEAK.end.x, 0, PEAK.end.y)],
		[Vector3(PEAK.position.x, 0, PEAK.position.y), Vector3(PEAK.position.x, 0, bz - 0.4)],
		[Vector3(PEAK.position.x, 0, bz + 0.4), Vector3(PEAK.position.x, 0, PEAK.end.y)]])
	var rm := MeshInstance3D.new()
	rm.mesh = Kit.tube_mesh(rails, 0.022, 8)
	rm.material_override = steel
	rm.layers = Kit.vis_layers
	root.add_child(rm)
	# The ladders.
	var east := Vector3(1, 0, 0)
	var low := _ladder(root, steel, Vector3(DECK.position.x - 0.08, 0.0, LADDER_Z), east, LOW)
	var high := _ladder(root, steel, Vector3(TOP.position.x - 0.08, LOW, LADDER_Z), east, HIGH)
	var peak := _ladder(root, steel, Vector3(PEAK_LADDER_X, HIGH, PEAK.end.y + 0.08), Vector3(0, 0, -1), PEAK_Y)
	return [[low, high, peak], boards]


## A pedestal from the ground (its foot, an x-z rectangle) up to `top`, under `deck` (x-z): a
## rounded column that stays the foot's size up to `sweep` of the way, then curves out (a quarter
## ellipse: upright at first, level at the top) to the deck's size, so it meets the deck's
## underside like the concrete towers at a real dive pool. Open at both ends (in the ground and
## in the slab). Smooth normals; textured world-space (triplanar), so no UVs.
static func _pedestal(foot: Rect2, deck: Rect2, top: float, sweep: float) -> ArrayMesh:
	const SIDES := 32
	const LEVELS := 16
	const ROUND := 0.5   # the cross-section's corners: 2 / its superellipse's power (4)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fc := foot.get_center()
	var dc := deck.get_center()
	var rows := LEVELS + 2
	for r in rows:
		var t := 0.0
		var g := 0.0
		if r > 0:
			# Rings closer together near the top, where it curves fastest.
			var u := sin(PI / 2.0 * float(r - 1) / LEVELS)
			t = sweep + (1.0 - sweep) * u
			g = 1.0 - sqrt(maxf(1.0 - u * u, 0.0))
		var y := lerpf(-0.02, top, t)
		var c := fc.lerp(dc, g)
		var h := (foot.size / 2.0).lerp(deck.size / 2.0, g)
		for i in SIDES:
			var a := TAU * i / SIDES
			var ca := cos(a)
			var sa := sin(a)
			st.add_vertex(Vector3(c.x + h.x * signf(ca) * pow(absf(ca), ROUND), y, c.y + h.y * signf(sa) * pow(absf(sa), ROUND)))
	for r in rows - 1:
		for i in SIDES:
			var a0 := r * SIDES + i
			var a1 := r * SIDES + (i + 1) % SIDES
			var b0 := a0 + SIDES
			var b1 := a1 + SIDES
			# Clockwise seen from outside (Godot's front faces): the other way round shows the
			# inside of the far wall through it.
			st.add_index(a0)
			st.add_index(a1)
			st.add_index(b0)
			st.add_index(a1)
			st.add_index(b1)
			st.add_index(b0)
	st.generate_normals()
	return st.commit()


## A deck's slab: concrete `thick` deep with its blue top, its top at y; a collider (as deep)
## and an invisible top to stand on.
static func _slab(root: Node3D, r: Rect2, y: float, thick: float, concrete: Material, top_mat: Material) -> void:
	var c := r.get_center()
	Kit.add_rbox(root, Vector3(r.size.x, thick - 0.026, r.size.y), Vector3(c.x, y - 0.026 - (thick - 0.026) / 2.0 - 0.002, c.y), concrete, 0.02)
	Kit.add_box(root, Vector3(r.size.x - 0.04, 0.026, r.size.y - 0.04), Vector3(c.x, y - 0.013, c.y), top_mat)
	_box_col(root, Vector3(r.size.x, thick, r.size.y), Vector3(c.x, y - thick / 2.0, c.y), Kit.LAYER_STRUCTURE)
	Kit.add_stand(root, Vector3(r.size.x, 0.04, r.size.y), Vector3(c.x, y, c.y))


## A ladder up from `foot` (the middle of its rails' line, at the floor it starts on) to the
## floor `to`, facing `face` (the way you step off at the top): two rails that reach OVER past
## the top and bend over onto it, rungs every 0.3 m only up to the deck's lip, so at the top the
## way forward between the rails is clear.
static func _ladder(root: Node3D, steel: Material, foot: Vector3, face: Vector3, to: float) -> Ladder:
	var lad := Ladder.new()
	var from := foot.y
	lad.bottom = from
	lad.top = to
	lad.foot = foot
	lad.across = Vector3(-face.z, 0, face.x)
	lad.landing = Vector3(foot.x, to, foot.z) + face * 0.53
	root.add_child(lad)
	for sd: float in [-LADDER_HALF, LADDER_HALF]:
		var base := Vector3(foot.x, 0.0, foot.z) + lad.across * sd
		var a := base + Vector3(0, from, 0)
		var b := base + Vector3(0, to + OVER, 0)
		var c := b + face * 0.38
		var d := base + face * 0.38 + Vector3(0, to, 0)
		var m := MeshInstance3D.new()
		m.mesh = Kit.smooth_tube_mesh(PackedVector3Array([a, b, c, d]), 0.024, 0.16, 10)
		m.material_override = steel
		m.layers = Kit.vis_layers
		root.add_child(m)
		Kit.add_cylinder(root, 0.045, 0.012, a + Vector3(0, 0.009, 0), steel, 0, -1.0, 12)
		Kit.add_cylinder(root, 0.045, 0.012, d + Vector3(0, 0.009, 0), steel, 0, -1.0, 12)
		lad.segs.append([a, b])
		lad.segs.append([b, c])
		lad.segs.append([c, d])
	var rung_rot := Vector3(PI / 2, 0, 0) if absf(lad.across.z) > 0.5 else Vector3(0, 0, PI / 2)
	var y := from + 0.3
	while y <= to + 0.001:
		var mid := Vector3(foot.x, y, foot.z)
		Kit.add_cylinder(root, 0.018, LADDER_HALF * 2.0, mid, steel, 0, -1.0, 8, rung_rot)
		lad.segs.append([mid - lad.across * LADDER_HALF, mid + lad.across * LADDER_HALF])
		y += 0.3
	return lad


## A railing at floor height y along each [from, to] (y ignored): posts, a handrail and a middle
## rail (into `paths`, one tube mesh for all), and a collider as high as the handrail.
static func _railing(root: Node3D, paths: Array, y: float, segs: Array) -> void:
	for s: Array in segs:
		var a: Vector3 = s[0] + Vector3(0, y, 0)
		var b: Vector3 = s[1] + Vector3(0, y, 0)
		var length := a.distance_to(b)
		var posts := maxi(1, int(ceil(length / 1.2)))
		for i in posts + 1:
			var p := a.lerp(b, float(i) / posts)
			paths.append(PackedVector3Array([p, p + Vector3(0, RAIL_H, 0)]))
		paths.append(PackedVector3Array([a + Vector3(0, RAIL_H, 0), b + Vector3(0, RAIL_H, 0)]))
		paths.append(PackedVector3Array([a + Vector3(0, RAIL_H / 2.0, 0), b + Vector3(0, RAIL_H / 2.0, 0)]))
		var along_x := absf(b.x - a.x) > absf(b.z - a.z)
		var size := Vector3(length, RAIL_H, 0.1) if along_x else Vector3(0.1, RAIL_H, length)
		_box_col(root, size, (a + b) / 2.0 + Vector3(0, RAIL_H / 2.0, 0), Kit.LAYER_STRUCTURE)


static func _box_col(root: Node3D, size: Vector3, pos: Vector3, layer: int) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	b.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	b.add_child(cs)
	root.add_child(b)
