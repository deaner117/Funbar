extends "res://src/games/lawn/lawn_game.gd"
## Beer darts: each side's beer can stands on the grass at its end of the lane, 3.5 m apart; you
## stand behind yours and throw darts at the other side's. A dart stuck in the can's side is 1, in
## its lid 3. Each side has three darts on the holder beside its can; once all three are thrown
## and stuck, they go back to the holder. First to 5.
## A dart (origin at its tip, pointing along -z) flies on its own here (simulate): gravity, a
## little drag, nose into the wind; it sticks into whatever its tip reaches first.

const CAN_R := 0.033
const CAN_H := 0.122
const CANS := [Vector3(0.0, GROUND, 26.25), Vector3(0.0, GROUND, 29.75)]
const HOLDER_X := 0.55
const HOLDER_Y := 0.9
const STILL := 0.8
const BACK := 2.0

var _parts: Array[MultiMesh] = []   # steel, brass, flights
var _back := [0.0, 0.0]
var _tp := [0, 0]          # points this turn (its darts so far)


func build() -> void:
	title = "BEER DARTS"
	target = 5
	how = "Stand behind your can and throw your three darts at the other side's can: stuck in the side 1, in the lid 3. Your darts come back to the holder once all three are thrown. First to 5."
	var wood := Kit.tmat(Color(0.45, 0.3, 0.18), "grain", 1.5, 0.7)
	var cork := Kit.mat(Color(0.7, 0.55, 0.38), 0.95)
	var lid := Kit.mat(Color(0.78, 0.8, 0.82), 0.3, 0.8)
	for team in 2:
		var c: Vector3 = CANS[team]
		var body := Kit.add_cylinder(self, CAN_R, CAN_H, c + Vector3(0, CAN_H / 2.0, 0), Kit.mat(RED if team == 0 else BLUE, 0.35, 0.5), Kit.LAYER_FURNITURE, -1.0, 16)
		body.set_meta(&"dart_can", team)
		Kit.add_cylinder(self, CAN_R - 0.004, 0.004, c + Vector3(0, CAN_H + 0.001, 0), lid, 0, -1.0, 16)
		var hp := _holder_top(team)
		Kit.add_box(self, Vector3(0.05, HOLDER_Y - GROUND, 0.05), Vector3(hp.x, (HOLDER_Y + GROUND) / 2.0 - 0.03, hp.z), wood)
		Kit.add_box(self, Vector3(0.3, 0.2, 0.3), Vector3(hp.x, GROUND + 0.01, hp.z), wood)
		Kit.add_cylinder(self, 0.07, 0.06, hp + Vector3(0, -0.03, 0), cork, 0, -1.0, 16)
	Kit.merge_static(self, [], func(_p: Vector3) -> String: return "")
	var steel := Kit.mat(Color(0.75, 0.76, 0.78), 0.3, 0.9)
	var brass := Kit.mat(Color(0.78, 0.62, 0.25), 0.35, 0.8)
	_parts.append(moving_multimesh(Kit.cylinder_mesh(1.0, 1.0, -1.0, 6), 12, steel))
	_parts.append(moving_multimesh(Kit.cylinder_mesh(1.0, 1.0, -1.0, 10), 6, brass))
	_parts.append(moving_multimesh(Kit.box_mesh(Vector3.ONE), 12, Kit.mm_mat(0.6), true))
	for i in 6:
		var team := 0 if i < 3 else 1
		var t := add_thing(team, _home_xf(team, i % 3), 0.05, true)
		for f in 2:
			_parts[2].set_instance_color(i * 2 + f, (RED if team == 0 else BLUE).lightened(0.15))
		lg.register(t)


## The top of side `team`'s dart holder (beside its can, on the thrower's side of it).
func _holder_top(team: int) -> Vector3:
	var c: Vector3 = CANS[team]
	return Vector3(c.x + HOLDER_X, HOLDER_Y, c.z + (-0.35 if team == 0 else 0.35))


## Dart k of a side, tip down in the cork.
func _home_xf(team: int, k: int) -> Transform3D:
	var hp := _holder_top(team) + Vector3((k - 1) * 0.035, -0.012, 0)
	return Transform3D(Basis(Vector3.RIGHT, -PI / 2), hp)


func distance(t: Thing, p: Vector3) -> float:
	# Anywhere along it (the tip is its origin, the flights 14 cm behind).
	var c := Geometry3D.get_closest_point_to_segment(p, t.global_position, t.global_transform * Vector3(0, 0, 0.14))
	return c.distance_to(p) - 0.03


## In the hand pointing where the hand points, held by the barrel.
func hold_for(_t: Thing, hand: Node) -> Transform3D:
	var ht: Transform3D = hand.global_transform
	return Transform3D(Basis.IDENTITY, ht.affine_inverse() * (hand.grab_point() as Vector3) + Vector3(0, 0, -0.06))


