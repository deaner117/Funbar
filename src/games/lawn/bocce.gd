extends "res://src/games/lawn/lawn_game.gd"
## Open bocce, anywhere on the lawn: no court. Throw the little white pallino first, from wherever
## you like (a ring on the grass marks where it was thrown from: throw your balls from about
## there), then your four balls. When every ball that's been thrown lies still (and each side
## that's playing has thrown all four), the side with the ball nearest the pallino scores one for
## each of its balls nearer than the other side's best. The next frame starts where the pallino
## lay: the balls are gathered there, and you throw from there, so a game wanders round the lawn.
## Out (past the hedges, onto the patio or the hot tub's deck) a ball doesn't count; the pallino
## out spoils the frame. First to 7. Alone, each ball within 50 cm of the pallino scores.
## Balls roll on the grass with a rolling drag of their own (own_step).

const BOUNDS := Rect2(-12.4, 21.7, 24.8, 15.9)   # the lawn, inside the hedges (as disc golf)
const DECK := Rect2(4.25, 23.35, 7.25, 5.3)      # the hot tub's deck: out
const START := Vector3(0.25, 0.0, 23.45)         # where the balls first lie (by the stand)
const BALL_R := 0.0535
const PALLINO_R := 0.025
const ROLL := 1.3          # rolling drag on the grass, m/s²
const STILL := 1.2
const SHOW := 4.0          # a scored frame stays out this long
const GAP := 0.6           # gathered balls lie this far either side of the throwing spot
const NONE := Vector3(0, -50, 0)

var _mm: MultiMesh
var _ring: MeshInstance3D
var _wait := 0.0
var _void := false
var _spot := START         # where this frame is thrown from (where the last pallino lay)
var _from := NONE         # where this frame's pallino was thrown from (the ring), or NONE


func build() -> void:
	title = "BOCCE"
	target = 7
	how = "Anywhere on the lawn. Throw the white pallino first, from wherever you like, then your four balls from about where it was thrown (the ring). When they're all still, the side nearest the pallino scores a point for each ball nearer than the other side's best. The next frame starts where the pallino lay. First to 7."
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.26
	tm.outer_radius = 0.3
	tm.rings = 24
	tm.ring_segments = 4
	_ring.mesh = tm
	_ring.material_override = Kit.mat(Color(0.95, 0.95, 0.92), 0.9)
	_ring.layers = Kit.vis_layers
	_ring.scale = Vector3(1, 0.15, 1)
	_ring.position = Vector3(0, -50, 0)
	add_child(_ring)
	_mm = moving_multimesh(Kit.sphere_mesh(1.0, 16), 9, Kit.mm_mat(0.45), true)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.15
	pm.friction = 0.6
	for i in 9:
		var team := -1 if i == 0 else (0 if i <= 4 else 1)
		var r := PALLINO_R if i == 0 else BALL_R
		var t := add_thing(team, _gathered(i, START), r + 0.03, false)
		t.mass = 0.08 if i == 0 else 0.92
		t.physics_material_override = pm
		t.continuous_cd = true
		t.collision_layer = Kit.LAYER_BALL
		t.collision_mask = Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE | Kit.LAYER_BALL
		t.angular_damp = 0.4
		var cs := CollisionShape3D.new()
		var s := SphereShape3D.new()
		s.radius = r
		cs.shape = s
		t.add_child(cs)
		t.data["r"] = r
		_mm.set_instance_color(i, Color(0.96, 0.95, 0.9) if team < 0 else (RED if team == 0 else BLUE))
		lg.register(t)


## Where ball i lies when the balls are gathered at spot: the pallino on it, Red's four in a row
## to one side, Blue's to the other.
func _gathered(i: int, spot: Vector3) -> Transform3D:
	var r := PALLINO_R if i == 0 else BALL_R
	var x := 0.0
	if i > 0:
		var team := 0 if i <= 4 else 1
		var k := (i - 1) % 4
		x = (-1.0 if team == 0 else 1.0) * (GAP + k * 0.14)
	return Transform3D(Basis.IDENTITY, Vector3(spot.x + x, GROUND + r + 0.002, spot.z))


## A spot on the lawn to gather the balls at, near p: inside the hedges with room for the rows,
## off the hot tub's deck.
func _fit(p: Vector3) -> Vector3:
	var m := GAP + 0.6
	var x := clampf(p.x, BOUNDS.position.x + m, BOUNDS.end.x - m)
	var z := clampf(p.z, BOUNDS.position.y + 0.5, BOUNDS.end.y - 0.5)
	var d := DECK.grow_individual(m, 0.5, m, 0.5)
	if d.has_point(Vector2(x, z)):
		x = d.position.x   # (the deck's west side: toward the middle of the lawn)
	return Vector3(x, GROUND, z)


func _out(t: Thing) -> bool:
	var p := t.global_position
	var q := Vector2(p.x, p.z)
	return not BOUNDS.has_point(q) or DECK.has_point(q) or p.y < GROUND - 0.2 or p.y > GROUND + 0.4


