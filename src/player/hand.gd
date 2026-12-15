extends XRController3D
## One hand: a tracked controller (aim pose: -Z points where the controller points) or, with the
## controller put down, the tracked bare hand. Draws the hand, points a laser at buttons (the
## trigger presses them), grabs things with the grip, and measures how fast the hand is moving
## for throws.
##
## With bare hands, gestures stand in for the controller (see trigger_value(), grip_value() and
## stick_value(), which everything reads instead of the controller's own inputs):
## - a pinch (thumb and index tips together, the other fingers loose) is the trigger;
## - a closed hand is the grip;
## - a pinch where there's no button to press, dragged, is the thumbstick (the left one walks,
##   the right one turns), with a dot where the pinch started;
## - the left palm turned toward your face and a pinch is the menu button (unless Settings >
##   Hand menu is Off: then it's a plain pinch, and only a controller opens the menu).
## The laser comes out of the index finger: with a bare hand from its knuckle along the finger
## (the way it points in the hand's frame, held still through a pinch so clicking doesn't swing
## it), with a controller where the controller points, from the index fingertip. The node's
## own transform is the aim pose: the headset's aim ray for hands (the hand interaction
## profile), or if the runtime gives none a ray from the shoulder through the pinch; held things
## and the range grab go by it.
##
## The laser on a window's bar (the menu's Grip) and the trigger (a pinch) carries the window
## along the laser until you let go. With Settings > Range grab on, the grip at nothing near
## picks up a free thing from afar along the aim ray: it flies to the hand (Flight) and is held
## as if grabbed there; half a grip aims, with a faint line and a glow on what you'd get.

signal menu_pressed
signal jump_pressed   # A or X (no bare-hand gesture for it)

const Kit := preload("res://src/core/kit.gd")
const HandModel := preload("res://src/player/hand_model.gd")
const RAY_LENGTH := 5.0
## Where the palm is, in aim-pose space: grabbing happens around here.
const GRAB_OFFSET := Vector3(0, -0.03, 0.05)
## The glove mesh, in aim-pose space.
const GLOVE_OFFSET := Vector3(0, -0.025, 0.075)
const PRESS := 0.6
const LET_GO := 0.35
## Bare hands: a pinch-drag this long (m) is a full stick; less than the dead zone is none.
const STICK_FULL := 0.08
const STICK_DEAD := 0.015
## OpenXR hand joints used here.
const J_PALM := 0
const J_WRIST := 1
const J_THUMB_PROXIMAL := 3
const J_THUMB_TIP := 5
const J_INDEX_PROXIMAL := 7
const J_INDEX_INTERMEDIATE := 8
const J_INDEX_TIP := 10
const J_MIDDLE_PROXIMAL := 12
const J_LITTLE_PROXIMAL := 22
const J_OTHER_TIPS := [15, 20, 25]   # middle, ring, little
## The index fingertip's bone in the hand mesh (a controller's laser starts there).
const BONE_INDEX_TIP := 9
## A controller's index curled round its trigger less than this (hand_model.gd) counts as up:
## the laser's start follows the fingertip then.
const TIP_UP := 0.05
## The bare-hand laser's direction follows the finger at this rate (1/s), faster when it turns
## quickly (up to RAY_FAST), so a still hand's pointer doesn't shake and a quick one keeps up.
const RAY_EASE := 12.0
const RAY_FAST := 60.0
## The pinch past which the bare-hand laser's direction is held (in the hand's frame).
const RAY_HOLD_PINCH := 0.05
## Range grab: how far, how far off the aim ray (radians), half a grip to aim, and the flight
## to the hand (seconds: FLY_MIN, plus FLY_PER_M a metre, at most FLY_MAX).
const RANGE_MIN := 0.2
const RANGE_MAX := 6.0
const RANGE_CONE := 0.16
const AIM_GRIP := 0.15
const AIM_EVERY := 3   # physics ticks between aiming scans
const FLY_MIN := 0.22
const FLY_PER_M := 0.03
const FLY_MAX := 0.4

