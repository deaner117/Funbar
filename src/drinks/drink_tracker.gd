extends Node
## Real things held in bare hands, seen by the headset's front camera: the core shared by the
## mansion (real_drinks.gd) and the Detect Test (detect_test/detect_test.gd). Nothing here
## draws; the host calls update(delta) once a frame and listens to `changed`. See
## docs/DETECT_TEST.md for how to teach it, train a model and tune it.
##
## - The CamDetect Android plugin (detect_test/android_plugin) opens a passthrough camera and runs
##   MediaPipe's EfficientDet-Lite0 (80 COCO classes) a few times a second, and compares the crop
##   around each hand with what you taught it (or with a model trained on the laptop).
## - Each tracked hand's palm is projected into that camera image (the camera's pose on the
##   headset and its lens intrinsics come from Camera2); the crops around the hands go to the
##   plugin.
## - A phone or drink box over a closed hand votes for a shape; which drink comes from the
##   taught/trained match. Two votes in the last five results attach it.
## - It stays held (sticky) until the tracked hand is seen open for OPEN_RELEASE_S, or that hand
##   picks up a controller. Losing hand tracking (at your mouth, below the cameras) never lets go.

## Hand `hand` (0 left, 1 right) now holds `kind` ("" = let go), and why.
signal changed(hand: int, kind: String, why: String)
## Every detection result from the plugin (parsed), after the votes.
signal detected(result: Dictionary)

const HandModel := preload("res://src/player/hand_model.gd")
const Shapes := preload("res://src/drinks/drink_shapes.gd")

# OpenXR hand joints (XRHandTracker.HandJoint).
const J_PALM := 0
const J_WRIST := 1
const J_INDEX_PROX := 7
const J_INDEX_TIP := 10
const J_MIDDLE_PROX := 12
const J_LITTLE_PROX := 22
## Middle, ring and little fingers: knuckle (proximal), intermediate, distal, tip.
const J_CURL_FINGERS := [[12, 13, 14, 15], [17, 18, 19, 20], [22, 23, 24, 25]]

## Detector label -> what it tells us. COCO has no "can", and calls cans, cups and glasses
## bottle, cup, wine glass or vase more or less at random, so those only mean "a drink"; which
## drink comes from what you taught it (the Teach buttons), else DRINK_FALLBACK.
const LABEL_GROUP := {"bottle": "drink", "cup": "drink", "wine glass": "drink", "vase": "drink",
	"cell phone": "phone", "remote": "phone"}
const DRINK_FALLBACK := {"bottle": "can", "cup": "cup", "wine glass": "glass", "vase": "glass"}
## Taught labels that are shapes (the "none" label is an empty hand, taught so a bare fist
## doesn't look like a can).
const TAUGHT_SHAPES := ["can", "cup", "glass"]
## A taught label counts when its similarity (0..1) is at least EMB_MIN and beats the runner-up
## by EMB_MARGIN. Without a detector box near the hand it needs EMB_SOLO (the detector often
## loses a can your hand covers).
const EMB_MIN := 0.55
const EMB_MARGIN := 0.03
const EMB_SOLO := 0.75
const TEACH_SAMPLES := 40        # crops saved per Teach press (one per result: 4 s at 100 ms, 8 s at 200)

## Grip (0 open .. 1 fist) comes from how straight the middle, ring and little fingers are: each
## finger's knuckle-to-tip distance over its length (STRAIGHT_OPEN about 1 for a flat finger,
## about 0.75 wrapped round a can, 0.3-0.5 in a fist), mapped so STRAIGHT_OPEN is 0 and
## STRAIGHT_OPEN - STRAIGHT_RANGE is 1. (The old fingertip-to-palm distance read a hand round a
## can as open.) The log ("grip") shows both numbers, for tuning.
const STRAIGHT_OPEN := 0.95
const STRAIGHT_RANGE := 0.35
## Hand closed enough to be holding something, and open enough to let go (a can reads about 0.6).
const GRIP_HOLD := 0.3
const GRIP_RELEASE := 0.12
const OPEN_RELEASE_S := 0.6      # open this long to drop the shape
## Hand tracking lost (often, with the hand at your mouth): the shape stays held regardless, but
## is only drawn where the hand was last seen for this long.
const LOST_SHOW_S := 1.0
const CONTROLLER_RELEASE_S := 1.0  # a controller in the hand this long: it isn't holding a drink
const VOTES := 5                 # results remembered per hand
const ATTACH_VOTES := 2
const SWITCH_VOTES := 3
## Where the held thing's middle is, ahead of the palm joint (toward the palm side), for projecting
## into the camera image and for the crop around the hand.
const OBJECT_OFFSET := 0.045
const ROI_SIZE_M := 0.26         # crop size around the hand, metres at the hand's distance
const INTERVALS := [200, 100, 333]
const POSE_FIX_NAMES := ["lens", "lens*flip", "lens inverse", "ignore rot"]


