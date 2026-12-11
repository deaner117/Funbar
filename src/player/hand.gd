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
## The headset's own aim ray for hands (the hand interaction profile) points the laser; if the
## runtime gives none, a ray from the shoulder through the pinch does.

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
const J_INDEX_TIP := 10
const J_OTHER_TIPS := [15, 20, 25]   # middle, ring, little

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
	_laser.rotation.x = -PI / 2
	_laser.visible = false
	add_child(_laser)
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


func _physics_process(_delta: float) -> void:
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
		elif hand_tracked:
			if _palm_to_face() and _hand_menu_ok():
				menu_pressed.emit()
			else:
				_start_drag()
	elif _trigger and t < LET_GO:
		_trigger = false
		_slider = null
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

	_update_laser()


func _update_laser() -> void:
	_hover = null
	if _slider and (not is_instance_valid(_slider) or not _slider.is_visible_in_tree()):
		_slider = null
	if _slider:
		# Dragging a slider: the laser goes on to where it meets the slider's plane, even off its
		# ends (the value just stops there).
		var n := _slider.global_basis.z
		var dir := -global_transform.basis.z
		var den := dir.dot(n)
		if absf(den) > 0.05:
			var at := global_position + dir * ((_slider.global_position - global_position).dot(n) / den)
			_slider.drag_to(at)
			_show_laser(at)
			return
	var hit := {}
	if held == null and not _drag and is_tracked():
		var from := global_position
		var to := from - global_transform.basis.z * RAY_LENGTH
		var q := PhysicsRayQueryParameters3D.create(from, to, Kit.LAYER_UI)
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


func _show_laser(to: Vector3) -> void:
	var length := global_position.distance_to(to)
	_laser.visible = true
	_laser.scale = Vector3(1, length, 1)
	_laser.position = Vector3(0, 0, -length / 2.0)
	_dot.visible = true
	_dot.global_position = to
