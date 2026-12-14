extends "res://src/games/lawn/lawn_game.gd"
## Ladder ball: a ladder of three rungs (top 3, middle 2, bottom 1) 4.6 m down the lane from a
## throw line. Each side has three bolas (two golf balls on a rope); throw them underhand so they
## spin and wrap round a rung. Once a side's three are thrown and still, the ones hanging on a
## rung score; with both sides' rounds in, only the difference counts. First to exactly 21: a
## round that would take you over doesn't count. The bolas go back to the line after each round.
##
## A bola is simulated here, not by the physics engine (simulate, held_step): its two balls
## (A is the thing's origin, B in data) fall, bounce off the ground and the ladder's tubes, and
## the rope keeps them within its length. A rope sweeping across a rung catches on it: each ball
## then swings on its own share of the rope from the top of the rung, and the rope slips over
## the rung only when one side pulls much harder than the other (SLIP), so a bola that catches
## off-centre or spins too hard falls off. Held, ball A follows the hand and B swings below it.

const BALL_R := 0.021
const ROPE := 0.33
const BAR_R := 0.016
const LZ := 32.2           # the ladder's line, across the lane
const HALF_W := 0.3
const RUNGS := [0.34, 0.67, 1.0]
const TOP := 1.05
const LINE_Z := 27.6
const SUB := 4
const SLIP := 2.5
const STILL := 1.5
const BACK := 2.5

var _segs: Array = []      # [from, to, radius]: the tubes a ball hits
var _balls: MultiMesh
var _ropes: MultiMesh
var _back := [0.0, 0.0]


func build() -> void:
	title = "LADDER BALL"
	target = 21
	exact = true
	how = "Throw your three bolas underhand from behind the line so they spin round a rung: top 3, middle 2, bottom 1. When both sides have thrown, only the difference scores. First to exactly 21: a round that would take you over doesn't count."
	var pvc := Kit.mat(Color(0.93, 0.93, 0.9), 0.5)
	var rung_c := [Kit.mat(Color(0.95, 0.75, 0.15), 0.5), Kit.mat(Color(0.95, 0.5, 0.15), 0.5), Kit.mat(Color(0.85, 0.2, 0.15), 0.5)]
	var y0 := GROUND
	for sx: float in [-HALF_W, HALF_W]:
		Kit.add_cylinder(self, BAR_R, TOP, Vector3(sx, y0 + TOP / 2.0, LZ), pvc, 0, -1.0, 10)
		_segs.append([Vector3(sx, y0, LZ), Vector3(sx, y0 + TOP, LZ), BAR_R])
		Kit.add_cylinder(self, BAR_R, 0.7, Vector3(sx, y0 + BAR_R, LZ), pvc, 0, -1.0, 10, Vector3(PI / 2, 0, 0))
		_segs.append([Vector3(sx, y0 + BAR_R, LZ - 0.35), Vector3(sx, y0 + BAR_R, LZ + 0.35), BAR_R])
		Kit.add_sphere(self, BAR_R * 1.4, Vector3(sx, y0 + TOP, LZ), pvc, 0, 8)
	for k in RUNGS.size():
		var y: float = y0 + RUNGS[k]
		Kit.add_cylinder(self, BAR_R, HALF_W * 2.0, Vector3(0, y, LZ), rung_c[k], 0, -1.0, 10, Vector3(0, 0, PI / 2))
		_segs.append([Vector3(-HALF_W, y, LZ), Vector3(HALF_W, y, LZ), BAR_R])
		var l := Kit.add_label(self, str(k + 1), 0.12, Vector3(HALF_W + 0.09, y, LZ), PI, Color(1, 1, 1))
		l.outline_size = 10
		l.outline_modulate = Color(0, 0, 0, 0.7)
	Kit.add_box(self, Vector3(2.6, 0.004, 0.05), Vector3(0, GROUND + 0.002, LINE_Z), Kit.mat(Color(0.95, 0.95, 0.92), 0.9))
	Kit.merge_static(self, [], func(_p: Vector3) -> String: return "")
	_balls = moving_multimesh(Kit.sphere_mesh(BALL_R, 10), 12, Kit.mm_mat(0.4), true)
	_ropes = moving_multimesh(Kit.box_mesh(Vector3.ONE), 12, Kit.mat(Color(0.12, 0.12, 0.12), 0.9))
	for i in 6:
		var team := 0 if i < 3 else 1
		var x := -1.0 + 0.2 * i if team == 0 else 0.6 + 0.2 * (i - 3)
		var t := add_thing(team, Transform3D(Basis.IDENTITY, Vector3(x, GROUND + BALL_R, LINE_Z - 0.2)), BALL_R, true)
		var c := RED if team == 0 else BLUE
		_balls.set_instance_color(i * 2, c)
		_balls.set_instance_color(i * 2 + 1, c)
		lg.register(t)


