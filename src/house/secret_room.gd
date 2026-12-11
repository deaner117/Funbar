extends Node3D
## The secret room's door (prefix "sr"): the lounge's middle bookshelf, hinged at its front west
## corner. It is locked until someone finds the two-tone book (it starts in a free spot on one of
## the three bookshelves, Mansion.BOOK_SLOTS, picked at random), opens it (trigger, while holding
## it) and types the code on the keypad hidden in a hollow in its pages (laser and trigger, with
## the other hand); or until someone inside presses EXIT by the doorway. Then the shelf springs
## open a few degrees with a hiss and smoke, and can be pulled open the rest of the way by
## grabbing it anywhere. Let go while moving, it swings on, slowing, and bounces back a little
## off its stop. Pushed (or swung) shut, it latches and locks again. Anything standing on its
## shelves goes round with it.
##
## The room itself is mansion.gd's (_secret_room); the opening behind the shelf is covered by its
## back panel, which runs 3 mm off the wall and 5 cm past the opening on each side, so nothing
## shows until it opens. room_cull.gd hides the room while the door is shut (is_open()).
## A guest stands in the room (secret_guest.gd, `guest`), drawn and animated only while the room
## can be seen.
##
## Networking: the code is typed on one headset, which sends `sr_unlock`; whoever holds the door
## streams `sr_a` (angle, held) at 20 Hz, and so does whoever let it go while it swings on;
## `sr_lock` when it latches; `sr_full` for joiners. The
## book is a prop (props.gd, kind "book"): its opening and closing are prop events.
##
## The cellar's secret bottle (secret_cellar.gd: the one with a navy and crimson label, in the
## rack by the door): grab it and twist your wrist, and it turns in place with your hand; every
## quarter turn (BOTTLE_CLICK) it clicks and the guest puts on her next outfit (back the other
## way, the one before; guest_outfit.gd). `sr_out` (the outfit, the way it turned) tells
## everyone, and their bottle turns the quarter turn too; `sr_full` carries the outfit.