class HandState:
	var right := false
	var id := "L"
	var tracked := false
	var joints: Array = []        # 26 Transform3D, world space
	var grip := 0.0
	var straight := 1.0           # finger straightness that grip comes from (see STRAIGHT_OPEN)
	var obj_point := Vector3.ZERO # where a held thing would be (world)
	var uv := Vector2(-1, -1)     # obj_point in the camera image (normalized), x < 0 = not in view
	var depth := 0.0
	var roi := Rect2()
	var votes: Array = []
	var seen_label := ""
	var seen_score := 0.0
	var emb := {}                 # nearest taught labels for this hand's crop: {l, s, l2, s2, src}
	var why := ""                 # what the last vote was based on
	var shape := ""               # attached shape
	var open_time := 0.0
	var lost_time := 0.0
	var controller_time := 0.0


var origin: Node3D
var camera: Node3D
var controllers: Array = []      # XRController3D per hand (left, right)
var log_prefix := "DT: "
var hands: Array[HandState] = []

var cam: Object                  # the CamDetect singleton (null on the desktop, or without the plugin)
var cameras: Array = []
var cam_info := {}
var cam_position := 0            # 0 left camera, 1 right
var want_camera := true
var running := false
var crop := false
var pose_fix := 2                # "lens inverse": what lined up on the Quest 3 (2026-12-05)
var interval_idx := 0
var gpu := false
var use_model := true            # the trained model (when the APK has one) rather than the taught examples
var preview_every := 0           # send a preview image every N results (0: none)

var img_size := Vector2(1280, 960)
var fx := 0.0
var fy := 0.0
var cx := 0.0
var cy := 0.0
var lens_t := Vector3.ZERO
var lens_q := Quaternion.IDENTITY

var last_det := {}
var last_status := "starting"
var results := 0
var _perm_timer := 0.0
var _roi_timer := 0.0
var _log_timer := 1.0


## `controller_nodes`: the XRController3D of each hand (left, right), to tell a held controller
## from a bare hand.
func setup(p_origin: Node3D, p_camera: Node3D, controller_nodes: Array, prefix := "DT: ") -> void:
	origin = p_origin
	camera = p_camera
	controllers = controller_nodes
	log_prefix = prefix
	hands.clear()
	for i in 2:
		var h := HandState.new()
		h.right = i == 1
		h.id = "R" if h.right else "L"
		hands.append(h)
	_init_camera()
	_compute_lens()


func has_plugin() -> bool:
	return cam != null


## Camera on or off. Off stops the camera and detection; what's held stays held (clear() drops it).
func set_camera_on(on: bool) -> void:
	want_camera = on
	if not on:
		_stop_camera()
	_perm_timer = 0.0


## Lets go of everything.
func clear(why := "cleared") -> void:
	for i in hands.size():
		if hands[i].shape != "":
			_detach(i, why)


func set_interval(idx: int) -> void:
	interval_idx = idx % INTERVALS.size()
	if cam:
		cam.setOptions(JSON.stringify({"interval_ms": INTERVALS[interval_idx]}))


func set_gpu(on: bool) -> void:
	gpu = on
	if cam:
		cam.setOptions(JSON.stringify({"delegate": "gpu" if gpu else "cpu"}))


