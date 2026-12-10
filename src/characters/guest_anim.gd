extends Node
## Animations for the secret room guest made from her key frames (guest_poser.gd saves them),
## played on her to preview. secret_guest.gd makes it; its controls are on her big Tune panel
## (tune_panel.gd) under "Guest animation", below "Guest pose" and "Guest face":
## - A sequence is a list of steps, kept in user://guest_sequence.json (on the headset:
##   adb shell run-as com.homebrew.hangoutmansion cat files/guest_sequence.json). A step is:
##   - a key frame: she blends from where she is to its pose ("Blend in", eased), then holds it
##     ("Hold"). Only her posture and face change (the face's shapes blend too): she stays
##     on the spot she's on. Moves and walks keep the face she has.
##   - a move taken from her own clip (MOVES: steps ahead and back, turns, a spin, a knee raise,
##     each for either side; the left/right twins are the clip mirrored). It carries her across
##     the floor as the clip does. "Upper body" picks whether her waist up holds the pose
##     she's in (the default) or does the clip's. "Speed" plays it faster or slower.
##   - a walk: "Walk ahead" metres (back if less than 0) while turning "Walk turn" degrees (to
##     her left if more than 0; 0 m turns her on the spot), stepping so her feet stay planted
##     (her legs reach each step by two-bone IK), with her hips dipping and her arms swinging a
##     little; the rest of her holds the pose she's in.
## - "Add" picks what a new step does, "Add step" adds it with the numbers set under it, before
##   the step picked ("Step"; at "End", after the last). Picking a step puts its numbers in
##   those controls, so one in the middle can be changed ("Replace it" puts it back as they
##   say), deleted ("Delete it"; at End, the last) or played on from ("Play from it"), with
##   the rest left as they are. "Play / stop" plays it all from her spot (and again, if "At the
##   end" is "Loop").
##   Stopped or finished, she stays as she is, paused (guest_poser.gd can save that as a key
##   frame or change it). Her clip's "Play" (guest_poser.gd) takes her back to her spot.
## - "Key frames mirrored": a key frame step added with it on plays the key frame as in a mirror
##   (her left side's pose and face shapes on her right), so one side's fidget gives the other's.
## - "Bake it": the sequence as an Animation (bake()), saved to user://guest_baked/baked_<n>.res
##   and offered as a fidget at once. Copy one into models/npcobserver/baked/ (the command is
##   printed) and every headset has it. Both folders are loaded at startup (secret_guest.gd).
##
## Fidgets (section "Guest fidgets"): "Keep as fidget" keeps a copy of the sequence in
## user://guest_fidgets.json. With "Fidgets by herself" on, her own long clip is what she does,
## played through whole; now and then, as it comes round to its end (after between the fewest and
## most plays of it, "Clip plays between"), she picks one at random instead (yours and the baked
## ones, never the same twice running), plays it from the pose she's in, then blends back
## (BACK_BLEND) to her clip's pose where it paused, her face as it was and her spot (a fidget that
## walks glides back), stands there, and her clip goes round again from its start. "Play it"
## plays the one picked; "Delete it" forgets one of yours (or a baked one remade on this headset,
## the project's coming back); "Edit it" puts one in the sequence to change (edit_fidget). Baked
## ones play the same way (their tracks sampled on her bones and face here, not through her
## AnimationPlayer, which only has her own clip: a face or tongue track there would fight the
## face's sliders and blinking).
##
## How it moves her: while a sequence plays, every pose is moved (by her root bone,
## CC_Base_BoneRoot) so she stands at her skeleton's origin (between her ankles, facing her
## hips' way), and how far she's gone goes to her node (secret_guest.gd) instead. So a key frame
## is a posture wherever she is (her clip's drift in it dropped), and a move or walk ends with
## her somewhere else.
## Her skeleton's space is centimetres (the model scales it by 0.01).
## Local only, as she is. Costs nothing unless playing (a preview tool: about 100 bones set a
## frame, more for a walk's IK).

const SECTION := "Guest animation"
const SEQUENCE := "user://guest_sequence.json"
const FIDGETS := "Guest fidgets"
const FIDGET_FILE := "user://guest_fidgets.json"
## Baked animations: written to BAKED_TO; loaded (by secret_guest.gd) from BAKED_TO and
## BAKED_RES (the project's, for everyone's headset).
const BAKED_TO := "user://guest_baked"
const BAKED_RES := "res://models/npcobserver/baked"
const BAKE_FPS := 30.0
const BACK_BLEND := 0.8      # s: a fidget's way back to her clip
## Moves taken from her clip: [name, from (s), to (s), mirrored].
const MOVES := [
	["Step ahead, right foot", 0.0, 1.7, false],
	["Step ahead, left foot", 0.0, 1.7, true],
	["Step back, right foot", 2.1, 3.5, false],
	["Step back, left foot", 2.1, 3.5, true],
	["Turn right (120 deg)", 3.5, 5.3, false],
	["Turn left (120 deg)", 3.5, 5.3, true],
	["Half turn left", 6.3, 8.1, false],
	["Half turn right", 6.3, 8.1, true],
	["Spin right", 13.7, 16.3, false],
	["Spin left", 13.7, 16.3, true],
	["Knee up, left", 11.2, 13.1, false],
	["Knee up, right", 11.2, 13.1, true],
]
const WALK := "Walk"
const STRIDE := 0.35        # m: a walk's longest step
const TURN_STEP := 45.0     # deg: the most one step of a walk turns her
const WALK_SPEED := 0.55    # m/s
const TURN_SPEED := 90.0    # deg/s
const STEP_TIME := 0.45     # s: a step takes at least this
const LIFT := 0.06          # m: how high a stepping foot lifts
const BOB := 0.012          # m: how far her hips dip as she steps
const SWAY := 0.015         # m: how far her hips move over the foot she stands on
const ARM_SWING := 8.0      # deg

var playing := false
# The Tune page's numbers for the next step (and the sequence's ending).
var next := 0.0
var blend := 0.6
var hold := 0.5
var speed := 1.0
var upper := 0.0            # 0: her waist up holds her pose through a move; 1: does the move's
var walk_m := 1.5
var walk_deg := 0.0
var at_end := 0.0           # 0: stop, 1: loop
## The sequence: [{do: "key", key (its number), blend, hold} or {do: "move", move (its name),
## blend, speed, upper ("pose"/"move")} or {do: "walk", ahead (m), turn (deg), speed}].
var steps: Array = []

var _guest: Node3D
var _sk: Skeleton3D
var _clip: Animation
var _poser: Node
var _main: Node
var _spot: Transform3D       # her node's own place
var _k := Transform3D.IDENTITY   # skeleton space -> her node's space
var _unit := 100.0           # skeleton units a metre
var _keys := 0               # key frames saved (as the Add choice lists them)
var _n := 0
var _parent := PackedInt32Array()
var _order := PackedInt32Array()     # parents before children
var _mirror := PackedInt32Array()    # each bone's other-side twin (itself in the middle)
var _rest_q: Array[Quaternion] = []  # global rest rotations
var _rest_p: Array[Vector3] = []     # rest positions (in each bone's parent)
var _upper := PackedByteArray()      # 1: the waist or above
var _rot_track := PackedInt32Array()
var _pos_track := PackedInt32Array()
var _root := -1
var _hip := -1
var _legs: Array[PackedInt32Array] = []   # [thigh, calf, foot], left then right
var _arms := PackedInt32Array()           # upper arms, left then right