var main: Node
## The thing this hand holds (a node in the "grabbable" group), or null.
var held: Node = null
## Smoothed world-space speed of the grab point (m/s), for throws.
var velocity := Vector3.ZERO
## True while the bare hand is tracked (the controller is down).
var hand_tracked := false
## Tests hand in their own tracker; otherwise the OpenXR one for this hand.
var fake_tracker: XRHandTracker = null

## The visible hand; friends see the same model, posed from `curl_values()` (controllers) or
## `finger_code()` (bare hands).
var model: HandModel
var _laser: MeshInstance3D
var _dot: MeshInstance3D
var _anchor: MeshInstance3D
var _hover: Node = null
var _hover_at := Vector3.ZERO   # where the laser meets _hover
var _slider: Node3D = null      # a slider being dragged (trigger held since pressing it)
var _carry: Node3D = null       # a window's bar carried on the laser (trigger held since)
var _carry_len := 0.0           # how far along the laser it's held
## The laser: where it starts and which way it points (world), worked out each physics tick.
var ray_from := Vector3.ZERO
var ray_dir := Vector3.FORWARD
var _finger_dir := Vector3.ZERO   # bare hands: the index finger's way in the hand's frame
var _ray_dir_o := Vector3.ZERO    # bare hands: the smoothed ray direction, origin space
var _tip_at := Vector3.ZERO       # a controller: the index fingertip, this node's frame, trigger up
## Range grab.
var _aim_list: Array = []   # what could be range-grabbed, gathered as aiming starts
var _aiming := false
var _aim_tick := 0
var _aim_target: Node3D = null
var _aim_line: MeshInstance3D
var _aim_glow: MeshInstance3D
var _flight: Flight
var _samples: Array = []   # [time_s, grab point]
var _trigger := false
var _grip := false
var _local: Array = []   # the 26 tracked joints, in the XR origin's space (bare hands)
var _pinch := 0.0
var _grasp := 0.0
var _drag := false
var _drag_from := Vector3.ZERO   # where the pinch started, in the XR origin's space
var _stick := Vector2.ZERO


func _ready() -> void:
	add_to_group("player_hands")
	model = HandModel.new(tracker == &"right_hand")
	model.position = GLOVE_OFFSET
	add_child(model)

	_laser = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0015
	cyl.bottom_radius = 0.0015
	cyl.height = 1.0
	cyl.radial_segments = 6
	_laser.mesh = cyl
	_laser.material_override = Kit.flat(Color(0.6, 0.85, 1.0, 0.7))
	_laser.top_level = true   # placed along ray_from/ray_dir (_place_line)
	_laser.visible = false
	add_child(_laser)
	# Range grab's aiming hint: a fainter, warmer line and a glow round the thing you'd get.
	_aim_line = MeshInstance3D.new()
	_aim_line.mesh = cyl
	_aim_line.material_override = Kit.flat(Color(1.0, 0.85, 0.55, 0.35))
	_aim_line.top_level = true
	_aim_line.visible = false
	add_child(_aim_line)
	_aim_glow = MeshInstance3D.new()
	_aim_glow.mesh = Kit.sphere_mesh(1.0, 12)
	_aim_glow.material_override = Kit.halo_mat(Color(1.0, 0.8, 0.45), 0.6)
	_aim_glow.top_level = true
	_aim_glow.visible = false
	add_child(_aim_glow)
	_flight = Flight.new()
	_flight.hand = self
	add_child(_flight)
	_dot = MeshInstance3D.new()
	_dot.mesh = Kit.sphere_mesh(0.008, 8)
	_dot.material_override = Kit.flat(Color(1, 1, 1))
	_dot.top_level = true
	_dot.visible = false
	add_child(_dot)
	_anchor = MeshInstance3D.new()
	_anchor.mesh = Kit.sphere_mesh(0.009, 10)
	_anchor.material_override = Kit.flat(Color(0.6, 0.85, 1.0, 0.8))
	_anchor.top_level = true
	_anchor.visible = false
	add_child(_anchor)
	button_pressed.connect(_on_button_pressed)