func set_use_model(on: bool) -> void:
	use_model = on
	if cam:
		cam.setOptions(JSON.stringify({"match": "model" if use_model else "taught"}))


## Uses the other front camera (restarts it).
func switch_camera() -> void:
	cam_position = 1 - cam_position
	if running:
		_stop_camera()   # update() starts it again with the other camera


func set_crop(on: bool) -> void:
	crop = on
	_roi_timer = 0.0


func forget() -> void:
	if cam:
		cam.forget()


## Saves the next TEACH_SAMPLES crops of hand `i` as `label`. Returns "" when it started, else why
## it couldn't.
func teach(label: String, i: int) -> String:
	var h := hands[i]
	if cam == null or not running:
		return "teach: the camera isn't running"
	if not h.tracked or h.uv.x < 0.0:
		return "teach %s: hold it in your %s hand, in the camera's view" % [label, "right" if h.right else "left"]
	cam.teach(JSON.stringify({"label": label, "roi": h.id, "samples": TEACH_SAMPLES}))
	print(log_prefix, "teach %s from the %s hand" % [label, "right" if h.right else "left"])
	return ""


func has_trained_model() -> bool:
	return not (last_det.get("model_labels", []) as Array).is_empty()


## Meta's "simultaneous hands and controllers": a controller in one hand and the other hand
## tracked bare (to hold a drink). The extension has to be on in project.godot
## (openxr/extensions/meta/simultaneous_hands_and_controllers, for the detect_test and
## real_drinks features) and then resumed once the session runs. Returns whether it's now on.
static func set_hands_and_controllers(on: bool, prefix: String) -> bool:
	const EXT := "OpenXRMetaSimultaneousHandsAndControllersExtension"
	var ext: Object = Engine.get_singleton(EXT) if Engine.has_singleton(EXT) else null
	if ext == null and ClassDB.class_exists(EXT) and ClassDB.class_has_method(EXT, "get_singleton"):
		ext = ClassDB.class_call_static(EXT, "get_singleton")
	if ext == null:
		print(prefix, "hands+controllers: extension not found")
		return false
	if not ext.call("is_simultaneous_hands_and_controllers_supported"):
		print(prefix, "hands+controllers: not supported here")
		return false
	if on:
		ext.call("resume_simultaneous_hands_and_controllers_tracking")
		print(prefix, "hands+controllers: on (a controller in one hand, the other hand bare)")
	else:
		ext.call("pause_simultaneous_hands_and_controllers_tracking")
		print(prefix, "hands+controllers: off")
	return on


# ---------------------------------------------------------------- per frame

func update(delta: float) -> void:
	# Start the camera once there's permission (and again after it was switched).
	if cam and want_camera and not running:
		_perm_timer -= delta
		if _perm_timer <= 0.0:
			_perm_timer = 1.0
			if cam.hasCameraPermission():
				_start_camera()
	for i in hands.size():
		_update_hand(i, delta)
	_roi_timer -= delta
	if cam and running and _roi_timer <= 0.0:
		_roi_timer = 0.1
		_send_rois()
	# Once a second while the camera runs: the cost, and each tracked hand's grip (for tuning
	# GRIP_* and STRAIGHT_*).
	_log_timer -= delta
	if _log_timer <= 0.0 and running:
		_log_timer = 1.0
		print(log_prefix, "perf app %d fps, process %.1f ms, camera %.0f fps, detect %d ms, match %d ms" % [Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, float(last_det.get("fps", 0.0)), int(last_det.get("ms", 0)), int(last_det.get("emb_ms", 0))])
		for h in hands:
			if h.tracked:
				print(log_prefix, "grip %s %.2f (straight %.2f)%s" % [h.id, h.grip, h.straight, " HOLD " + h.shape if h.shape != "" else ""])


