extends SkeletonModifier3D
## The secret room guest's eye contact: now and then, whatever she's doing (her clip, a fidget,
## a sequence), she looks at a player in the room, her eyes first and her head after, and holds
## it a few seconds. Only while her own pose lets her: if her head (as her animation has it)
## turns too far from them or tips down, the look fades and the eye contact breaks, and she
## waits for the next one. A SkeletonModifier3D, last of hers (after the poser's gravity), so it
## turns her final pose each frame and is never in a key frame or a bake (the skeleton puts its
## poses back after its modifiers). Local only, like her clip: on each headset she picks from
## the players in the room, that headset's own player most often.
##
## Cost: while she's seen, a few vector sums a frame; while she looks, 4 bones turned (her neck,
## head and eyes). Off while she's hidden or paused for posing (secret_guest.gd sets active).

## Seconds between looks, and how long one lasts (random in each range): a look about every
## 4.5 s (the owner wanted twice as many as at first, every 8.5 s).
const GAP := Vector2(0.5, 1.5)
const HOLD := Vector2(2.5, 4.5)
## A look starts only if her head, as animated, is within START_TURN of the player and tipped
## down less than START_DOWN (the sine of its pitch); it breaks past BREAK_TURN or BREAK_DOWN.
const START_TURN := deg_to_rad(55.0)
const BREAK_TURN := deg_to_rad(75.0)
const START_DOWN := -0.34   # about 20 degrees down
const BREAK_DOWN := -0.42   # about 25 degrees down
## Her neck turns NECK_SHARE of the way (at most NECK_MAX rad), her head HEAD_SHARE of what's
## left (at most HEAD_MAX), her eyes the rest (at most EYE_MAX each).
const NECK_SHARE := 0.3
const NECK_MAX := 0.3
const HEAD_SHARE := 0.8
const HEAD_MAX := 0.6
const EYE_MAX := 0.4
## How fast her eyes and her head come round (and go back), weight per second.
const EYE_RATE := 6.0
const HEAD_RATE := 1.6
## How often "me" (this headset's player) is the one picked when others are in the room too.
const ME_FIRST := 0.6

## Her body (its +z is her front) and who she can look at: a Callable giving [[key, head
## position (world)]...], the players in the room (secret_guest.gd).
var body: Node3D
var people: Callable
## The Tune page's switch (1 on).
var eye_contact := 1.0

var _neck := -1
var _head := -1
var _eyes: Array[int] = []
var _rest := {}         # bone -> its global rest rotation
var _who: Variant = null
var _at := Vector3.ZERO  # where she's looking (world): the player's head, kept as the look fades
var _wait := 0.0
var _eye_w := 0.0
var _head_w := 0.0


## Finds her bones (sk: her skeleton; find: the poser's bone lookup, names without suffixes).
func setup(find: Callable) -> void:
	_neck = find.call("CC_Base_NeckTwist01")
	_head = find.call("CC_Base_Head")
	for e: String in ["CC_Base_L_Eye", "CC_Base_R_Eye"]:
		var b: int = find.call(e)
		if b >= 0:
			_eyes.append(b)
	var sk := get_skeleton()
	for b: int in [_neck, _head] + _eyes:
		if b >= 0:
			_rest[b] = sk.get_bone_global_rest(b).basis.get_rotation_quaternion()
	_wait = randf_range(1.0, GAP.y)


## Whether she's looking at someone now (tests, screenshots).
func looking() -> bool:
	return _who != null


## Who she's looking at (a key from people), or null.
func who() -> Variant:
	return _who


## Starts a look at once if she can (tests, screenshots); false if no one is where she can.
func look_now() -> bool:
	_wait = 0.0
	_who = null
	_think(0.0, true)
	return _who != null


func _process_modification() -> void:
	if _head < 0 or body == null or not people.is_valid():
		return
	var dt := get_process_delta_time()
	if eye_contact < 0.5:
		_who = null
	else:
		_think(dt, false)
	var on := 1.0 if _who != null else 0.0
	_eye_w = move_toward(_eye_w, on, dt * EYE_RATE)
	_head_w = move_toward(_head_w, on, dt * HEAD_RATE)
	if _eye_w <= 0.0 and _head_w <= 0.0:
		return
	var sk := get_skeleton()
	var to_sk := sk.global_transform.affine_inverse()
	var fwd := (to_sk.basis * body.global_basis.z).normalized()
	var at := to_sk * _at
	var hw := smoothstep(0.0, 1.0, _head_w)
	if _neck >= 0:
		_turn(sk, _neck, fwd, at, NECK_SHARE, NECK_MAX, hw)
	_turn(sk, _head, fwd, at, HEAD_SHARE, HEAD_MAX, hw)
	var ew := smoothstep(0.0, 1.0, _eye_w)
	for e in _eyes:
		_turn(sk, e, fwd, at, 1.0, EYE_MAX, ew)


## Who she looks at, and whether her pose still lets her.
func _think(dt: float, now: bool) -> void:
	_wait -= dt
	if _who == null and _wait > 0.0 and not now:
		return
	var sk := get_skeleton()
	var g := sk.global_transform
	var hp := sk.get_bone_global_pose(_head)
	var head := g * hp.origin
	# Where her head faces as her animation has it (before any look: this runs first).
	var fwd := (g.basis.inverse() * body.global_basis.z).normalized()
	var face := (g.basis * ((hp.basis.get_rotation_quaternion() * (_rest[_head] as Quaternion).inverse()) * fwd)).normalized()
	var list: Array = people.call()
	if _who != null:
		var p: Variant = null
		for e: Array in list:
			if typeof(e[0]) == typeof(_who) and e[0] == _who:
				p = e[1]
		if p == null or not _can(face, head, p, BREAK_TURN, BREAK_DOWN) or _wait <= 0.0:
			_who = null
			_wait = randf_range(GAP.x, GAP.y)
		else:
			_at = p
		return
	var ok := []
	for e: Array in list:
		if _can(face, head, e[1], START_TURN, START_DOWN):
			ok.append(e)
	if ok.is_empty():
		_wait = 0.5   # (no one she can look at just now: try again soon)
		return
	var pick: Array = ok[randi() % ok.size()]
	for e: Array in ok:
		if e[0] is String and (ok.size() == 1 or randf() < ME_FIRST):   # ("me"; others are peer ids)
			pick = e
	_who = pick[0]
	_at = pick[1]
	_wait = randf_range(HOLD.x, HOLD.y)


## Whether she can look from her head (facing face) at p without turning past turn or tipped
## down past down.
static func _can(face: Vector3, head: Vector3, p: Vector3, turn: float, down: float) -> bool:
	return face.y > down and face.angle_to(p - head) < turn


## Turns bone b (skeleton space) share of the way toward at (at most most rad), by weight w.
## fwd: her front at rest, the way the bone faces in her rest pose.
func _turn(sk: Skeleton3D, b: int, fwd: Vector3, at: Vector3, share: float, most: float, w: float) -> void:
	var g := sk.get_bone_global_pose(b)
	var gq := g.basis.get_rotation_quaternion()
	var cur := (gq * (_rest[b] as Quaternion).inverse()) * fwd
	var to := (at - g.origin).normalized()
	var ang := cur.angle_to(to)
	if ang < 0.001:
		return
	var q := Quaternion(cur.cross(to).normalized(), minf(ang * share, most) * w)
	var p := sk.get_bone_parent(b)
	var pq := sk.get_bone_global_pose(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	sk.set_bone_pose_rotation(b, (pq.inverse() * q * gq).normalized())