func set_color(c: Color) -> void:
	model.set_cuff_color(c)


## Tracked at all: the controller, or the bare hand.
func is_tracked() -> bool:
	return hand_tracked or get_has_tracking_data()


## The trigger, 0..1 (a pinch with bare hands).
func trigger_value() -> float:
	if hand_tracked:
		return 0.0 if _grasp > 0.5 else maxf(_pinch, get_float("trigger"))
	return get_float("trigger")


## The grip, 0..1 (a closed hand with bare hands).
func grip_value() -> float:
	if hand_tracked:
		return maxf(_grasp, get_float("grip"))
	return get_float("grip")


## The thumbstick (x right, y forward); with bare hands, the pinch-drag.
func stick_value() -> Vector2:
	if hand_tracked:
		return _stick
	return get_vector2("primary")


## [grip, trigger] as 0..9, for friends' copies of this hand.
func curl_values() -> Array:
	return [roundi(grip_value() * 9.0), roundi(trigger_value() * 9.0)]


## The tracked fingers for friends ("" with a controller).
func finger_code() -> String:
	return model.finger_code() if hand_tracked else ""


func grab_point() -> Vector3:
	if hand_tracked:
		# Just off the palm, where a held thing sits.
		var p := _joint(J_PALM)
		return p.origin + model.palm_normal() * 0.025
	return global_transform * GRAB_OFFSET


## The glove's pose, sent to friends so they see this hand.
func glove_transform() -> Transform3D:
	return model.glove_transform()


func buzz(strength := 0.3, seconds := 0.04) -> void:
	trigger_haptic_pulse("haptic", 0.0, strength, seconds, 0.0)


func _on_button_pressed(button_name: String) -> void:
	if button_name in ["by_button", "menu_button"]:
		if hand_tracked and not _hand_menu_ok():
			return   # (the headset's own hand menu gesture, with Hand menu off)
		menu_pressed.emit()
	elif button_name == "ax_button":
		jump_pressed.emit()


func _process(_delta: float) -> void:
	_update_hand_tracking()
	if _drag:
		_anchor.global_position = _origin_xf() * _drag_from


func _origin_xf() -> Transform3D:
	var o := get_parent() as Node3D
	return o.global_transform if o else Transform3D.IDENTITY


## Reads the bare hand, if it's tracked: poses the model from it and works out the pinch and how
## closed the hand is.
func _update_hand_tracking() -> void:
	var t := fake_tracker
	if t == null:
		t = XRServer.get_tracker(&"/user/hand_tracker/right" if tracker == &"right_hand" else &"/user/hand_tracker/left") as XRHandTracker
	var need := XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_VALID
	var ok := t != null and t.has_tracking_data and t.hand_tracking_source != XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER \
		and (t.get_hand_joint_flags(J_WRIST) & need) == need
	if not ok:
		if hand_tracked:
			hand_tracked = false
			_pinch = 0.0
			_grasp = 0.0
			_finger_dir = Vector3.ZERO
			_ray_dir_o = Vector3.ZERO
			_end_drag()
			model.use_controller_pose()
		return
	hand_tracked = true
	var ox := _origin_xf()
	_local.resize(XRHandTracker.HAND_JOINT_MAX)
	var world := []
	for j in XRHandTracker.HAND_JOINT_MAX:
		_local[j] = t.get_hand_joint_transform(j)
		world.append(ox * (_local[j] as Transform3D))
	if not get_has_tracking_data():
		global_transform = _hand_aim()
	model.pose_from_joints(world)
	var d := _jp(J_THUMB_TIP).distance_to(_jp(J_INDEX_TIP))
	_pinch = clampf((0.045 - d) / 0.03, 0.0, 1.0)
	var curl := 0.0
	for j: int in J_OTHER_TIPS:
		curl += _jp(j).distance_to(_jp(J_PALM))
	_grasp = clampf((0.085 - curl / 3.0) / 0.04, 0.0, 1.0)


