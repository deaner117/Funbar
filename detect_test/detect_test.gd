extends Node3D
## Detect Test: can the Quest's front cameras spot a can, phone or cup in your hand, and can we
## put a matching model in your virtual hand? A separate APK ("Detect Test",
## com.homebrew.hangoutmansion.detecttest) built by build_detect.ps1; the mansion is untouched.
## See docs/DETECT_TEST.md for what to try and what the readout means.
##
## Pieces:
## - The CamDetect Android plugin (detect_test/android_plugin) opens a passthrough camera and
##   runs MediaPipe's EfficientDet-Lite0 (80 COCO classes) a few times a second. It sends boxes
##   (normalized image coordinates) and a small preview image.
## - Here each tracked hand's palm is projected into that camera image (the camera's pose on the
##   headset and its lens intrinsics come from Camera2). A phone or drink box over your hand,
##   with the hand closed, votes for a shape; which drink comes from comparing the crop around
##   your hand with the things you taught it in the headset (Teach buttons, kept on the Quest
##   between launches). Two votes in the last five results attach it. It stays attached
##   (sticky) until the hand opens for a moment, so it survives the can leaving the cameras'
##   view while you drink.
## - Three views test whether the camera works without visible passthrough: VR (opaque blend),
##   Hidden (passthrough on, but a closed room covers it) and MR (passthrough visible).

const Kit := preload("res://kit.gd")
const HandModel := preload("res://hand_model.gd")
const Shapes := preload("res://detect_test/dt_shapes.gd")
const DtPanel := preload("res://detect_test/dt_panel.gd")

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
## can as open.) Readout and log ("DT: grip") show both numbers, for tuning.
const STRAIGHT_OPEN := 0.95
const STRAIGHT_RANGE := 0.35
## Hand closed enough to be holding something, and open enough to let go (a can reads about 0.6).
const GRIP_HOLD := 0.3
const GRIP_RELEASE := 0.12
const OPEN_RELEASE_S := 0.6      # open this long to drop the shape
const LOST_KEEP_S := 5.0         # hand tracking lost (often, with the hand at your mouth): keep the shape this long
const VOTES := 5                 # results remembered per hand
const ATTACH_VOTES := 2
const SWITCH_VOTES := 3
## Where the held thing's middle is, ahead of the palm joint (toward the palm side), for projecting
## into the camera image and for the crop around the hand.
const OBJECT_OFFSET := 0.045
const ROI_SIZE_M := 0.26         # crop size around the hand, metres at the hand's distance
const INTERVALS := [200, 100, 333]
const VIEW_NAMES := ["VR (opaque)", "Hidden (pt on, covered)", "MR (pt visible)"]
const POSE_FIX_NAMES := ["lens", "lens*flip", "lens inverse", "ignore rot"]
const FORCE := ["", "can", "phone", "cup", "glass"]
const TEACH_BUTTONS := {"t_can": "can", "t_cup": "cup", "t_glass": "glass", "t_none": "none"}

enum View { VR, HIDDEN, MR }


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
	var emb := {}                 # nearest taught labels for this hand's crop: {l, s, l2, s2}
	var why := ""                 # what the last vote was based on
	var shape := ""               # attached shape
	var open_time := 0.0
	var lost_time := 0.0
	var node: Node3D
	var node_kind := ""
	var model: HandModel
	var controller: XRController3D


var xr := false
var xr_interface: OpenXRInterface
var origin: XROrigin3D
var camera: XRCamera3D
var env: Environment
var room: Node3D
var panel: DtPanel
var hands: Array[HandState] = []

var cam: Object                  # the CamDetect singleton (null on the desktop)
var cameras: Array = []
var cam_info := {}
var cam_position := 0            # 0 left camera, 1 right
var want_camera := true
var running := false
var view := View.HIDDEN
var crop := false
var pose_fix := 2                # "lens inverse": what lined up on the Quest 3 (2026-12-05)
var force_idx := 0
var interval_idx := 0
var gpu := false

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
var _info_timer := 0.0
var _grip_log_timer := 1.0
var _placed := false
var _place_timer := 1.0


func _ready() -> void:
	if not get_tree().node_added.is_connected(Kit.on_node_added):
		get_tree().node_added.connect(Kit.on_node_added)
	xr = _start_xr()
	_build_world()
	_build_rig()
	panel = DtPanel.new()
	add_child(panel)
	panel.pressed.connect(_on_button)
	panel.position = Vector3(0.0, 1.25, -0.55)
	_build_shelf()
	_init_camera()
	_compute_lens()
	_set_view(View.HIDDEN if xr else View.VR)
	_refresh_labels()


