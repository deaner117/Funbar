extends Node3D
## A human hand: the skinned Godot XR Tools hand mesh (CC0, see CREDITS.md) on the 26-joint
## OpenXR hand skeleton, smooth shaded in one flat skin colour, with a sleeve cuff in the
## player's colour over the open end at the wrist.
##
## It's posed three ways:
## - by a controller: `set_curl(grip, trigger)` curls the fingers round it (grip curls middle,
##   ring and little and the thumb a little, trigger the index);
## - by hand tracking: `pose_from_joints()` follows the tracked joints (finger directions only,
##   so the hand keeps its own proportions; it's scaled to the player's hand size);
## - by a friend's hand tracking: `apply_finger_code()` sets the bones `finger_code()` sent.
##
## On a controller the node sits where the old glove did (`hand.gd` GLOVE_OFFSET in aim space),
## palm turned in toward the grip. The mesh itself is under `root`, which tracking moves freely.

const Kit := preload("res://src/core/kit.gd")
const SCENES := [preload("res://models/hands/xrtools/hand_l.gltf"), preload("res://models/hands/xrtools/hand_r.gltf")]

## Light skin to start; more tones later (set_skin).
const SKIN := Color(0.95, 0.78, 0.66)
## Skeleton bones (the same order as the OpenXR joints, which add one: joint 0 is the palm).
const WRIST := 0
const THUMB := [1, 2, 3]
const FINGERS := [[6, 7, 8], [11, 12, 13], [16, 17, 18], [21, 22, 23]]   # index .. little
const TIPS := [4, 9, 14, 19, 24]
## The bones that move, in the order finger_code() sends them (each one's child is the next bone).
const MOVING := [1, 2, 3, 5, 6, 7, 8, 10, 11, 12, 13, 15, 16, 17, 18, 20, 21, 22, 23]
## Bend per joint for a full fist (radians): knuckle, middle, tip; and the thumb's.
const CURL := [1.45, 1.6, 1.1]
const THUMB_CURL := [0.35, 0.6, 0.7]
const REST := 0.18
## Where the palm's middle is in the mesh's own space (fingers -Z, thumb +Y).
const PALM_CENTRE := Vector3(0, -0.004, -0.03)
## finger_code(): radians per step, each axis-angle component in one byte.
const CODE_STEP := 1.0 / 40.0

var is_right := true
var skin_mat: StandardMaterial3D
var cuff_mat: StandardMaterial3D
## Holds the mesh; on a controller it keeps `_ctrl_pose`, tracking places it.
var root: Node3D
var skeleton: Skeleton3D
var tracked := false

var _ctrl_pose: Transform3D
var _rest_rot: Array[Quaternion] = []   # per bone, the rest rotation (local)
var _rest_glob: Array[Basis] = []       # per bone, the rest basis in skeleton space
var _child_dir: Array[Vector3] = []     # per bone, toward its child, in its own space
var _palm_n := Vector3.ZERO             # toward the palm, skeleton space
var _wrist_frame: Transform3D           # hand_frame() at rest, skeleton space
var _frame_sign := 1.0
var _rest_len := 0.0                    # wrist to middle fingertip along the bones
var _hand_scale := 1.0
var _grip := 0.0
var _trigger := 0.0
var _shown_grip := -1.0
var _shown_trigger := -1.0
var _targets := {}                      # bone -> Quaternion, eased toward (friends' hands)


func _init(right := true) -> void:
	is_right = right


func _ready() -> void:
	var s := 1.0 if is_right else -1.0
	skin_mat = StandardMaterial3D.new()
	skin_mat.albedo_color = SKIN
	skin_mat.roughness = 0.75
	cuff_mat = StandardMaterial3D.new()
	cuff_mat.albedo_color = Color(0.3, 0.55, 1.0)
	cuff_mat.roughness = 0.8

	root = Node3D.new()
	# The mesh's rest pose has the fingers along -Z and the thumb up (+Y), palm sideways. Roll it
	# a quarter turn so the back of the hand is up, then turn the palm in toward the grip with
	# the fingers a little down the controller; the palm's middle lands on this node.
	var b := Basis.from_euler(Vector3(-0.25, 0.0, -1.05 * s)) * Basis(Vector3.BACK, PI / 2.0 * s)
	_ctrl_pose = Transform3D(b, -(b * PALM_CENTRE))
	root.transform = _ctrl_pose
	add_child(root)
	var scene: Node3D = SCENES[1 if is_right else 0].instantiate()
	root.add_child(scene)
	skeleton = scene.find_children("*", "Skeleton3D", true, false)[0]
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = skin_mat
		mi.layers = Kit.VIS_ALL
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ap: AnimationPlayer in scene.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()
	_measure()

	# The mesh stops at the wrist (open, at z 0.026): the hand ends there, in a band in the
	# player's colour over the edge, its back closed by a shallow cap of the same colour.
	var c := Vector3(0.0035 * -s, -0.0025, 0.0)   # the wrist opening's middle
	var dome := SphereMesh.new()
	dome.radius = 1.0
	dome.height = 2.0
	dome.radial_segments = 20
	dome.rings = 8
	var cap := _mesh(dome, cuff_mat)
	cap.transform = Transform3D(Basis(Vector3(0.0255, 0, 0), Vector3(0, 0.035, 0), Vector3(0, 0, 0.01)), c + Vector3(0, 0, 0.027))
	var torus := TorusMesh.new()
	torus.inner_radius = 0.8
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 8
	var band := _mesh(torus, cuff_mat)
	band.transform = Transform3D(Basis(Vector3(0.029, 0, 0), Vector3(0, 0, 0.09), Vector3(0, -0.039, 0)), c + Vector3(0, 0, 0.027))
	set_curl(0.0, 0.0)


