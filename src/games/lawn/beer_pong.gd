extends "res://src/games/lawn/lawn_game.gd"
## Beer pong on an 8 ft table across the lane, after the owner's USA vs Vietnam game: the same
## party cups (a hollow wall you can rim out of, a drink the ball is caught in), the same 2.7 g
## ball (bouncy, nearly frictionless, with quadratic air drag) that loses speed off a cup's back
## lip so it drops in more often, and the same rules: ten cups each in a triangle, two balls a
## turn, sink both and you get the balls back, a bounce shot (first touching the table) sinks
## two cups, and when your last cup goes the other side gets a redemption turn; if they clear
## yours too it's overtime, three cups each.
##
## The thrower's headset judges its own ball (sunk, missed) and sends it; the referee keeps the
## turns and the cups. Red's cups are at the near (house) end, Blue's at the far end; you throw
## from behind your own cups at the other side's. The balls wait in the holders at the thrower's end.

const TABLE_C := Vector3(0.0, 0.0, 28.0)
const HALF_L := 1.22
const HALF_W := 0.305
const TOP_Y := GROUND + 0.69
const CUP_TOP_R := 0.0475
const CUP_BOTTOM_R := 0.03
const CUP_H := 0.12
const LIQUID_H := 0.0585
const BALL_R := 0.02
const DRAG := 0.12
const CUP_SPACING := CUP_TOP_R * 2.0 + 0.003
const BACK_KEEP := 0.6
const CUPS := 10
const SETTLE := 0.6       # a ball still this long (not in a cup) has missed
const NEXT := 1.5         # then the balls go to the next thrower after this long

var _cup_bodies := [[], []]
var _cup_pos := [[], []]       # each cup's base (world)
var _alive := [[], []]
var _walls: MultiMesh
var _rims: MultiMesh
var _beer: MultiMesh
var _turn := 0                 # who's throwing
var _res := {}                 # ball index -> "sink" / "miss" this turn
var _sunk := 0                 # balls sunk this turn
var _made := 0                 # cups taken this turn (a bounce shot takes two)
var _phase := "play"           # play, redemption
var _cleared_by := -1          # who cleared the other side's cups (redemption)
var _next := 0.0


func build() -> void:
	title = "BEER PONG"
	how = "Throw from behind your cups at the other side's: two balls a turn. Sink both and you get the balls back; a bounce shot sinks two cups. When your last cup goes, the other side gets a redemption turn."
	var wood := Kit.tmat(Color(0.86, 0.8, 0.7), "grain", 1.5, 0.6)
	var leg := Kit.mat(Color(0.2, 0.2, 0.22), 0.5, 0.6)
	var top := Kit.add_box(self, Vector3(HALF_W * 2.0, 0.03, HALF_L * 2.0), TABLE_C + Vector3(0, TOP_Y - 0.015, 0), wood, Kit.LAYER_FURNITURE)
	top.set_meta(&"pong_table", true)
	for sx: float in [-HALF_W + 0.05, HALF_W - 0.05]:
		for sz: float in [-HALF_L + 0.08, HALF_L - 0.08]:
			Kit.add_box(self, Vector3(0.04, 0.66, 0.04), TABLE_C + Vector3(sx, GROUND + 0.33, sz), leg)
	# A stripe down the middle, and a ring at each end where the balls wait.
	Kit.add_box(self, Vector3(0.01, 0.002, HALF_L * 2.0 - 0.02), TABLE_C + Vector3(0, TOP_Y + 0.001, 0), Kit.mat(Color(0.95, 0.95, 0.95), 0.8))
	for e in 2:
		for i in 2:
			var h := _holder(e, i)
			Kit.add_cylinder(self, 0.028, 0.012, h + Vector3(0, -BALL_R + 0.006, 0), leg, 0, -1.0, 12)
	Kit.merge_static(self, [], func(_p: Vector3) -> String: return "")
	_build_cups()
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.9
	pm.friction = 0.01
	for i in 2:
		var t := add_thing(-1, Transform3D(Basis.IDENTITY, _holder(0, i)), 0.05, false)
		t.mass = 0.0027
		t.continuous_cd = true
		t.contact_monitor = true
		t.max_contacts_reported = 2
		t.physics_material_override = pm
		t.collision_layer = Kit.LAYER_BALL
		t.collision_mask = Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE
		t.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		t.linear_damp = 0.0
		t.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		t.angular_damp = 1.5
		var cs := CollisionShape3D.new()
		var s := SphereShape3D.new()
		s.radius = BALL_R
		cs.shape = s
		t.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.mesh = Kit.sphere_mesh(BALL_R, 14)
		mi.material_override = Kit.mat(Color(1.0, 0.97, 0.9), 0.45)
		mi.layers = Kit.vis_layers
		t.add_child(mi)
		t.body_entered.connect(_touched.bind(t))
		lg.register(t)