func _update_hand(i: int, delta: float) -> void:
	var h := hands[i]
	var t := XRServer.get_tracker(&"/user/hand_tracker/right" if h.right else &"/user/hand_tracker/left") as XRHandTracker
	var need := XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID
	h.tracked = t != null and t.has_tracking_data and t.hand_tracking_source != XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER \
		and (t.get_hand_joint_flags(J_WRIST) & need) == need and (t.get_hand_joint_flags(J_PALM) & need) == need
	if h.tracked:
		var ox := origin.global_transform
		h.joints.resize(XRHandTracker.HAND_JOINT_MAX)
		for j in XRHandTracker.HAND_JOINT_MAX:
			h.joints[j] = ox * t.get_hand_joint_transform(j)
		var palm: Vector3 = h.joints[J_PALM].origin
		h.straight = _straightness(h)
		h.grip = clampf((STRAIGHT_OPEN - h.straight) / STRAIGHT_RANGE, 0.0, 1.0)
		var f := hand_frame(i)
		h.obj_point = palm - f.basis.y * OBJECT_OFFSET
		var p := project(h.obj_point)
		h.depth = p.z
		if p.z > 0.0 and p.x > -0.1 and p.x < 1.1 and p.y > -0.1 and p.y < 1.1:
			h.uv = Vector2(p.x, p.y)
			var half := Vector2(fx, fy) * ROI_SIZE_M / p.z / img_size / 2.0
			half = half.clamp(Vector2(0.05, 0.05), Vector2(0.4, 0.4))
			h.roi = Rect2(h.uv - half, half * 2.0)
		else:
			h.uv = Vector2(-1, -1)
			h.roi = Rect2()
		h.lost_time = 0.0
		h.controller_time = 0.0
		if h.shape != "":
			if h.grip < GRIP_RELEASE:
				h.open_time += delta
				if h.open_time > OPEN_RELEASE_S:
					_detach(i, "hand opened")
			else:
				h.open_time = 0.0
	else:
		h.uv = Vector2(-1, -1)
		# Losing hand tracking never lets go (it often happens with the hand at your mouth): the
		# drink stays held, hidden after LOST_SHOW_S, until the tracked hand is seen open. Only
		# picking up a controller with that hand lets go of it.
		if h.shape != "":
			h.lost_time += delta
			if holds_controller(i):
				h.controller_time += delta
				if h.controller_time > CONTROLLER_RELEASE_S:
					_detach(i, "controller in that hand")
			else:
				h.controller_time = 0.0


## Whether hand `i` holds a real controller (not a bare hand, nor a lost one): the hand tracker
## says its data comes from a controller, or the controller tracker is tracked with a
## controller's interaction profile (Touch, not hand interaction).
func holds_controller(i: int) -> bool:
	var right := i == 1
	var t := XRServer.get_tracker(&"/user/hand_tracker/right" if right else &"/user/hand_tracker/left") as XRHandTracker
	if t != null and t.has_tracking_data and t.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER:
		return true
	if i >= controllers.size() or controllers[i] == null:
		return false
	var ctrl := controllers[i] as XRController3D
	var c := XRServer.get_tracker(ctrl.tracker) as XRPositionalTracker
	if c == null or not ctrl.get_has_tracking_data():
		return false
	var p := str(c.profile).to_lower()
	return p.contains("controller") and not p.contains("hand")


## Whether the shape in hand `i` should be drawn: the hand is tracked, or was a moment ago.
func shape_visible(i: int) -> bool:
	return hands[i].tracked or hands[i].lost_time < LOST_SHOW_S


## How straight the middle, ring and little fingers are on average: knuckle-to-tip distance over
## the finger's length along its joints (1 flat, smaller as they curl).
func _straightness(h: HandState) -> float:
	var sum := 0.0
	for f: Array in J_CURL_FINGERS:
		var length := 0.0
		for k in 3:
			length += (h.joints[f[k]] as Transform3D).origin.distance_to((h.joints[f[k + 1]] as Transform3D).origin)
		var chord := (h.joints[f[0]] as Transform3D).origin.distance_to((h.joints[f[3]] as Transform3D).origin)
		sum += chord / maxf(length, 0.001)
	return sum / J_CURL_FINGERS.size()


## Hand `i`'s frame from its last tracked joints (see frame_of).
func hand_frame(i: int) -> Transform3D:
	return frame_of(hands[i].joints, hands[i].right)