const Kit := preload("res://src/core/kit.gd")
const ArcadeKit := preload("res://src/games/arcade/arcade_kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const Props := preload("res://src/hangout/props.gd")
const Mansion := preload("res://src/house/mansion.gd")
const SecretGuest := preload("res://src/characters/secret_guest.gd")
const SecretDesk := preload("res://src/house/secret_desk.gd")

const CODE := "69420"
## The guest's spot: inside the glass reception desk's curve (secret_desk.gd), 30 cm back from its
## inner edge a third of the way round from the rack, facing out across it (south-west) toward
## the room and the bookshelf's doorway (so she's the first thing you see as it opens): at
## SecretDesk.CENTRE + dir(30 degrees) * 1.15 m.
const GUEST_POS := Vector3(-15.575, 0, -12.104)
const GUEST_YAW := -0.5236   # (facing dir(30 degrees))
## The book: thickness (x), height (y), depth (z, spine at +z); cover board thickness.
const W := 0.05
const H := 0.30
const D := 0.23
const CT := 0.004
const PAGE_X := W / 2.0 - CT - 0.003    # the top page (under the front cover)
const HOLLOW_X := PAGE_X - 0.025        # the bottom of the hollow cut in the pages
## Its two colours: navy, with a crimson band round the top of the binding.
const NAVY := Color("1f3b5a")
const CRIMSON := Color("8c2f39")
const BAND := 0.1
const COVER_OPEN := -PI * 0.97
## The bookshelf, in its own frame (origin on the floor in the middle of its front... of its
## sides' middle; the lounge's shelves are built the same way): 2 m wide, 3 m tall.
const SHELF_HALF := 1.005               # to the outside of a side
const FRONT_Z := 0.21                   # the front of the sides
const BACK_Z := -0.247                  # the back of its back panel (3 mm off the wall)
const CRACK := 0.06                     # how far it springs open when unlocked (radians, ~3.4 deg)
const MAX_OPEN := 1.8                   # about 103 degrees
const SEND_HZ := 20.0
## Swinging free: slowing by FRICTION (rad/s^2) and DAMP (per second), and off the stop at
## MAX_OPEN coming back at BOUNCE of its speed. EXIT gives it EXIT_PUSH (rad/s).
const FRICTION := 0.4
const DAMP := 1.2
const BOUNCE := 0.35
const EXIT_PUSH := 3.0   # to about 85 degrees: wide enough to walk round it
## The book's spot for screenshots and the tests: the door's third shelf (Mansion.BOOK_SLOTS).
const DOOR_SLOT := 2

class Door extends Node3D:
	var game: Node

	func grab_distance(p: Vector3) -> float:
		return game.door_distance(p)

	func on_grab(h: Node) -> bool:
		return game.door_grab(h)

	func on_release(h: Node) -> void:
		game.door_release(h)


class BottleGrab extends Node3D:
	var game: Node

	func grab_distance(p: Vector3) -> float:
		return game.bottle_distance(p)

	func on_grab(h: Node) -> bool:
		return game.bottle_grab(h)

	func on_release(h: Node) -> void:
		game.bottle_release(h)


## A quarter turn of the secret bottle: the next outfit.
const BOTTLE_CLICK := PI / 2.0
## Let go of it once the hand is this far (m) from where it took hold.
const BOTTLE_LET_GO := 0.3

var main: Node
var props: Node
## The hinge (turns about y), and the shelf on it in the lounge shelves' frame.
var door: Door
var shelf: Node3D
var book: Node   # the Prop, once main has added it (set_book)
var guest: SecretGuest
var unlocked := false
## How far open, in radians (0 shut).
var angle := 0.0

var _yaw := 0.0
var _target := 0.0
var _crack_t := -1.0
var _holder: Node = null
var _remote_held := false
var _grab_phi := 0.0
var _grab_angle := 0.0
var _grab_local := Vector3.ZERO
var _send_in := 0.0
var _sync_in := 0.0
## Which of Mansion.BOOK_SLOTS the book started in (its home, for Tidy up).
var home_slot := 0
var _vel := 0.0          # rad/s: while we hold it (for the throw), or while it swings free
var _swinging := false   # we let it go moving (or pressed EXIT): we move it and stream it
var _push_after_crack := 0.0
var _exit_b: Node
var _hiss: AudioStreamPlayer3D
var _clunk: AudioStreamPlayer3D
# The book's insides.
var _cover: Node3D
var _cover_a := 0.0
var _keypad: Node3D
var _display: Label3D
var _beep: AudioStreamPlayer3D
var _sounds := {}   # "blip", "ding", "buzz"
var _open := false
var _entry := ""
var _message_until := 0.0
var _demo := false   # the book is posed for a screenshot: don't close it
var bottle: MeshInstance3D   # the cellar's secret bottle (the mansion's; we turn it)
var _bottle_xf := Transform3D()   # as it lies (its axis its +y)
var _bottle_a := 0.0       # how far it's turned about its axis (rad)
var _bottle_to := 0.0      # where it's turning to (someone else turned it)
var _bottle_click := 0.0   # its turn at the last click
var _bottle_hand: Node = null
var _bottle_twist := 0.0   # the hand's twist about the bottle last frame
var _bottle_at := Vector3.ZERO   # where the hand took hold
var _tick: AudioStreamPlayer3D


## anchor: [position of the shelf's frame, yaw] (mansion "secret_shelf"); props: the props module.
func setup(anchor: Array, props_module: Node) -> void:
	props = props_module
	_yaw = anchor[1]
	var rest := Basis(Vector3.UP, _yaw)
	door = Door.new()
	door.game = self
	door.position = (anchor[0] as Vector3) + rest * Vector3(-SHELF_HALF, 0, FRONT_Z)
	door.rotation.y = _yaw
	door.add_to_group("grabbable")   # (so room_cull never hides it either)
	add_child(door)
	shelf = Node3D.new()
	shelf.position = Vector3(SHELF_HALF, 0, -FRONT_Z)
	door.add_child(shelf)
	_build_shelf()
	home_slot = randi() % Mansion.BOOK_SLOTS.size()
	props.builders["book"] = _build_book
	props.trigger_handlers["book"] = _on_book_trigger
	props.event_handlers["book"] = _on_book_event
	_hiss = ArcadeKit.player3d(shelf, Vector3(0.9, 1.5, -0.2), _hiss_stream(), -2.0)
	_clunk = ArcadeKit.player3d(shelf, Vector3(0.9, 1.0, -0.2), ArcadeKit.sfx("hit"), -10.0)
	_build_exit()
	# Built before room_cull sorts the visuals, so it puts her in this room.
	guest = SecretGuest.new()
	guest.main = main
	add_child(guest)
	guest.setup(GUEST_POS, GUEST_YAW)
	if guest.poser != null:
		# The glass desk in front of her, for her hands, elbows, breasts and hips to touch.
		guest.poser.desk = SecretDesk.shape()
	# Its glass draws in front of her see-through clothes and hair while it's between you and her.
	if main != null and main.get("mansion") != null and main.mansion.secret_desk != null:
		guest.glass = main.mansion.secret_desk
		guest.glass_shape = SecretDesk.shape()
	if guest.outfit != null:
		guest.outfit.on_worn = func(i: int) -> void: main.send({"t": "sr_out", "o": i, "d": 0})
	if main != null and main.get("mansion") != null and main.mansion.secret_bottle != null:
		_setup_bottle(main.mansion.secret_bottle)
	_isolate_lights.call_deferred()


## The book's home (for props.add_prop): its slot, which turns with the door if it's on it.
func book_home() -> Transform3D:
	return slot_xf(home_slot)


## Where the book stands in one of Mansion.BOOK_SLOTS, now.
func slot_xf(i: int) -> Transform3D:
	var s: Array = Mansion.BOOK_SLOTS[i]
	var frame: Transform3D = shelf.global_transform if s[0] == 1 else 		Transform3D(Basis(Vector3.UP, _yaw), Vector3(Mansion.SHELF_X[s[0]], 0, Mansion.SHELF_Z))
	return frame * Mansion.slot_local(s, H)


## Moves the book's home (and, unless someone holds it, the book) to slot i.
func set_home_slot(i: int) -> void:
	home_slot = i
	if book != null:
		book.home = slot_xf(i)
		props.send_home(book)


func book_size() -> Vector3:
	return Vector3(W, H, D)


func set_book(b: Node) -> void:
	book = b


## Whether you can see through the doorway (room_cull.gd).
func is_open() -> bool:
	return angle > 0.0005


# ---------------------------------------------------------------- the bookshelf

## The same bookshelf as the lounge's others (mansion._lounge), but deeper at the back so it
## seals the opening, with colliders that turn with it and its books leaving a gap for the book.
func _build_shelf() -> void:
	# Built with the lounge's own (world-mapped) wood, merged into one mesh, then given the same
	# wood mapped to the shelf, so the grain turns with it.
	var wood := Kit.tmat(Color("3b2618"), "grain", 2.0, 0.5)
	Kit.add_box(shelf, Vector3(2.0, 3.0, -BACK_Z - 0.18), Vector3(0, 1.5, (BACK_Z - 0.18) / 2.0), wood)
	for sx: float in [-0.98, 0.98]:
		Kit.add_rbox(shelf, Vector3(0.05, 3.0, 0.42), Vector3(sx, 1.5, 0), wood, 0.01)
	for row in 5:
		Kit.add_rbox(shelf, Vector3(1.92, 0.035, 0.4), Vector3(0, 0.1 + row * 0.68, 0), wood, 0.008)
	Kit.merge_static(shelf, [], func(_p: Vector3) -> String: return "")
	var moving := Kit.tmat(Color("3b2618"), "grain", 2.0, 0.5, 0.0, false)
	for c in shelf.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).material_override == wood:
			(c as MeshInstance3D).material_override = moving
	# Colliders: props land on the shelves and bounce off the rest; the player can't walk through.
	var body := StaticBody3D.new()
	body.collision_layer = Kit.LAYER_FURNITURE
	body.collision_mask = 0
	shelf.add_child(body)
	_shape(body, Vector3(2.0, 3.0, -BACK_Z - 0.18), Vector3(0, 1.5, (BACK_Z - 0.18) / 2.0))
	for sx: float in [-0.98, 0.98]:
		_shape(body, Vector3(0.05, 3.0, 0.42), Vector3(sx, 1.5, 0))
	for row in 5:
		_shape(body, Vector3(1.92, 0.035, 0.4), Vector3(0, 0.1 + row * 0.68, 0))
	var block := StaticBody3D.new()
	block.collision_layer = Kit.LAYER_BLOCKER
	block.collision_mask = 0
	shelf.add_child(block)
	_shape(block, Vector3(SHELF_HALF * 2.0, 3.0, FRONT_Z - BACK_Z), Vector3(0, 1.5, (FRONT_Z + BACK_Z) / 2.0))
	# Books, as on the other shelves, with gaps at its book slots.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var xf: Array[Transform3D] = []
	var col: Array = []
	for row in 4:
		Mansion.row_books(Transform3D.IDENTITY, 1, row, rng, xf, col)
	Kit.add_multimesh(shelf, Kit.box_mesh(Vector3.ONE), xf, Kit.mm_mat(0.8), col)


