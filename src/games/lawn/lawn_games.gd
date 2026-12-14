extends Node3D
## The backyard games, on the lawn south of the patio. A stand by the stepping stones picks the
## game set up there: cornhole (props.gd's boards and bags), bocce, ladder ball, beer pong, beer
## darts or disc golf (three holes round the lawn). Red plays Blue; the host's headset is the
## referee and keeps the score, shown on the scoreboard beside the lane and sent to everyone.
##
## Each game is a lawn_game.gd and lives on its own node, put away (hidden, out of the physics
## world) while another game is on. Their throwables are lawn_thing.gd: like the basketballs,
## whoever last grabbed one simulates it and streams it. Messages: lg_sel (the game chosen),
## lg_o (a thing moved), lg_e (a game event: a sunk cup, a stroke...), lg_s (a game's score and
## state, from the referee), lg_c (a button for the referee: new game, return all), lg_full.

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const Thing := preload("res://src/games/lawn/lawn_thing.gd")
const GAME_SCRIPTS := [
	preload("res://src/games/lawn/cornhole.gd"),
	preload("res://src/games/lawn/bocce.gd"),
	preload("res://src/games/lawn/ladder_ball.gd"),
	preload("res://src/games/lawn/beer_pong.gd"),
	preload("res://src/games/lawn/beer_darts.gd"),
	preload("res://src/games/lawn/disc_golf.gd"),
]

const SEND_HZ := 20.0
const THROW_BOOST := 1.05
## The game picker, by the stepping stones where you come down onto the lawn (facing north-east,
## toward the patio steps and the lane), and the scoreboard beside the lane, facing up it.
const STAND := [Vector3(-2.6, -0.05, 22.7), 2.36]
const BOARD := [Vector3(-3.7, -0.05, 30.4), 1.86]
const BOARD_SIZE := Vector2(2.24, 1.19)   # the scoreboard's face (m) and its pixels
const BOARD_PX := Vector2i(1536, 816)
const GROUND := -0.05
const RED := Color(0.85, 0.16, 0.13)
const BLUE := Color(0.2, 0.42, 0.92)

var main: Node
var props: Node
var games: Array = []
var active := 0
var things: Array = []

var _buttons: Array = []
var _how: Label3D
var _board_vp: SubViewport   # the scoreboard's face, drawn again only when it changes
var _board_draw: Node2D
var _dirty := true


func setup(p: Node) -> void:
	props = p
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	_build_stand()
	_build_board()
	for s: GDScript in GAME_SCRIPTS:
		var g: Node3D = s.new()
		g.lg = self
		g.main = main
		g.index = games.size()
		add_child(g)
		g.build()
		games.append(g)
	Kit.vis_layers = before
	for g: Node in games:
		g.set_active(g.index == active)
	_apply_ownership()
	_refresh()


## Adds a thing to the shared list (in the same order on every headset).
func register(t: Thing) -> void:
	t.lg = self
	t.index = things.size()
	t.owner_slot = main.host_slot()
	t.target = t.home
	t.last_pos = t.home.origin
	t.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	t.freeze = true
	if t.custom:
		t.collision_layer = 0
		t.collision_mask = 0
	t.add_to_group("grabbable")
	things.append(t)
	t.game.on_home(t)


# ---------------------------------------------------------------- the stand and the board

