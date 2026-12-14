extends "res://src/games/lawn/lawn_game.gd"
## Disc golf: three holes round the lawn, each a tee pad and a chain basket. Red and Blue each
## have a disc. Every throw is a stroke; your disc waits where it landed (floating at waist
## height over its lie, a marker on the grass below) and you throw again from there. Into the
## chains and it's holed. Out of bounds (over the hedges, onto the patio or the hot tub's deck)
## costs a stroke and the disc comes back to where you threw from. When everyone playing has
## holed out, everyone goes on to the next tee. Fewest strokes over the three holes wins.
##
## A disc flies on its own here (simulate): lift and drag from its angle of attack (the usual
## flat-plate disc model: CL = 0.15 + 1.4a, CD = 0.08 + 2.72(a + 3 deg)^2), a gentle turn to the
## right while it's fast and a fade to the left as it slows, then it skids to a stop.

const HOLES := [
	{"tee": Vector3(0.6, 0.0, 23.3), "basket": Vector3(-9.8, 0.0, 35.4), "par": 3},
	{"tee": Vector3(-8.4, 0.0, 36.7), "basket": Vector3(9.6, 0.0, 34.4), "par": 3},
	{"tee": Vector3(10.6, 0.0, 31.3), "basket": Vector3(-1.0, 0.0, 29.4), "par": 3},
]
const BOUNDS := Rect2(-12.4, 21.7, 24.8, 15.9)      # the lawn, inside the hedges
const DECK := Rect2(4.25, 23.35, 7.25, 5.3)         # the hot tub's deck: out of bounds
const DISC_R := 0.105
const MASS := 0.17
const AREA := PI * DISC_R * DISC_R
const RHO := 1.225
const HOVER := 0.9          # a disc waits this high over its lie
const LIE_REACH := 2.2      # throw from within this of your lie
const CHAIN_R := 0.27
const CHAIN_Y := Vector2(0.6, 1.3)   # the catching zone, above the basket's foot
const MAX_STROKES := 8
const NEXT := 3.0

var _discs: Array = []
var _markers: Array[MeshInstance3D] = []
var _hole := 0
var _strokes := [[0, 0, 0], [0, 0, 0]]
var _holed := [false, false]
var _lies := [Vector3.ZERO, Vector3.ZERO]
var _next := 0.0


func build() -> void:
	title = "DISC GOLF"
	how = "Three holes round the lawn. Throw from the tee; every throw is a stroke, and your disc waits over where it landed for the next one. Into the chains to hole out. Out of bounds (over the hedge, the patio, the hot tub deck) costs a stroke. Fewest strokes wins."
	var mat_pad := Kit.mat(Color(0.25, 0.25, 0.27), 0.95)
	var steel := Kit.mat(Color(0.75, 0.76, 0.78), 0.35, 0.8)
	var yellow := Kit.mat(Color(0.95, 0.78, 0.15), 0.5, 0.3)
	var chain := Kit.mat(Color(0.82, 0.82, 0.84), 0.3, 0.9)
	var post := Kit.tmat(Color(0.45, 0.3, 0.18), "grain", 1.5, 0.7)
	for k in HOLES.size():
		var h: Dictionary = HOLES[k]
		var tee: Vector3 = h["tee"]
		var bk: Vector3 = h["basket"]
		var dir := Vector3(bk.x - tee.x, 0, bk.z - tee.z).normalized()
		var yaw := atan2(dir.x, dir.z)
		Kit.add_box(self, Vector3(1.2, 0.02, 2.4), Vector3(tee.x, GROUND + 0.01, tee.z) + dir * 0.6, mat_pad, 0, Vector3(0, yaw, 0))
		# A sign and a disc stand beside the tee.
		var side := dir.cross(Vector3.UP).normalized()
		var sp := Vector3(tee.x, GROUND, tee.z) - side * 0.9
		Kit.add_box(self, Vector3(0.05, 0.85, 0.05), sp + Vector3(0, 0.425, 0), post)
		Kit.add_box(self, Vector3(0.36, 0.03, 0.22), sp + Vector3(0, 0.865, 0), post, 0, Vector3(0, yaw, 0))
		var l := Kit.add_label(self, "HOLE %d   PAR %d   %d m" % [k + 1, h["par"], roundi(Vector2(bk.x - tee.x, bk.z - tee.z).length())],
			0.07, sp + Vector3(0, 1.15, 0), yaw + PI, Color(1, 0.95, 0.8))
		l.outline_size = 10
		l.outline_modulate = Color(0, 0, 0, 0.7)
		# The basket: a pole, a tray, chains hanging from a top band, a number on top.
		var b := Vector3(bk.x, GROUND, bk.z)
		Kit.add_cylinder(self, 0.02, 1.4, b + Vector3(0, 0.7, 0), steel, Kit.LAYER_FURNITURE, -1.0, 8)
		Kit.add_cylinder(self, 0.3, 0.16, b + Vector3(0, 0.62, 0), steel, 0, 0.32, 16)
		Kit.add_cylinder(self, 0.31, 0.05, b + Vector3(0, 1.32, 0), yellow, 0, -1.0, 16)
		var links: Array[Transform3D] = []
		for i in 12:
			var a := TAU * i / 12.0
			var top := b + Vector3(cos(a) * 0.28, 1.3, sin(a) * 0.28)
			var low := b + Vector3(cos(a) * 0.06, 0.78, sin(a) * 0.06)
			links.append(segment(top, low, 0.008))
		Kit.add_multimesh(self, Kit.box_mesh(Vector3.ONE), links, chain)
		var n := Kit.label(str(k + 1), 0.2, Color(0.1, 0.1, 0.1), true)
		n.position = b + Vector3(0, 1.55, 0)
		add_child(n)
	Kit.merge_static(self, [], func(_p: Vector3) -> String: return "")
	for team in 2:
		var c := RED if team == 0 else BLUE
		var t := add_thing(team, _tee_xf(0, team), DISC_R + 0.02, true)
		var mi := MeshInstance3D.new()
		mi.mesh = Kit.cylinder_mesh(DISC_R, 0.02, DISC_R - 0.012, 20)
		mi.material_override = Kit.mat(c, 0.45)
		mi.layers = Kit.vis_layers
		t.add_child(mi)
		Kit.add_box(mi, Vector3(0.12, 0.003, 0.025), Vector3(0.02, 0.011, 0), Kit.mat(Color(0.97, 0.97, 0.95), 0.5))
		var mk := MeshInstance3D.new()
		mk.mesh = Kit.cylinder_mesh(0.06, 0.004, -1.0, 12)
		mk.material_override = Kit.mat(c.lightened(0.2), 0.6)
		mk.layers = Kit.vis_layers
		mk.position = Vector3(0, -50, 0)
		add_child(mk)
		_markers.append(mk)
		_discs.append(t)
		lg.register(t)
		var tee: Vector3 = HOLES[0]["tee"]
		_lies[team] = Vector3(tee.x, GROUND, tee.z)