## Where ball i waits at end e (0 Red's, near the house; 1 Blue's).
func _holder(e: int, i: int) -> Vector3:
	var s := -1.0 if e == 0 else 1.0
	return TABLE_C + Vector3((i * 2 - 1) * (HALF_W - 0.06), TOP_Y + BALL_R + 0.002, s * (HALF_L - 0.06))


static func cup_radius_at(y: float) -> float:
	return lerpf(CUP_BOTTOM_R, CUP_TOP_R, clampf(y / CUP_H, 0.0, 1.0))


## Ten party cups a side in the classic triangle, point toward the middle: static bodies with a
## hollow wall (shared trimesh, both faces solid), drawn as three MultiMeshes for all twenty.
func _build_cups() -> void:
	var wall := CylinderMesh.new()
	wall.top_radius = CUP_TOP_R
	wall.bottom_radius = CUP_BOTTOM_R
	wall.height = CUP_H
	wall.radial_segments = 20
	wall.rings = 1
	wall.cap_top = false
	wall.cap_bottom = false
	var shape := wall.create_trimesh_shape()
	shape.backface_collision = true
	var rim := TorusMesh.new()
	rim.inner_radius = CUP_TOP_R - 0.002
	rim.outer_radius = CUP_TOP_R + 0.002
	rim.rings = 20
	rim.ring_segments = 5
	var beer := CylinderMesh.new()
	beer.top_radius = cup_radius_at(LIQUID_H) - 0.0015
	beer.bottom_radius = beer.top_radius
	beer.height = 0.002
	beer.radial_segments = 20
	var wall_mat := StandardMaterial3D.new()
	wall_mat.vertex_color_use_as_albedo = true
	wall_mat.roughness = 0.45
	wall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pm := PhysicsMaterial.new()
	pm.friction = 0.5
	pm.bounce = 0.3
	var wx: Array[Transform3D] = []
	var rx: Array[Transform3D] = []
	var bx: Array[Transform3D] = []
	var colors: Array = []
	for team in 2:
		var s := -1.0 if team == 0 else 1.0
		var back := HALF_L - CUP_TOP_R - 0.02
		var row_step := CUP_SPACING * 0.866
		for row in 4:
			var n := 4 - row
			for i in n:
				var p := TABLE_C + Vector3((i - (n - 1) / 2.0) * CUP_SPACING, TOP_Y, s * (back - row * row_step))
				_cup_pos[team].append(p)
				_alive[team].append(true)
				var body := StaticBody3D.new()
				body.collision_layer = Kit.LAYER_FURNITURE
				body.collision_mask = 0
				body.physics_material_override = pm
				body.set_meta(&"cup", true)
				var cs := CollisionShape3D.new()
				cs.shape = shape
				cs.position.y = CUP_H / 2.0
				body.add_child(cs)
				add_child(body)
				body.global_position = p
				_cup_bodies[team].append(body)
				wx.append(Transform3D(Basis.IDENTITY, p + Vector3(0, CUP_H / 2.0, 0)))
				rx.append(Transform3D(Basis.IDENTITY, p + Vector3(0, CUP_H, 0)))
				bx.append(Transform3D(Basis.IDENTITY, p + Vector3(0, LIQUID_H, 0)))
				colors.append(RED if team == 0 else BLUE)
	_walls = Kit.add_multimesh(self, wall, wx, wall_mat, colors).multimesh
	_rims = Kit.add_multimesh(self, rim, rx, Kit.mat(Color(0.97, 0.97, 0.97), 0.4)).multimesh
	_beer = Kit.add_multimesh(self, beer, bx, Kit.mat(Color(0.85, 0.6, 0.15), 0.3)).multimesh