## Joint j in world space, where the origin is now (it moves as you walk and turn).
func _joint(j: int) -> Transform3D:
	return _origin_xf() * (_local[j] as Transform3D)


func _jp(j: int) -> Vector3:
	return _joint(j).origin


## A pointing ray for a bare hand: from about the shoulder through the pinch.
func _hand_aim() -> Transform3D:
	var at := (_jp(J_THUMB_PROXIMAL) + _jp(J_INDEX_PROXIMAL)) / 2.0
	var shoulder := at + Vector3(0, 0.3, 0.3)
	if main and main.get("camera"):
		var cam: Transform3D = main.camera.global_transform
		var side := cam.basis.x
		side.y = 0.0
		shoulder = cam.origin + Vector3(0, -0.18, 0) + side.normalized() * (0.17 if tracker == &"right_hand" else -0.17)
	var dir := at - shoulder
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	var up := Vector3.UP if absf(dir.normalized().y) < 0.99 else Vector3.BACK
	return Transform3D(Basis.looking_at(dir.normalized(), up), at)


## Whether a bare hand may press the menu button: Settings > Hand menu is On, or the menu is
## open (a hand can always shut it).
func _hand_menu_ok() -> bool:
	if not main or main.get("hand_menu") != false:
		return true
	var m: Node3D = main.get("menu")
	return m != null and m.visible


## The left palm turned to face you.
func _palm_to_face() -> bool:
	if tracker == &"right_hand" or not main or not main.get("camera"):
		return false
	var p := _joint(J_PALM)
	var to_head: Vector3 = (main.camera.global_position - p.origin).normalized()
	return model.palm_normal().dot(to_head) > 0.55


func _pinch_point() -> Vector3:
	return ((_local[J_THUMB_TIP] as Transform3D).origin + (_local[J_INDEX_TIP] as Transform3D).origin) / 2.0


func _start_drag() -> void:
	if main and not main.get("hand_moving"):
		return   # (Settings > Hand moving: off)
	_drag = true
	_drag_from = _pinch_point()
	_stick = Vector2.ZERO
	_anchor.visible = true


func _end_drag() -> void:
	_drag = false
	_stick = Vector2.ZERO
	_anchor.visible = false


## The pinch-drag as a stick, measured along where you're looking (flat).
func _update_stick() -> void:
	var off := _pinch_point() - _drag_from
	var fwd := Vector3.FORWARD
	if main and main.get("camera"):
		fwd = -(main.camera.transform.basis.z as Vector3)
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD
	var right := Vector3(-fwd.z, 0, fwd.x)
	var v := Vector2(off.dot(right), off.dot(fwd))
	var l := v.length()
	_stick = Vector2.ZERO if l < STICK_DEAD else v / l * clampf((l - STICK_DEAD) / (STICK_FULL - STICK_DEAD), 0.0, 1.0)