func _mesh(m: Mesh, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = material
	mi.layers = Kit.VIS_ALL
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi


## The rest pose, measured once: each bone's rest rotation and direction to its child, which way
## the palm faces, and the wrist joint's frame the OpenXR way (-Z toward the fingers, +Y out of
## the back of the hand).
func _measure() -> void:
	var sk := skeleton
	for b in sk.get_bone_count():
		_rest_rot.append(sk.get_bone_rest(b).basis.get_rotation_quaternion())
		var g := sk.get_bone_global_rest(b)
		_rest_glob.append(g.basis.orthonormalized())
		var ch := sk.get_bone_children(b)
		var d := Vector3(0, 1, 0)
		if ch.size() > 0:
			d = (g.basis.inverse() * (sk.get_bone_global_rest(ch[0]).origin - g.origin)).normalized()
		_child_dir.append(d)
	var w := _pos(WRIST)
	var up := (_pos(14) - w).normalized()
	var n := up.cross(_pos(21) - _pos(6)).normalized()
	if n.dot(_pos(4) - w) < 0.0:
		n = -n
	_palm_n = n
	# The hand's frame from the knuckles' positions alone (tracking is placed the same way, so
	# no runtime's joint axes are trusted); the sign that makes +Y the back of the hand.
	_frame_sign = 1.0
	if hand_frame(w, _pos(11), _pos(6), _pos(21), 1.0).y.dot(-n) < 0.0:
		_frame_sign = -1.0
	_wrist_frame = Transform3D(hand_frame(w, _pos(11), _pos(6), _pos(21), _frame_sign), w)
	_rest_len = _chain_len([_pos(0), _pos(10), _pos(11), _pos(12), _pos(13), _pos(14)])


## A hand's frame from its wrist, middle, index and little knuckles: -Z toward the middle
## knuckle, Y across the knuckles' line times `sgn` (made the back of the hand).
static func hand_frame(w: Vector3, mid: Vector3, idx: Vector3, lit: Vector3, sgn: float) -> Basis:
	var z := -(mid - w).normalized()
	var y := (idx - lit).cross(mid - w) * sgn
	y = (y - z * y.dot(z)).normalized()
	return Basis(y.cross(z), y, z)


## Which way the palm faces now (world space).
func palm_normal() -> Vector3:
	return (root.global_basis * _palm_n).normalized()


func _pos(b: int) -> Vector3:
	return skeleton.get_bone_global_rest(b).origin


static func _chain_len(pts: Array) -> float:
	var l := 0.0
	for i in pts.size() - 1:
		l += (pts[i + 1] as Vector3).distance_to(pts[i])
	return l


func set_cuff_color(c: Color) -> void:
	cuff_mat.albedo_color = c


func set_skin(c: Color) -> void:
	skin_mat.albedo_color = c


## The transform this node would need, on a controller, to show the hand where it is now: what
## friends are sent (their copy keeps `_ctrl_pose` under it).
func glove_transform() -> Transform3D:
	return root.global_transform.orthonormalized() * _ctrl_pose.affine_inverse()


## Back on a controller after hand tracking.
func use_controller_pose() -> void:
	if not tracked:
		return
	tracked = false
	root.top_level = false
	root.transform = _ctrl_pose
	_shown_grip = -1.0
	set_curl(_grip, _trigger)


## How far the index is curled round the trigger as shown (0..1; hand.gd starts the laser at its
## tip as it is at 0).
func index_curl() -> float:
	return maxf(_shown_trigger, 0.0)


## grip and trigger 0..1 (only re-poses when they change).
func set_curl(grip: float, trigger: float) -> void:
	_grip = clampf(grip, 0.0, 1.0)
	_trigger = clampf(trigger, 0.0, 1.0)
	if tracked or not skeleton:
		return
	if absf(_grip - _shown_grip) < 0.01 and absf(_trigger - _shown_trigger) < 0.01:
		return
	_shown_grip = _grip
	_shown_trigger = _trigger
	_targets.clear()
	for b in skeleton.get_bone_count():
		skeleton.set_bone_pose_rotation(b, _rest_rot[b])
	for i in 4:
		var c := REST + (1.0 - REST) * _grip
		if i == 0:
			c = REST * 0.6 + (0.85 - REST * 0.6) * _trigger   # the index curls round the trigger
		_curl_chain(FINGERS[i], [CURL[0] * c, CURL[1] * c, CURL[2] * c])
	var tc := 0.15 + 0.6 * _grip
	_curl_chain(THUMB, [THUMB_CURL[0] * tc, THUMB_CURL[1] * tc, THUMB_CURL[2] * tc])


## Bends each joint of a finger toward the palm, about the axis across the finger.
func _curl_chain(chain: Array, angles: Array) -> void:
	var b0: int = chain[0]
	var axis := (_pos(chain[1]) - _pos(b0)).normalized().cross(_palm_n).normalized()
	for j in chain.size():
		var b: int = chain[j]
		var local_axis := (_rest_glob[b].inverse() * axis).normalized()
		skeleton.set_bone_pose_rotation(b, _rest_rot[b] * Quaternion(local_axis, float(angles[j])))


## Poses the hand from tracked joints: `joints` is the 26 OpenXR joint transforms (palm first)
## in world space; only their positions are used. The hand's frame (hand_frame() of the tracked
## wrist and knuckles) goes where the mesh's is; each finger bone turns (from its parent, the
## shortest way) to point at the next tracked joint. (Trusting the runtime's wrist axes put the
## hand upside down on the Quest.)
func pose_from_joints(joints: Array) -> void:
	tracked = true
	_targets.clear()
	var wp := (joints[XRHandTracker.HAND_JOINT_WRIST] as Transform3D).origin
	var jw := Transform3D(hand_frame(wp, (joints[12] as Transform3D).origin, (joints[7] as Transform3D).origin,
		(joints[22] as Transform3D).origin, _frame_sign), wp)
	# The player's hand size, against the mesh's (smoothed; trackers wobble).
	var pts := [jw.origin]
	for j in [11, 12, 13, 14, 15]:
		pts.append((joints[j] as Transform3D).origin)
	var ratio := clampf(_chain_len(pts) / _rest_len, 0.8, 1.25)
	_hand_scale = lerpf(_hand_scale, ratio, 0.05)
	var t := Transform3D(jw.basis.orthonormalized().scaled(Vector3.ONE * _hand_scale), jw.origin) * _wrist_frame.affine_inverse()
	# Placed in world space: the controller node above may still move after this, this frame.
	root.top_level = true
	root.global_transform = t
	var inv := t.affine_inverse()
	var glob: Array[Basis] = []
	glob.resize(skeleton.get_bone_count())
	glob[WRIST] = _rest_glob[WRIST]
	for b in skeleton.get_bone_count():
		if b == WRIST:
			continue
		var p := skeleton.get_bone_parent(b)
		var g0: Basis = glob[p] * Basis(_rest_rot[b])
		if b in MOVING:
			var d := inv * (joints[b + 2] as Transform3D).origin - inv * (joints[b + 1] as Transform3D).origin
			var u := g0 * _child_dir[b]
			if d.length_squared() > 1e-8:
				g0 = Basis(Quaternion(u.normalized(), d.normalized())) * g0
		glob[b] = g0.orthonormalized()
		skeleton.set_bone_pose_rotation(b, (glob[p].inverse() * glob[b]).get_rotation_quaternion())


## The moving bones' rotations (from rest, as axis * angle), three bytes each, in base64: what
## friends are sent while this hand is tracked.
func finger_code() -> String:
	var bytes := PackedByteArray()
	for b: int in MOVING:
		var q := _rest_rot[b].inverse() * skeleton.get_bone_pose_rotation(b)
		if q.w < 0.0:
			q = -q
		var v := Vector3.ZERO
		var a := q.get_angle()
		if a > 0.0001:
			v = q.get_axis() * a
		for k in 3:
			bytes.append(clampi(roundi(v[k] / CODE_STEP) + 128, 0, 255))
	return Marshalls.raw_to_base64(bytes)


## A friend's tracked hand: eases the bones toward what `finger_code()` sent.
func apply_finger_code(code: String) -> void:
	var bytes := Marshalls.base64_to_raw(code)
	if bytes.size() != MOVING.size() * 3:
		return
	tracked = false
	_shown_grip = -1.0   # a later set_curl re-poses
	for i in MOVING.size():
		var v := Vector3(bytes[i * 3] - 128, bytes[i * 3 + 1] - 128, bytes[i * 3 + 2] - 128) * CODE_STEP
		var q := Quaternion.IDENTITY
		if v.length() > 0.0001:
			q = Quaternion(v.normalized(), v.length())
		_targets[MOVING[i]] = _rest_rot[MOVING[i]] * q


func _process(delta: float) -> void:
	if _targets.is_empty():
		return
	var k := 1.0 - exp(-18.0 * delta)
	for b: int in _targets:
		skeleton.set_bone_pose_rotation(b, skeleton.get_bone_pose_rotation(b).slerp(_targets[b], k))