# Playing: the step, its time, and where it started from.
var _i := 0
var _t := 0.0
var _from_r: Array[Quaternion] = []
var _from_p: Array[Vector3] = []
var _to_r: Array[Quaternion] = []
var _to_p: Array[Vector3] = []
## Each bone's scale (Size, and the poser's squeeze), the same way (her clip has none: 1).
var _from_s: Array[Vector3] = []
var _to_s: Array[Vector3] = []
var _pre_s: Array[Vector3] = []
var _back_s: Array[Vector3] = []
var _node0: Transform3D
var _root0: Transform3D
var _move: Array = []
var _walk := {}
var _face_from := {}         # her face's shapes as the step started (key -> weight)
var _face_to := {}           # a key frame's
# Fidgets: sequences she plays by herself now and then, from her clip and back to it.
var _run: Array = []         # the steps playing (the sequence, or a fidget and its way back)
var _fidget := false
var _baking := false
var _pre_r: Array[Quaternion] = []   # her pose as a fidget started (to come back to)
var _pre_p: Array[Vector3] = []
var _face_before := {}
var _back_node: Transform3D
var _back_r: Array[Quaternion] = []  # her clip's pose to go back to, as her clip has it
var _back_p: Array[Vector3] = []
var _plays_left := 1         # her clip's plays till the next fidget
var _just_back := false      # a fidget just ended (her clip plays through once before the next)
var _last_fidget := -1
var _editing := ""           # the baked fidget the sequence came from ("Bake it" remakes it)
var _editing_own := -1       # or your fidget's number ("Keep as fidget" puts it back)
var _clip_root: Node
var _baked_anims := {}       # name -> Animation
var _bk_for: Animation       # the baked animation the track maps are for
var _bk_rot := PackedInt32Array()
var _bk_pos := PackedInt32Array()
var _bk_scl := PackedInt32Array()
var _bk_face: Array = []     # [track, face key]
var _sk_path := ""
## Fidgets kept (user://guest_fidgets.json): [{name, steps}, ...].
var fidgets: Array = []
## Baked animations (bake(); in her AnimationPlayer as "baked/<name>"), set by secret_guest.gd.
var baked: PackedStringArray = []
## Plays a baked animation on her (secret_guest.gd sets it).
var play_baked: Callable
var fidgets_on := 1.0
var plays_min := 1.0         # her clip's plays between fidgets, fewest and most
var plays_max := 2.0
var pick := 0.0              # the fidget picked to try or delete
var mirrored := 0.0          # Add step: a key frame mirrored (her other side's)
## The step picked to change (0 the first; steps.size(): "End", after the last). Picking one
## puts its numbers in the controls above (Add, Blend in, Hold...).
var _quiet := false
var at := 0.0:
	set(v):
		at = v
		var i := roundi(v)
		if not _quiet and i >= 0 and i < steps.size():
			_load_step(steps[i])
			# Changing a fidget: its key frame on her, to change and replace.
			if (_editing != "" or _editing_own >= 0) and steps[i].get("do") == "key" and _poser != null:
				_poser._show(int(steps[i].key) - 1)
		_relabel()


func setup(guest: Node3D, sk: Skeleton3D, clip: Animation, clip_root: Node, poser: Node, main: Node) -> void:
	_guest = guest
	_sk = sk
	_clip = clip
	_poser = poser
	_main = main
	_spot = guest.transform
	_n = sk.get_bone_count()
	for a: Array in [_from_r, _to_r, _pre_r, _back_r]:
		a.resize(_n)
	for a: Array in [_from_p, _to_p, _pre_p, _back_p]:
		a.resize(_n)
	for a: Array in [_from_s, _to_s, _pre_s, _back_s]:
		a.resize(_n)
		a.fill(Vector3.ONE)
	_clip_root = clip_root
	_parent.resize(_n)
	_mirror.resize(_n)
	_rest_q.resize(_n)
	_rest_p.resize(_n)
	_upper.resize(_n)
	_rot_track.resize(_n)
	_pos_track.resize(_n)
	var names := {}
	for b in _n:
		_parent[b] = sk.get_bone_parent(b)
		_rest_q[b] = sk.get_bone_global_rest(b).basis.get_rotation_quaternion()
		_rest_p[b] = sk.get_bone_rest(b).origin
		names[_bare(sk.get_bone_name(b))] = b
	# Parents before children.
	var done := {}
	while _order.size() < _n:
		for b in _n:
			if not done.has(b) and (_parent[b] < 0 or done.has(_parent[b])):
				done[b] = true
				_order.append(b)
	for b in _n:
		var bare := _bare(sk.get_bone_name(b))
		var twin := bare
		if bare.begins_with("CC_Base_L_"):
			twin = "CC_Base_R_" + bare.substr(10)
		elif bare.begins_with("CC_Base_R_"):
			twin = "CC_Base_L_" + bare.substr(10)
		_mirror[b] = names.get(twin, b)
	_root = names.get("CC_Base_BoneRoot", -1)
	_hip = names.get("CC_Base_Hip", -1)
	var waist: int = names.get("CC_Base_Waist", -1)
	for b in _order:
		_upper[b] = 1 if b == waist or (_parent[b] >= 0 and _upper[_parent[b]] == 1) else 0
	for side: String in ["L", "R"]:
		_legs.append(PackedInt32Array([names.get("CC_Base_%s_Thigh" % side, -1),
			names.get("CC_Base_%s_Calf" % side, -1), names.get("CC_Base_%s_Foot" % side, -1)]))
		_arms.append(names.get("CC_Base_%s_Upperarm" % side, -1))
	# Her clip's tracks, by bone.
	_rot_track.fill(-1)
	_pos_track.fill(-1)
	var sk_path := str(clip_root.get_path_to(sk))
	_sk_path = sk_path
	for t in clip.get_track_count():
		var path := clip.track_get_path(t)
		if str(path).get_slice(":", 0) != sk_path:
			continue
		var b := sk.find_bone(path.get_concatenated_subnames())
		if b < 0:
			continue
		match clip.track_get_type(t):
			Animation.TYPE_ROTATION_3D: _rot_track[b] = t
			Animation.TYPE_POSITION_3D: _pos_track[b] = t
	_load()
	_load_fidgets()
	_plays_left = _plays()
	set_process(false)
	if main == null or main.get("tune") == null:
		return
	var tn: Node = main.tune
	tn.add_action(SECTION, _seq_label(), self, "toggle", [], "Play / stop", true)
	at = steps.size()
	tn.add_choice(SECTION, "Step (picked: its numbers fill those below)", self, "at", _step_names(), true)
	_add_choice()
	tn.add_action(SECTION, "A new step, before the one picked", self, "add_step", [], "Add step", true)
	tn.add(SECTION, "Blend in (s)", self, "blend", 0.0, 3.0, 0.05, true)
	tn.add(SECTION, "Hold (s, key frames)", self, "hold", 0.0, 5.0, 0.1, true)
	tn.add_choice(SECTION, "Key frames mirrored (her other side's)", self, "mirrored", PackedStringArray(["No", "Yes"]), true)
	tn.add(SECTION, "Speed (moves, walks)", self, "speed", 0.25, 2.0, 0.05, true)
	tn.add_choice(SECTION, "Upper body (moves)", self, "upper", PackedStringArray(["Holds the pose", "Does the move's"]), true)
	tn.add(SECTION, "Walk ahead (m)", self, "walk_m", -3.0, 6.0, 0.05, true)
	tn.add(SECTION, "Walk turn (deg, + left)", self, "walk_deg", -360.0, 360.0, 5.0, true)
	tn.add_action(SECTION, _picked_label(), self, "replace_step", [], "Replace it", true)
	tn.add_action(SECTION, "The step picked (at End: the last)", self, "delete_step", [], "Delete it", true)
	tn.add_action(SECTION, "The sequence from the step picked", self, "play_from", [], "Play from it", true)
	tn.add_choice(SECTION, "At the end", self, "at_end", PackedStringArray(["Stop", "Loop"]), true)
	tn.add_action(SECTION, "The sequence, as an animation", self, "bake", [], "Bake it", true)
	tn.add_choice(FIDGETS, "Fidgets by herself", self, "fidgets_on", PackedStringArray(["Off", "On"]), true)
	tn.add(FIDGETS, "Clip plays between, fewest", self, "plays_min", 1.0, 6.0, 1.0, true)
	tn.add(FIDGETS, "Clip plays between, most", self, "plays_max", 1.0, 10.0, 1.0, true)
	tn.add_action(FIDGETS, _keep_label(), self, "keep_fidget", [], "Keep as fidget", true)
	tn.add_choice(FIDGETS, "Fidget", self, "pick", _fidget_names(), true)
	tn.add_action(FIDGETS, "The fidget picked", self, "try_fidget", [], "Play it", true)
	tn.add_action(FIDGETS, "The fidget picked, into the sequence to change", self, "edit_fidget", [], "Edit it", true)
	tn.add_action(FIDGETS, "The same, its key frames put back as it has them", self, "edit_fidget_fresh", [], "Edit it, from the start", true)
	tn.add_action(FIDGETS, "The fidget picked (yours, or a baked one remade here)", self, "delete_fidget", [], "Delete it", true)
	_relabel_edit()   # (a fidget being changed, kept with the sequence)