## Where side `team`'s disc waits at hole k's tee (on the stand beside it).
func _tee_xf(k: int, team: int) -> Transform3D:
	var h: Dictionary = HOLES[k]
	var tee: Vector3 = h["tee"]
	var bk: Vector3 = h["basket"]
	var dir := Vector3(bk.x - tee.x, 0, bk.z - tee.z).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var sp := Vector3(tee.x, GROUND, tee.z) - side * 0.9
	return Transform3D(Basis.IDENTITY, sp + Vector3(0, 0.9, 0) + side * (0.1 if team == 0 else -0.1))


func _hover_xf(lie: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(lie.x, GROUND + HOVER, lie.z))


func _basket(k: int) -> Vector3:
	var bk: Vector3 = HOLES[k]["basket"]
	return Vector3(bk.x, GROUND, bk.z)


# ---------------------------------------------------------------- the disc

func on_home(t: Thing) -> void:
	t.data["mode"] = "wait"
	t.data["back"] = false
	t.data["free"] = false


func on_grabbed(t: Thing) -> void:
	t.data["mode"] = "held"


func on_thrown(t: Thing, _hand: Node, v: Vector3) -> void:
	t.data["mode"] = "fly"
	t.data["back"] = false
	var lie: Vector3 = _lies[t.team]
	var off := Vector2(t.global_position.x - lie.x, t.global_position.z - lie.z).length()
	if _holed[t.team] or over:
		t.data["free"] = true   # done with this hole: just for fun
		return
	t.data["free"] = false
	if v.length() < 1.5:
		t.data["free"] = true   # dropped, not thrown: no stroke, and it goes back
		t.data["back"] = true
		return
	if off > LIE_REACH:
		t.data["free"] = true
		t.data["back"] = true
		main.notify("Throw from your lie (where your disc was)")
		return
	t.data["back"] = false
	lg.event(self, "throw", [t.index])


func simulate(t: Thing, delta: float) -> void:
	match str(t.data["mode"]):
		"fly":
			for s in 2:
				if _fly(t, delta / 2.0):
					break
		"slide":
			_slide(t, delta)


