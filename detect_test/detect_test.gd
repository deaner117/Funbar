extends Node3D
## Detect Test: can the Quest's front cameras spot a can, phone or cup in your hand, and can we
## put a matching model in your virtual hand? A separate APK ("Detect Test",
## com.homebrew.hangoutmansion.detecttest) built by build_detect.ps1: the lab for the mansion's
## real drinks. See docs/DETECT_TEST.md for what to try and what the readout means.
##
## The detection itself (camera plugin, hands projected into the image, votes, grip, sticky
## holds) is drink_tracker.gd, shared with the mansion (real_drinks.gd). This scene adds a closed
## test room, a panel of buttons, a camera preview with the boxes drawn on it, a readout, the
## Teach buttons and three views that test whether the camera works without visible passthrough:
## VR (opaque blend), Hidden (passthrough on, but a closed room covers it) and MR (passthrough
## visible).

const Kit := preload("res://src/core/kit.gd")
const HandModel := preload("res://src/player/hand_model.gd")
const Shapes := preload("res://src/drinks/drink_shapes.gd")
const Tracker := preload("res://src/drinks/drink_tracker.gd")
const DtPanel := preload("res://detect_test/dt_panel.gd")

const VIEW_NAMES := ["VR (opaque)", "Hidden (pt on, covered)", "MR (pt visible)"]
const FORCE := ["", "can", "phone", "cup", "glass"]
const TEACH_BUTTONS := {"t_can": "can", "t_cup": "cup", "t_glass": "glass", "t_none": "none"}

enum View { VR, HIDDEN, MR }

var xr := false
var xr_interface: OpenXRInterface
var origin: XROrigin3D
var camera: XRCamera3D
var env: Environment
var room: Node3D
var panel: DtPanel
var tracker: Tracker
var controllers: Array = []      # XRController3D per hand (left, right)
var models: Array = []           # HandModel per hand
var shape_nodes: Array = [null, null]
var shape_kinds: Array = ["", ""]

var view := View.HIDDEN
var force_idx := 0
var _info_timer := 0.0
var _placed := false
var _place_timer := 1.0
var _had_model := false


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
	tracker = Tracker.new()
	tracker.preview_every = 1
	add_child(tracker)
	tracker.setup(origin, camera, controllers, "DT: ")
	tracker.detected.connect(_on_detections)
	if tracker.cam:
		tracker.cam.connect("preview", _on_preview)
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
			xr_interface.display_refresh_rate = 90.0
		Tracker.set_hands_and_controllers(true, "DT: "))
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
		var right := i == 1
		var c := XRController3D.new()
		c.tracker = &"right_hand" if right else &"left_hand"
		c.pose = &"aim"
		origin.add_child(c)
		controllers.append(c)
		var m := HandModel.new(right)
		c.add_child(m)
		models.append(m)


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
		tracker.last_status = "alpha blend (passthrough) not supported here"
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


# ---------------------------------------------------------------- detections and preview