func _shape(body: StaticBody3D, size: Vector3, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)


## EXIT, on the room's side of the doorway, east of it: from inside, it unlocks the shelf (with
## the hiss and smoke) and swings it open. A red button on a dark plate, at shoulder height.
func _build_exit() -> void:
	var d: Vector3 = Mansion.SECRET_DOOR
	var face: float = (main.mansion.rooms["Secret Room"] as Rect2).end.y - Mansion.WALL_T
	var at := Vector3(d.x + d.y / 2.0 + 0.4, 1.35, face)
	var plate := Kit.add_box(self, Vector3(0.26, 0.16, 0.006), at + Vector3(0, 0, -0.003), Kit.mat(Color(0.12, 0.1, 0.09), 0.5, 0.4))
	plate.layers = Kit.VIS_SECRET
	_exit_b = Button3D.new("EXIT", Vector2(0.2, 0.1), Color(0.62, 0.1, 0.1), _on_exit)
	_exit_b.position = at + Vector3(0, 0, -0.014)
	_exit_b.rotation.y = PI
	add_child(_exit_b)


func _on_exit() -> void:
	if not unlocked:
		_push_after_crack = EXIT_PUSH
		_unlock(true)
	elif _holder == null and not _remote_held and angle < 0.6:
		fling(EXIT_PUSH)