## One step of flight. True once it's landed or caught.
func _fly(t: Thing, h: float) -> bool:
	var v := t.vel
	var bs := t.global_basis.orthonormalized()
	var n := bs.y
	var sp := v.length()
	if sp > 0.1:
		var vh := v / sp
		var alpha := asin(clampf(-vh.dot(n), -1.0, 1.0))
		var q := 0.5 * RHO * sp * sp * AREA
		var lift_dir := n - vh * vh.dot(n)
		if lift_dir.length() > 0.0001:
			lift_dir = lift_dir.normalized()
		var cl := 0.15 + 1.4 * alpha
		var cd := 0.08 + 2.72 * (alpha + 0.052) * (alpha + 0.052)
		v += ((lift_dir * cl - vh * cd) * q / MASS + G) * h
		# Turn right while it's fast, fade left as it slows (a right-hand backhand's flight).
		var k := clampf(sp / 15.0, 0.0, 1.0)
		var bank := (0.25 * k - 0.6 * (1.0 - k)) * h
		bs = Basis(vh, bank) * bs
	else:
		v += G * h
	var p0 := t.global_position
	var p1 := p0 + v * h
	# Into the chains?
	var bk := _basket(_hole)
	var hp := Vector2(p1.x - bk.x, p1.z - bk.z).length()
	if hp < CHAIN_R and p1.y > bk.y + CHAIN_Y.x and p1.y < bk.y + CHAIN_Y.y:
		t.global_transform = Transform3D(Basis.IDENTITY, bk + Vector3(0.08, 0.62, 0.05))
		t.vel = Vector3.ZERO
		t.data["mode"] = "basket"
		if not t.data["free"]:
			lg.event(self, "in", [t.index])
		lg.sync(t)
		return true
	var q2 := PhysicsRayQueryParameters3D.create(p0, p1 + v.normalized() * 0.012, Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE)
	var hit := get_world_3d().direct_space_state.intersect_ray(q2)
	if not hit.is_empty():
		var nrm: Vector3 = hit["normal"]
		var at: Vector3 = hit["position"]
		if nrm.y > 0.55:
			v -= nrm * v.dot(nrm)
			v *= 0.55
			var fwd := (v - nrm * v.dot(nrm))
			fwd = fwd.normalized() if fwd.length() > 0.001 else bs.z
			t.global_transform = Transform3D(Basis.looking_at(fwd, nrm), at + nrm * 0.012)
			t.vel = v
			t.data["mode"] = "slide"
			return true
		v -= nrm * v.dot(nrm) * 1.4
		v *= 0.5
		p1 = at + nrm * 0.02
	t.global_transform = Transform3D(bs, p1)
	t.vel = v
	return false


func _slide(t: Thing, delta: float) -> void:
	var v := t.vel
	var s := v.length()
	if s < 0.05:
		t.vel = Vector3.ZERO
		_landed(t)
		return
	t.vel = v * maxf(s - 5.0 * delta, 0.0) / s
	t.global_position += t.vel * delta


## At rest on the ground: where does it lie?
func _landed(t: Thing) -> void:
	var p := t.global_position
	var lie := Vector3(p.x, GROUND, p.z)
	if t.data["back"]:
		t.data["mode"] = "wait"
		lg.put_home(t, _hover_xf(_lies[t.team]))
		return
	if t.data["free"]:
		t.data["mode"] = "rest"
		lg.sync(t)
		return
	var ob := not BOUNDS.has_point(Vector2(p.x, p.z)) or DECK.has_point(Vector2(p.x, p.z)) or p.y > GROUND + 0.3 or p.y < GROUND - 0.3
	if ob:
		lg.event(self, "ob", [t.index])
		lg.put_home(t, _hover_xf(_lies[t.team]))
		return
	lg.event(self, "lie", [t.index, snappedf(lie.x, 0.01), snappedf(lie.z, 0.01)])
	lg.put_home(t, _hover_xf(lie))


func pack_extra(t: Thing) -> Variant:
	return str(t.data["mode"])


func unpack_extra(t: Thing, x: Variant) -> void:
	t.data["mode"] = str(x)


func tick(delta: float) -> void:
	for team in 2:
		var t: Thing = _discs[team]
		var mi: MeshInstance3D = t.get_child(0) if t.get_child_count() > 0 else null
		if mi != null and str(t.data.get("mode", "")) == "fly":
			mi.rotate_y(25.0 * delta)
		var lie: Vector3 = _lies[team]
		var show: bool = not _holed[team] and lie != Vector3.ZERO and str(t.data.get("mode", "")) != "fly"
		_markers[team].position = Vector3(lie.x, GROUND + 0.003, lie.z) if show else Vector3(0, -50, 0)


# ---------------------------------------------------------------- the rules