func distance(t: Thing, p: Vector3) -> float:
	var b: Vector3 = t.data["b"]
	return minf(t.global_position.distance_to(p), b.distance_to(p)) - 0.035


## Picked up by whichever ball is nearer the hand (that one becomes A).
func hold_for(t: Thing, hand: Node) -> Transform3D:
	var gp: Vector3 = hand.grab_point()
	var b: Vector3 = t.data["b"]
	if gp.distance_to(b) < gp.distance_to(t.global_position):
		t.data["b"] = t.global_position
		t.global_position = b
	var ht: Transform3D = hand.global_transform
	return Transform3D(Basis.IDENTITY, ht.affine_inverse() * gp)


func on_grabbed(t: Thing) -> void:
	t.data["rung"] = -1
	t.data["sleep"] = false
	t.data["pa"] = t.global_position


func on_thrown(t: Thing, _hand: Node, _v: Vector3) -> void:
	t.data["sleep"] = false
	t.data["st"] = 0.0


func on_home(t: Thing) -> void:
	var b := t.home.origin + Vector3(0, 0, -0.3)
	t.data["b"] = b
	t.data["bt"] = b
	t.data["bv"] = Vector3.ZERO
	t.data["rung"] = -1
	t.data["cx"] = 0.0
	t.data["l1"] = ROPE / 2.0
	t.data["sleep"] = false
	t.data["st"] = 0.0
	t.data["pa"] = t.home.origin


func held_step(t: Thing, delta: float) -> void:
	_step(t, delta, true)


func simulate(t: Thing, delta: float) -> void:
	if t.data["sleep"]:
		return
	_step(t, delta, false)
	var bv: Vector3 = t.data["bv"]
	var calm := 0.12 if int(t.data["rung"]) >= 0 else 0.05   # a caught bola may stop with a last little sway
	if t.vel.length() < calm and bv.length() < calm:
		t.data["st"] = float(t.data["st"]) + delta
		if t.data["st"] > 0.6:
			t.data["sleep"] = true
			t.vel = Vector3.ZERO
			t.data["bv"] = Vector3.ZERO
	else:
		t.data["st"] = 0.0


func follow_step(t: Thing, delta: float) -> void:
	var b: Vector3 = t.data["b"]
	var bt: Vector3 = t.data["bt"]
	t.data["b"] = bt if b.distance_to(bt) > 1.0 else b.lerp(bt, 1.0 - exp(-20.0 * delta))


func pack_extra(t: Thing) -> Variant:
	var b: Vector3 = t.data["b"]
	return [snappedf(b.x, 0.001), snappedf(b.y, 0.001), snappedf(b.z, 0.001), int(t.data["rung"]),
		snappedf(float(t.data["cx"]), 0.001), snappedf(float(t.data["l1"]), 0.001)]


func unpack_extra(t: Thing, x: Variant) -> void:
	var a: Array = x
	if a.size() < 6:
		return
	t.data["bt"] = Vector3(float(a[0]), float(a[1]), float(a[2]))
	t.data["rung"] = int(a[3])
	t.data["cx"] = float(a[4])
	t.data["l1"] = float(a[5])