## Where a held shape sits in hand `i` (world), from its last tracked joints (see held_of).
func held_transform(i: int, kind: String) -> Transform3D:
	return held_of(hands[i].joints, hands[i].right, kind)


## A hand's frame from its 26 joints' positions (world; the Quest's joint orientations aren't
## used, see HANDOFF "Hands"): -Z toward the fingers, +Y the back of the hand, origin at the
## palm joint.
static func frame_of(joints: Array, right: bool) -> Transform3D:
	var w: Vector3 = joints[J_WRIST].origin
	var b := HandModel.hand_frame(w, joints[J_MIDDLE_PROX].origin, joints[J_INDEX_PROX].origin,
		joints[J_LITTLE_PROX].origin, -1.0 if right else 1.0)
	return Transform3D(b, joints[J_PALM].origin)


## Where a held `kind` sits in a hand with these 26 joints (world). Can and cup: across the palm,
## the top toward the index finger and thumb. Phone: its back on the palm, long side along the
## fingers. Identity when there are no joints.
static func held_of(joints: Array, right: bool, kind: String) -> Transform3D:
	if joints.size() < XRHandTracker.HAND_JOINT_MAX:
		return Transform3D.IDENTITY
	var f := frame_of(joints, right)
	var up := f.basis.y                 # back of the hand
	var fwd := -f.basis.z               # toward the fingers
	var across: Vector3 = (joints[J_INDEX_PROX].origin - joints[J_LITTLE_PROX].origin)
	across = (across - fwd * across.dot(fwd) - up * across.dot(up)).normalized()
	var palm := f.origin
	match kind:
		"phone":
			var z := -up                     # screen faces the way the palm does
			var y := fwd
			return Transform3D(Basis(y.cross(z), y, z), palm - up * 0.018 + fwd * 0.02)
		"cup", "glass":
			var y2 := across
			var z2 := up
			return Transform3D(Basis(y2.cross(z2), y2, z2), palm - up * (0.040 + 0.02) + across * 0.01)
	var y3 := across
	var z3 := up
	return Transform3D(Basis(y3.cross(z3), y3, z3), palm - up * (Shapes.CAN_R + 0.02) + across * 0.01)


# ---------------------------------------------------------------- camera plugin

func _init_camera() -> void:
	if not Engine.has_singleton("CamDetect"):
		last_status = "no CamDetect plugin (desktop, or the APK was built without it)"
		print(log_prefix, last_status)
		return
	cam = Engine.get_singleton("CamDetect")
	cam.connect("status", _on_cam_status)
	cam.connect("detections", _on_detections)
	var list: String = cam.listCameras()
	print(log_prefix, "cameras: ", list)
	var parsed: Variant = JSON.parse_string(list)
	if parsed is Array:
		cameras = parsed
	if want_camera and not cam.hasCameraPermission():
		cam.requestCameraPermission()
		last_status = "asking for camera permission"


## Asks for the camera permission if it isn't granted yet (the first time the camera is wanted).
func request_permission() -> void:
	if cam and not cam.hasCameraPermission():
		cam.requestCameraPermission()
		last_status = "asking for camera permission"


func _pick_camera(position_wanted: int) -> Dictionary:
	var any := {}
	for c: Variant in cameras:
		if c is Dictionary and int(c.get("source", -1)) == 0:
			if int(c.get("position", -1)) == position_wanted:
				return c
			if any.is_empty():
				any = c
	if any.is_empty() and not cameras.is_empty() and cameras[0] is Dictionary:
		any = cameras[0]
	return any


func _start_camera() -> void:
	if cam == null:
		return
	cam_info = _pick_camera(cam_position)
	var w := 1280
	var h := 960
	var sizes: Array = cam_info.get("sizes", [])
	if not sizes.has("1280x960") and not sizes.is_empty():
		var parts := str(sizes[0]).split("x")
		w = int(parts[0])
		h = int(parts[1])
	img_size = Vector2(w, h)
	_compute_lens()
	var cfg := {
		"camera_id": str(cam_info.get("id", "")), "position": cam_position, "width": w, "height": h,
		"interval_ms": INTERVALS[interval_idx], "score": 0.3, "max_results": 8,
		"preview_every": preview_every, "preview_w": 400, "delegate": "gpu" if gpu else "cpu",
		"match": "model" if use_model else "taught",
	}
	running = cam.start(JSON.stringify(cfg))
	print(log_prefix, "start camera %s -> %s" % [JSON.stringify(cfg), running])