func _show_cup(team: int, i: int, on: bool) -> void:
	_alive[team][i] = on
	var body: StaticBody3D = _cup_bodies[team][i]
	(body.get_child(0) as CollisionShape3D).set_deferred("disabled", not on)
	var p: Vector3 = _cup_pos[team][i] if on else Vector3(0, -50, 0)
	var k := team * CUPS + i
	_walls.set_instance_transform(k, Transform3D(Basis.IDENTITY, p + Vector3(0, CUP_H / 2.0, 0)))
	_rims.set_instance_transform(k, Transform3D(Basis.IDENTITY, p + Vector3(0, CUP_H, 0)))
	_beer.set_instance_transform(k, Transform3D(Basis.IDENTITY, p + Vector3(0, LIQUID_H, 0)))


func _cups_left(team: int) -> int:
	return (_alive[team] as Array).count(true)


# ---------------------------------------------------------------- the ball

func on_home(t: Thing) -> void:
	t.data["res"] = ""
	t.data["first"] = ""


func on_thrown(t: Thing, _hand: Node, _v: Vector3) -> void:
	t.data["res"] = ""
	t.data["first"] = ""


func _touched(body: Node, t: Thing) -> void:
	if t.freeze or t.owner_slot != main.me():
		return
	if not t.thrown or str(t.data.get("res", "")) != "":
		return
	if str(t.data.get("first", "")) == "":
		t.data["first"] = "table" if body.has_meta(&"pong_table") else ("cup" if body.has_meta(&"cup") else "other")
	if body.has_meta(&"cup"):
		_cup_give(t, body as Node3D)


## Off the back lip or the back inside wall of a cup (the far side from where the ball came,
## its top half), the ball keeps only BACK_KEEP of its speed: the cup gives a little.
func _cup_give(t: Thing, cup: Node3D) -> void:
	var pv: Vector3 = t.data.get("pv", Vector3.ZERO)
	var local := t.global_position - cup.global_position
	var d := Vector2(local.x, local.z)
	var vh := Vector2(pv.x, pv.z)
	if local.y < CUP_H * 0.45 or d.length() < 0.004 or vh.length() < 0.3:
		return
	if d.normalized().dot(vh.normalized()) < 0.3:
		return
	t.linear_velocity *= BACK_KEEP


func own_step(t: Thing, _delta: float) -> void:
	if t.hand != null or t.freeze:
		return
	var v := t.linear_velocity
	t.data["pv"] = v
	t.apply_central_force(-v * v.length() * DRAG * t.mass)
	if not t.thrown or str(t.data["res"]) != "":
		return
	var p := t.global_position
	for team in 2:
		for i in CUPS:
			if not _alive[team][i]:
				continue
			var l: Vector3 = p - (_cup_pos[team][i] as Vector3)
			if l.y > LIQUID_H + BALL_R + 0.002 or l.y < 0.0:
				continue
			if Vector2(l.x, l.z).length() < cup_radius_at(LIQUID_H) - BALL_R * 0.3:
				t.data["res"] = "sink"
				lg.event(self, "sink", [t.index, team, i, 1 if t.data["first"] == "table" else 0])
				return
	if p.y < TOP_Y - 0.12 or t.still_for > SETTLE or (t.moving_for > SETTLE and p.y < TOP_Y + 0.05):
		t.data["res"] = "miss"
		lg.event(self, "miss", [t.index])


# ---------------------------------------------------------------- the rules

func on_event(e: String, d: Variant, _from: int) -> void:
	var a: Array = d
	var ti := int(a[0])
	if ti >= 0 and ti < lg.things.size():
		lg.things[ti].data["res"] = e
	match e:
		"sink":
			var team := int(a[1])
			var i := int(a[2])
			if _alive[team][i]:
				_show_cup(team, i, false)
			main.notify("Bounce shot: two cups!" if int(a[3]) == 1 else "Sunk it!")
			if main.is_host():
				_judge_sink(ti, team, int(a[3]) == 1)
		"miss":
			if main.is_host():
				_judge(ti, "miss")
		"extra":
			var team := int(a[1])
			var i := int(a[2])
			if _alive[team][i]:
				_show_cup(team, i, false)
		"cup":
			_show_cup(int(a[1]), int(a[2]), int(a[3]) == 1)