## The other lights don't reach in here, nor this room's lamp out (Kit.VIS_SECRET).
func _isolate_lights() -> void:
	for l: Node in main.find_children("*", "Light3D", true, false):
		var light := l as Light3D
		if light.light_cull_mask != Kit.VIS_SECRET:
			light.light_cull_mask &= ~Kit.VIS_SECRET
		# Upstairs (upstairs.gd) has its own lights the same way.
		if light.light_cull_mask != Kit.VIS_UPPER:
			light.light_cull_mask &= ~Kit.VIS_UPPER


# ---------------------------------------------------------------- the door

## How far p is from the shelf (anywhere on it), once it's unlocked.
func door_distance(p: Vector3) -> float:
	if not unlocked:
		return INF
	var l := shelf.to_local(p)
	var c := Vector3(0, 1.5, (FRONT_Z + BACK_Z) / 2.0)
	var half := Vector3(SHELF_HALF, 1.5, (FRONT_Z - BACK_Z) / 2.0)
	var out := ((l - c).abs() - half).max(Vector3.ZERO)
	return out.length() - 0.03


func door_grab(h: Node) -> bool:
	if _remote_held or not unlocked:
		return false
	_holder = h
	_crack_t = -1.0
	_swinging = false
	_vel = 0.0
	_grab_phi = _phi(h.grab_point())
	_grab_angle = angle
	_grab_local = door.to_local(h.grab_point())
	_send_angle()
	return true


func door_release(h: Node) -> void:
	if _holder != h:
		return
	_holder = null
	if angle < 0.015:
		_lock(true)
	else:
		fling(_vel)


## Sets the door swinging at v rad/s (+ opens), here: we move it and stream it till it stops.
func fling(v: float) -> void:
	_vel = clampf(v, -3.5, 3.5)
	_swinging = absf(_vel) > 0.05
	_send_angle()


## The hand's angle round the hinge, measured from the shut shelf's front (grows as it opens).
func _phi(p: Vector3) -> float:
	var l := Basis(Vector3.UP, _yaw).inverse() * (p - door.global_position)
	return atan2(l.z, l.x)


func _send_angle() -> void:
	_target = angle
	main.send({"t": "sr_a", "a": snappedf(angle, 0.001), "h": _holder != null})


func _unlock(send: bool) -> void:
	if unlocked:
		return
	unlocked = true
	_crack_t = 0.0
	_swinging = false
	_hiss.play()
	_clunk.play()
	_smoke()
	if send:
		main.send({"t": "sr_unlock"})


func _lock(send: bool) -> void:
	unlocked = false
	angle = 0.0
	_target = 0.0
	_crack_t = -1.0
	_swinging = false
	_vel = 0.0
	_push_after_crack = 0.0
	_apply_angle()
	_clunk.play()
	if send:
		main.send({"t": "sr_lock"})


## Turns the shelf to `angle`, and with it anything standing on it that's ours to move (the
## book, a can): the shelves' colliders turn too, but a prop resting on one wouldn't follow.
## The book's home goes round with it if it's on this shelf.
func _apply_angle() -> void:
	var want := _yaw - angle
	if is_equal_approx(door.rotation.y, want):
		return
	var before := shelf.global_transform
	door.rotation.y = want
	var after := shelf.global_transform
	if book != null and Mansion.BOOK_SLOTS[home_slot][0] == 1:
		book.home = slot_xf(home_slot)
	if props == null:
		return
	var to_before := before.affine_inverse()
	var me: int = main.me()
	var send := _sync_in <= 0.0
	for b: Node in props.props:
		if b.hand != null or b.remote_held or b.owner_slot != me or b.gone_until > 0.0:
			continue
		var l: Vector3 = to_before * (b.global_position as Vector3)
		if absf(l.x) > SHELF_HALF or l.y < 0.0 or l.y > 3.0 or l.z < BACK_Z or l.z > FRONT_Z + 0.05:
			continue
		b.global_transform = after * (to_before * (b.global_transform as Transform3D))
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		if send:
			_sync_in = 1.0 / SEND_HZ
			props.sync(b)


## A puff of smoke out of the cracks: down the side that opens and along the top.
func _smoke() -> void:
	for e: Array in [[Vector3(0.99, 1.4, BACK_Z + 0.03), Vector3(0.02, 1.4, 0.02), 70], [Vector3(0.1, 3.0, BACK_Z + 0.03), Vector3(0.9, 0.02, 0.02), 40]]:
		var p := GPUParticles3D.new()
		p.amount = e[2]
		p.lifetime = 3.0
		p.one_shot = true
		p.explosiveness = 0.7
		p.local_coords = false
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = e[1]
		pm.direction = Vector3(0.35, 0.25, 1.0)
		pm.spread = 30.0
		pm.initial_velocity_min = 0.5
		pm.initial_velocity_max = 1.3
		pm.damping_min = 0.6
		pm.damping_max = 1.0
		pm.gravity = Vector3(0, 0.12, 0)
		pm.scale_min = 0.6
		pm.scale_max = 1.2
		var sc := Curve.new()
		sc.add_point(Vector2(0.0, 0.4))
		sc.add_point(Vector2(1.0, 1.6))
		var sct := CurveTexture.new()
		sct.curve = sc
		pm.scale_curve = sct
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
		g.colors = PackedColorArray([Color(0.85, 0.85, 0.88, 0.0), Color(0.85, 0.85, 0.88, 0.32), Color(0.8, 0.8, 0.84, 0.0)])
		var gt := GradientTexture1D.new()
		gt.gradient = g
		pm.color_ramp = gt
		p.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.3, 0.3)
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = Kit.soft_texture()
		q.material = m
		p.draw_pass_1 = q
		p.layers = Kit.VIS_ALL
		p.add_to_group("dbg_smoke")   # the Debug page's "Smoke, steam" switch (debug.gd)
		shelf.add_child(p)
		p.position = e[0]
		p.emitting = true
		p.finished.connect(p.queue_free)


