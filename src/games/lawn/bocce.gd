extends "res://src/games/lawn/lawn_game.gd"
## Bocce on a low-sided court down the lawn's lane. Throw the little white pallino first, then
## your four balls from behind the line; when every ball that's been thrown lies still (and each
## side that's playing has thrown all four), the side with the ball nearest the pallino scores
## one for each of its balls nearer than the other side's best. Then everything goes back to the
## start. First to 7. Alone, each ball within 50 cm of the pallino scores.
## Balls roll on the grass with a rolling drag of their own (own_step); the court's boards stop them.

const COURT := Rect2(-0.95, 23.0, 2.4, 11.0)   # x, z inside the boards
const LINE_Z := 24.2                           # throw from behind this
const BALL_R := 0.0535
const PALLINO_R := 0.025
const ROLL := 1.3          # rolling drag on the grass, m/s²
const STILL := 1.2
const SHOW := 4.0          # a scored frame stays out this long

var _mm: MultiMesh
var _wait := 0.0


func build() -> void:
	title = "BOCCE"
	target = 7
	how = "Throw the white pallino first, then your four balls, from behind the white line. When they're all still, the side nearest the pallino scores a point for each ball nearer than the other side's best. First to 7."
	var wood := Kit.tmat(Color(0.55, 0.4, 0.25), "grain", 1.5, 0.7)
	var x0 := COURT.position.x
	var x1 := COURT.end.x
	var z0 := COURT.position.y
	var z1 := COURT.end.y
	var mx := (x0 + x1) / 2.0
	var mz := (z0 + z1) / 2.0
	for side: Array in [[Vector3(COURT.size.x + 0.2, 0.14, 0.1), Vector3(mx, GROUND + 0.07, z0 - 0.05)],
			[Vector3(COURT.size.x + 0.2, 0.14, 0.1), Vector3(mx, GROUND + 0.07, z1 + 0.05)],
			[Vector3(0.1, 0.14, COURT.size.y), Vector3(x0 - 0.05, GROUND + 0.07, mz)],
			[Vector3(0.1, 0.14, COURT.size.y), Vector3(x1 + 0.05, GROUND + 0.07, mz)]]:
		Kit.add_box(self, side[0], side[1], wood, Kit.LAYER_FURNITURE)
	Kit.add_box(self, Vector3(COURT.size.x, 0.004, 0.05), Vector3(mx, GROUND + 0.002, LINE_Z), Kit.mat(Color(0.95, 0.95, 0.92), 0.9))
	Kit.merge_static(self, [], func(_p: Vector3) -> String: return "")
	_mm = moving_multimesh(Kit.sphere_mesh(1.0, 16), 9, Kit.mm_mat(0.45), true)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.15
	pm.friction = 0.6
	for i in 9:
		var team := -1 if i == 0 else (0 if i <= 4 else 1)
		var r := PALLINO_R if i == 0 else BALL_R
		var x := mx if i == 0 else (x0 + 0.25 + (i - 1) * 0.15 if team == 0 else x1 - 0.25 - (i - 5) * 0.15)
		var t := add_thing(team, Transform3D(Basis.IDENTITY, Vector3(x, GROUND + r + 0.002, z0 + 0.45)), r + 0.03, false)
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


func reset() -> void:
	_wait = 0.0


func referee(delta: float) -> void:
	if note_throwers():
		lg.send_state(self)
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			return_all()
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
	var pal: Vector3 = things[0].global_position
	var d := [[], []]
	for t: Thing in things:
		if t.team >= 0 and t.thrown:
			d[t.team].append(Vector2(t.global_position.x - pal.x, t.global_position.z - pal.z).length())
	for team in 2:
		d[team].sort()
	if d[0].is_empty() or d[1].is_empty():
		var team := 0 if not d[0].is_empty() else 1
		var n := 0
		for x: float in d[team]:
			if x < 0.5:
				n += 1
		award(team, n, "practice: %d within 50 cm, best %d cm" % [n, roundi(d[team][0] * 100.0)])
	else:
		var w := 0 if d[0][0] < d[1][0] else 1
		var best_other: float = d[1 - w][0]
		var n := 0
		for x: float in d[w]:
			if x < best_other:
				n += 1
		award(w, n, "nearest by %d cm" % maxi(1, roundi((best_other - d[w][0]) * 100.0)))
	main.notify(status)
	_wait = SHOW
	lg.send_state(self)