func _on_detections(d: Dictionary) -> void:
	if _had_model != tracker.has_trained_model():
		_had_model = tracker.has_trained_model()
		_refresh_labels()   # the Match button's label
	var dets: Array = d.get("dets", [])
	if not dets.is_empty():
		var parts := []
		for e: Variant in dets:
			if e is Dictionary:
				parts.append("%s %.2f" % [e.get("l", "?"), float(e.get("s", 0))])
		print("DT: detect #%d (%d ms%s): %s" % [tracker.results, int(d.get("ms", 0)), ", crop" if d.get("crop", false) else "", ", ".join(parts)])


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
## and the crops around them.
func _draw_overlay(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	for e: Variant in tracker.last_det.get("dets", []):
		if not e is Dictionary:
			continue
		var col := Color(0.2, 1.0, 0.3) if Tracker.LABEL_GROUP.has(e.get("l", "")) else Color(0.6, 0.6, 0.6)
		_rect(img, Rect2(float(e.x) * w, float(e.y) * h, float(e.w) * w, float(e.h) * h), col)
	for hs: Tracker.HandState in tracker.hands:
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
	tracker.update(delta)
	var pokers: Array = []   # one per hand (left, right), null where there's nothing to poke with
	for i in 2:
		var h: Tracker.HandState = tracker.hands[i]
		var m: HandModel = models[i]
		var c: XRController3D = controllers[i]
		if h.tracked:
			m.pose_from_joints(h.joints)
			m.visible = true
			pokers.append((h.joints[Tracker.J_INDEX_TIP] as Transform3D).origin)
		else:
			if m.tracked:
				m.use_controller_pose()
			m.visible = c.get_has_tracking_data()
			pokers.append(c.global_transform * Vector3(0, 0, -0.06) if m.visible else null)
		_show_shape(i)
	panel.poke(pokers, delta)
	_info_timer -= delta
	if _info_timer <= 0.0:
		_info_timer = 0.2
		_update_info()


func _show_shape(i: int) -> void:
	var h: Tracker.HandState = tracker.hands[i]
	var kind := h.shape
	if h.right and FORCE[force_idx] != "":
		kind = FORCE[force_idx]
	if kind != shape_kinds[i]:
		if shape_nodes[i]:
			(shape_nodes[i] as Node).queue_free()
			shape_nodes[i] = null
		shape_kinds[i] = kind
		if kind != "":
			shape_nodes[i] = Shapes.make(kind)
			add_child(shape_nodes[i])
			if h.tracked:
				(shape_nodes[i] as Node3D).global_transform = tracker.held_transform(i, kind)
	var node := shape_nodes[i] as Node3D
	if node and h.tracked:
		node.global_transform = node.global_transform.interpolate_with(tracker.held_transform(i, kind), 0.6)
	if node:
		node.visible = tracker.shape_visible(i) and not h.joints.is_empty()


# ---------------------------------------------------------------- panel

## pointer: the hand that pressed (0 left, 1 right; -1 a desktop key, taken as the left).
func _on_button(id: String, pointer := -1) -> void:
	if TEACH_BUTTONS.has(id):
		var status := tracker.teach(TEACH_BUTTONS[id], 0 if pointer == 1 else 1)
		if status != "":
			tracker.last_status = status
			print("DT: ", status)
	match id:
		"cam":
			tracker.set_camera_on(not tracker.want_camera)
		"view":
			_set_view(((view + 1) % 3) as View)
		"crop":
			tracker.set_crop(not tracker.crop)
		"side":
			tracker.switch_camera()
		"pose":
			tracker.pose_fix = (tracker.pose_fix + 1) % Tracker.POSE_FIX_NAMES.size()
		"force":
			force_idx = (force_idx + 1) % FORCE.size()
		"rate":
			tracker.set_interval(tracker.interval_idx + 1)
		"center":
			_place_panel()
		"gpu":
			tracker.set_gpu(not tracker.gpu)
		"forget":
			tracker.forget()
		"match":
			tracker.set_use_model(not tracker.use_model)
	print("DT: button %s (pointer %d)" % [id, pointer])
	_refresh_labels()
	_update_info()


func _refresh_labels() -> void:
	panel.set_label("cam", "Camera: " + ("on" if tracker.want_camera else "off"))
	panel.set_label("view", ["VR", "Hidden", "MR"][view])
	panel.set_label("crop", "Hand crop" if tracker.crop else "Full frame")
	panel.set_label("side", "Left cam" if tracker.cam_position == 0 else "Right cam")
	panel.set_label("pose", "Pose: %d" % tracker.pose_fix)
	var f: String = FORCE[force_idx]
	panel.set_label("force", "Force R: " + (f if f != "" else "off"))
	panel.set_label("rate", "Every %d ms" % Tracker.INTERVALS[tracker.interval_idx])
	panel.set_label("center", "Recenter")
	panel.set_label("gpu", "Detect: " + ("GPU" if tracker.gpu else "CPU"))
	panel.set_label("forget", "Forget taught")
	panel.set_label("t_can", "Teach: can")
	panel.set_label("t_cup", "Teach: cup")
	panel.set_label("t_glass", "Teach: glass")
	panel.set_label("t_none", "Teach: empty")
	var has_model := tracker.has_trained_model()
	panel.set_label("match", ("Match: model" if tracker.use_model else "Match: taught") if has_model else "Match: taught\n(no model)")


func _update_info() -> void:
	var d := tracker.last_det
	var lines := []
	lines.append("App: %d fps (scripts %.1f ms)   Camera: %s %.0f fps" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"on" if tracker.running else "off", float(d.get("fps", 0.0)) if tracker.running else 0.0])
	lines.append("Detect: %d ms (+%d convert, +%d taught)  #%d" % [int(d.get("ms", 0)), int(d.get("cvt", 0)), int(d.get("emb_ms", 0)), tracker.results])
	lines.append("Model: %s on %s, %s" % ["ready" if d.get("model", false) else "-", d.get("delegate", "-"), "hand crop" if d.get("crop", false) else "full frame"])
	var taught: Dictionary = d.get("taught", {})
	var tparts := []
	for k: String in taught:
		tparts.append("%s %d" % [k, int(taught[k])])
	lines.append("Taught: " + (", ".join(tparts) if not tparts.is_empty() else "nothing"))
	var labels: Array = d.get("model_labels", [])
	lines.append("Matching: %s   Photos to pull: %d" % [
		("trained model (%s)" % ", ".join(labels)) if d.get("match", "") == "model" else "taught" + ("" if not labels.is_empty() else " (no model)"),
		int(d.get("photos", 0))])
	lines.append("View: %s   Pose: %s" % [VIEW_NAMES[view], Tracker.POSE_FIX_NAMES[tracker.pose_fix]])
	lines.append("")
	for i in 2:
		var h: Tracker.HandState = tracker.hands[i]
		var s := "%s: " % ("Right" if h.right else "Left")
		if not h.tracked:
			s += "controller" if tracker.holds_controller(i) else "not tracked"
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
			lines.append("   like: " + tracker.emb_text(i))
	lines.append("")
	var parts := []
	for e: Variant in d.get("dets", []):
		if e is Dictionary:
			parts.append("%s %.2f" % [e.get("l", "?"), float(e.get("s", 0))])
	lines.append("Seen: " + (", ".join(parts) if not parts.is_empty() else "nothing"))
	lines.append("")
	lines.append(_wrap(tracker.last_status, 44))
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