## A bone's name without the model's numeric suffix.
static func _bare(n: String) -> String:
	var u := n.rfind("_")
	return n.substr(0, u) if u > 0 and n.substr(u + 1).is_valid_int() else n


# ---------------------------------------------------------------- the sequence

## What Add offers: the key frames saved, then the moves, then a walk.
func _choices() -> PackedStringArray:
	var out := PackedStringArray()
	for k in _keys:
		out.append("Key frame %d" % (k + 1))
	for m: Array in MOVES:
		out.append(m[0])
	out.append(WALK)
	return out


func _add_choice() -> void:
	_keys = _poser.keys().size() if _poser != null else 0
	if _main != null and _main.get("tune") != null:
		_main.tune.add_choice(SECTION, "Add", self, "next", _choices(), true)


## A key frame was saved (guest_poser.gd): offer it.
func keys_changed() -> void:
	var was := _keys
	_add_choice()
	if roundi(next) >= was:
		next += _keys - was   # (still pointing at the same move)


## The key frames the sequence's and your fidgets' steps use (number -> true).
func keys_used() -> Dictionary:
	var out := {}
	for list: Array in [steps] + fidgets.map(func(f: Dictionary) -> Array: return f.steps):
		for s: Dictionary in list:
			if s.get("do") == "key":
				out[int(s.key)] = true
	return out


## The key frames were numbered again (guest_poser.remove_duplicates): key frame k is map[k - 1]
## now. The sequence's and your fidgets' steps follow, and the Add choice.
func keys_renumbered(map: Array[int]) -> void:
	if playing:
		stop()
	for list: Array in [steps] + fidgets.map(func(f: Dictionary) -> Array: return f.steps):
		for s: Dictionary in list:
			if s.get("do") == "key" and int(s.key) >= 1 and int(s.key) <= map.size():
				s.key = map[int(s.key) - 1]
	_save()
	_save_fidgets()
	var was := _keys
	var ni := roundi(next)
	if ni >= 0 and ni < mini(was, map.size()):
		next = float(map[ni] - 1)
	_add_choice()
	if ni >= was:
		next = float(ni + _keys - was)   # (still pointing at the same move)
	_pick(roundi(at))


## Key frame n was deleted (guest_poser.gd): the steps that used it go, from the sequence and
## your fidgets, and the ones after it move up a number.
func key_deleted(n: int) -> void:
	if playing:
		stop()
	steps = _without_key(steps, n)
	_pick(mini(roundi(at), steps.size()))
	_save()
	for f: Dictionary in fidgets:
		f.steps = _without_key(f.steps, n)
	var gone := fidgets.filter(func(f: Dictionary) -> bool: return (f.steps as Array).is_empty())
	for f: Dictionary in gone:
		print("Guest animation: %s used only key frame %d, deleted it" % [f.name, n])
		fidgets.erase(f)
	_save_fidgets()
	pick = clampf(pick, 0.0, maxf(0.0, _fidget_names().size() - 1.0))
	var at := roundi(next)
	if at > n - 1 and at < _keys:
		next = float(at - 1)   # (still the same key frame; keys_changed moves a move's or walk's)
	keys_changed()


static func _without_key(list: Array, n: int) -> Array:
	var out := []
	for s: Dictionary in list:
		if s.get("do") == "key":
			var k := int(s.key)
			if k == n:
				continue
			if k > n:
				s = s.duplicate()
				s.key = k - 1
		out.append(s)
	return out


## A step from the controls (Add's choice and the numbers under it).
func _make_step() -> Dictionary:
	var i := roundi(next)
	if i < _keys:
		var s := {"do": "key", "key": i + 1, "blend": snappedf(blend, 0.01), "hold": snappedf(hold, 0.01)}
		if mirrored > 0.5:
			s["mirror"] = true
		return s
	if i < _keys + MOVES.size():
		return {"do": "move", "move": MOVES[i - _keys][0], "blend": snappedf(blend, 0.01),
			"speed": snappedf(speed, 0.01), "upper": "pose" if upper < 0.5 else "move"}
	return {"do": "walk", "ahead": snappedf(walk_m, 0.01), "turn": snappedf(walk_deg, 0.1),
		"speed": snappedf(speed, 0.01)}


## The controls set from step s (picking it), so it can be changed and put back.
func _load_step(s: Dictionary) -> void:
	match str(s.get("do")):
		"key":
			next = clampf(float(int(s.key) - 1), 0.0, maxf(_keys - 1.0, 0.0))
			blend = float(s.get("blend", blend))
			hold = float(s.get("hold", hold))
			mirrored = 1.0 if s.get("mirror", false) else 0.0
		"move":
			for m in MOVES.size():
				if MOVES[m][0] == str(s.move):
					next = float(_keys + m)
			blend = float(s.get("blend", blend))
			speed = float(s.get("speed", speed))
			upper = 0.0 if s.get("upper") == "pose" else 1.0
		"walk":
			next = float(_keys + MOVES.size())
			walk_m = float(s.get("ahead", walk_m))
			walk_deg = float(s.get("turn", walk_deg))
			speed = float(s.get("speed", speed))


## Adds a step from the controls before the step picked (at End: after the last), the picked
## one staying picked.
func add_step() -> void:
	if playing:
		stop()
	var i := clampi(roundi(at), 0, steps.size())
	steps.insert(i, _make_step())
	print("Guest animation: added %s as step %d" % [_describe(steps[i]), i + 1])
	_pick(i + 1)
	_save()


## Puts the controls' step in place of the step picked.
func replace_step() -> void:
	var i := roundi(at)
	if i < 0 or i >= steps.size():
		return
	if playing:
		stop()
	steps[i] = _make_step()
	print("Guest animation: step %d now %s" % [i + 1, _describe(steps[i])])
	_save()


## Deletes the step picked (at End, the last one); the one after it is picked next.
func delete_step() -> void:
	if steps.is_empty():
		return
	if playing:
		stop()
	var i := roundi(at)
	if i >= steps.size():
		i = steps.size() - 1
	print("Guest animation: removed step %d, %s" % [i + 1, _describe(steps[i])])
	steps.remove_at(i)
	if steps.is_empty():
		_stop_editing()
	_pick(mini(roundi(at), steps.size()))
	_save()


## Plays the sequence from the step picked (at End, from the start), from the pose she's in.
func play_from() -> void:
	var i := roundi(at)
	_start(steps.slice(i) if i < steps.size() else steps, false)


## Picks step i without loading its numbers (they're the ones just used).
func _pick(i: int) -> void:
	_quiet = true
	at = float(i)
	_quiet = false


func _save() -> void:
	var f := FileAccess.open(SEQUENCE, FileAccess.WRITE)
	if f:
		var d := {"steps": steps}
		if _editing != "":
			d["editing"] = _editing   # (the baked fidget it's changing: Bake it remakes it)
		if _editing_own >= 0:
			d["editing_own"] = _editing_own
		f.store_string(JSON.stringify(d, "\t") + "\n")
	_relabel()


func _load() -> void:
	if not FileAccess.file_exists(SEQUENCE):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SEQUENCE))
	if d is Dictionary and d.get("steps") is Array:
		steps = d.steps
		_editing = str(d.get("editing", ""))
		_editing_own = int(d.get("editing_own", -1))


func _relabel() -> void:
	if _main == null or _main.get("tune") == null:
		return
	_main.tune.relabel_action(self, "toggle", _seq_label())
	_main.tune.set_names(self, "at", _step_names())
	_main.tune.relabel_action(self, "replace_step", _picked_label())


func _seq_label() -> String:
	if steps.is_empty():
		return "Sequence (empty)"
	var secs := 0.0
	for s: Dictionary in steps:
		secs += _length(s)
	return "Sequence: %d step%s, %.1f s" % [steps.size(), "" if steps.size() == 1 else "s", secs]


## The step picker's names: "Step 1"... and "End" (after the last).
func _step_names() -> PackedStringArray:
	var out := PackedStringArray()
	for i in steps.size():
		out.append("Step %d" % (i + 1))
	out.append("End")
	return out


## The Replace row: which step is picked and what it is now.
func _picked_label() -> String:
	var i := roundi(at)
	if i < 0 or i >= steps.size():
		return "Picked: End (Add step adds after the last)"
	return "Step %d now: %s" % [i + 1, _describe(steps[i])]