# ---------------------------------------------------------------- XR, world, rig

func _start_xr() -> bool:
	xr_interface = XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr_interface == null or not xr_interface.is_initialized():
		print("DT: OpenXR is not running: desktop mode (keys 1-9 and 0 press the first ten buttons).")
		return false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true
	xr_interface.session_begun.connect(func() -> void:
		var rates := xr_interface.get_available_display_refresh_rates()
		if 90.0 in rates:
			xr_interface.display_refresh_rate = 90.0)
	return true


func _build_world() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.57, 0.62)
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.5, 0.0)
	sun.light_energy = 0.9
	sun.shadow_enabled = false
	add_child(sun)

	# A closed room (inside faces), so in the Hidden view nothing of the passthrough shows.
	room = Node3D.new()
	add_child(room)
	var shell := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(6, 3, 6)
	bm.flip_faces = true
	shell.mesh = bm
	shell.material_override = Shapes._mat(Color(0.42, 0.45, 0.5), 0.9)
	shell.position = Vector3(0, 1.5, 0)
	room.add_child(shell)
	# Floor tiles in a checker (a little above the shell's floor) and a few pillars for depth.
	var tiles := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var tile := BoxMesh.new()
	tile.size = Vector3(0.48, 0.01, 0.48)
	mm.mesh = tile
	mm.instance_count = 144
	var k := 0
	for i in 12:
		for j in 12:
			mm.set_instance_transform(k, Transform3D(Basis.IDENTITY, Vector3(-2.75 + i * 0.5, 0.005, -2.75 + j * 0.5)))
			mm.set_instance_color(k, Color(0.3, 0.32, 0.36) if (i + j) % 2 == 0 else Color(0.5, 0.52, 0.56))
			k += 1
	tiles.multimesh = mm
	var tm := Shapes._mat(Color.WHITE, 0.9)
	tm.vertex_color_use_as_albedo = true
	tiles.material_override = tm
	room.add_child(tiles)
	for p: Vector3 in [Vector3(-2.2, 0, -2.2), Vector3(2.2, 0, -2.2), Vector3(-2.2, 0, 2.2), Vector3(2.2, 0, 2.2)]:
		Shapes._box(room, Vector3(0.3, 2.98, 0.3), p + Vector3(0, 1.5, 0), Shapes._mat(Color(0.65, 0.5, 0.35)))
	var title := Kit.label("DETECT TEST", 0.25, Color(0.85, 0.9, 1.0))
	title.position = Vector3(0, 2.3, -2.97)
	room.add_child(title)


func _build_rig() -> void:
	origin = XROrigin3D.new()
	add_child(origin)
	camera = XRCamera3D.new()
	camera.near = 0.02
	origin.add_child(camera)
	if not xr:
		camera.position = Vector3(0, 1.6, 0.2)
	for i in 2:
		var h := HandState.new()
		h.right = i == 1
		h.id = "R" if h.right else "L"
		var c := XRController3D.new()
		c.tracker = &"right_hand" if h.right else &"left_hand"
		c.pose = &"aim"
		origin.add_child(c)
		h.controller = c
		var m := HandModel.new(h.right)
		c.add_child(m)
		h.model = m
		hands.append(h)


## A table in front with each test shape on it, labelled: these are what get put in your hand.
func _build_shelf() -> void:
	var table := Node3D.new()
	table.position = Vector3(0, 0, -0.75)
	room.add_child(table)
	Shapes._box(table, Vector3(0.7, 0.04, 0.4), Vector3(0, 0.72, 0), Shapes._mat(Color(0.35, 0.25, 0.18)))
	Shapes._box(table, Vector3(0.06, 0.7, 0.06), Vector3(0, 0.35, 0), Shapes._mat(Color(0.25, 0.18, 0.12)))
	var x := -0.255
	for kind: String in Shapes.KINDS:
		var s := Shapes.make(kind)
		table.add_child(s)
		var half_h := 0.0
		match kind:
			"can": half_h = Shapes.CAN_H / 2.0
			"cup": half_h = Shapes.CUP_H / 2.0
			"glass": half_h = Shapes.GLASS_H / 2.0
			"phone": half_h = Shapes.PHONE.z / 2.0
		s.position = Vector3(x, 0.742 + half_h, 0.0)
		if kind == "phone":
			s.rotation = Vector3(-PI / 2.0, 0, 0)   # lying flat, screen up
		var l := Kit.label(kind, 0.03, Color.WHITE)
		l.position = Vector3(x, 0.75, 0.205)
		l.rotation = Vector3(-0.6, 0, 0)
		table.add_child(l)
		x += 0.17