func on_thrown(t: Thing, _hand: Node, _v: Vector3) -> void:
	if t == things[0]:
		var p := t.global_position
		lg.event(self, "from", [snappedf(p.x, 0.01), snappedf(p.z, 0.01)])


func on_event(e: String, d: Variant, _from_slot: int) -> void:
	if e == "from":
		var a: Array = d
		_from = Vector3(float(a[0]), GROUND, float(a[1]))


func own_step(t: Thing, delta: float) -> void:
	if t.hand != null or t.freeze:
		return
	var r: float = t.data["r"]
	if t.global_position.y > GROUND + r + 0.015:
		return
	var v := t.linear_velocity
	var h := Vector2(v.x, v.z).length()
	if h <= 0.0:
		return
	var k := maxf(h - ROLL * delta, 0.0) / h
	t.linear_velocity = Vector3(v.x * k, v.y, v.z * k)
	t.angular_velocity *= k


func tick(_delta: float) -> void:
	for i in things.size():
		var t: Thing = things[i]
		var r: float = t.data["r"]
		_mm.set_instance_transform(i, Transform3D(t.global_basis.orthonormalized().scaled(Vector3.ONE * r), t.global_position))
	# The ring where the pallino was thrown from (or, before it is, where the balls were gathered).
	var at := _from if _from != NONE else _spot
	_ring.position = Vector3(at.x, GROUND + 0.004, at.z)


func reset() -> void:
	_wait = 0.0
	_void = false
	_spot = START
	_from = NONE
	status = "Throw the pallino anywhere on the lawn"


## Everything back by the stand (New game, Return all).
func return_all() -> void:
	_spot = START
	_from = NONE
	_wait = 0.0
	for i in things.size():
		lg.put_home(things[i], _gathered(i, START))
	lg.send_state(self)


## The next frame: the balls gathered where the pallino lay (or, if it went out, where it was
## thrown from).
func _next_frame() -> void:
	var pal: Thing = things[0]
	var at := _from if _void or _out(pal) else pal.global_position
	if at == NONE:
		at = _spot
	_spot = _fit(at)
	_from = NONE
	_void = false
	for i in things.size():
		lg.put_home(things[i], _gathered(i, _spot))
	status = "Next frame from here: throw the pallino"
	lg.send_state(self)


func referee(delta: float) -> void:
	if note_throwers():
		lg.send_state(self)
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			_next_frame()
		return
	var thrown := [0, 0]
	for t: Thing in things:
		if t.hand != null or t.remote_held:
			return
		if t.thrown:
			if t.still_for < STILL:
				return
			if t.team >= 0:
				thrown[t.team] += 1
	if thrown[0] + thrown[1] == 0:
		return
	for team in 2:
		if thrown[team] > 0 and thrown[team] < 4:
			return
	# The frame's over: measure to the pallino.
	var pal: Thing = things[0]
	_wait = SHOW
	if not pal.thrown or _out(pal):
		_void = true
		status = "The pallino's out: that frame doesn't count"
		for team in 2:
			if thrown[team] > 0:
				add_turn(team, "-")
		main.notify(status)
		lg.send_state(self)
		return
	var pp := pal.global_position
	var d := [[], []]
	for t: Thing in things:
		if t.team >= 0 and t.thrown and not _out(t):
			d[t.team].append(Vector2(t.global_position.x - pp.x, t.global_position.z - pp.z).length())
	for team in 2:
		d[team].sort()
	var playing := [thrown[0] > 0, thrown[1] > 0]
	if not (playing[0] and playing[1]):
		var team := 0 if playing[0] else 1
		var n := 0
		for x: float in d[team]:
			if x < 0.5:
				n += 1
		add_turn(team, n)
		var best := "best %d cm" % roundi(d[team][0] * 100.0) if not d[team].is_empty() else "all out"
		award(team, n, "practice: %d within 50 cm, %s" % [n, best])
	elif d[0].is_empty() and d[1].is_empty():
		for team in 2:
			add_turn(team, 0)
		status = "Every ball's out: no score"
	else:
		var w := 0 if d[1].is_empty() or (not d[0].is_empty() and d[0][0] < d[1][0]) else 1
		var best_other: float = d[1 - w][0] if not d[1 - w].is_empty() else INF
		var n := 0
		for x: float in d[w]:
			if x < best_other:
				n += 1
		add_turn(w, n)
		add_turn(1 - w, 0)
		award(w, n, "nearest by %d cm" % maxi(1, roundi((best_other - d[w][0]) * 100.0)) if best_other < INF else "the other side's all out")
	main.notify(status)
	lg.send_state(self)


func write_state(d: Dictionary) -> void:
	d["spot"] = [_spot.x, _spot.z]
	d["from"] = [_from.x, _from.z] if _from != NONE else []


func read_state(d: Dictionary) -> void:
	var s: Array = d.get("spot", [START.x, START.z])
	_spot = Vector3(float(s[0]), GROUND, float(s[1]))
	var f: Array = d.get("from", [])
	_from = Vector3(float(f[0]), GROUND, float(f[1])) if f.size() == 2 else NONE