func _describe(s: Dictionary) -> String:
	match str(s.get("do")):
		"key":
			return "key frame %d%s (%.1f s in, %.1f s)" % [int(s.key), " mirrored" if s.get("mirror", false) else "",
				float(s.blend), float(s.hold)]
		"move":
			return "%s (x%.2f%s)" % [s.move, float(s.speed), "" if s.get("upper") == "pose" else ", its upper body"]
		"walk":
			return "walk %.2f m, %+.0f deg (x%.2f)" % [float(s.ahead), float(s.turn), float(s.speed)]
	return "?"


## How long a step takes (s).
func _length(s: Dictionary) -> float:
	match str(s.get("do")):
		"key":
			return float(s.blend) + float(s.hold)
		"move":
			var m := _move_def(str(s.move))
			return (float(m[2]) - float(m[1])) / maxf(float(s.speed), 0.05) if not m.is_empty() else 0.0
		"walk":
			return _walk_time(float(s.ahead), float(s.turn)) / maxf(float(s.speed), 0.05)
	return 0.0


static func _move_def(name: String) -> Array:
	for m: Array in MOVES:
		if m[0] == name:
			return m
	return []


# ---------------------------------------------------------------- playing

## Play / stop.
func toggle() -> void:
	if playing:
		stop()
	else:
		play()


## Plays the sequence from her spot, from the pose she's in.
func play() -> void:
	_start(steps, false)


## Plays run (a list of steps) from the pose she's in; a fidget goes back to her clip after.
func _start(run: Array, fidget: bool) -> void:
	if run.is_empty() or _sk == null:
		return
	_fidget = fidget
	_run = run.duplicate()
	var quiet: Node = _poser.get("face")
	if quiet != null and not _poser.paused:
		quiet.quiet()   # (her mouth's and eyes' own movement off first: not part of the pose)
	if fidget:
		# What to come back to: her pose as her clip has it now, and her face.
		for b in _n:
			_pre_r[b] = _sk.get_bone_pose_rotation(b)
			_pre_p[b] = _sk.get_bone_pose_position(b)
			_pre_s[b] = _sk.get_bone_pose_scale(b)
		var face: Node = _poser.get("face")
		_face_before = face.weights.duplicate() if face != null else {}
		_run.append({"do": "back", "blend": BACK_BLEND})
	_poser.pause()
	_k = _guest.global_transform.affine_inverse() * _sk.global_transform
	_unit = 1.0 / _k.basis.get_scale().x
	_fold()
	playing = true
	set_process(true)
	_i = 0
	_begin()


## Stops where she is (paused, her pose there to change or save).
func stop() -> void:
	if not playing:
		return
	playing = false
	_fidget = false
	set_process(false)
	_poser.adopt()


## Back to her spot (her clip's Play): stopped first.
func home() -> void:
	stop()
	if _guest != null:
		_guest.transform = _spot


## Her pose moved so she stands at her skeleton's origin, what that took going to her node (from
## her spot): she doesn't move, but now her node carries her.
func _fold() -> void:
	for b in _n:
		_to_r[b] = _sk.get_bone_pose_rotation(b)
		_to_p[b] = _sk.get_bone_pose_position(b)
	var at := _reroot(_to_r, _to_p)
	_sk.set_bone_pose_rotation(_root, _to_r[_root])
	_sk.set_bone_pose_position(_root, _to_p[_root])
	_guest.transform = _spot * _k * at * _k.affine_inverse()


## Where a pose stands her (skeleton space): on the floor between her ankles, facing her hips'
## way. (Not her root bone's turn: the clip's root track only ever turns one way, her hips
## making up the difference.)
func _floor_of(r: Array[Quaternion], p: Array[Vector3]) -> Transform3D:
	var mid := (_glob(_legs[0][2], r, p).origin + _glob(_legs[1][2], r, p).origin) * 0.5
	var right := _glob(_legs[1][0], r, p).origin - _glob(_legs[0][0], r, p).origin
	var f := Vector3.UP.cross(right)
	return Transform3D(Basis(Vector3.UP, atan2(f.x, f.z)), Vector3(mid.x, 0.0, mid.z))


## Moves pose r/p (its root bone) so it stands at the origin facing +z; returns where it stood.
func _reroot(r: Array[Quaternion], p: Array[Vector3]) -> Transform3D:
	var at := _floor_of(r, p)
	var br := at.affine_inverse() * Transform3D(Basis(r[_root]), p[_root])   # (its parent is the identity)
	r[_root] = br.basis.get_rotation_quaternion()
	p[_root] = br.origin
	return at


## Bone b's skeleton-space transform in pose r/p.
func _glob(b: int, r: Array[Quaternion], p: Array[Vector3]) -> Transform3D:
	var t := Transform3D(Basis(r[b]), p[b])
	var q := _parent[b]
	while q >= 0:
		t = Transform3D(Basis(r[q]), p[q]) * t
		q = _parent[q]
	return t


func _process(delta: float) -> void:
	if not playing:
		return
	var s: Dictionary = _run[_i]
	_t += delta * (maxf(float(s.get("speed", 1.0)), 0.05) if s.get("do") != "key" else 1.0)
	if not _tick(s):
		return
	_i += 1
	if _i >= _run.size():
		if _fidget:
			_end_fidget()
			return
		if at_end < 0.5 or _baking:
			stop()
			if not _baking:
				print("Guest animation: done")
			return
		_i = 0
		_guest.transform = _spot   # (a loop starts again from her spot)
	_begin()


## Starts step _i from the pose she's in.
func _begin() -> void:
	_t = 0.0
	_node0 = _guest.transform
	for b in _n:
		_from_r[b] = _sk.get_bone_pose_rotation(b)
		_from_p[b] = _sk.get_bone_pose_position(b)
		_from_s[b] = _sk.get_bone_pose_scale(b)
		_to_s[b] = _from_s[b]
	var s: Dictionary = _run[_i]
	match str(s.get("do")):
		"key":
			_key_pose(int(s.key), bool(s.get("mirror", false)))
		"back":
			_back_pose()
		"baked":
			var face: Node = _poser.get("face")
			_face_from = face.weights.duplicate() if face != null else {}
		"move":
			_move = _move_def(str(s.move))
			if not _move.is_empty():
				_sample(float(_move[1]), bool(_move[3]))
				_root0 = _floor_of(_to_r, _to_p)
		"walk":
			_plan_walk(float(s.ahead), float(s.turn))


## Plays step s at _t; true when it's over.
func _tick(s: Dictionary) -> bool:
	match str(s.get("do")):
		"key":
			var b_in := float(s.blend)
			var w := _ease(_t / b_in) if b_in > 0.0 else 1.0
			_blend_to(w, false)
			_blend_face(w)
			return _t >= b_in + float(s.hold)
		"move":
			return _tick_move(s)
		"walk":
			return _tick_walk()
		"baked":
			return _tick_baked(s)
		"back":
			var w := _ease(_t / float(s.blend))
			_blend_to(w, false)
			_blend_face(w)
			_guest.transform = _node0.interpolate_with(_back_node, w)
			return _t >= float(s.blend)
	return true


static func _ease(x: float) -> float:
	return smoothstep(0.0, 1.0, x)


## Sets her pose part way (w) from where the step started to _to_r/_to_p (her waist up kept
## as it started if hold_upper).
func _blend_to(w: float, hold_upper: bool) -> void:
	for b in _n:
		if hold_upper and _upper[b] == 1:
			_sk.set_bone_pose_rotation(b, _from_r[b])
			_sk.set_bone_pose_position(b, _from_p[b])
			_sk.set_bone_pose_scale(b, _from_s[b])
		else:
			_sk.set_bone_pose_rotation(b, _from_r[b].slerp(_to_r[b], w))
			_sk.set_bone_pose_position(b, _from_p[b].lerp(_to_p[b], w))
			_sk.set_bone_pose_scale(b, _from_s[b].lerp(_to_s[b], w))


## Her face part way (w) from its shapes as the step started to the key frame's.
func _blend_face(w: float) -> void:
	var face: Node = _poser.get("face")
	if face == null or (_face_from.is_empty() and _face_to.is_empty()):
		return
	for k: String in _face_from:
		if not _face_to.has(k):
			face.set_weight(k, lerpf(float(_face_from[k]), 0.0, w))
	for k: String in _face_to:
		face.set_weight(k, lerpf(float(_face_from.get(k, 0.0)), float(_face_to[k]), w))