func _build_stand() -> void:
	var p := Node3D.new()
	p.position = STAND[0]
	p.rotation.y = STAND[1]
	add_child(p)
	var wood := Kit.tmat(Color(0.45, 0.3, 0.18), "grain", 1.5, 0.7)
	Kit.add_box(p, Vector3(0.5, 0.05, 0.4), Vector3(0, 0.025, 0), wood)
	Kit.add_box(p, Vector3(0.08, 1.0, 0.08), Vector3(0, 0.5, 0), wood)
	var face := Node3D.new()
	face.position = Vector3(0, 1.1, 0.06)
	face.rotation.x = -0.6
	p.add_child(face)
	Kit.add_box(face, Vector3(0.64, 0.74, 0.03), Vector3(0, 0, -0.02), wood)
	Kit.add_label(face, "BACKYARD GAMES", 0.04, Vector3(0, 0.32, 0.0), 0.0, Color(1, 0.93, 0.75))
	var names := ["Cornhole", "Bocce", "Ladder ball", "Beer pong", "Beer darts", "Disc golf"]
	for i in names.size():
		var b := Button3D.new(names[i], Vector2(0.27, 0.065), Color(0.2, 0.32, 0.22), _choose.bind(i))
		b.position = Vector3(-0.145 + 0.29 * (i % 2), 0.24 - 0.08 * (i / 2), 0.0)
		face.add_child(b)
		_buttons.append(b)
	var n := Button3D.new("New game", Vector2(0.27, 0.06), Color(0.55, 0.3, 0.2), _command.bind("new"))
	n.position = Vector3(-0.145, -0.025, 0.0)
	face.add_child(n)
	var r := Button3D.new("Return all", Vector2(0.27, 0.06), Color(0.2, 0.35, 0.55), _command.bind("return"))
	r.position = Vector3(0.145, -0.025, 0.0)
	face.add_child(r)
	_how = Kit.add_label(face, "", 0.02, Vector3(0, -0.075, 0.0), 0.0, Color(0.95, 0.95, 0.9))
	_how.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_how.width = 1720.0
	_how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## The scoreboard: a title, a table of what each side scored on each turn (a row each, a cell a
## turn, filled in left to right, the total at the end) and the line under it. Drawn into a
## SubViewport only when it changes (UPDATE_ONCE) and shown on one unshaded quad: one draw call.
func _build_board() -> void:
	var p := Node3D.new()
	p.position = BOARD[0]
	p.rotation.y = BOARD[1]
	add_child(p)
	var wood := Kit.tmat(Color(0.35, 0.24, 0.15), "grain", 1.5, 0.7)
	for sx: float in [-1.05, 1.05]:
		Kit.add_box(p, Vector3(0.1, 2.6, 0.1), Vector3(sx, 1.3, -0.06), wood, Kit.LAYER_FURNITURE)
	Kit.add_box(p, Vector3(2.3, 1.25, 0.06), Vector3(0, 1.95, -0.03), Kit.mat(Color(0.08, 0.1, 0.09), 0.9), Kit.LAYER_FURNITURE)
	Kit.add_box(p, Vector3(2.4, 0.06, 0.1), Vector3(0, 2.6, -0.04), wood)
	_board_vp = SubViewport.new()
	_board_vp.size = BOARD_PX
	_board_vp.disable_3d = true
	_board_vp.transparent_bg = false
	_board_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_board_draw = Node2D.new()
	_board_draw.draw.connect(_draw_board)
	_board_vp.add_child(_board_draw)
	p.add_child(_board_vp)
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = BOARD_SIZE
	mi.mesh = qm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = _board_vp.get_texture()
	mi.material_override = m
	mi.position = Vector3(0, 1.95, 0.004)
	mi.layers = Kit.vis_layers
	p.add_child(mi)


func _refresh() -> void:
	_dirty = false
	for i in _buttons.size():
		_buttons[i].active = i == active
	var g: Node = games[active] if active < games.size() else null
	if g == null:
		return
	_how.text = g.how
	_board_draw.queue_redraw()
	_board_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