func _physics_process(delta: float) -> void:
	_update_ray(delta)
	# Hand speed over the last ~80 ms.
	var now := Time.get_ticks_msec() / 1000.0
	var p := grab_point()
	_samples.append([now, p])
	while _samples.size() > 2 and now - float(_samples[0][0]) > 0.08:
		_samples.pop_front()
	var dt := now - float(_samples[0][0])
	if dt > 0.005:
		velocity = (p - (_samples[0][1] as Vector3)) / dt

	# Trigger and grip with hysteresis (their analog values are more reliable than clicks).
	var t := trigger_value()
	if not _trigger and t > PRESS:
		_trigger = true
		if held != null and held.has_method("on_trigger"):
			held.on_trigger(self)
		elif _hover and _hover.has_method("press") and _hover.press():
			buzz(0.25, 0.03)
			if _hover.has_method("drag_to"):
				_slider = _hover
				_slider.drag_to(_hover_at)
		elif _hover and _hover.has_method("laser_grab") and _hover.laser_grab(self, _hover_at):
			# A window's bar: it rides the laser, this far along it, until the trigger lets go.
			_carry = _hover
			_carry_len = ray_from.distance_to(_hover_at)
			buzz(0.3, 0.04)
		elif hand_tracked and _hover == null:   # (a pinch on a panel's back does nothing)
			if _palm_to_face() and _hand_menu_ok():
				menu_pressed.emit()
			else:
				_start_drag()
	elif _trigger and t < LET_GO:
		_trigger = false
		_slider = null
		_drop_carry()
		_end_drag()
	if _drag:
		if hand_tracked and held == null:
			_update_stick()
		else:
			_end_drag()
	var g := grip_value()
	# Holding something keeps the fingers wrapped round it (a tracked hand shows itself).
	model.set_curl(maxf(g, 0.75 if held != null else 0.0), t)
	if not _grip and g > PRESS:
		_grip = true
		if main and held == null:
			main.try_grab(self)
	elif _grip and g < LET_GO:
		_grip = false
		if main and held != null:
			main.release(self)
	_update_aim(g)

	_update_laser()


## Where the laser starts and points (ray_from, ray_dir), this tick.
## A bare hand: from the index knuckle along the finger's first bone. That direction is kept in
## the hand's own frame (wrist and knuckles) and held there while a pinch closes, so the click
## doesn't drag the pointer down, though turning the hand still steers it; it eases toward the
## finger, faster the quicker it turns, so tracking jitter doesn't shake it.
## A controller: where it points (the aim pose), from the hand mesh's index fingertip as it is
## with the trigger up (kept in this node's frame): pulling the trigger curls that finger round
## it, and the laser started from where it went, shifting a few cm, off a small button.
func _update_ray(delta: float) -> void:
	if not hand_tracked:
		ray_dir = -global_basis.z
		ray_from = global_position
		if model and model.skeleton:
			# (About 4 cm beside the aim line and 6 cm ahead of the aim pose.)
			if _tip_at == Vector3.ZERO or model.index_curl() < TIP_UP:
				_tip_at = global_transform.affine_inverse() * (model.skeleton.global_transform * model.skeleton.get_bone_global_pose(BONE_INDEX_TIP).origin)
			ray_from = global_transform * _tip_at
		return
	var w := (_local[J_WRIST] as Transform3D).origin
	var kn := (_local[J_INDEX_PROXIMAL] as Transform3D).origin
	var frame := HandModel.hand_frame(w, (_local[J_MIDDLE_PROXIMAL] as Transform3D).origin, kn,
		(_local[J_LITTLE_PROXIMAL] as Transform3D).origin, 1.0)
	var bone := (_local[J_INDEX_INTERMEDIATE] as Transform3D).origin - kn
	if _finger_dir == Vector3.ZERO or (_pinch < RAY_HOLD_PINCH and not _trigger):
		if bone.length_squared() > 1e-6:
			_finger_dir = (frame.transposed() * bone).normalized()   # (frame is orthonormal)
	var want := (frame * _finger_dir).normalized() if _finger_dir != Vector3.ZERO else -frame.z
	if _ray_dir_o == Vector3.ZERO:
		_ray_dir_o = want
	else:
		var turn := _ray_dir_o.angle_to(want)
		var rate := lerpf(RAY_EASE, RAY_FAST, clampf(turn / 0.15, 0.0, 1.0))
		_ray_dir_o = _ray_dir_o.slerp(want, 1.0 - exp(-rate * delta)).normalized()
	var ox := _origin_xf()
	ray_from = ox * kn
	ray_dir = (ox.basis * _ray_dir_o).normalized()