# ---------------------------------------------------------------- the bola

func _rung_top(k: int, cx: float) -> Vector3:
	return Vector3(cx, GROUND + RUNGS[k] + BAR_R, LZ)


func _step(t: Thing, delta: float, held: bool) -> void:
	var h := delta / SUB
	var a := t.global_position
	var av := t.vel
	var b: Vector3 = t.data["b"]
	var bv: Vector3 = t.data["bv"]
	var rung: int = t.data["rung"]
	var cx: float = t.data["cx"]
	var l1: float = t.data["l1"]
	var side: float = t.data.get("side", 1.0)
	var pa: Vector3 = t.data["pa"]   # held: where the hand had A last tick
	var a_now := a
	if held and (b.distance_to(a) > ROPE * 1.2 or pa.distance_to(a) > 0.5):
		# Just picked up from afar (range grab): B hangs from it, still.
		b = a + (b - a).normalized() * ROPE if b.distance_to(a) > ROPE else b
		bv = Vector3.ZERO
		pa = a
	for s in SUB:
		var a0 := a
		var b0 := b
		var damp := 1.0 - (3.0 if rung >= 0 else 0.1) * h
		if held:
			a = pa.lerp(a_now, float(s + 1) / SUB)
		else:
			av = (av + G * h) * damp
			a = a0 + av * h
		bv = (bv + G * h) * damp
		b = b0 + bv * h
		if rung >= 0:
			# Each ball on its share of the rope, hanging from where the rope leaves the rung
			# on its side (A's side front or back, B's the other), so the rope never pulls a
			# ball into the rung and the two hang either side of it.
			var c := Vector3(cx, GROUND + RUNGS[rung], LZ)
			var ca := c + Vector3(0, 0, side * BAR_R)
			var cb := c - Vector3(0, 0, side * BAR_R)
			var sa := 0.0
			var sb := 0.0
			var da := a - ca
			var la := da.length()
			if la > l1:
				sa = la - l1
				a = ca + da / la * l1
			var db := b - cb
			var lb := db.length()
			var l2 := ROPE - l1
			if lb > l2:
				sb = lb - l2
				b = cb + db / lb * l2
			var ab := b - a
			var dab := ab.length()
			if dab < BALL_R * 2.0 and dab > 0.0001:   # the balls don't overlap
				var push := ab / dab * (BALL_R * 2.0 - dab) * 0.5
				a -= push
				b += push
			if sb > sa * SLIP + 0.00002:
				l1 -= (sb - sa * SLIP) * 0.5
			elif sa > sb * SLIP + 0.00002:
				l1 += (sa - sb * SLIP) * 0.5
			cx = clampf(lerpf(cx, (a.x + b.x) * 0.5, 0.05), -HALF_W + 0.03, HALF_W - 0.03)
			if l1 < 0.03 or l1 > ROPE - 0.03 or (a.y > c.y + BAR_R and b.y > c.y + BAR_R):
				rung = -1   # it slipped off
		else:
			var d := b - a
			var l := d.length()
			if l > ROPE:
				var corr := d / l * (l - ROPE)
				if held:
					b -= corr
				else:
					a += corr * 0.5
					b -= corr * 0.5
			if not held and l > ROPE * 0.5:
				var got := _catch(a0, b0, a, b)
				if got.size() > 0:
					rung = got[0]
					cx = got[1]
					side = -1.0 if a.z < LZ else 1.0
					var c := Vector3(cx, GROUND + RUNGS[rung], LZ)
					var la := a.distance_to(c + Vector3(0, 0, side * BAR_R))
					var slack := ROPE - (la + b.distance_to(c - Vector3(0, 0, side * BAR_R)))
					l1 = clampf(la + slack * 0.5, 0.03, ROPE - 0.03)
		if not held:
			av = (a - a0) / h
		bv = (b - b0) / h
		if not held:
			var ra := _collide(a, av, h)
			a = ra[0]
			av = ra[1]
		var rb := _collide(b, bv, h)
		b = rb[0]
		bv = rb[1]
	if held:
		t.data["pa"] = a_now
	else:
		t.global_position = a
		t.vel = av
	t.data["b"] = b
	t.data["bt"] = b
	t.data["bv"] = bv
	t.data["rung"] = rung
	t.data["cx"] = cx
	t.data["l1"] = l1
	t.data["side"] = side