## Draws the scoreboard's face (BOARD_PX pixels) for the game that's on.
func _draw_board() -> void:
	var g: Node = games[active]
	var d := _board_draw
	var font: Font = ThemeDB.fallback_font
	var w := float(BOARD_PX.x)
	d.draw_rect(Rect2(Vector2.ZERO, Vector2(BOARD_PX)), Color(0.08, 0.1, 0.09))
	d.draw_string(font, Vector2(0, 100), g.board_title(), HORIZONTAL_ALIGNMENT_CENTER, w, 72, Color(1, 0.95, 0.8))
	# The table: names, the turn cells (the latest columns() of them), the total.
	var n: int = g.columns()
	var cl: Array = [g.cells(0), g.cells(1)]
	var start := maxi(0, maxi(cl[0].size(), cl[1].size()) - n)
	var x0 := 480.0
	var x1 := 1270.0
	var cw := (x1 - x0) / n
	var tx := 1290.0
	var tw := w - 30.0 - tx
	var top := 214.0
	var rh := 172.0
	var heads: Array = g.headers()
	var dim := Color(0.75, 0.75, 0.7)
	for k in mini(n, heads.size() - start):
		d.draw_string(font, Vector2(x0 + cw * k, top - 14), str(heads[start + k]), HORIZONTAL_ALIGNMENT_CENTER, cw, 30, dim)
	d.draw_string(font, Vector2(tx, top - 14), g.total_header(), HORIZONTAL_ALIGNMENT_CENTER, tw, 30, dim)
	for team in 2:
		var y := top + team * (rh + 14.0)
		var c: Color = RED if team == 0 else BLUE
		var name := _fit_text(font, team_name(team, g.team_slot[team]), 58, x0 - 50.0)
		d.draw_string(font, Vector2(30, y + rh / 2.0 + 20), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 58, c.lightened(0.3))
		var row: Array = cl[team]
		for k in n:
			var i := start + k
			var txt: String = str(row[i]) if i < row.size() else ""
			var cell := Rect2(x0 + cw * k + 3.0, y, cw - 6.0, rh)
			d.draw_rect(cell, c.darkened(0.55) if txt != "" else Color(0.15, 0.17, 0.16))
			if txt != "":
				d.draw_string(font, Vector2(cell.position.x, y + rh / 2.0 + 27), txt, HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, 78, Color(1, 1, 0.97))
		var tot := Rect2(tx, y, tw, rh)
		d.draw_rect(tot, c.darkened(0.3))
		d.draw_string(font, Vector2(tx, y + rh / 2.0 + 36), g.total_text(team), HORIZONTAL_ALIGNMENT_CENTER, tw, 104, Color(1, 1, 1))
	d.draw_multiline_string(font, Vector2(30, top + 2.0 * rh + 14.0 + 80.0), g.status, HORIZONTAL_ALIGNMENT_CENTER, w - 60.0, 54, 3, Color(1.0, 0.86, 0.4))