## A sharp hiss of escaping air that dies away, over a dull thunk (the latch letting go).
static func _hiss_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 2.2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 69420
	var data := PackedByteArray()
	data.resize(n * 2)
	var prev := 0.0
	var smooth := 0.0
	for i in n:
		var t := float(i) / rate
		var white := rng.randf_range(-1.0, 1.0)
		var high := white - prev   # high-passed: hiss rather than rumble
		prev = white
		smooth = lerpf(smooth, high, 0.7)
		var v := smooth * minf(t * 30.0, 1.0) * exp(-t * 1.5) * 0.55
		if t < 0.15:
			v += sin(TAU * 62.0 * t) * (1.0 - t / 0.15) * 0.7
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


func _process(delta: float) -> void:
	_sync_in -= delta
	_send_in -= delta
	if _holder != null:
		var a := clampf(_grab_angle + wrapf(_phi(_holder.grab_point()) - _grab_phi, -PI, PI), 0.0, MAX_OPEN)
		# How fast it's turning (smoothed), so letting go keeps it going.
		if delta > 0.0:
			_vel = lerpf(_vel, (a - angle) / delta, 1.0 - exp(-12.0 * delta))
		angle = a
		if _send_in <= 0.0:
			_send_in = 1.0 / SEND_HZ
			_send_angle()
		# Let go if the hand ends up well away from where it took hold (pulled past the stop).
		if (_holder.grab_point() as Vector3).distance_to(door.to_global(_grab_local)) > 0.5:
			main.release(_holder)
	elif _crack_t >= 0.0:
		_crack_t += delta
		angle = CRACK * smoothstep(0.0, 0.45, _crack_t)
		_target = angle
		if _crack_t > 0.45:
			_crack_t = -1.0
			if _push_after_crack != 0.0:
				fling(_push_after_crack)
				_push_after_crack = 0.0
	elif _swinging:
		# Free: slowing down, bouncing back off the stop, latching if it swings shut.
		angle += _vel * delta
		_vel = move_toward(_vel, 0.0, FRICTION * delta) * exp(-DAMP * delta)
		if angle >= MAX_OPEN:
			angle = MAX_OPEN
			_vel = -absf(_vel) * BOUNCE
			_clunk.play()
		if angle <= 0.0:
			_lock(true)
		elif absf(_vel) < 0.02:
			_swinging = false
			_vel = 0.0
			_send_angle()
		elif _send_in <= 0.0:
			_send_in = 1.0 / SEND_HZ
			_send_angle()
	else:
		angle = lerpf(angle, _target, 1.0 - exp(-14.0 * delta))
		if absf(angle - _target) < 0.0002:
			angle = _target
	_apply_angle()
	_update_book(delta)
	if bottle != null and (_bottle_hand != null or _bottle_a != _bottle_to):
		_update_bottle(delta)


# ---------------------------------------------------------------- the book