## Key frame n's pose into _to_r/_to_p, standing where she is (its root bone at her feet's
## frame), and its face into _face_to. Bones it doesn't have stay as they are.
func _key_pose(n: int, mirrored := false) -> void:
	for b in _n:
		_to_r[b] = _from_r[b]
		_to_p[b] = _from_p[b]
	var keys: Array = _poser.keys()
	if n < 1 or n > keys.size():
		push_warning("Guest animation: no key frame %d" % n)
		return
	# Her face: from its shapes now to the key frame's (one saved before faces were kept leaves
	# it as it is).
	var face: Node = _poser.get("face")
	_face_from = face.weights.duplicate() if face != null else {}
	_face_to = keys[n - 1].get("face", _face_from)
	if mirrored and face != null:
		_face_to = face.mirror_weights(_face_to)
	var pose: Dictionary = keys[n - 1].get("pose", {})
	for b in _n:
		var k: Dictionary = pose.get(_sk.get_bone_name(b), {})
		if k.has("r"):
			var r: Array = k.r
			_to_r[b] = Quaternion(r[0], r[1], r[2], r[3]).normalized()
		if k.has("p"):
			var p: Array = k.p
			_to_p[b] = Vector3(p[0], p[1], p[2])
		var sc: Array = k.get("s", [1.0, 1.0, 1.0])
		_to_s[b] = Vector3(sc[0], sc[1], sc[2])
	if mirrored:
		_mirror_pose()   # (her other side's, as in a mirror)
	_reroot(_to_r, _to_p)


# ---------------------------------------------------------------- moves from her clip

## Her clip's pose at time c into _to_r/_to_p (mirrored: her other side's, as in a mirror).
## Bones it doesn't move keep the pose she started the step in.
func _sample(c: float, mirrored: bool) -> void:
	for b in _n:
		_to_r[b] = _clip.rotation_track_interpolate(_rot_track[b], c) if _rot_track[b] >= 0 else _from_r[b]
		_to_p[b] = _clip.position_track_interpolate(_pos_track[b], c) if _pos_track[b] >= 0 else _from_p[b]
		_to_s[b] = Vector3.ONE
	if mirrored:
		_mirror_pose()


## _to_r/_to_p mirrored across her middle (skeleton x to -x): each bone takes its twin's turn
## from rest, mirrored, so it works whatever way the bones' own axes point.
func _mirror_pose() -> void:
	var g: Array[Transform3D] = []
	g.resize(_n)
	for b in _order:
		var l := Transform3D(Basis(_to_r[b]), _to_p[b])
		g[b] = l if _parent[b] < 0 else g[_parent[b]] * l
	# Turns: each bone turned from its rest as its twin is from its, in the mirror. Places: the
	# root where the mirror puts it; every other bone where its rest has it in its parent, moved
	# by as much as its twin is moved from its own rest (in the world, mirrored). (Not each bone's
	# twin's place reflected: her rig's left and right bones don't face as mirror images, so in
	# a parent turned as above that put a knee 13 cm off her thigh.)
	var rot: Array[Quaternion] = []
	rot.resize(_n)
	for b in _n:
		var d: Quaternion = g[_mirror[b]].basis.get_rotation_quaternion() * _rest_q[_mirror[b]].inverse()
		rot[b] = Quaternion(d.x, -d.y, -d.z, d.w) * _rest_q[b]
	var sc := _to_s.duplicate()
	var pos := _to_p.duplicate()
	for b in _n:
		var src := _mirror[b]
		if _parent[b] < 0:
			var o: Vector3 = g[src].origin
			_to_p[b] = Vector3(-o.x, o.y, o.z)
			_to_r[b] = rot[b]
		else:
			var moved: Vector3 = pos[src] - _rest_p[src]
			if _parent[src] >= 0:
				moved = g[_parent[src]].basis * moved
			moved.x = -moved.x
			_to_p[b] = _rest_p[b] + Basis(rot[_parent[b]]).inverse() * moved
			_to_r[b] = (rot[_parent[b]].inverse() * rot[b]).normalized()
		_to_s[b] = sc[src]   # (its twin's size)


func _tick_move(s: Dictionary) -> bool:
	if _move.is_empty():
		return true
	var c := minf(float(_move[1]) + _t, float(_move[2]))
	_sample(c, bool(_move[3]))
	# How far she's gone since the move started goes to her node.
	var root := _reroot(_to_r, _to_p)
	var b_in := float(s.blend)
	_blend_to(_ease(_t / b_in) if b_in > 0.0 else 1.0, s.get("upper") == "pose")
	_guest.transform = _node0 * _k * (_root0.affine_inverse() * root) * _k.affine_inverse()
	return c >= float(_move[2])


# ---------------------------------------------------------------- walking

## How long a walk takes at speed 1 (s), and its steps (each foot's move, the last bringing her
## feet together).
func _walk_time(ahead: float, turn: float) -> float:
	var n := _walk_steps(ahead, turn)
	return maxf(maxf(absf(ahead) / WALK_SPEED, absf(turn) / TURN_SPEED), STEP_TIME * (n + 1))


static func _walk_steps(ahead: float, turn: float) -> int:
	return maxi(1, ceili(maxf(absf(ahead) / STRIDE - 0.001, absf(turn) / TURN_STEP - 0.001)))


## Where a walk has taken her root (in her feet's frame at the start, skeleton units) by u (0
## to 1): along an arc that turns her by th as she goes d.
func _path(u: float) -> Transform3D:
	var d: float = _walk.d
	var th: float = _walk.th
	var a := th * u
	var o := Vector3(0, 0, d * u) if absf(th) < 0.001 else Vector3(d / th * (1.0 - cos(a)), 0, d / th * sin(a))
	return Transform3D(Basis(Vector3.UP, a), o)


func _plan_walk(ahead: float, turn: float) -> void:
	var n := _walk_steps(ahead, turn)
	_walk = {"d": ahead * _unit, "th": deg_to_rad(turn), "n": n, "time": _walk_time(ahead, turn), "moves": []}
	# Her feet as they start, and where they stand beside her root.
	var feet: Array[Transform3D] = []
	var y := INF
	for leg in _legs:
		var g := _sk.get_bone_global_pose(leg[2])
		feet.append(g)
		y = minf(y, g.origin.y)
	var stand: Array[Transform3D] = []
	for f in 2:
		var x: float = feet[f].origin.x
		x = clampf(x, 0.06 * _unit, 0.14 * _unit) if f == 0 else clampf(x, -0.14 * _unit, -0.06 * _unit)
		stand.append(Transform3D(feet[f].basis, Vector3(x, y, 0.0)))
	# The first step: the foot on the side she turns to, else her right.
	var first := 0 if turn > 0.0 else 1
	var last: Array[Transform3D] = [feet[0], feet[1]]
	var slot: float = _walk.time / (n + 1)
	for k in n + 1:
		var f := (first + k) % 2
		var u := minf(1.0, (k + 1.5) / n) if k < n else 1.0
		var land := _path(u) * stand[f]
		_walk.moves.append([f, last[f], land, k * slot, (k + 1) * slot])
		last[f] = land


func _tick_walk() -> bool:
	var T: float = _walk.time
	var t := minf(_t, T)
	var path := _path(_ease(t / T))
	var into := path.affine_inverse()
	# Her pose as she started, hips dipping and swaying over the foot she stands on.
	for b in _n:
		_sk.set_bone_pose_rotation(b, _from_r[b])
		_sk.set_bone_pose_position(b, _from_p[b])
	var swing := -1
	var s := 0.0
	for mv: Array in _walk.moves:
		if t >= mv[3] and t < mv[4]:
			swing = mv[0]
			s = (t - mv[3]) / (mv[4] - mv[3])
	if swing >= 0:
		var lift := sin(PI * s)
		var off := Vector3((-1.0 if swing == 0 else 1.0) * SWAY * lift, -BOB * lift, 0.0) * _unit
		var p := _sk.get_bone_parent(_hip)
		_sk.set_bone_pose_position(_hip, _from_p[_hip] + _sk.get_bone_global_pose(p).basis.inverse() * off)
		# Arms: the one opposite the stepping leg forward (a turn about her x), the other back.
		for side in 2:
			var arm := _arms[side]
			if arm < 0:
				continue
			var ang := deg_to_rad(ARM_SWING) * lift * (1.0 if side == swing else -1.0)
			_set_global_rot(arm, Quaternion(Vector3.RIGHT, ang) * _sk.get_bone_global_pose(arm).basis.get_rotation_quaternion())
	# Each foot where it's planted or on its way, in her root's frame now.
	for f in 2:
		var at := Transform3D()
		var found := false
		for mv: Array in _walk.moves:
			if mv[0] != f or t < mv[3]:
				continue
			found = true
			if t >= mv[4]:
				at = mv[2]
			else:
				var e := _ease((t - mv[3]) / (mv[4] - mv[3]))
				var a: Transform3D = mv[1]
				var b: Transform3D = mv[2]
				at = Transform3D(Basis(a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), e)),
					a.origin.lerp(b.origin, e) + Vector3.UP * LIFT * _unit * sin(PI * (t - mv[3]) / (mv[4] - mv[3])))
		if not found:
			# Not moved yet: where it started.
			for mv: Array in _walk.moves:
				if mv[0] == f:
					at = mv[1]
					break
		_leg(f, into * at)
	_guest.transform = _node0 * _k * path * _k.affine_inverse()
	return _t >= T