## text, cut short with "..." to fit in width px at size.
static func _fit_text(font: Font, text: String, size: int, width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= width:
		return text
	var t := text
	while t.length() > 1 and font.get_string_size(t + "...", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		t = t.substr(0, t.length() - 1)
	return t + "..."


## Redraws the board and the stand (a game's score or state changed).
func refresh() -> void:
	_dirty = true


func team_name(team: int, slot: int) -> String:
	var t := "RED" if team == 0 else "BLUE"
	if slot < 0:
		return t
	return "%s  %s" % [t, main.name_of(slot)]


# ---------------------------------------------------------------- choosing and buttons

func _choose(i: int) -> void:
	if i == active:
		return
	main.send({"t": "lg_sel", "g": i})
	_select(i)


func _select(i: int) -> void:
	if i == active or i < 0 or i >= games.size():
		return
	games[active].set_active(false)
	active = i
	games[active].set_active(true)
	_apply_ownership()
	if main.is_host():
		games[active].new_game()
	refresh()


func _command(c: String) -> void:
	if main.is_host():
		_do(c)
	else:
		main.send({"t": "lg_c", "c": c, "g": active})


func _do(c: String) -> void:
	var g: Node = games[active]
	match c:
		"new":
			g.new_game()
		"return":
			g.return_all()


# ---------------------------------------------------------------- grabbing and throwing

func thing_distance(t: Thing, p: Vector3) -> float:
	if not t.game.active or bool(t.data.get("out", false)):
		return INF
	return t.game.distance(t, p)


func grab(t: Thing, hand: Node) -> bool:
	if not t.game.active:
		return false
	var me: int = main.me()
	if t.remote_held and t.owner_slot != me:
		return false
	if t.hand != null and t.hand != hand:
		t.hand.held = null
	t.hold = t.game.hold_for(t, hand)
	t.hand = hand
	t.owner_slot = me
	t.remote_held = false
	t.freeze = true
	t.send_in = 0.0
	t.still_for = 0.0
	t.game.on_grabbed(t)
	_send(t)
	return true


func let_go(t: Thing, hand: Node) -> void:
	if t.hand != hand:
		return
	t.hand = null
	var v: Vector3 = ((hand.velocity as Vector3) * THROW_BOOST).limit_length(16.0)
	t.thrown = true
	t.thrower = main.me()
	t.moving_for = 0.0
	t.still_for = 0.0
	if t.custom:
		t.vel = v
	else:
		t.freeze = false
		t.linear_velocity = v
		t.angular_velocity = Vector3.ZERO
	t.game.on_thrown(t, hand, v)
	_send(t)


## Puts a thing back where it starts (or at `xf`), owned by this headset, for everyone. Not one
## someone is holding.
func put_home(t: Thing, xf: Variant = null) -> void:
	if t.hand != null or (t.remote_held and t.owner_slot != main.me()):
		return
	var at: Transform3D = t.home if xf == null else xf
	t.owner_slot = main.me()
	t.remote_held = false
	t.global_transform = at
	t.target = at
	t.target_v = Vector3.ZERO
	t.vel = Vector3.ZERO
	if not t.custom:
		t.freeze = false
		t.linear_velocity = Vector3.ZERO
		t.angular_velocity = Vector3.ZERO
	t.thrown = false
	t.thrower = -1
	t.moving_for = 0.0
	t.send_in = 0.0
	t.still_for = 0.0
	t.last_pos = at.origin
	t.game.on_home(t)
	_send(t)


## Tells everyone where a thing is now.
func sync(t: Thing) -> void:
	_send(t)


func _send(t: Thing) -> void:
	var v := t.vel if t.custom or t.freeze else t.linear_velocity
	var m := {"t": "lg_o", "i": t.index, "p": Kit.pack_tf(t.global_transform), "v": Kit.pack_v3(v),
		"held": t.hand != null, "th": t.thrower, "tw": t.thrown}
	var x: Variant = t.game.pack_extra(t)
	if x != null:
		m["x"] = x
	main.send(m)


## A game event (a sunk cup, a stroke, a landing...): sent to everyone and applied here.
func event(g: Node, e: String, d: Variant = null) -> void:
	main.send({"t": "lg_e", "g": g.index, "e": e, "d": d})
	g.on_event(e, d, main.me())


## The referee's score and state for a game, to everyone.
func send_state(g: Node) -> void:
	main.send({"t": "lg_s", "g": g.index, "st": g.state()})
	if g.index == active:
		refresh()


# ---------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	var g: Node = games[active]
	var me: int = main.me()
	for t: Thing in g.things:
		if t.hand != null:
			t.global_transform = (t.hand.global_transform as Transform3D) * t.hold
			g.held_step(t, delta)
		elif t.owner_slot != me:
			if not t.remote_held:
				t.target.origin += t.target_v * delta
			if t.global_position.distance_to(t.target.origin) > 1.5:
				t.global_transform = t.target
			elif not t.global_transform.is_equal_approx(t.target):
				t.global_transform = t.global_transform.interpolate_with(t.target, 1.0 - exp(-20.0 * delta))
			g.follow_step(t, delta)
		elif t.custom:
			g.simulate(t, delta)
		var p := t.global_position
		var still := p.distance_to(t.last_pos) < 0.0004 and t.hand == null and not t.remote_held
		t.still_for = t.still_for + delta if still else 0.0
		t.last_pos = p
		if t.owner_slot != me:
			continue
		if t.hand == null and not t.custom and not t.freeze:
			_claim_near(g, t, delta)
		g.own_step(t, delta)
		var moving := t.hand != null or t.speed() > 0.03
		t.moving_for = 0.0 if moving else t.moving_for + delta
		if p.y < -3.0 or p.distance_to(t.home.origin) > 70.0:
			put_home(t)
			continue
		t.send_in -= delta
		if t.send_in <= 0.0 and t.moving_for < 0.4 and main.has_friends():
			t.send_in = 1.0 / SEND_HZ
			_send(t)
	g.tick(delta)
	if main.is_host() and not g.over:
		g.referee(delta)
	if _dirty:
		_refresh()


## A ball of ours rolling at one someone else has: it becomes ours just before they meet, so it
## gets knocked on (theirs is shown kinematically here, as solid as a wall).
func _claim_near(g: Node, t: Thing, delta: float) -> void:
	var v := t.linear_velocity.length()
	if v < 0.15:
		return
	var me: int = main.me()
	for o: Thing in g.things:
		if o == t or o.custom or o.owner_slot == me or o.hand != null or o.remote_held:
			continue
		if t.global_position.distance_to(o.global_position) < t.radius + o.radius + v * delta * 4.0 + 0.02:
			o.owner_slot = me
			o.target = o.global_transform
			o.freeze = false
			o.linear_velocity = Vector3.ZERO
			_send(o)


func _apply_ownership() -> void:
	var me: int = main.me()
	for t: Thing in things:
		if t.hand != null or t.custom:
			t.freeze = true
		else:
			t.freeze = t.owner_slot != me or not t.game.active
		if t.owner_slot != me:
			t.target = t.global_transform


# ---------------------------------------------------------------- network

func handle(msg: Dictionary, from: int) -> void:
	match str(msg.get("t", "")):
		"lg_o":
			var i := int(msg.get("i", -1))
			if i < 0 or i >= things.size():
				return
			var t: Thing = things[i]
			if t.hand != null:
				if from < main.me():   # grabbed at the same moment: the lower slot keeps it
					t.hand.held = null
					t.hand = null
				else:
					return
			t.owner_slot = from
			t.remote_held = bool(msg.get("held", false))
			t.thrower = int(msg.get("th", -1))
			t.thrown = bool(msg.get("tw", false))
			t.target = Kit.unpack_tf(msg.get("p"), t.global_transform)
			t.target_v = Kit.unpack_v3(msg.get("v"))
			t.vel = t.target_v
			t.freeze = true
			if msg.has("x"):
				t.game.unpack_extra(t, msg["x"])
		"lg_e":
			var gi := int(msg.get("g", -1))
			if gi >= 0 and gi < games.size():
				games[gi].on_event(str(msg.get("e", "")), msg.get("d"), from)
		"lg_s":
			var gi := int(msg.get("g", -1))
			if gi >= 0 and gi < games.size():
				games[gi].apply(msg.get("st", {}))
				if gi == active:
					refresh()
		"lg_sel":
			_select(int(msg.get("g", 0)))
		"lg_c":
			if main.is_host() and int(msg.get("g", -1)) == active:
				_do(str(msg.get("c", "")))
		"lg_full":
			var a := int(msg.get("a", 0))
			if a != active and a >= 0 and a < games.size():
				games[active].set_active(false)
				active = a
				games[active].set_active(true)
			var st: Array = msg.get("st", [])
			for k in mini(st.size(), games.size()):
				games[k].apply(st[k])
			var list: Array = msg.get("th", [])
			for k in mini(list.size(), things.size()):
				var e: Array = list[k]
				var t: Thing = things[k]
				if t.hand != null:
					continue
				t.owner_slot = int(e[0])
				t.target = Kit.unpack_tf(e[1], t.global_transform)
				t.global_transform = t.target
				t.target_v = Vector3.ZERO
				t.vel = Vector3.ZERO
				t.remote_held = bool(e[2])
				t.thrown = bool(e[3])
				t.thrower = int(e[4])
				if e.size() > 5 and e[5] != null:
					t.game.unpack_extra(t, e[5])
			_apply_ownership()
			refresh()


func full_state() -> Dictionary:
	var list := []
	for t: Thing in things:
		list.append([t.owner_slot, Kit.pack_tf(t.global_transform), t.hand != null or t.remote_held, t.thrown, t.thrower,
			t.game.pack_extra(t)])
	var st := []
	for g: Node in games:
		st.append(g.state())
	return {"t": "lg_full", "a": active, "st": st, "th": list}


func on_identity_changed(old_id: int, new_id: int) -> void:
	for t: Thing in things:
		if t.hand != null or t.owner_slot == old_id:
			t.owner_slot = new_id
		else:
			t.owner_slot = main.host_slot()
		t.remote_held = false
		if t.thrower == old_id:
			t.thrower = new_id
	for g: Node in games:
		for k in 2:
			if g.team_slot[k] == old_id:
				g.team_slot[k] = new_id
	_apply_ownership()
	refresh()


func on_peer_left(slot: int) -> void:
	var host: int = main.host_slot()
	for t: Thing in things:
		if t.owner_slot == slot:
			t.owner_slot = host
			t.remote_held = false
	_apply_ownership()
	refresh()