func _update_laser() -> void:
	_hover = null
	if _slider and (not is_instance_valid(_slider) or not _slider.is_visible_in_tree()):
		_slider = null
	if _slider:
		# Dragging a slider: the laser goes on to where it meets the slider's plane, even off its
		# ends (the value just stops there).
		var n := _slider.global_basis.z
		var den := ray_dir.dot(n)
		if absf(den) > 0.05:
			var at := ray_from + ray_dir * ((_slider.global_position - ray_from).dot(n) / den)
			_slider.drag_to(at)
			_show_laser(at)
			return
	if _carry and (not is_instance_valid(_carry) or not _carry.is_visible_in_tree() or held != null):
		_drop_carry()
	if _carry:
		# Carrying a window: it holds the point the laser grabbed this far along it.
		var at := ray_from + ray_dir * _carry_len
		_carry.laser_move(self, at)
		_show_laser(at)
		return
	var hit := {}
	if held == null and not _drag and is_tracked():
		var q := PhysicsRayQueryParameters3D.create(ray_from, ray_from + ray_dir * RAY_LENGTH, Kit.LAYER_UI)
		hit = get_world_3d().direct_space_state.intersect_ray(q)
		# Look past anything hidden that's still on LAYER_UI, rather than losing the laser.
		for i in 3:
			if hit.is_empty() or (hit.collider as Node3D).is_visible_in_tree():
				break
			q.exclude = q.exclude + [hit.rid]
			hit = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not (hit.collider as Node3D).is_visible_in_tree():
		_laser.visible = false
		_dot.visible = false
		return
	_hover = hit.collider
	_hover_at = hit.position
	if _hover.has_method("hover"):
		_hover.hover()
	_show_laser(hit.position)


func _drop_carry() -> void:
	if _carry and is_instance_valid(_carry):
		_carry.laser_release(self)
	_carry = null


func _show_laser(to: Vector3) -> void:
	_place_line(_laser, ray_from, to)
	_dot.visible = true
	_dot.global_position = to