## Draws the book on its prop: one mesh for the boards, spine and pages (with the hollow), one
## for the front cover (it turns on the spine), and the keypad in the hollow (shown when open).
## The same material as the shelves' books, so it looks like them but for its crimson band.
func _build_book(b: Node) -> void:
	var m := Kit.mm_mat(0.8)
	var navy := NAVY.darkened(0.1)
	var red := CRIMSON.darkened(0.1)
	var page := Color(0.93, 0.89, 0.8)
	var y_band := H / 2.0 - BAND
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Back cover and spine, in two colours.
	_two_tone(st, Vector3(-W / 2.0, -H / 2.0, -D / 2.0), Vector3(-W / 2.0 + CT, H / 2.0, D / 2.0 - CT), y_band, navy, red)
	_two_tone(st, Vector3(-W / 2.0, -H / 2.0, D / 2.0 - CT), Vector3(W / 2.0, H / 2.0, D / 2.0), y_band, navy, red)
	# The pages: a block with a hollow cut in it (a slab under the hollow and four sides round it).
	var py := H / 2.0 - 0.005
	var z0 := -D / 2.0 + 0.004
	var z1 := D / 2.0 - CT
	var hy := H / 2.0 - 0.03
	var hz0 := -D / 2.0 + 0.025
	var hz1 := D / 2.0 - 0.025
	var x0 := -W / 2.0 + CT
	_box(st, Vector3(x0, -py, z0), Vector3(HOLLOW_X, py, z1), page)
	_box(st, Vector3(HOLLOW_X, hy, z0), Vector3(PAGE_X, py, z1), page)
	_box(st, Vector3(HOLLOW_X, -py, z0), Vector3(PAGE_X, -hy, z1), page)
	_box(st, Vector3(HOLLOW_X, -hy, z0), Vector3(PAGE_X, hy, hz0), page)
	_box(st, Vector3(HOLLOW_X, -hy, hz1), Vector3(PAGE_X, hy, z1), page)
	var body := MeshInstance3D.new()
	body.mesh = st.commit()
	body.material_override = m
	body.layers = Kit.VIS_ALL
	b.add_child(body)
	b.vis = body
	# The front cover, hinged at the spine, lined with endpaper.
	_cover = Node3D.new()
	_cover.position = Vector3(W / 2.0 - CT / 2.0, 0, D / 2.0 - CT / 2.0)
	b.add_child(_cover)
	var cs := SurfaceTool.new()
	cs.begin(Mesh.PRIMITIVE_TRIANGLES)
	_two_tone(cs, Vector3(-CT / 2.0, -H / 2.0, -D + CT / 2.0), Vector3(CT / 2.0, H / 2.0, -CT / 2.0), y_band, navy, red)
	_box(cs, Vector3(-CT / 2.0 - 0.0008, -H / 2.0 + 0.006, -D + CT / 2.0 + 0.006), Vector3(-CT / 2.0, H / 2.0 - 0.006, -CT / 2.0 - 0.002), page.darkened(0.05))
	var cover := MeshInstance3D.new()
	cover.mesh = cs.commit()
	cover.material_override = m
	cover.layers = Kit.VIS_ALL
	_cover.add_child(cover)
	_build_keypad(b)


## A box from lo to hi, its lower part one colour and above y_split another.
static func _two_tone(st: SurfaceTool, lo: Vector3, hi: Vector3, y_split: float, below: Color, above: Color) -> void:
	_box(st, lo, Vector3(hi.x, y_split, hi.z), below)
	_box(st, Vector3(lo.x, y_split, lo.z), hi, above)