## VR: opaque blend. Hidden: passthrough on (alpha blend) but the closed room covers it. MR: the
## room is hidden so you see your real room.
func _set_view(v: View) -> void:
	var alpha_ok := xr and XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in xr_interface.get_supported_environment_blend_modes()
	if v != View.VR and xr and not alpha_ok:
		last_status = "alpha blend (passthrough) not supported here"
		v = View.VR
	view = v
	var pt := v != View.VR
	if xr:
		get_viewport().transparent_bg = pt
		xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND if pt else XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	env.background_color = Color(0, 0, 0, 0) if pt else Color(0.1, 0.11, 0.14)
	room.visible = v != View.MR
	print("DT: view -> %s" % VIEW_NAMES[v])


func _place_panel() -> void:
	var head := camera.global_transform
	var fwd := -head.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.01:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var side := fwd.cross(Vector3.UP).normalized()   # to the right
	panel.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP) * Basis(Vector3.RIGHT, -0.35),
		head.origin + fwd * 0.5 - side * 0.12 + Vector3(0, -0.3, 0))


# ---------------------------------------------------------------- camera plugin

func _init_camera() -> void:
	if not Engine.has_singleton("CamDetect"):
		last_status = "no CamDetect plugin (desktop, or the APK was built without it)"
		print("DT: ", last_status)
		return
	cam = Engine.get_singleton("CamDetect")
	cam.connect("status", _on_cam_status)
	cam.connect("detections", _on_detections)
	cam.connect("preview", _on_preview)
	var list: String = cam.listCameras()
	print("DT: cameras: ", list)
	var parsed: Variant = JSON.parse_string(list)
	if parsed is Array:
		cameras = parsed
	if not cam.hasCameraPermission():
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
		"preview_every": 1, "preview_w": 400, "delegate": "gpu" if gpu else "cpu",
	}
	running = cam.start(JSON.stringify(cfg))
	print("DT: start camera %s -> %s" % [JSON.stringify(cfg), running])