func _judge_sink(ti: int, team: int, bounce: bool) -> void:
	var shooter := _turn
	if team != shooter:   # sinking the other side's cup (not your own)
		scores[shooter] += 1
		_made += 1
		if bounce:
			# A bounce shot takes a second cup too: the furthest one back still standing.
			for i in CUPS:
				if _alive[team][i]:
					lg.event(self, "extra", [-1, team, i])
					scores[shooter] += 1
					_made += 1
					break
	_sunk += 1
	_judge(ti, "sink")


func _judge(ti: int, r: String) -> void:
	_res[ti] = r
	note_throwers_for_turn()
	if _res.size() >= 2:
		_end_turn()
	else:
		status = "%s: one ball to go" % TEAMS[_turn]
	lg.send_state(self)


## The ball thrower is on the side whose turn it is.
func note_throwers_for_turn() -> bool:
	for t: Thing in things:
		if t.thrown and t.thrower >= 0 and team_slot[_turn] != t.thrower:
			team_slot[_turn] = t.thrower
			return true
	return false


func _end_turn() -> void:
	add_turn(_turn, _made)
	_made = 0
	var other := 1 - _turn
	if _cups_left(other) == 0:
		if _phase == "play":
			_phase = "redemption"
			_cleared_by = _turn
			_turn = other
			status = "%s cleared the cups!  %s: redemption turn" % [TEAMS[_cleared_by], TEAMS[_turn]]
		else:
			# Redemption cleared the winner's cups too: overtime, three cups each.
			_phase = "play"
			for team in 2:
				for i in CUPS:
					_set_cup(team, i, i >= CUPS - 3)
			_turn = _cleared_by
			_cleared_by = -1
			status = "OVERTIME!  Three cups each.  %s throws" % TEAMS[_turn]
	elif _sunk >= 2:
		status = "Balls back!  %s throws again" % TEAMS[_turn]
	elif _phase == "redemption":
		over = true
		status = "%s WINS!   Press New game to play again" % TEAMS[_cleared_by]
		main.notify(status)
	else:
		_turn = other
		status = "%s to throw" % TEAMS[_turn]
	_res.clear()
	_sunk = 0
	_next = NEXT


func _set_cup(team: int, i: int, on: bool) -> void:
	if _alive[team][i] != on:
		lg.event(self, "cup", [-1, team, i, 1 if on else 0])


func tick(_delta: float) -> void:
	pass


func referee(delta: float) -> void:
	if _next > 0.0:
		_next -= delta
		if _next <= 0.0:
			for i in things.size():
				lg.put_home(things[i], Transform3D(Basis.IDENTITY, _holder(_turn, i)))


func reset() -> void:
	_turn = 0
	_res.clear()
	_sunk = 0
	_made = 0
	_phase = "play"
	_cleared_by = -1
	_next = 0.0
	for team in 2:
		for i in CUPS:
			_show_cup(team, i, true)
	status = "RED throws first: from behind your cups (the house end)"


func return_all() -> void:
	_res.clear()
	_sunk = 0
	for i in things.size():
		lg.put_home(things[i], Transform3D(Basis.IDENTITY, _holder(_turn, i)))


func board_title() -> String:
	return title + ("   -   REDEMPTION" if _phase == "redemption" else "")


func total_header() -> String:
	return "CUPS LEFT"


func total_text(team: int) -> String:
	return str(_cups_left(team))


func write_state(d: Dictionary) -> void:
	d["turn"] = _turn
	d["ph"] = _phase
	d["cb"] = _cleared_by
	var cups := []
	for team in 2:
		for i in CUPS:
			cups.append(1 if _alive[team][i] else 0)
	d["cups"] = cups


func read_state(d: Dictionary) -> void:
	_turn = int(d.get("turn", 0))
	_phase = str(d.get("ph", "play"))
	_cleared_by = int(d.get("cb", -1))
	var cups: Array = d.get("cups", [])
	if cups.size() == CUPS * 2:
		for team in 2:
			for i in CUPS:
				var on := int(cups[team * CUPS + i]) == 1
				if _alive[team][i] != on:
					_show_cup(team, i, on)