func _stop_camera() -> void:
	if cam and running:
		cam.stop()
	running = false


## The camera's intrinsics for the image size used, and its pose on the headset.
func _compute_lens() -> void:
	var t: Array = cam_info.get("pose_t", [0.0, 0.0, 0.0])
	var r: Array = cam_info.get("pose_r", [0.0, 0.0, 0.0, 1.0])
	if t.size() >= 3:
		lens_t = Vector3(t[0], t[1], t[2])
	if r.size() >= 4:
		lens_q = Quaternion(r[0], r[1], r[2], r[3]).normalized()
	var intr: Array = cam_info.get("intr", [])
	var w := img_size.x
	var h := img_size.y
	if intr.size() >= 4 and float(intr[0]) > 1.0:
		# Intrinsics are for the sensor's (pre-correction) active array; the stream is that area
		# centre-cropped to the output's aspect and scaled.
		var a: Array = cam_info.get("pre", cam_info.get("active", [0, 0, w, h]))
		var sensor := Vector2(float(a[2]) - float(a[0]), float(a[3]) - float(a[1]))
		var s := maxf(w / sensor.x, h / sensor.y)
		fx = float(intr[0]) * s
		fy = float(intr[1]) * s
		cx = (float(intr[2]) - sensor.x / 2.0) * s + w / 2.0
		cy = (float(intr[3]) - sensor.y / 2.0) * s + h / 2.0
	else:
		fx = w * 0.6   # a guess (about 80 degrees across) if the camera gives none
		fy = fx
		cx = w / 2.0
		cy = h / 2.0
	if cam:
		print(log_prefix, "lens t=%s q=%s ref=%s f=(%.1f, %.1f) c=(%.1f, %.1f) img=%s" % [lens_t, lens_q,
			cam_info.get("pose_ref", "?"), fx, fy, cx, cy, img_size])


func _lens_basis() -> Basis:
	match pose_fix:
		0:
			return Basis(lens_q)   # Camera2 optical frame: +X right, +Y down, +Z forward
		1:
			return Basis(lens_q) * Basis(Vector3.RIGHT, PI)
		2:
			return Basis(lens_q).inverse()
	return Basis(Vector3.RIGHT, PI)   # looking straight ahead from the head


## A world point in the camera image: normalized (0..1) uv in x, y and depth in z; z <= 0 when
## it's behind the camera.
func project(p: Vector3) -> Vector3:
	var cam_xf := camera.global_transform * Transform3D(_lens_basis(), lens_t)
	var c := cam_xf.affine_inverse() * p
	if c.z < 0.03:
		return Vector3(-1, -1, 0)
	return Vector3((fx * c.x / c.z + cx) / img_size.x, (fy * c.y / c.z + cy) / img_size.y, c.z)


func _on_cam_status(msg: String) -> void:
	last_status = msg
	print(log_prefix, "camera: ", msg)


func _on_detections(json: String) -> void:
	var d: Variant = JSON.parse_string(json)
	if not d is Dictionary:
		return
	last_det = d
	results += 1
	var dets: Array = d.get("dets", [])
	for h in hands:
		h.emb = {}
		for e: Variant in d.get("emb", []):
			if e is Dictionary and str(e.get("roi", "")) == h.id:
				h.emb = e
	for i in hands.size():
		_vote(i, dets)
	detected.emit(d)


func _send_rois() -> void:
	var list := []   # always sent: the plugin compares them to what was taught
	for h in hands:
		if h.tracked and h.uv.x >= 0.0 and h.roi.size.x > 0.0:
			list.append({"id": h.id, "x": h.roi.position.x, "y": h.roi.position.y, "w": h.roi.size.x, "h": h.roi.size.y})
	cam.setRois(JSON.stringify({"crop": crop, "rois": list}))