static func _box(st: SurfaceTool, lo: Vector3, hi: Vector3, c: Color) -> void:
	var mid := (lo + hi) / 2.0
	var h := (hi - lo) / 2.0
	for f: Array in [[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.BACK, Vector3.UP],
			[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
			[Vector3.BACK, Vector3.RIGHT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		Props._quad(st, mid + n * absf(n.dot(h)), u * absf(u.dot(h)), v * absf(v.dot(h)), n, c)


## The keypad in the hollow: a little screen over 1-9, C, 0, OK. It faces the open page (+x);
## its own frame has x to the reader's right and y up.
func _build_keypad(b: Node) -> void:
	_keypad = Node3D.new()
	_keypad.position = Vector3(HOLLOW_X, 0, 0)
	_keypad.rotation.y = PI / 2.0
	_keypad.visible = false
	b.add_child(_keypad)
	var plate := Kit.add_box(_keypad, Vector3(0.176, 0.236, 0.004), Vector3(0, 0, 0.002), Kit.mat(Color(0.06, 0.06, 0.07), 0.4, 0.3))
	plate.layers = Kit.VIS_ALL
	var screen := Kit.add_box(_keypad, Vector3(0.15, 0.034, 0.003), Vector3(0, 0.088, 0.0055), Kit.flat(Color(0.03, 0.1, 0.06)))
	screen.layers = Kit.VIS_ALL
	_display = Kit.label("", 0.022, Color(0.35, 1.0, 0.55))
	_display.position = Vector3(0, 0.088, 0.0095)
	_keypad.add_child(_display)
	var keys := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "C", "0", "OK"]
	for k in keys.size():
		var key: String = keys[k]
		var c := Color(0.18, 0.18, 0.2)
		if key == "C":
			c = Color(0.45, 0.12, 0.12)
		elif key == "OK":
			c = Color(0.12, 0.4, 0.18)
		var btn := Button3D.new(key, Vector2(0.046, 0.036), c, _on_key.bind(key))
		btn.position = Vector3((k % 3 - 1) * 0.054, 0.04 - (k / 3) * 0.044, 0.011)
		_keypad.add_child(btn)
	for k: String in ["blip", "ding", "buzz"]:
		_sounds[k] = ArcadeKit.sfx(k)
	_beep = ArcadeKit.player3d(b, Vector3.ZERO, _sounds["blip"], -14.0)
	_show_entry()


func _on_book_trigger(b: Node, hand: Node) -> void:
	if b.hand != hand:
		return
	if _open:
		props.prop_event(b, "shut")
		return
	# Turn it to face you as it opens, like a book you're reading, held under its spine.
	b.hold = (hand.global_transform as Transform3D).affine_inverse() * _reading_pose(hand)
	props.prop_event(b, "open")


func _reading_pose(hand: Node) -> Transform3D:
	var g: Vector3 = hand.grab_point()
	var x: Vector3 = (main.camera.global_position as Vector3) - g
	x = x.normalized() if x.length() > 0.05 else -(main.camera.global_basis.z as Vector3)
	var y := Vector3.UP - x * x.dot(Vector3.UP)
	if y.length() < 0.1:
		y = -(main.camera.global_basis.z as Vector3)
		y = (y - x * x.dot(y))
	y = y.normalized()
	var basis := Basis(x, y, x.cross(y))
	return Transform3D(basis, g + y * 0.1 - basis * Vector3(W / 2.0, 0, D / 2.0))


func _on_book_event(_b: Node, e: String, _from: int) -> void:
	match e:
		"open":
			_open = true
			_entry = ""
			_show_entry()
		"shut":
			_open = false
			_keypad.visible = false


func _on_key(key: String) -> void:
	if not _open:
		return
	_beep.stream = _sounds["blip"]
	match key:
		"C":
			_entry = ""
		"OK":
			if _entry == CODE:
				_beep.stream = _sounds["ding"]
				_message("OPEN", Color(0.35, 1.0, 0.55))
				_unlock(true)
			else:
				_beep.stream = _sounds["buzz"]
				_message("WRONG", Color(1.0, 0.3, 0.25))
			_entry = ""
		_:
			if _entry.length() < 8:
				_entry += key
	_beep.play()
	if Time.get_ticks_msec() / 1000.0 >= _message_until:
		_show_entry()


func _message(text: String, c: Color) -> void:
	_display.text = text
	_display.modulate = c
	_message_until = Time.get_ticks_msec() / 1000.0 + 1.2


func _show_entry() -> void:
	_display.text = _entry if _entry != "" else "ENTER CODE"
	_display.modulate = Color(0.35, 1.0, 0.55) if _entry != "" else Color(0.2, 0.55, 0.32)


## Typed on this headset (for the tests): presses each key in turn, then OK.
func type_code(code: String) -> void:
	for ch in code:
		_on_key(ch)
	_on_key("OK")


func _update_book(delta: float) -> void:
	if book == null:
		return
	var want := COVER_OPEN if _open else 0.0
	if _cover_a != want:
		_cover_a = move_toward(_cover_a, want, delta * 6.0)
		_cover.rotation.y = _cover_a
	# The keypad shows once the cover is well open, and hides as soon as it starts to close.
	_keypad.visible = _open and _cover_a < -1.2
	if _message_until > 0.0 and Time.get_ticks_msec() / 1000.0 >= _message_until:
		_message_until = 0.0
		_show_entry()
	# Let go of, it closes.
	if _open and not _demo and book.hand == null and not book.remote_held and book.owner_slot == main.me():
		props.prop_event(book, "shut")


# ---------------------------------------------------------------- screenshots

## Sets the door for a screenshot, here only: "shut" (locked, the book home and closed),
## "cracked" (just unlocked) or "open" (pulled open 90 degrees).
func demo(state: String) -> void:
	_holder = null
	_remote_held = false
	_swinging = false
	_vel = 0.0
	match state:
		"shut":
			_lock(false)
			if _demo:
				_demo = false
				_on_book_event(book, "shut", 0)
				_cover_a = 0.0
				_cover.rotation.y = 0.0
				book.freeze = false
			set_home_slot(DOOR_SLOT)
		"cracked":
			unlocked = true
			angle = CRACK
			_target = CRACK
			_crack_t = -1.0
		"open":
			unlocked = true
			angle = PI / 2.0
			_target = angle
			_crack_t = -1.0
	_apply_angle()


## The book open in front of a camera at cam, as if held up to read, with `typed` on its screen.
func demo_book(cam: Transform3D, typed: String) -> void:
	_demo = true
	var x := cam.basis.z
	var y := cam.basis.y
	var basis := Basis(x, y, x.cross(y)).rotated(cam.basis.x, -0.35)
	book.freeze = true
	book.global_transform = Transform3D(basis, cam.origin - cam.basis.z * 0.5 - cam.basis.y * 0.12 - basis * Vector3(W / 2.0, 0, D / 2.0))
	_on_book_event(book, "open", 0)
	_cover_a = COVER_OPEN
	_cover.rotation.y = _cover_a
	for ch in typed:
		_on_key(ch)


# ---------------------------------------------------------------- the secret bottle

func _setup_bottle(b: MeshInstance3D) -> void:
	bottle = b
	_bottle_xf = b.transform
	var grab := BottleGrab.new()
	grab.name = "SecretBottleGrab"
	grab.game = self
	grab.add_to_group("grabbable")
	add_child(grab)
	grab.global_position = b.global_transform * Vector3(0, 0.25, 0)
	_tick = ArcadeKit.player3d(self, grab.position, ArcadeKit.sfx("blip"), -14.0)


## How far p is from the bottle (its body and neck, the end of it out of the rack).
func bottle_distance(p: Vector3) -> float:
	var a := bottle.global_transform * Vector3(0, 0.1, 0)
	var b := bottle.global_transform * Vector3(0, 0.3, 0)
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b)) - 0.03