## Stretches a unit cylinder (along its y) from a to b.
static func _place_line(line: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		line.visible = false
		return
	var y := d / length
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	line.global_transform = Transform3D(Basis(x, y * length, x.cross(y)), (a + b) / 2.0)
	line.visible = true


# ---------------------------------------------------------------- range grab

## Half a grip (Settings > Range grab on, nothing held): aiming. What's on offer is gathered
## once as it starts; every few ticks the best of it on the aim ray gets the hint.
func _update_aim(g: float) -> void:
	var on: bool = main != null and main.get("range_grab") == true and held == null and not _grip \
		and not _drag and _carry == null and _slider == null and is_tracked() and g > AIM_GRIP
	if on != _aiming:
		_aiming = on
		_aim_tick = 0
		if on:
			_aim_list = main.range_grabbables()
		else:
			_aim_target = null
			_aim_line.visible = false
			_aim_glow.visible = false
	if not _aiming:
		return
	if _aim_tick % AIM_EVERY == 0:
		_aim_target = _range_pick()
	_aim_tick += 1
	if _aim_target == null or not is_instance_valid(_aim_target):
		_aim_line.visible = false
		_aim_glow.visible = false
		return
	var at := _aim_target.global_position
	_place_line(_aim_line, grab_point(), at)
	_aim_glow.global_position = at
	_aim_glow.scale = Vector3.ONE * (_size_of(_aim_target) + 0.05)
	_aim_glow.visible = true


## How far a thing reaches out from its middle (where a grab at its middle would be its surface).
static func _size_of(g: Node3D) -> float:
	return maxf(0.0, -float(g.grab_distance(g.global_position)))


## The free thing nearest the aim ray (within RANGE_CONE of it, RANGE_MIN to RANGE_MAX away, in
## sight, not held by anyone), or null.
func _range_pick() -> Node3D:
	var from := global_position
	var dir := -global_basis.z
	var space := get_world_3d().direct_space_state
	var cone := cos(RANGE_CONE)
	var skip1: Node3D = null   # the nearest ones that were out of sight
	var skip2: Node3D = null
	for _attempt in 3:
		var best: Node3D = null
		var best_s := INF
		for n: Variant in _aim_list:
			if not is_instance_valid(n) or n == skip1 or n == skip2:
				continue
			var g := n as Node3D
			if not g.is_visible_in_tree():
				continue
			if g.get("hand") != null or g.get("remote_held") == true:
				continue
			var to := g.global_position - from
			var d := to.length()
			if d < RANGE_MIN or d > RANGE_MAX:
				continue
			var cos_a := to.dot(dir) / d
			if cos_a < cone:
				continue
			var s := acos(minf(cos_a, 1.0)) + d * 0.005   # nearest the ray; a little for nearness
			if s < best_s:
				best_s = s
				best = g
		if best == null:
			return null
		# In sight (no wall between), and not out of play (a prop that's gone is INF away).
		var q := PhysicsRayQueryParameters3D.create(from, best.global_position, Kit.LAYER_STRUCTURE)
		if space.intersect_ray(q).is_empty() and is_finite(float(best.grab_distance(best.global_position))):
			return best
		if skip1 == null:
			skip1 = best
		else:
			skip2 = best
	return null


## The grip found nothing within reach: picks up the thing on the aim ray, if any. It's put in
## the hand and grabbed there (on_grab, so it's held, owned and sent as any grab is), then
## Flight shows it flying in from where it was. True if it got one.
func range_grab() -> bool:
	if not _aiming:
		_aim_list = main.range_grabbables()
	var g := _range_pick()
	_aim_list.clear()
	if g == null:
		return false
	var was := g.global_transform
	var gp := grab_point()
	var toward := (was.origin - gp).normalized()
	g.global_transform = Transform3D(was.basis, gp + toward * _size_of(g) * 0.8)
	if not g.on_grab(self):
		g.global_transform = was
		return false
	held = g
	buzz(0.4, 0.05)
	var t := clampf(FLY_MIN + FLY_PER_M * gp.distance_to(was.origin), FLY_MIN, FLY_MAX)
	_flight.start(g, was, t)
	return true


## Shows a range-grabbed thing flying from where it was into the hand: ease-out (fast, then
## settling), over `time`. Its owner script keeps it in the hand as usual (in physics ticks, or a
## frame's processing); this runs after those (process_priority) and draws it part of the way
## there. When no physics tick ran this frame it's still where this put it, so the hand's
## position from the last tick (`_true`) is used.
class Flight extends Node:
	var hand: Node
	var thing: Node3D = null
	var from := Transform3D.IDENTITY
	var time := 0.3
	var t := 0.0
	var _set := Transform3D.IDENTITY
	var _true := Transform3D.IDENTITY

	func _ready() -> void:
		process_priority = 100
		set_process(false)

	func start(g: Node3D, was: Transform3D, seconds: float) -> void:
		thing = g
		from = was
		time = seconds
		t = 0.0
		_true = g.global_transform
		_set = Transform3D(Basis(), Vector3(INF, INF, INF))
		set_process(true)

	func flying() -> bool:
		return thing != null

	func _process(delta: float) -> void:
		if thing == null or not is_instance_valid(thing) or hand.held != thing:
			thing = null
			set_process(false)
			return
		var now := thing.global_transform
		if not now.is_equal_approx(_set):
			_true = now
		t += delta
		var u := clampf(t / time, 0.0, 1.0)
		if u >= 1.0:
			thing.global_transform = _true
			thing = null
			set_process(false)
			return
		var e := 1.0 - pow(1.0 - u, 3.0)
		_set = from.interpolate_with(_true, e)
		thing.global_transform = _set