## Bends leg f (two-bone IK) so its ankle is at target (skeleton space), the knee forward, the
## foot turned as target is.
func _leg(f: int, target: Transform3D) -> void:
	var th := _legs[f][0]
	var ca := _legs[f][1]
	var ft := _legs[f][2]
	if th < 0 or ca < 0 or ft < 0:
		return
	var a := _sk.get_bone_global_pose(th)
	var b := _sk.get_bone_global_pose(ca)
	var c := _sk.get_bone_global_pose(ft)
	var l1 := a.origin.distance_to(b.origin)
	var l2 := b.origin.distance_to(c.origin)
	var to := target.origin - a.origin
	var dist := clampf(to.length(), absf(l1 - l2) + 0.001 * _unit, l1 + l2 - 0.001 * _unit)
	var u := to.normalized()
	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var fwd := Vector3(0, 0, 1)
	var side := (fwd - u * fwd.dot(u)).normalized()
	var knee := a.origin + u * (l1 * cos_a) + side * (l1 * sqrt(1.0 - cos_a * cos_a))
	var q1 := Quaternion((b.origin - a.origin).normalized(), (knee - a.origin).normalized())
	_set_global_rot(th, q1 * a.basis.get_rotation_quaternion())
	b = _sk.get_bone_global_pose(ca)
	c = _sk.get_bone_global_pose(ft)
	var q2 := Quaternion((c.origin - b.origin).normalized(), (target.origin - b.origin).normalized())
	_set_global_rot(ca, q2 * b.basis.get_rotation_quaternion())
	_set_global_rot(ft, target.basis.get_rotation_quaternion())