func on_home(t: Thing) -> void:
	t.data["stuck"] = true
	t.data["hit"] = 0


func on_grabbed(t: Thing) -> void:
	t.data["stuck"] = false


func on_thrown(t: Thing, _hand: Node, v: Vector3) -> void:
	t.data["stuck"] = false
	t.data["hit"] = 0
	if v.length() > 0.5:
		t.global_basis = Basis.looking_at(v.normalized(), Vector3.UP if absf(v.normalized().y) < 0.99 else Vector3.FORWARD)


func simulate(t: Thing, delta: float) -> void:
	if t.data["stuck"]:
		return
	var v := t.vel
	v += G * delta
	v -= v * v.length() * 0.01 * delta
	var p0 := t.global_position
	var p1 := p0 + v * delta
	var q := PhysicsRayQueryParameters3D.create(p0, p1, Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		t.global_position = (hit["position"] as Vector3) + v.normalized() * 0.012
		t.vel = Vector3.ZERO
		t.data["stuck"] = true
		var col: Object = hit["collider"]
		if col != null and col.has_meta(&"dart_can"):
			var can := int(col.get_meta(&"dart_can"))
			var pts := 3 if (hit["normal"] as Vector3).y > 0.7 else 1
			if can != t.team:
				t.data["hit"] = pts
				lg.event(self, "hit", [t.index, pts])
		lg.sync(t)
		return
	t.global_position = p1
	if v.length() > 0.5:
		var dir := v.normalized()
		t.global_basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
	t.vel = v


func pack_extra(t: Thing) -> Variant:
	return [1 if t.data["stuck"] else 0]


func unpack_extra(t: Thing, x: Variant) -> void:
	var a: Array = x
	if a.size() > 0:
		t.data["stuck"] = int(a[0]) == 1


func on_event(e: String, d: Variant, _from: int) -> void:
	if e != "hit":
		return
	var a: Array = d
	var ti := int(a[0])
	if ti < 0 or ti >= lg.things.size():
		return
	var t: Thing = lg.things[ti]
	var pts := int(a[1])
	main.notify("In the lid! 3 points" if pts == 3 else "Hit the can!")
	if main.is_host() and not over:
		note_throwers()
		_tp[t.team] += pts
		award(t.team, pts, "in the lid!" if pts == 3 else "in its side")
		if over:   # (the referee stops: this turn goes in now)
			add_turn(t.team, _tp[t.team])
			_tp[t.team] = 0
		lg.send_state(self)


func tick(_delta: float) -> void:
	for i in things.size():
		var t: Thing = things[i]
		var x := t.global_transform
		var b := x.basis.orthonormalized()
		# Tip and shaft (steel), barrel (brass), two crossed flights.
		_parts[0].set_instance_transform(i * 2, Transform3D(b * Basis(Vector3.RIGHT, PI / 2) * Basis.from_scale(Vector3(0.0012, 0.03, 0.0012)), x * Vector3(0, 0, 0.015)))
		_parts[0].set_instance_transform(i * 2 + 1, Transform3D(b * Basis(Vector3.RIGHT, PI / 2) * Basis.from_scale(Vector3(0.0018, 0.035, 0.0018)), x * Vector3(0, 0, 0.0975)))
		_parts[1].set_instance_transform(i, Transform3D(b * Basis(Vector3.RIGHT, PI / 2) * Basis.from_scale(Vector3(0.0035, 0.05, 0.0035)), x * Vector3(0, 0, 0.055)))
		var fc := x * Vector3(0, 0, 0.125)
		_parts[2].set_instance_transform(i * 2, Transform3D(b * Basis.from_scale(Vector3(0.03, 0.001, 0.035)), fc))
		_parts[2].set_instance_transform(i * 2 + 1, Transform3D(b * Basis.from_scale(Vector3(0.001, 0.03, 0.035)), fc))


func reset() -> void:
	_back = [0.0, 0.0]
	_tp = [0, 0]


func return_all() -> void:
	for t: Thing in things:
		lg.put_home(t)
	_back = [0.0, 0.0]


func referee(delta: float) -> void:
	if note_throwers():
		lg.send_state(self)
	for team in 2:
		var mine := things.filter(func(t: Thing) -> bool: return t.team == team)
		if _back[team] > 0.0:
			_back[team] -= delta
			if _back[team] <= 0.0:
				for t: Thing in mine:
					lg.put_home(t)
			continue
		var done := true
		for t: Thing in mine:
			if not t.thrown or t.still_for < STILL or t.hand != null or t.remote_held:
				done = false
		if done:
			_back[team] = BACK
			add_turn(team, _tp[team])
			_tp[team] = 0
			lg.send_state(self)