# ---------------------------------------------------------------- votes

## One result's vote for hand `i`: the best phone or drink box over the hand (detector), then for
## a drink which one, from what was taught (the embedder) or else the box's label. With no box, a
## very close match to something taught still votes (EMB_SOLO).
func _vote(i: int, dets: Array) -> void:
	var h := hands[i]
	var group := ""
	var best_label := ""
	var best_score := 0.0
	if h.tracked and h.uv.x >= 0.0:
		for e: Variant in dets:
			if not e is Dictionary:
				continue
			var g: String = LABEL_GROUP.get(e.get("l", ""), "")
			if g == "":
				continue
			var roi_id := str(e.get("roi", ""))
			if roi_id != "" and roi_id != h.id:
				continue
			var r := Rect2(float(e.x), float(e.y), float(e.w), float(e.h))
			if r.grow(maxf(r.size.x, r.size.y) * 0.5 + 0.03).has_point(h.uv) and float(e.s) > best_score:
				group = g
				best_label = str(e.l)
				best_score = float(e.s)
	var taught := _taught_shape(h, EMB_MIN)
	var best := ""
	h.why = ""
	if group == "phone":
		best = "phone"
		h.why = "box %s" % best_label
	elif group == "drink":
		best = taught if taught != "" else str(DRINK_FALLBACK.get(best_label, "can"))
		h.why = "box %s + taught %s" % [best_label, taught] if taught != "" else "box %s" % best_label
	elif h.tracked and h.uv.x >= 0.0:
		best = _taught_shape(h, EMB_SOLO)
		if best != "":
			h.why = "taught only"
	h.votes.push_back(best if h.grip >= GRIP_HOLD else "")
	while h.votes.size() > VOTES:
		h.votes.pop_front()
	h.seen_label = best_label
	h.seen_score = best_score
	var counts := {}
	for v: String in h.votes:
		if v != "":
			counts[v] = int(counts.get(v, 0)) + 1
	var top := ""
	var n := 0
	for k: String in counts:
		if int(counts[k]) > n:
			top = k
			n = int(counts[k])
	if h.shape == "" and n >= ATTACH_VOTES:
		_attach(i, top, best_label)
	elif h.shape != "" and top != "" and top != h.shape and n >= SWITCH_VOTES:
		_attach(i, top, best_label)


## The taught shape this hand's crop is nearest to, if it's at least `min_sim` similar and beats
## the runner-up by EMB_MARGIN; "" otherwise (or when the nearest is the empty hand).
func _taught_shape(h: HandState, min_sim: float) -> String:
	var l := str(h.emb.get("l", ""))
	var s := float(h.emb.get("s", 0.0))
	var s2 := float(h.emb.get("s2", 0.0))
	if l in TAUGHT_SHAPES and s >= min_sim and s - s2 >= EMB_MARGIN:
		return l
	return ""


func _attach(i: int, kind: String, label: String) -> void:
	var h := hands[i]
	h.shape = kind
	h.open_time = 0.0
	print(log_prefix, "HOLD %s hand -> %s (box \"%s\", %s, taught nearest %s)" % [h.id, kind, label, h.why, emb_text(i)])
	changed.emit(i, kind, h.why)


## The nearest taught (or model) labels for hand `i`'s crop, for logs and readouts.
func emb_text(i: int) -> String:
	var h := hands[i]
	if h.emb.is_empty():
		return "-"
	var s := "%s %.2f" % [h.emb.get("l", "?"), float(h.emb.get("s", 0))]
	if h.emb.has("l2"):
		s += " / %s %.2f" % [h.emb.get("l2", "?"), float(h.emb.get("s2", 0))]
	return s + " (%s)" % h.emb.get("src", "?")


func _detach(i: int, why: String) -> void:
	var h := hands[i]
	print(log_prefix, "DROP %s hand %s (%s, grip %.2f, straight %.2f)" % [h.id, h.shape, why, h.grip, h.straight])
	h.shape = ""
	h.votes.clear()
	h.open_time = 0.0
	h.lost_time = 0.0
	h.controller_time = 0.0
	changed.emit(i, "", why)
