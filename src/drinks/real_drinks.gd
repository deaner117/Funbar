extends Node3D
## Real drinks: the can, cup, glass or phone you're really holding, seen by the headset's front
## camera (drink_tracker.gd, the same code as the Detect Test) and drawn in your bare hand, and
## in your avatar's hand for friends. Message prefix "rd".
##
## Off until it's turned on in Settings ("Real drinks"), and only in a build with the camera
## plugin (the mansion's own build has it, see docs/DETECT_TEST.md). Turning it on asks for the
## camera permission the first time, and turns on Meta's "hands and controllers together", so
## you can hold a controller in one hand and a drink in the other.
##
## Only what each hand holds and where it sits in the hand go over the network ("rd_hold": kinds
## and the shape's pose in the glove's frame), when it changes, every so often while it drifts,
## and to each newcomer. Every client draws its own copy in that avatar's hand.

const Kit := preload("res://src/core/kit.gd")
const Shapes := preload("res://src/drinks/drink_shapes.gd")
const Tracker := preload("res://src/drinks/drink_tracker.gd")

## The shape's place in the hand is sent again when it has moved this much in the glove's frame
## (checked every OFFSET_EVERY_S).
const OFFSET_RESEND_M := 0.01
const OFFSET_RESEND_RAD := 0.15
const OFFSET_EVERY_S := 0.5
const SMOOTH := 0.6   # how far each frame the shape moves toward where the hand says it is

var main: Node
var enabled := false
var tracker: Tracker              # made the first time it's turned on, with the plugin
var held: Array = ["", ""]        # what my hands hold (left, right)
var _nodes: Array = [null, null]  # the shapes in my hands
var _lost: Array = [0.0, 0.0]     # seconds each of my hands hasn't been tracked
var _placed: Array = [false, false]
var _sent: Array = [null, null]   # the shape in the glove's frame (Transform3D), as last sent
var _offset_timer := 0.0
var _theirs := {}                 # slot -> {"k": [kinds], "n": [shape nodes]}
var _session := false
var _hands_and_controllers := false


func _ready() -> void:
	main.net.peer_joined.connect(_on_peer_joined)
	if main.xr:
		main.xr_interface.session_begun.connect(func() -> void:
			_session = true
			if enabled:
				_hands_and_controllers = Tracker.set_hands_and_controllers(true, "RD: "))


## Whether this build can see real drinks (it has the camera plugin, and runs in the headset).
func available() -> bool:
	return main.xr and Engine.has_singleton("CamDetect")


func set_enabled(on: bool) -> void:
	if on == enabled:
		return
	enabled = on
	print("RD: real drinks %s" % ("on" if on else "off"))
	if on:
		if available():
			if tracker == null:
				tracker = Tracker.new()
				add_child(tracker)
				tracker.setup(main.origin, main.camera, main.hands, "RD: ")
				tracker.changed.connect(_on_tracker_changed)
			else:
				tracker.set_camera_on(true)
				tracker.request_permission()
		if _session:
			_hands_and_controllers = Tracker.set_hands_and_controllers(true, "RD: ")
	else:
		if tracker:
			tracker.set_camera_on(false)
			tracker.clear("real drinks off")
		if _hands_and_controllers:
			Tracker.set_hands_and_controllers(false, "RD: ")
			_hands_and_controllers = false
		for i in 2:
			hold(i, "")


## Whether this hand (one of main.hands) holds a real drink: it doesn't grab things then.
func hand_busy(hand: Node) -> bool:
	var i: int = main.hands.find(hand)
	return i >= 0 and held[i] != ""


## Hand `i` (0 left, 1 right) now holds `kind` ("" = nothing): drawn in it, and sent to friends.
## The tracker calls it; so do tests.
func hold(i: int, kind: String) -> void:
	if held[i] == kind:
		return
	held[i] = kind
	if _nodes[i]:
		(_nodes[i] as Node).queue_free()
		_nodes[i] = null
	_placed[i] = false
	_sent[i] = null
	if kind != "":
		_nodes[i] = Shapes.make(kind, Kit.VIS_ALL)
		(_nodes[i] as Node3D).visible = false
		add_child(_nodes[i])
		_place_mine(i, 0.0)
	_send_hold()


func _on_tracker_changed(i: int, kind: String, _why: String) -> void:
	hold(i, kind)


func _process(delta: float) -> void:
	if tracker and enabled:
		tracker.update(delta)
	for i in 2:
		_place_mine(i, delta)
	if held[0] == "" and held[1] == "":
		return
	_offset_timer -= delta
	if _offset_timer <= 0.0:
		_offset_timer = OFFSET_EVERY_S
		for i in 2:
			if _drifted(i):
				_send_hold()
				break