func on_event(e: String, d: Variant, from: int) -> void:
	var a: Array = d
	var ti := int(a[0])
	if ti < 0 or ti >= lg.things.size():
		return
	var t: Thing = lg.things[ti]
	var team := t.team
	match e:
		"lie":
			_lies[team] = Vector3(float(a[1]), GROUND, float(a[2]))
	if not main.is_host():
		return
	match e:
		"throw":
			_strokes[team][_hole] += 1
			team_slot[team] = from
			status = "%s: stroke %d" % [TEAMS[team], _strokes[team][_hole]]
		"ob":
			_strokes[team][_hole] += 1
			status = "%s: out of bounds, +1 (now %d)" % [TEAMS[team], _strokes[team][_hole]]
			main.notify(status)
		"in":
			_holed[team] = true
			var s: int = _strokes[team][_hole]
			var par: int = HOLES[_hole]["par"]
			var word: String = "an ACE" if s == 1 else {-2: "an eagle", -1: "a birdie", 0: "par", 1: "a bogey"}.get(s - par, "%+d" % (s - par))
			status = "%s holes out in %d: %s!" % [TEAMS[team], s, word]
			main.notify(status)
	if _strokes[team][_hole] >= MAX_STROKES and not _holed[team]:
		_holed[team] = true
		status = "%s picks up at %d" % [TEAMS[team], MAX_STROKES]
	_check_hole()
	lg.send_state(self)


func _check_hole() -> void:
	var playing := 0
	for team in 2:
		if _strokes[team][_hole] > 0:
			playing += 1
			if not _holed[team]:
				return
	if playing > 0 and _next <= 0.0:
		_next = NEXT


func referee(delta: float) -> void:
	if _next <= 0.0:
		return
	_next -= delta
	if _next > 0.0:
		return
	if _hole >= HOLES.size() - 1:
		over = true
		var tot := [_total(0), _total(1)]
		var played_both: bool = tot[0] > 0 and tot[1] > 0
		if played_both and tot[0] != tot[1]:
			var w := 0 if tot[0] < tot[1] else 1
			status = "%s WINS %d to %d!   Press New game to play again" % [TEAMS[w], tot[w], tot[1 - w]]
		elif played_both:
			status = "A tie at %d!   Press New game to play again" % tot[0]
		else:
			status = "Round done: %d (par 9).   Press New game to play again" % maxi(tot[0], tot[1])
		main.notify(status)
	else:
		_hole += 1
		_holed = [false, false]
		status = "Hole %d" % (_hole + 1)
		_to_tee()
	lg.send_state(self)


func _to_tee() -> void:
	for team in 2:
		var t: Thing = _discs[team]
		t.home = _tee_xf(_hole, team)
		var tee: Vector3 = HOLES[_hole]["tee"]
		_lies[team] = Vector3(tee.x, GROUND, tee.z)
		lg.put_home(t)


func _total(team: int) -> int:
	var s := 0
	for k in HOLES.size():
		s += int(_strokes[team][k])
	return s


func reset() -> void:
	_hole = 0
	_strokes = [[0, 0, 0], [0, 0, 0]]
	_holed = [false, false]
	_next = 0.0
	status = "Hole 1: throw from the tee by the stepping stones"


func return_all() -> void:
	if _strokes[0][_hole] == 0 and _strokes[1][_hole] == 0:
		_to_tee()
		return
	for team in 2:
		var t: Thing = _discs[team]
		if not _holed[team]:
			lg.put_home(t, _hover_xf(_lies[team]))


func board() -> Array:
	var lines := []
	for team in 2:
		var cells := ""
		for k in HOLES.size():
			var s: int = _strokes[team][k]
			cells += "  %s" % (str(s) if s > 0 else "-")
		lines.append("%s   %s   = %d" % [lg.team_name(team, team_slot[team]), cells, _total(team)])
	return ["DISC GOLF   -   hole %d of %d, par %d" % [_hole + 1, HOLES.size(), HOLES[_hole]["par"]], lines[0], lines[1], status]


func write_state(d: Dictionary) -> void:
	d["hole"] = _hole
	d["str"] = _strokes
	d["hd"] = _holed
	d["lies"] = [[_lies[0].x, _lies[0].z], [_lies[1].x, _lies[1].z]]


func read_state(d: Dictionary) -> void:
	var hole := int(d.get("hole", 0))
	var st: Array = d.get("str", [[0, 0, 0], [0, 0, 0]])
	for team in 2:
		for k in HOLES.size():
			_strokes[team][k] = int(st[team][k])
	var hd: Array = d.get("hd", [false, false])
	_holed = [bool(hd[0]), bool(hd[1])]
	var lies: Array = d.get("lies", [])
	if lies.size() == 2:
		for team in 2:
			_lies[team] = Vector3(float(lies[team][0]), GROUND, float(lies[team][1]))
	if hole != _hole:
		_hole = hole
		for team in 2:
			_discs[team].home = _tee_xf(_hole, team)