## Turns bone b so its skeleton-space rotation is q.
func _set_global_rot(b: int, q: Quaternion) -> void:
	var p := _sk.get_bone_parent(b)
	var pq := _sk.get_bone_global_pose(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	_sk.set_bone_pose_rotation(b, (pq.inverse() * q).normalized())


# ---------------------------------------------------------------- mirroring

## Her pose as it is now, mirrored (her other side's, as in a mirror), standing where she
## stands (guest_poser.gd's "Mirror pose").
func mirror_now() -> void:
	for b in _n:
		_to_r[b] = _sk.get_bone_pose_rotation(b)
		_to_p[b] = _sk.get_bone_pose_position(b)
		_to_s[b] = _sk.get_bone_pose_scale(b)
	var at := _floor_of(_to_r, _to_p)
	_mirror_pose()
	_reroot(_to_r, _to_p)
	var br := at * Transform3D(Basis(_to_r[_root]), _to_p[_root])
	_to_r[_root] = br.basis.get_rotation_quaternion()
	_to_p[_root] = br.origin
	for b in _n:
		_sk.set_bone_pose_rotation(b, _to_r[b])
		_sk.set_bone_pose_position(b, _to_p[b])
		_sk.set_bone_pose_scale(b, _to_s[b])


# ---------------------------------------------------------------- fidgets

## secret_guest.gd calls this as her clip comes round to its end: after every few plays of it
## (between plays_min and plays_max) starts a random fidget there instead (true if it did), never
## the one just played. The end she comes back to after one doesn't count: her clip goes round
## once more first.
func clip_ended() -> bool:
	if _just_back:
		_just_back = false
		return false
	var n := fidgets.size() + baked.size()
	if fidgets_on < 0.5 or playing or n == 0:
		return false
	_plays_left -= 1
	if _plays_left > 0:
		return false
	_plays_left = _plays()
	var i := randi() % n
	if n > 1 and i == _last_fidget:
		i = (i + 1 + randi() % (n - 1)) % n
	_last_fidget = i
	_play_fidget(i)
	return true


func _plays() -> int:
	return randi_range(roundi(minf(plays_min, plays_max)), roundi(maxf(plays_min, plays_max)))


## Plays fidget i (yours, then the baked ones) from her clip, and back to it.
func _play_fidget(i: int) -> void:
	if playing:
		stop()
	if i < fidgets.size():
		_start(fidgets[i].steps, true)
	elif i - fidgets.size() < baked.size():
		var a: Animation = _baked_anims.get(baked[i - fidgets.size()])
		if a != null:
			_start([{"do": "baked", "name": baked[i - fidgets.size()]}], true)


## "Play it": the fidget picked.
func try_fidget() -> void:
	_play_fidget(roundi(pick))


## "Keep as fidget": a copy of the sequence as it is now.
func keep_fidget() -> void:
	if steps.is_empty():
		return
	if _editing_own >= 0 and _editing_own < fidgets.size():
		fidgets[_editing_own].steps = steps.duplicate(true)
		_save_fidgets()
		pick = float(_editing_own)
		print("Guest animation: put the sequence back as %s" % fidgets[_editing_own].name)
		return
	var n := 1
	var names := _fidget_names()
	while names.has("Fidget %d" % n):
		n += 1
	fidgets.append({"name": "Fidget %d" % n, "steps": steps.duplicate(true)})
	_save_fidgets()
	pick = float(fidgets.size() - 1)
	print("Guest animation: kept the sequence as Fidget %d" % n)


## "Delete it": the fidget picked, if it's one of yours (a baked one is a file: delete that).
func delete_fidget() -> void:
	var i := roundi(pick)
	if i >= fidgets.size() and i - fidgets.size() < baked.size():
		_delete_baked(baked[i - fidgets.size()])
		return
	if i < 0 or i >= fidgets.size():
		return
	print("Guest animation: deleted %s" % fidgets[i].name)
	fidgets.remove_at(i)
	if _editing_own == i:
		_stop_editing()
	elif _editing_own > i:
		_editing_own -= 1
	_save_fidgets()
	pick = 0.0


## A baked fidget made on this headset (BAKED_TO) deleted: one the project has too goes back to
## the project's; the project's own can't be deleted here (delete its file in BAKED_RES).
func _delete_baked(name: String) -> void:
	var mine := BAKED_TO.path_join(name + ".res")
	if not FileAccess.file_exists(mine):
		print("Guest animation: %s is the project's (delete %s.res in models/npcobserver/baked)" % [name, name])
		return
	DirAccess.remove_absolute(mine)
	var shipped := BAKED_RES.path_join(name + ".res")
	var a: Animation = load(shipped) as Animation if ResourceLoader.exists(shipped) else null
	if a != null:
		add_baked(name, a)
		print("Guest animation: deleted this headset's %s; the project's is back" % name)
		return
	_baked_anims.erase(name)
	baked.remove_at(baked.find(name))
	if _editing == name:
		_stop_editing()
	print("Guest animation: deleted %s" % name)
	pick = 0.0
	_relabel_fidgets()


## "Edit it": the fidget picked into the sequence above, to change. Yours: its steps (on your key
## frames). A baked one: its steps on key frames of its own in your list (copies of the ones its
## file keeps: bake() puts them in its "source" meta), each marked with the fidget it's for, so
## editing it again takes you back to them (and your changes) instead of adding more (_copies_of).
## Then pick a step and she shows its key frame: change her with the pose controls (Guest pose,
## Guest breasts), "Replace with this", play the sequence, and "Bake it" remakes that baked
## fidget (on this headset: BAKED_TO, over the project's; the command to copy it to the project
## is printed), or "Keep as fidget" puts yours back. Which one you're changing is kept with the
## sequence, so that still holds after a restart.
func edit_fidget() -> void:
	_edit_fidget(false)


## "Edit it, from the start": as Edit it, but a baked fidget's key frames in your list are put
## back as its file has them (your changes to them dropped; nothing added if they're there).
func edit_fidget_fresh() -> void:
	_edit_fidget(true)


func _edit_fidget(fresh: bool) -> void:
	var i := roundi(pick)
	if playing:
		stop()
	if i >= 0 and i < fidgets.size():
		steps = (fidgets[i].steps as Array).duplicate(true)
		_editing = ""
		_editing_own = i
		print("Guest animation: %s in the sequence to change (Keep as fidget puts it back)" % fidgets[i].name)
	elif i >= fidgets.size() and i - fidgets.size() < baked.size():
		var name := baked[i - fidgets.size()]
		var a: Animation = _baked_anims.get(name)
		var src: Variant = a.get_meta("source", null) if a != null else null
		if not (src is Dictionary and src.get("keys") is Array and src.get("steps") is Array):
			print("Guest animation: %s keeps no key frames to change (baked before they were kept)" % name)
			return
		var all: Array = _poser.keys()
		var nums := _copies_of(name, src, all)
		var added := 0
		var reset := 0
		for j in nums.size():
			var k: Dictionary = (src.keys[j] as Dictionary).duplicate(true)
			k["fidget"] = name
			k["fidget_key"] = j + 1
			if nums[j] == 0:
				all.append(k)
				nums[j] = all.size()
				added += 1
			elif fresh:
				all[nums[j] - 1] = k
				reset += 1
			else:
				all[nums[j] - 1]["fidget"] = name   # (marked, if it wasn't)
				all[nums[j] - 1]["fidget_key"] = j + 1
		_poser.write_keys(all)
		steps = []
		for s: Dictionary in src.steps:
			var c := s.duplicate(true)
			if c.get("do") == "key":
				c.key = nums[clampi(int(c.key), 1, nums.size()) - 1]
			steps.append(c)
		_editing = name
		_editing_own = -1
		print("Guest animation: %s in the sequence to change, on key frames %s (%d added, %d put back as its file has them; Bake it remakes it)" % [
			name, ", ".join(nums.map(func(x: int) -> String: return str(x))), added, reset])
	else:
		return
	_pick(steps.size())
	_save()
	_relabel_edit()


## Baked fidget name's key frames in your list (all, as the key frames file has them), for its
## source key frames 1..n: their numbers (1 up; 0 where there's none yet). The ones marked as
## its; failing any, ones from before they were marked: the sequence's, if it's that fidget's
## steps on key frames of their own (you were changing it), else the last run of n in a row that
## are exactly its own.
func _copies_of(name: String, src: Dictionary, all: Array) -> Array[int]:
	var n: int = (src.keys as Array).size()
	var out: Array[int] = []
	out.resize(n)
	for i in all.size():
		var k: Dictionary = all[i]
		if str(k.get("fidget", "")) == name:
			var j := int(k.get("fidget_key", 0))
			if j >= 1 and j <= n:
				out[j - 1] = i + 1
	if out.count(0) < n:
		return out   # (some marked: any missing come anew)
	var from_seq := _steps_on(src.steps as Array, n, all)
	if not from_seq.is_empty():
		return from_seq
	for s in range(all.size() - n, -1, -1):
		var same := true
		for j in n:
			var k: Dictionary = all[s + j]
			if k.has("fidget") or JSON.stringify(k.get("pose", {})) != JSON.stringify((src.keys[j] as Dictionary).get("pose", {})):
				same = false
				break
		if same:
			for j in n:
				out[j] = s + j + 1
			return out
	return out


## If the sequence is src_steps (the same steps, timings and mirroring) on key frames of its own,
## unmarked, one for each of its n: their numbers, for its key frames 1..n; else [].
func _steps_on(src_steps: Array, n: int, all: Array) -> Array[int]:
	var none: Array[int] = []
	if steps.size() != src_steps.size() or _editing_own >= 0:
		return none
	var map := {}
	for i in steps.size():
		var a: Dictionary = steps[i]
		var b: Dictionary = src_steps[i]
		if a.get("do") != b.get("do") or bool(a.get("mirror", false)) != bool(b.get("mirror", false)):
			return none
		for f: String in ["blend", "hold"]:
			if not is_equal_approx(float(a.get(f, 0.0)), float(b.get(f, 0.0))):
				return none
		if a.get("do") == "key":
			var j := int(b.key)
			var k := int(a.key)
			if int(map.get(j, k)) != k or k < 1 or k > all.size() or (all[k - 1] as Dictionary).has("fidget"):
				return none
			map[j] = k
	if map.size() != n or _invert(map).size() != n:   # (one key frame for each)
		return none
	var out: Array[int] = []
	for j in range(1, n + 1):
		if not map.has(j):
			return none
		out.append(int(map[j]))
	return out


static func _invert(d: Dictionary) -> Dictionary:
	var out := {}
	for k: Variant in d:
		out[d[k]] = k
	return out


func _stop_editing() -> void:
	_editing = ""
	_editing_own = -1
	_relabel_edit()


func _relabel_edit() -> void:
	if _main == null or _main.get("tune") == null:
		return
	_main.tune.relabel_action(self, "bake", "The sequence, as an animation" + (" (remakes %s)" % _editing if _editing != "" else ""))
	_main.tune.relabel_action(self, "keep_fidget", _keep_label())


## The sequence with the key frames it uses (copies, numbered 1 up in the order first used), to
## keep in a baked fidget so it can be changed later (edit_fidget).
func _source(list: Array) -> Dictionary:
	var all: Array = _poser.keys() if _poser != null else []
	var keys := []
	var num := {}
	var out := []
	for s: Dictionary in list:
		var c := s.duplicate(true)
		if c.get("do") == "key":
			var k := int(c.key)
			if not num.has(k) and k >= 1 and k <= all.size():
				var kd: Dictionary = (all[k - 1] as Dictionary).duplicate(true)
				kd.erase("fidget")
				kd.erase("fidget_key")
				keys.append(kd)
				num[k] = keys.size()
			c.key = num.get(k, 1)
		out.append(c)
	return {"keys": keys, "steps": out}


func _fidget_names() -> PackedStringArray:
	var out := PackedStringArray()
	for f: Dictionary in fidgets:
		out.append(str(f.name))
	for b: String in baked:
		out.append("Baked: " + b)
	if out.is_empty():
		out.append("(none yet)")
	return out


func _keep_label() -> String:
	if _editing_own >= 0 and _editing_own < fidgets.size():
		return "The sequence above (puts back %s)" % fidgets[_editing_own].name
	return "The sequence above (%d kept)" % fidgets.size() if not fidgets.is_empty() else "The sequence above"


func _relabel_fidgets() -> void:
	if _main == null or _main.get("tune") == null:
		return
	_main.tune.set_names(self, "pick", _fidget_names())
	_main.tune.relabel_action(self, "keep_fidget", _keep_label())


func _load_fidgets() -> void:
	if not FileAccess.file_exists(FIDGET_FILE):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIDGET_FILE))
	if d is Array:
		for f: Variant in d:
			if f is Dictionary and f.get("steps") is Array and not (f.steps as Array).is_empty():
				fidgets.append(f)


func _save_fidgets() -> void:
	var f := FileAccess.open(FIDGET_FILE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(fidgets, "\t") + "\n")
	_relabel_fidgets()


## Her way back from a fidget: to her clip's pose at the time it paused (bones it doesn't move
## at their rest) and her face as it was, on her spot.
func _back_pose() -> void:
	_sample(_poser.clip_time(), false)
	# Bones her clip doesn't move (her toes, helper bones...) at their rest, as her clip has them
	# (not as they were when the fidget began: paused in a pose you were changing, they'd keep it).
	for b in _n:
		if _rot_track[b] < 0:
			_to_r[b] = _sk.get_bone_rest(b).basis.get_rotation_quaternion()
		if _pos_track[b] < 0:
			_to_p[b] = _rest_p[b]
		_to_s[b] = Vector3.ONE
		_back_r[b] = _to_r[b]
		_back_p[b] = _to_p[b]
		_back_s[b] = _to_s[b]
	_back_node = _spot * _k * _reroot(_to_r, _to_p) * _k.affine_inverse()
	var face: Node = _poser.get("face")
	_face_from = face.weights.duplicate() if face != null else {}
	_face_to = _face_before