## My shape in hand i follows the bare hand while it's tracked; it stays where it was last seen
## for a moment once tracking is lost (Tracker.LOST_SHOW_S), then hides, still held.
func _place_mine(i: int, delta: float) -> void:
	var node := _nodes[i] as Node3D
	if node == null:
		return
	var joints: Array = main.hands[i].world_joints()
	if joints.is_empty():
		_lost[i] += delta
	else:
		_lost[i] = 0.0
		var target := Tracker.held_of(joints, i == 1, held[i])
		node.global_transform = node.global_transform.interpolate_with(target, SMOOTH) if _placed[i] else target
		_placed[i] = true
	node.visible = _placed[i] and _lost[i] < Tracker.LOST_SHOW_S


## Where my shape in hand i sits in the glove's frame (what friends attach to my avatar's hand),
## or null when the hand isn't tracked.
func _offset(i: int) -> Variant:
	var node := _nodes[i] as Node3D
	if node == null or not _placed[i] or _lost[i] > 0.0:
		return null
	var glove: Transform3D = main.hands[i].glove_transform()
	return glove.affine_inverse() * node.global_transform


func _drifted(i: int) -> bool:
	var now: Variant = _offset(i)
	if now == null:
		return false
	if _sent[i] == null:
		return true
	var a: Transform3D = now
	var b: Transform3D = _sent[i]
	return a.origin.distance_to(b.origin) > OFFSET_RESEND_M \
		or a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion()) > OFFSET_RESEND_RAD


func _send_hold() -> void:
	var offsets := []
	for i in 2:
		var o: Variant = _offset(i) if held[i] != "" else null
		if o != null:
			_sent[i] = o
		offsets.append(Kit.pack_tf(o) if o != null else null)
	main.send({"t": "rd_hold", "k": held.duplicate(), "o": offsets})


func _on_peer_joined(_slot: int) -> void:
	if held[0] != "" or held[1] != "":
		_send_hold()


# ---------------------------------------------------------------- friends' drinks

## A friend's drink in their avatar's hand. Returns the shape node in hand i (or null).
func friend_shape(slot: int, i: int) -> Node3D:
	var e: Dictionary = _theirs.get(slot, {})
	if e.is_empty():
		return null
	var n: Variant = e["n"][i]
	return n as Node3D if n != null and is_instance_valid(n) else null


func handle(msg: Dictionary, from: int) -> void:
	if str(msg.get("t", "")) != "rd_hold" or not main.avatars.has(from):
		return
	var av: Node = main.avatars[from]
	if not _theirs.has(from):
		_theirs[from] = {"k": ["", ""], "n": [null, null]}
	var e: Dictionary = _theirs[from]
	var kinds: Variant = msg.get("k", [])
	var offsets: Variant = msg.get("o", [])
	for i in 2:
		var kind := str(kinds[i]) if kinds is Array and (kinds as Array).size() == 2 and kinds[i] is String else ""
		if not kind in Shapes.KINDS:
			kind = ""
		var node: Node3D = friend_shape(from, i)
		if kind != e["k"][i]:
			if node:
				node.queue_free()
			node = null
			e["n"][i] = null
			e["k"][i] = kind
			if kind != "":
				node = Shapes.make(kind, Kit.VIS_ALL)
				node.visible = false   # until its place in the hand is known
				av.hands[i].add_child(node)
				e["n"][i] = node
		var o: Variant = offsets[i] if offsets is Array and (offsets as Array).size() == 2 else null
		if node and o is Array:
			node.transform = Kit.unpack_tf(o)
			node.visible = true


## For --shots ("real_drinks"): friend `slot`'s avatar holds `kind` in hand i, placed from that
## hand model's bones as if they were tracked joints (as Alice's hand would send it).
func demo_friend(slot: int, i: int, kind: String) -> void:
	var hm: Node3D = main.avatars[slot].hands[i]
	var sk: Skeleton3D = hm.skeleton
	var joints := []
	for j in 26:   # OpenXR joint j is bone j - 1 of the hand model (the palm, joint 0, is bone 25)
		var bone := 25 if j == 0 else j - 1
		joints.append(Transform3D(Basis.IDENTITY, sk.global_transform * sk.get_bone_global_pose(bone).origin))
	var at := Tracker.held_of(joints, i == 1, kind)
	var e: Dictionary = _theirs.get(slot, {"k": ["", ""], "n": [null, null]})
	var kinds: Array = (e["k"] as Array).duplicate()
	kinds[i] = kind
	var offsets: Array = [null, null]
	offsets[i] = Kit.pack_tf(hm.global_transform.affine_inverse() * at)
	handle({"t": "rd_hold", "k": kinds, "o": offsets}, slot)


func full_state() -> Dictionary:
	return {}   # each player sends their own (on_identity_changed, _on_peer_joined)


func on_identity_changed(_old_id: int, _new_id: int) -> void:
	# Joined a room, or left one: friends' drinks went with their avatars; tell the new room
	# what's in my hands.
	_theirs.clear()
	if main.my_slot >= 0 and (held[0] != "" or held[1] != ""):
		_send_hold()


func on_peer_left(slot: int) -> void:
	_theirs.erase(slot)   # the shapes went with the avatar