func bottle_grab(h: Node) -> bool:
	if _bottle_hand != null:
		return false
	_bottle_hand = h
	_bottle_twist = _twist(h)
	_bottle_at = h.grab_point()
	_bottle_to = _bottle_a
	_bottle_click = _bottle_a   # (a quarter turn from where it's taken hold of)
	return true


func bottle_release(h: Node) -> void:
	if _bottle_hand == h:
		_bottle_hand = null
		_bottle_to = _bottle_a


## The hand's twist about the bottle's axis (rad, from a line across the bottle as it lies).
func _twist(h: Node) -> float:
	var g := bottle.get_parent() as Node3D
	var gb := g.global_basis if g != null else Basis.IDENTITY
	var ax := (gb * _bottle_xf.basis.y).normalized()
	var u := (gb * _bottle_xf.basis.x).normalized()
	var v := ax.cross(u)
	var hb: Basis = (h.glove_transform() as Transform3D).basis.orthonormalized()
	var w := hb.x if absf(hb.x.dot(ax)) < 0.8 else hb.z
	return atan2(w.dot(v), w.dot(u))


## Held: it turns as the hand twists, clicking to the next outfit every quarter turn. Else it
## turns on to where someone else turned it.
func _update_bottle(delta: float) -> void:
	if _bottle_hand != null:
		var t := _twist(_bottle_hand)
		_bottle_a += wrapf(t - _bottle_twist, -PI, PI)
		_bottle_twist = t
		_bottle_to = _bottle_a
		while _bottle_a - _bottle_click >= BOTTLE_CLICK:
			_bottle_click += BOTTLE_CLICK
			_bottle_turned(1)
		while _bottle_a - _bottle_click <= -BOTTLE_CLICK:
			_bottle_click -= BOTTLE_CLICK
			_bottle_turned(-1)
		if _bottle_hand != null and (_bottle_hand.grab_point() as Vector3).distance_to(_bottle_at) > BOTTLE_LET_GO:
			main.release(_bottle_hand)
	else:
		_bottle_a = lerpf(_bottle_a, _bottle_to, 1.0 - exp(-10.0 * delta))
		if absf(_bottle_a - _bottle_to) < 0.001:
			_bottle_a = _bottle_to
	bottle.transform = _bottle_xf * Transform3D(Basis(Vector3.UP, _bottle_a), Vector3.ZERO)


## A click of the bottle (d: +1 on, -1 back): her next (or last) outfit, for everyone.
func _bottle_turned(d: int) -> void:
	_tick.play()
	if _bottle_hand != null:
		_bottle_hand.buzz(0.5, 0.05)
	if guest == null or guest.outfit == null:
		return
	guest.outfit.wear(guest.outfit.worn + d)
	main.send({"t": "sr_out", "o": guest.outfit.worn, "d": d})


# ---------------------------------------------------------------- network

func handle(msg: Dictionary, from: int) -> void:
	match str(msg.get("t", "")):
		"sr_unlock":
			_unlock(false)
		"sr_lock":
			if _holder != null:
				_holder.held = null
				_holder = null
			_remote_held = false
			_lock(false)
		"sr_a":
			if _holder != null:
				if from > main.me():
					return
				_holder.held = null   # they grabbed it first
				_holder = null
			unlocked = true
			_crack_t = -1.0
			_swinging = false   # they're moving it now
			_push_after_crack = 0.0
			_target = float(msg.get("a", _target))
			_remote_held = bool(msg.get("h", false))
		"sr_out":
			if guest != null and guest.outfit != null:
				guest.outfit.wear(int(msg.get("o", 0)))
			var d := int(msg.get("d", 0))
			if d != 0 and bottle != null:
				# (Their bottle turned a click: ours turns the same, if no one here holds it.)
				_tick.play()
				if _bottle_hand == null:
					_bottle_to += d * BOTTLE_CLICK
		"sr_full":
			if guest != null and guest.outfit != null and msg.has("o"):
				guest.outfit.wear(int(msg.get("o", 0)))
			unlocked = bool(msg.get("u", false))
			angle = float(msg.get("a", 0.0))
			_target = angle
			_crack_t = -1.0
			_apply_angle()


func full_state() -> Dictionary:
	var out := {"t": "sr_full", "u": unlocked, "a": snappedf(_target if _holder == null else angle, 0.001)}
	if guest != null and guest.outfit != null:
		out["o"] = guest.outfit.worn
	return out


func on_identity_changed(_old_id: int, _new_id: int) -> void:
	pass


func on_peer_left(_slot: int) -> void:
	_remote_held = false