## A fidget's over: her clip's pose exactly, on her spot, and her clip on again.
func _end_fidget() -> void:
	playing = false
	_fidget = false
	_just_back = true
	set_process(false)
	for b in _n:
		_sk.set_bone_pose_rotation(b, _back_r[b])
		_sk.set_bone_pose_position(b, _back_p[b])
		_sk.set_bone_pose_scale(b, _back_s[b])
	_guest.transform = _spot
	_poser.resume()


# ---------------------------------------------------------------- baking

## A baked animation (from bake(), or a file of them) to offer as a fidget.
func add_baked(name: String, a: Animation) -> void:
	_baked_anims[name] = a
	if not baked.has(name):
		baked.append(name)
	_relabel_fidgets()


## "Bake it": plays the sequence through at BAKE_FPS (at once, unseen) and keeps every frame as
## an Animation: every bone's rotation (and position where it moves), her travel put on her root
## bone (starting between her feet at the skeleton's origin, as a key frame's posture is, so it
## plays from wherever she stands), and her face's shapes as blend shape tracks (the face's on
## her head mesh, the tongue's and eyes' own on theirs). Saved to BAKED_TO/<name>.res and
## offered as a fidget; copy it to BAKED_RES for every headset.
func bake() -> void:
	if steps.is_empty() or _sk == null:
		return
	var face: Node = _poser.get("face")
	_baking = true
	_start(steps, false)
	var node0 := _guest.transform   # (folded: she stands at her skeleton's origin)
	var dt := 1.0 / BAKE_FPS
	var frames: Array = []
	frames.append(_bake_frame(face, node0))
	while playing and frames.size() < 300 * BAKE_FPS:
		_process(dt)
		frames.append(_bake_frame(face, node0))
	_baking = false
	var a := Animation.new()
	a.length = (frames.size() - 1) * dt
	a.step = dt
	for b in _n:
		var r_moves := _rot_track[b] >= 0
		var p_moves := _pos_track[b] >= 0
		for f: Array in frames:
			r_moves = r_moves or not (f[0][b] as Quaternion).is_equal_approx(frames[0][0][b])
			p_moves = p_moves or (f[1][b] as Vector3).distance_to(frames[0][1][b]) > 0.001
		var path := NodePath("%s:%s" % [_sk_path, _sk.get_bone_name(b)])
		var tr := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(tr, path)
		for i in frames.size() if r_moves else 1:
			a.rotation_track_insert_key(tr, i * dt, frames[i][0][b])
		if p_moves:
			var tp := a.add_track(Animation.TYPE_POSITION_3D)
			a.track_set_path(tp, path)
			for i in frames.size():
				a.position_track_insert_key(tp, i * dt, frames[i][1][b])
		var s_used := false
		for f: Array in frames:
			s_used = s_used or not (f[3][b] as Vector3).is_equal_approx(Vector3.ONE)
		if s_used:
			var ts := a.add_track(Animation.TYPE_SCALE_3D)
			a.track_set_path(ts, path)
			for i in frames.size():
				a.scale_track_insert_key(ts, i * dt, frames[i][3][b])
	# The face: every shape it ever has.
	var used := {}
	for f: Array in frames:
		for k: String in f[2]:
			used[k] = true
	for k: String in used:
		var mi: MeshInstance3D = face.mesh_of(k) if face != null else null
		if mi == null:
			continue
		var tb := a.add_track(Animation.TYPE_BLEND_SHAPE)
		a.track_set_path(tb, NodePath("%s:morph_%s" % [_clip_root.get_path_to(mi), k.substr(1)]))
		for i in frames.size():
			a.blend_shape_track_insert_key(tb, i * dt, float(frames[i][2].get(k, 0.0)))
	a.optimize()
	a.set_meta("source", _source(steps))   # (to change it later: edit_fidget)
	DirAccess.make_dir_recursive_absolute(BAKED_TO)
	var name := _editing
	if name == "":
		var n := 1
		while FileAccess.file_exists("%s/baked_%d.res" % [BAKED_TO, n]) or baked.has("baked_%d" % n):
			n += 1
		name = "baked_%d" % n
	var err := ResourceSaver.save(a, "%s/%s.res" % [BAKED_TO, name])
	print("Guest animation: baked the sequence (%.1f s, %d tracks) as %s/%s.res (%s). To keep it for every headset: adb exec-out run-as com.homebrew.hangoutmansion cat files/guest_baked/%s.res > models/npcobserver/baked/%s.res" % [
		a.length, a.get_track_count(), BAKED_TO, name, error_string(err), name, name])
	add_baked(name, a)
	pick = float(fidgets.size() + baked.find(name))
	_poser.play()   # (back to her clip, on her spot)


## Her pose now with her travel since node0 on her root bone, and her face.
func _bake_frame(face: Node, node0: Transform3D) -> Array:
	var r: Array[Quaternion] = []
	var p: Array[Vector3] = []
	var sc: Array[Vector3] = []
	r.resize(_n)
	p.resize(_n)
	sc.resize(_n)
	for b in _n:
		r[b] = _sk.get_bone_pose_rotation(b)
		p[b] = _sk.get_bone_pose_position(b)
		sc[b] = _sk.get_bone_pose_scale(b)
	var travel := _k.affine_inverse() * node0.affine_inverse() * _guest.transform * _k
	var root := travel * Transform3D(Basis(r[_root]), p[_root])
	r[_root] = root.basis.get_rotation_quaternion()
	p[_root] = root.origin
	return [r, p, face.weights.duplicate() if face != null else {}, sc]


## Plays baked animation step s (blending in from her pose over its first BACK_BLEND s).
func _tick_baked(s: Dictionary) -> bool:
	var a: Animation = _baked_anims.get(str(s.name))
	if a == null:
		return true
	if _bk_for != a:
		# Which track moves which bone, and which shape (by its mesh's prefix: f, t or e).
		_bk_for = a
		_bk_rot.resize(_n)
		_bk_pos.resize(_n)
		_bk_scl.resize(_n)
		_bk_scl.fill(-1)
		_bk_rot.fill(-1)
		_bk_pos.fill(-1)
		_bk_face.clear()
		var face: Node = _poser.get("face")
		for t in a.get_track_count():
			var path := a.track_get_path(t)
			match a.track_get_type(t):
				Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D:
					var b := _sk.find_bone(path.get_concatenated_subnames())
					if b >= 0:
						if a.track_get_type(t) == Animation.TYPE_ROTATION_3D:
							_bk_rot[b] = t
						elif a.track_get_type(t) == Animation.TYPE_POSITION_3D:
							_bk_pos[b] = t
						else:
							_bk_scl[b] = t
				Animation.TYPE_BLEND_SHAPE:
					var mi := _clip_root.get_node_or_null(NodePath(str(path).get_slice(":", 0))) as MeshInstance3D
					var k: String = face.key_of(mi, path.get_concatenated_subnames()) if face != null and mi != null else ""
					if k != "":
						_bk_face.append([t, k])
	var c := minf(_t, a.length)
	var w := _ease(_t / BACK_BLEND)
	for b in _n:
		if _bk_rot[b] >= 0:
			_sk.set_bone_pose_rotation(b, _from_r[b].slerp(a.rotation_track_interpolate(_bk_rot[b], c), w))
		if _bk_pos[b] >= 0:
			_sk.set_bone_pose_position(b, _from_p[b].lerp(a.position_track_interpolate(_bk_pos[b], c), w))
		_sk.set_bone_pose_scale(b, _from_s[b].lerp(a.scale_track_interpolate(_bk_scl[b], c) if _bk_scl[b] >= 0 else Vector3.ONE, w))
	var face: Node = _poser.get("face")
	if face != null:
		for f: Array in _bk_face:
			var k: String = f[1]
			face.set_weight(k, lerpf(float(_face_from.get(k, 0.0)), a.blend_shape_track_interpolate(f[0], c), w))
	return _t >= a.length


## For a screenshot (main.gd's "secret_fidget_*" views): baked fidget name played t s in, held.
func show_fidget(name: String, t: float) -> void:
	var i := baked.find(name)
	if i < 0:
		return
	_play_fidget(fidgets.size() + i)
	var dt := 1.0 / BAKE_FPS
	var s := 0.0
	while playing and s < t:
		_process(dt)
		s += dt
	set_process(false)