## Did the rope, moving from a0-b0 to a1-b1, sweep across a rung? [rung, x along it] or [].
func _catch(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3) -> Array:
	if absf((a1.z + b1.z) * 0.5 - LZ) > ROPE or absf((a1.x + b1.x) * 0.5) > HALF_W + ROPE:
		return []
	for k in RUNGS.size():
		var y: float = GROUND + RUNGS[k]
		var p := Vector3(-HALF_W + 0.02, y, LZ)
		var q := Vector3(HALF_W - 0.02, y, LZ)
		var hit: Variant = Geometry3D.segment_intersects_triangle(p, q, a0, b0, b1)
		if hit == null:
			hit = Geometry3D.segment_intersects_triangle(p, q, a0, b1, a1)
		if hit == null:
			# Or just touching it now, away from the ends of the rope.
			var cp := Geometry3D.get_closest_points_between_segments(a1, b1, p, q)
			var along := (cp[0] - a1).dot(b1 - a1) / maxf((b1 - a1).length_squared(), 0.0001)
			if cp[0].distance_to(cp[1]) < BAR_R + 0.004 and along > 0.15 and along < 0.85:
				hit = cp[1]
		if hit != null:
			return [k, (hit as Vector3).x]
	return []


## A ball pushed out of the ground and the ladder's tubes, bouncing off them.
func _collide(p: Vector3, v: Vector3, h: float) -> Array:
	if p.y < GROUND + BALL_R:
		p.y = GROUND + BALL_R
		if v.y < 0.0:
			v.y = -v.y * 0.2
		var f := maxf(0.0, 1.0 - 8.0 * h)
		v.x *= f
		v.z *= f
	if absf(p.z - LZ) > 0.45 or absf(p.x) > HALF_W + 0.1 or p.y > GROUND + TOP + 0.1:
		return [p, v]
	for s: Array in _segs:
		var q := Geometry3D.get_closest_point_to_segment(p, s[0], s[1])
		var d := p - q
		var dl := d.length()
		var m: float = BALL_R + float(s[2])
		if dl < m and dl > 0.00001:
			var n := d / dl
			p = q + n * m
			var vn := v.dot(n)
			if vn < 0.0:
				v -= n * vn * 1.3
			v -= (v - n * v.dot(n)) * minf(1.0, 4.0 * h)
	return [p, v]


# ---------------------------------------------------------------- looks and the referee

func tick(_delta: float) -> void:
	for i in things.size():
		var t: Thing = things[i]
		var a := t.global_position
		var b: Vector3 = t.data["b"]
		_balls.set_instance_transform(i * 2, Transform3D(Basis.IDENTITY, a))
		_balls.set_instance_transform(i * 2 + 1, Transform3D(Basis.IDENTITY, b))
		var rung: int = t.data["rung"]
		var mid: Vector3
		if rung >= 0:
			mid = _rung_top(rung, float(t.data["cx"]))
		else:
			var l := a.distance_to(b)
			mid = (a + b) * 0.5 + Vector3.DOWN * sqrt(maxf(0.0, ROPE * ROPE * 0.25 - l * l * 0.25))
			mid.y = maxf(mid.y, GROUND + 0.004)
		_ropes.set_instance_transform(i * 2, segment(a, mid, 0.005))
		_ropes.set_instance_transform(i * 2 + 1, segment(mid, b, 0.005))


func reset() -> void:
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
		if not done:
			continue
		var pts := 0
		for t: Thing in mine:
			var r: int = t.data["rung"]
			if r >= 0:
				pts += r + 1
		round_done(team, pts)
		main.notify(status)
		_back[team] = BACK
		lg.send_state(self)