func _stop_camera() -> void:
	if cam:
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
	print("DT: lens t=%s q=%s ref=%s f=(%.1f, %.1f) c=(%.1f, %.1f) img=%s" % [lens_t, lens_q,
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
	print("DT: camera: ", msg)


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
		_vote(h, dets)
	if not dets.is_empty():
		var parts := []
		for e: Dictionary in dets:
			parts.append("%s %.2f" % [e.get("l", "?"), float(e.get("s", 0))])
		print("DT: detect #%d (%d ms%s): %s" % [results, int(d.get("ms", 0)), ", crop" if d.get("crop", false) else "", ", ".join(parts)])


func _on_preview(bytes: PackedByteArray, meta: String) -> void:
	var m: Variant = JSON.parse_string(meta)
	if not m is Dictionary:
		return
	var w := int(m.get("w", 0))
	var h := int(m.get("h", 0))
	if w <= 0 or h <= 0 or bytes.size() != w * h * 3:
		return
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, bytes)
	_draw_overlay(img)
	panel.show_preview(img)


## Boxes (green = maps to a shape, grey = other), each hand's spot (yellow left, cyan right)
## and, in crop mode, the crops.
func _draw_overlay(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	for e: Variant in last_det.get("dets", []):
		if not e is Dictionary:
			continue
		var col := Color(0.2, 1.0, 0.3) if LABEL_GROUP.has(e.get("l", "")) else Color(0.6, 0.6, 0.6)
		_rect(img, Rect2(float(e.x) * w, float(e.y) * h, float(e.w) * w, float(e.h) * h), col)
	for hs in hands:
		var col := Color(0.2, 0.9, 1.0) if hs.right else Color(1.0, 0.9, 0.2)
		if hs.tracked and hs.uv.x >= 0.0:
			var p := Vector2i(int(hs.uv.x * w), int(hs.uv.y * h))
			img.fill_rect(Rect2i(p.x - 6, p.y - 1, 13, 3), col)
			img.fill_rect(Rect2i(p.x - 1, p.y - 6, 3, 13), col)
			if hs.roi.size.x > 0.0:   # the crop: detected in (crop mode) and compared to what you taught
				_rect(img, Rect2(hs.roi.position.x * w, hs.roi.position.y * h, hs.roi.size.x * w, hs.roi.size.y * h), col.darkened(0.3))


func _rect(img: Image, r: Rect2, col: Color) -> void:
	var a := Vector2i(r.position)
	var s := Vector2i(r.size)
	img.fill_rect(Rect2i(a.x, a.y, s.x, 2), col)
	img.fill_rect(Rect2i(a.x, a.y + s.y - 2, s.x, 2), col)
	img.fill_rect(Rect2i(a.x, a.y, 2, s.y), col)
	img.fill_rect(Rect2i(a.x + s.x - 2, a.y, 2, s.y), col)


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	if not _placed:
		_place_timer -= delta
		if _place_timer <= 0.0:
			_placed = true
			if xr:
				_place_panel()
	# Start the camera once there's permission (and again after a stop/start press).
	if cam and want_camera and not running:
		_perm_timer -= delta
		if _perm_timer <= 0.0:
			_perm_timer = 1.0
			if cam.hasCameraPermission():
				_start_camera()
	var pokers: Array = []   # one per hand (left, right), null where there's nothing to poke with
	for h in hands:
		_update_hand(h, delta)
		if h.tracked:
			pokers.append(h.joints[J_INDEX_TIP].origin)
		elif h.controller.get_has_tracking_data():
			pokers.append(h.controller.global_transform * Vector3(0, 0, -0.06))
		else:
			pokers.append(null)
	panel.poke(pokers, delta)
	_roi_timer -= delta
	if cam and running and _roi_timer <= 0.0:
		_roi_timer = 0.1
		_send_rois()
	_info_timer -= delta
	if _info_timer <= 0.0:
		_info_timer = 0.2
		_update_info()
	# Once a second, each tracked hand's grip, for tuning GRIP_* and STRAIGHT_* from the log.
	_grip_log_timer -= delta
	if _grip_log_timer <= 0.0:
		_grip_log_timer = 1.0
		for h in hands:
			if h.tracked:
				print("DT: grip %s %.2f (straight %.2f)%s" % [h.id, h.grip, h.straight, " HOLD " + h.shape if h.shape != "" else ""])


func _update_hand(h: HandState, delta: float) -> void:
	var t := XRServer.get_tracker(&"/user/hand_tracker/right" if h.right else &"/user/hand_tracker/left") as XRHandTracker
	var need := XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID
	h.tracked = t != null and t.has_tracking_data and t.hand_tracking_source != XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER \
		and (t.get_hand_joint_flags(J_WRIST) & need) == need and (t.get_hand_joint_flags(J_PALM) & need) == need
	if h.tracked:
		var ox := origin.global_transform
		h.joints.resize(XRHandTracker.HAND_JOINT_MAX)
		for j in XRHandTracker.HAND_JOINT_MAX:
			h.joints[j] = ox * t.get_hand_joint_transform(j)
		h.model.pose_from_joints(h.joints)
		h.model.visible = true
		var palm: Vector3 = h.joints[J_PALM].origin
		h.straight = _straightness(h)
		h.grip = clampf((STRAIGHT_OPEN - h.straight) / STRAIGHT_RANGE, 0.0, 1.0)
		var f := _hand_frame(h)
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
		if h.shape != "":
			if h.grip < GRIP_RELEASE:
				h.open_time += delta
				if h.open_time > OPEN_RELEASE_S:
					_detach(h, "hand opened")
			else:
				h.open_time = 0.0
	else:
		h.uv = Vector2(-1, -1)
		if h.model.tracked:
			h.model.use_controller_pose()
		h.model.visible = h.controller.get_has_tracking_data()
		if h.shape != "":
			h.lost_time += delta
			if h.lost_time > LOST_KEEP_S:
				_detach(h, "hand lost")
	_show_shape(h)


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


## The hand's frame from its joints' positions (the Quest's joint orientations aren't used, see
## HANDOFF "Hands"): -Z toward the fingers, +Y the back of the hand, origin at the palm joint.
func _hand_frame(h: HandState) -> Transform3D:
	var w: Vector3 = h.joints[J_WRIST].origin
	var b := HandModel.hand_frame(w, h.joints[J_MIDDLE_PROX].origin, h.joints[J_INDEX_PROX].origin,
		h.joints[J_LITTLE_PROX].origin, -1.0 if h.right else 1.0)
	return Transform3D(b, h.joints[J_PALM].origin)


## Where a held shape sits in the hand (world). Can and cup: across the palm, the top toward the
## index finger and thumb. Phone: its back on the palm, long side along the fingers.
func _held_transform(h: HandState, kind: String) -> Transform3D:
	var f := _hand_frame(h)
	var up := f.basis.y                 # back of the hand
	var fwd := -f.basis.z               # toward the fingers
	var across: Vector3 = (h.joints[J_INDEX_PROX].origin - h.joints[J_LITTLE_PROX].origin)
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


func _show_shape(h: HandState) -> void:
	var kind := h.shape
	if h.right and FORCE[force_idx] != "":
		kind = FORCE[force_idx]
	if kind != h.node_kind:
		if h.node:
			h.node.queue_free()
			h.node = null
		h.node_kind = kind
		if kind != "":
			h.node = Shapes.make(kind)
			add_child(h.node)
			if h.tracked:
				h.node.global_transform = _held_transform(h, kind)
	if h.node and h.tracked:
		var target := _held_transform(h, kind)
		h.node.global_transform = h.node.global_transform.interpolate_with(target, 0.6)
	if h.node:
		h.node.visible = h.tracked or h.lost_time < LOST_KEEP_S


## One result's vote for a hand: the best phone or drink box over the hand (detector), then for a
## drink which one, from what was taught (the embedder) or else the box's label. With no box, a
## very close match to something taught still votes (EMB_SOLO).
func _vote(h: HandState, dets: Array) -> void:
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
		_attach(h, top, best_label)
	elif h.shape != "" and top != "" and top != h.shape and n >= SWITCH_VOTES:
		_attach(h, top, best_label)


## The taught shape this hand's crop is nearest to, if it's at least `min_sim` similar and beats
## the runner-up by EMB_MARGIN; "" otherwise (or when the nearest is the empty hand).
func _taught_shape(h: HandState, min_sim: float) -> String:
	var l := str(h.emb.get("l", ""))
	var s := float(h.emb.get("s", 0.0))
	var s2 := float(h.emb.get("s2", 0.0))
	if l in TAUGHT_SHAPES and s >= min_sim and s - s2 >= EMB_MARGIN:
		return l
	return ""


func _attach(h: HandState, kind: String, label: String) -> void:
	h.shape = kind
	h.open_time = 0.0
	print("DT: HOLD %s hand -> %s (box \"%s\", %s, taught nearest %s)" % [h.id, kind, label, h.why, _emb_text(h)])


func _emb_text(h: HandState) -> String:
	if h.emb.is_empty():
		return "-"
	var s := "%s %.2f" % [h.emb.get("l", "?"), float(h.emb.get("s", 0))]
	if h.emb.has("l2"):
		s += " / %s %.2f" % [h.emb.get("l2", "?"), float(h.emb.get("s2", 0))]
	return s


func _detach(h: HandState, why: String) -> void:
	print("DT: DROP %s hand %s (%s, grip %.2f, straight %.2f)" % [h.id, h.shape, why, h.grip, h.straight])
	h.shape = ""
	h.votes.clear()
	h.open_time = 0.0
	h.lost_time = 0.0


func _send_rois() -> void:
	var list := []   # always sent: the plugin compares them to what was taught
	for h in hands:
		if h.tracked and h.uv.x >= 0.0 and h.roi.size.x > 0.0:
			list.append({"id": h.id, "x": h.roi.position.x, "y": h.roi.position.y, "w": h.roi.size.x, "h": h.roi.size.y})
	cam.setRois(JSON.stringify({"crop": crop, "rois": list}))


# ---------------------------------------------------------------- panel

## pointer: the hand that pressed (0 left, 1 right; -1 a desktop key, taken as the left).
func _on_button(id: String, pointer := -1) -> void:
	if TEACH_BUTTONS.has(id):
		_teach(TEACH_BUTTONS[id], hands[0 if pointer == 1 else 1])
	match id:
		"cam":
			want_camera = not want_camera
			if not want_camera:
				_stop_camera()
			_perm_timer = 0.0
		"view":
			_set_view(((view + 1) % 3) as View)
		"crop":
			crop = not crop
			_roi_timer = 0.0
		"side":
			cam_position = 1 - cam_position
			if running:
				_stop_camera()   # _process starts it again with the other camera
		"pose":
			pose_fix = (pose_fix + 1) % POSE_FIX_NAMES.size()
		"force":
			force_idx = (force_idx + 1) % FORCE.size()
		"rate":
			interval_idx = (interval_idx + 1) % INTERVALS.size()
			if cam:
				cam.setOptions(JSON.stringify({"interval_ms": INTERVALS[interval_idx]}))
		"center":
			_place_panel()
		"gpu":
			gpu = not gpu
			if cam:
				cam.setOptions(JSON.stringify({"delegate": "gpu" if gpu else "cpu"}))
		"forget":
			if cam:
				cam.forget()
	print("DT: button %s (pointer %d)" % [id, pointer])
	_refresh_labels()
	_update_info()


func _refresh_labels() -> void:
	panel.set_label("cam", "Camera: " + ("on" if want_camera else "off"))
	panel.set_label("view", ["VR", "Hidden", "MR"][view])
	panel.set_label("crop", "Hand crop" if crop else "Full frame")
	panel.set_label("side", "Left cam" if cam_position == 0 else "Right cam")
	panel.set_label("pose", "Pose: %d" % pose_fix)
	var f: String = FORCE[force_idx]
	panel.set_label("force", "Force R: " + (f if f != "" else "off"))
	panel.set_label("rate", "Every %d ms" % INTERVALS[interval_idx])
	panel.set_label("center", "Recenter")
	panel.set_label("gpu", "Detect: " + ("GPU" if gpu else "CPU"))
	panel.set_label("forget", "Forget taught")
	panel.set_label("t_can", "Teach: can")
	panel.set_label("t_cup", "Teach: cup")
	panel.set_label("t_glass", "Teach: glass")
	panel.set_label("t_none", "Teach: empty")


## Teach button: save the next few crops of hand `h` (the one that didn't press) as `label`.
func _teach(label: String, h: HandState) -> void:
	if cam == null or not running:
		last_status = "teach: the camera isn't running"
	elif not h.tracked or h.uv.x < 0.0:
		last_status = "teach %s: hold it in your %s hand, in the camera's view (see the cross)" % [label, "right" if h.right else "left"]
	else:
		cam.teach(JSON.stringify({"label": label, "roi": h.id, "samples": TEACH_SAMPLES}))
		print("DT: teach %s from the %s hand" % [label, "right" if h.right else "left"])
		return
	print("DT: ", last_status)


func _update_info() -> void:
	var d := last_det
	var lines := []
	lines.append("Camera: %s  %.1f fps" % ["running" if running else "off", float(d.get("fps", 0.0)) if running else 0.0])
	lines.append("Detect: %d ms (+%d convert, +%d taught)  #%d" % [int(d.get("ms", 0)), int(d.get("cvt", 0)), int(d.get("emb_ms", 0)), results])
	lines.append("Model: %s on %s, %s" % ["ready" if d.get("model", false) else "-", d.get("delegate", "-"), "hand crop" if d.get("crop", false) else "full frame"])
	var taught: Dictionary = d.get("taught", {})
	var tparts := []
	for k: String in taught:
		tparts.append("%s %d" % [k, int(taught[k])])
	lines.append("Taught: " + (", ".join(tparts) if not tparts.is_empty() else "nothing"))
	lines.append("View: %s   Pose: %s" % [VIEW_NAMES[view], POSE_FIX_NAMES[pose_fix]])
	lines.append("")
	for h in hands:
		var s := "%s: " % ("Right" if h.right else "Left")
		if not h.tracked:
			s += "not tracked"
		else:
			s += "grip %.2f (str %.2f)" % [h.grip, h.straight]
			if h.uv.x < 0.0:
				s += ", out of view"
			if h.seen_label != "":
				s += ", box %s %.2f" % [h.seen_label, h.seen_score]
		if h.shape != "":
			s += "  HOLD " + h.shape
		lines.append(s)
		if h.tracked and not h.emb.is_empty():
			lines.append("   like: " + _emb_text(h))
	lines.append("")
	var parts := []
	for e: Variant in d.get("dets", []):
		if e is Dictionary:
			parts.append("%s %.2f" % [e.get("l", "?"), float(e.get("s", 0))])
	lines.append("Seen: " + (", ".join(parts) if not parts.is_empty() else "nothing"))
	lines.append("")
	lines.append(_wrap(last_status, 44))
	panel.set_info("\n".join(lines))


static func _wrap(s: String, width: int) -> String:
	var out := ""
	var line := ""
	for word in s.split(" "):
		if line.length() + word.length() + 1 > width and line != "":
			out += line + "\n"
			line = word
		else:
			line = word if line == "" else line + " " + word
	return out + line


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo:
		var i: int = 9 if k.keycode == KEY_0 else k.keycode - KEY_1   # keys 1-9, 0
		if i >= 0 and i < mini(DtPanel.BUTTONS.size(), 10):
			_on_button(DtPanel.BUTTONS[i])
