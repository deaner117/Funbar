extends Node
## Posing the secret room guest by hand, to make new animations from (secret_guest.gd makes it).
## Its controls are on her own big Tune panel (tune_panel.gd; "Her controls" on the menu's Tune
## page opens it), under "Guest pose":
## - "Play / pause" stops her clip where she is (moving any pose slider does too) and starts it
##   again. Playing drops the pose's changes (save it first).
## - "Part to move" picks a part of her (a bone, or a few that move together, as her fingers),
##   and "Bend", "Turn" and "Tilt" rotate it, by degrees from where her paused clip (or the key
##   frame loaded) had it; children go with it. 0 is always that pose.
##   On her body, head and breasts they turn about her own axes (as she stands: x to her left,
##   y up, z ahead), one turn made in a fixed order (Godot's Euler YXZ: Tilt, then Bend, then
##   Turn), so only Turn's axis is always straight up: Bend's turns with Turn, and Tilt's with
##   Turn and Bend (at Bend +-90 Tilt's lines up with Turn's, and the two do the same).
##   Her arms and legs (collarbone, upper arm, forearm, hand, thigh, calf, foot, toes) turn about
##   their own axes as paused instead (OWN_AXES, _own_axes), the ones their joint limits use, so
##   each slider always does the same to the joint wherever the limb points: Bend swings it
##   toward its front (a hand toward its palm, an arm or thigh forward, an elbow or knee bending,
##   a foot or toes up), Tilt swings it sideways (a hand toward its thumb, an arm or leg out
##   from her side), Turn twists it along its length. Bend and Tilt are one swing (their sum, so
##   neither changes the other's way), then Turn. Left and right mirror each other.
##   "Axis lines" shows which way each turns the part picked while she's paused (_update_axes):
##   from its joint, a line along the axis each slider turns it about now (Bend red, Turn green,
##   Tilt blue) with a curved arrow round it the way a positive value turns. A line is dim where
##   its joint's limits stop a positive turn (pushed past a joint's range, a slider only slides
##   the part along its edge).
## - Hands, fingers and thumbs: "Curl" bends them toward the palm (each finger's three joints
##   together, the last a little less; on a hand, the wrist toward the palm) and "Spread" swings
##   them sideways in the palm's plane (on "fingers" they fan out about the middle finger,
##   on a hand it tips the wrist toward the thumb). These replace Bend, Turn and Tilt on fingers
##   and thumbs (a finger only bends one way); "index", "middle finger", "ring finger" and
##   "pinky" move one finger alone (_curl, _setup_curl). Joint limits still apply.
## - "Reach left / up / ahead" (cm, her axes), on a hand or foot, bends the limb to put it
##   there (two-bone IK, the hand keeping the way it faces); on a forearm or calf it swings the
##   elbow or knee toward there, the hand or foot staying put. Other parts don't move by it.
## - Her joints keep to what real ones do (LIMITS, from her relaxed rest pose): elbows, knees,
##   fingers and toes are hinges, the rest ball joints with a range each way and a twist; a
##   turn or reach past one stops there. Only the joints touched are held to them (her clip
##   and loaded key frames stay as they are), and no bone ever stretches or moves off its joint.
## - "Guest breasts": Together, Up, Forward, Push-up (together, up, forward and fuller at
##   once, as a push-up bra) and Fullness move each breast as a whole (its bone and its rib
##   root, which carries the side of her chest); a turn of the Breasts parts pivots about her
##   chest wall, so the whole breast tips, not just its tip. "Gravity" and "Jiggle": always on,
##   after her clip, sequence or pose (a SkeletonModifier3D, so never in a key frame): as her
##   chest tips her breasts hang toward the floor; as her upper body moves they lag on a spring
##   and bounce back (any animation jiggles by itself, no key frames for it).
## - "Body up / ahead / left" moves her whole body (her hips) from where it was.
## - The desk (secret_desk.gd): always on (as gravity; "Desk contact" turns it off), her hands
##   coming down on its top lie flat on it, fingers off the glass, her elbows and breasts rest
##   on it and her front stays behind its edge (_desk_body, _desk_arm, _desk_breast). Her arms
##   push her breasts aside where they would go into them (_arm_breast, always on). "Hands on
##   desk" leans her over it with both hands on it, a pose to start from.
## Every change is worked out again from the pose as paused or loaded (_pose_all), in order:
## turns, body, breasts, reaches, curls, then the joint limits.
## - "Save key frame" adds the pose to user://guest_keyframes.jsonl (on the headset:
##   adb shell run-as com.homebrew.hangoutmansion cat files/guest_keyframes.jsonl), one line
##   each, kept across runs: every bone's local rotation, position and scale, the changes made, the
##   face's shapes (guest_face.gd, "Guest face" on the panel) and where in her clip it
##   started. Key frames to build animations from, or blend to.
## - "Load next" / "Load previous" show the saved key frames in turn (paused), to check them or
##   carry on from one. "Replace with this" overwrites the one loaded with the pose as it is now
##   (load, change, replace); "Delete key frame" deletes it (the ones after move up a number, and
##   guest_anim.gd drops the sequence's and fidgets' steps that used it and renumbers the rest).
## - "Ghost" shows a saved key frame as a see-through copy of her (guest_ghost.gd), to pose the
##   next key frame against: how far she's moved from it, so steps aren't too big or too small.
## - "Mirror pose" flips her pose and face left to right (then that's the pose to change).
## - "Reset pose" drops the changes (back to the paused clip's pose or the loaded key frame);
##   her face keeps its shapes ("Reset face" drops those). Her clip's Play drops both.
## guest_anim.gd plays sequences of key frames (and moves) on her: touching any of these stops
## one where it is, to pose or save her from there; "Play" takes her back to her spot.
## Local only, as she is. Costs nothing while untouched: bones are set only when a slider moves.

const Kit := preload("res://src/core/kit.gd")
const Ghost := preload("res://src/characters/guest_ghost.gd")
const SECTION := "Guest pose"
const KEYFRAMES := "user://guest_keyframes.jsonl"
const JAW_OPEN := 22.0   # deg: the jaw's Bend with the face's "Mouth open" all the way
const SECTION_B := "Guest breasts"
## A breast turns and swings about a point this far behind its bone (cm, her chest's -z).
const PIVOT_BACK := 9.0
const BREAST_TURN := 25.0   # deg, the most a breast part's turn tips it
## Her left breast's mound on her mesh (m; her right's mirrored): its middle (x, y), its reach
## [in, out, down, up], the share of that that's all breast, and how far forward (z) it starts.
const MOUND := Vector2(0.095, 1.38)
const MOUND_R := Vector4(0.07, 0.08, 0.09, 0.09)
const MOUND_CORE := 0.5
const MOUND_FRONT := 0.03
## Push-up at 1: each breast together, up and forward (cm) and fuller (x).
const PUSHUP := [2.2, 2.0, 0.8, 1.07]
## Gravity at 1: how far her breasts drop toward the floor (cm) with her chest a quarter turn
## over (bent double or lying down; twice that upside down).
const GRAV_SAG := 4.0
## Jiggle at 1: each breast's spring (its bounce a second, and its damping: 1 wouldn't bounce)
## and the most it lags (cm).
const JIGGLE_HZ := 2.6
const JIGGLE_DAMP := 0.2
const JIGGLE_MAX := 3.0
## The desk (secret_desk.gd) she touches (m): her palm's middle over its top when the hand lies
## on it, how near it starts turning flat, how far down through it a hand still counts as on it
## (deeper, she's reaching under it), her elbow's and fingers' bones over it (and a fingertip
## past its last bone), a breast's skin from its bone (breast_cm, below), and her front kept off its edge.
const PALM_H := 0.012
const NEAR := 0.04
const THROUGH := 0.12
const ELBOW_H := 0.035
const FINGER_H := 0.008
const FINGER_TIP := 0.02
const BODY_GAP := 0.015
## A hand flat on the desk: its thumb swung out from the fingers (deg; Spread's way) and curled.
const THUMB_OUT := 25.0
const THUMB_CURL := 0.0
## Her arms against her breasts (_arm_breast; m): a breast's middle ahead of its bone (her
## chest's z), and her forearm's thickness against her upper arm's (that and the rest: the
## Guest breasts rows, below).
const BREAST_AHEAD := 0.015
const FOREARM := 0.78
## Her front, as bones and how far ahead of them (m): her lower belly, belly, thighs and knees.
const FRONT := [["Hip", 0.11], ["Waist", 0.11], ["L_Thigh", 0.08], ["R_Thigh", 0.08], ["L_Calf", 0.06], ["R_Calf", 0.06]]
## "Hands on the desk": her lean (parts bent forward, deg), and her hands this far in from its
## edge and apart (m).
const LEAN := [["Waist", 20.0], ["Chest", 12.0]]
const HANDS_IN := 0.15
const HANDS_APART := 0.38
## A flat hand's wrist bone: over the glass, and back from its palm's middle (m).
const WRIST_H := 0.03
const WRIST_BACK := 0.045
## How far each joint goes from her rest pose (she stands relaxed: arms down, palms in), deg.
## Her left side's (x mirrored for her right; "*_" is both). A ball joint: ["ball", e1, e2,
## [toward +e1, -e1, +e2, -e2], twist, its direction if not toward its child] (e1 and e2 her axes:
## x to her left, y up, z ahead; between two the limit's an ellipse). A hinge: ["hinge", the way it
## bends ("palm": toward her palm), [from straight (its parent's line), most bent], twist, how far
## it may lean off its line (a real elbow's carrying angle; her rig's fingers fan)]. Her clip
## stays inside all of them (checked at six points through it).
const LIMITS := {
	"Pelvis": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [25, 25, 20, 20], 15, Vector3.UP],
	"Waist": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [40, 25, 25, 25], 25, Vector3.ZERO],
	"Spine01": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [30, 20, 20, 20], 20, Vector3.ZERO],
	"Spine02": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [25, 15, 15, 15], 20, Vector3.ZERO],
	"NeckTwist01": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [30, 30, 25, 25], 20, Vector3.ZERO],
	"NeckTwist02": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [25, 25, 20, 20], 20, Vector3.ZERO],
	"Head": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [40, 40, 30, 30], 70, Vector3.UP],
	"*_Clavicle": ["ball", Vector3(0, 0, 1), Vector3(0, 1, 0), [25, 20, 30, 10], 20, Vector3.ZERO],
	"*_Upperarm": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [165, 55, 165, 35], 90, Vector3.ZERO],
	"*_Forearm": ["hinge", Vector3(0, 0, 1), [-3, 145], 85, 10],
	"*_Hand": ["ball", "palm", Vector3(0, 0, 1), [75, 85, 30, 30], 60, Vector3.ZERO],
	"*_Thumb1": ["ball", "palm", Vector3(0, 0, 1), [45, 30, 35, 35], 30, Vector3.ZERO],
	"*_Thumb2": ["hinge", "palm", [-10, 60], 10, 20],
	"*_Thumb3": ["hinge", "palm", [-15, 80], 10, 20],
	"*_Thigh": ["ball", Vector3(0, 0, 1), Vector3(1, 0, 0), [125, 35, 55, 25], 45, Vector3.ZERO],
	"*_Calf": ["hinge", Vector3(0, 0, -1), [-3, 150], 10, 10],
	"*_Foot": ["ball", Vector3(0, 1, 0), Vector3(1, 0, 0), [25, 45, 25, 25], 40, Vector3.ZERO],
	"*_ToeBase": ["ball", Vector3(0, 1, 0), Vector3(1, 0, 0), [40, 35, 20, 20], 25, Vector3.ZERO],
}
## The joints whose Bend, Turn and Tilt are about their own axes (her arms and legs), not hers.
const OWN_AXES := ["*_Clavicle", "*_Upperarm", "*_Forearm", "*_Hand", "*_Thigh", "*_Calf", "*_Foot", "*_ToeBase"]
## The parts there are to move: [name, its bones (without the model's numeric suffix)].
const FINGERS := ["Index1", "Index2", "Index3", "Mid1", "Mid2", "Mid3", "Ring1", "Ring2", "Ring3",
	"Pinky1", "Pinky2", "Pinky3"]
const THUMB := ["Thumb1", "Thumb2", "Thumb3"]
const SIDED := [["collarbone", ["Clavicle"]], ["upper arm", ["Upperarm"]], ["forearm", ["Forearm"]],
	["hand", ["Hand"]], ["fingers", FINGERS], ["thumb", THUMB], ["index", ["Index1", "Index2", "Index3"]],
	["middle finger", ["Mid1", "Mid2", "Mid3"]], ["ring finger", ["Ring1", "Ring2", "Ring3"]],
	["pinky", ["Pinky1", "Pinky2", "Pinky3"]], ["thigh", ["Thigh"]],
	["calf", ["Calf"]], ["foot", ["Foot"]], ["toes", ["ToeBase"]], ["breast", ["Breast"]]]
## (A part of a chain, as the tongue, turns each bone by the same, so the chain curls.)
## Curl and Spread (a hand, its fingers or thumb; _curl): each joint's share of the curl (by its
## bone's last digit; the hand's is 1), and each knuckle's way and share of the spread (+: toward
## the thumb's side; all the fingers at once fan out from the middle one, one finger alone goes
## away from it).
const CURL_SHARE := {"1": 1.0, "2": 1.0, "3": 0.8}
const SPREAD := {"Hand": 1.0, "Thumb1": 1.0, "Index1": 1.0, "Mid1": 0.15, "Ring1": -0.6, "Pinky1": -1.0}
const MIDDLE := [["Whole body", ["Hip"]], ["Pelvis", ["Pelvis"]], ["Waist", ["Waist"]],
	["Chest", ["Spine01"]], ["Upper chest", ["Spine02"]], ["Breasts", ["L_Breast", "R_Breast"]],
	["Neck", ["NeckTwist01"]], ["Upper neck", ["NeckTwist02"]], ["Head", ["Head"]],
	["Jaw", ["JawRoot"]], ["Tongue", ["Tongue01", "Tongue02", "Tongue03"]],
	["Tongue tip", ["Tongue02", "Tongue03"]], ["Eyes", ["L_Eye", "R_Eye"]]]

## Paused: her clip doesn't run (secret_guest.gd asks).
var paused := false
var _sk: Skeleton3D
var _ap: AnimationPlayer
var _names := PackedStringArray()   # the parts' names
var _bones: Array[PackedInt32Array] = []   # each part's bones
var _hip := -1
# The pose being changed (as paused or loaded): each bone's local rotation and position, and
# its global basis.
var _rot: Array[Quaternion] = []
var _pos: Array[Vector3] = []
var _glob: Array[Basis] = []
var _off := {}          # part -> Vector3 (degrees: Bend, Turn, Tilt; see _turn_of)
var _scl: Array[Vector3] = []
var _mov := {}          # part -> Vector3 (cm along her x, y and z; hands, feet, forearms, calves)
var _fing := {}         # part -> Vector2 (deg: curl toward the palm, spread; hands, fingers, thumbs)
var _curl_ax := {}      # bone -> the axis it curls about, in its parent's frame (_setup_curl)
var _spread_ax := {}    # bone -> the axis it spreads about (a hand, a knuckle), in its parent's frame
var _bone_key := {}     # bone -> its name without side or suffix ("Index1", "Hand")
var _curl_parts := {}   # part -> true if Curl and Spread move it; 2 if only they do (fingers, thumb)
## The breasts' settings (Guest breasts): together, up, forward (cm), push-up (0 to 1), fullness (%).
var _bst := {}
## Gravity's and jiggle's strengths (0 off, 1 as GRAV_* and JIGGLE_*). Not part of a pose. (The
## owner's choice, 2026-12-10: 1.3 and 1.5 times the first ones.)
var gravity := 1.3
var jiggle := 1.5
## Her breasts against her arms and the desk (Guest breasts rows; cm): a breast's skin from its
## bone, her upper arm's thickness (her forearm FOREARM of it), and the most her arms push a
## breast aside. Not part of a pose.
var breast_cm := 6.0
var arm_cm := 4.5
var arm_push_cm := 5.0
var _jig_x := [Vector3.ZERO, Vector3.ZERO]   # each breast's weight (world)
var _jig_v := [Vector3.ZERO, Vector3.ZERO]
var _jig_a := [Vector3.ZERO, Vector3.ZERO]   # its anchor last frame
var _jig_frame := -100
var _grav: Node         # the Gravity modifier on her skeleton
var _chest := -1        # Spine02
var _chest_rest := Quaternion.IDENTITY   # its global rest rotation (her chest as she stands)
var _breast: Array[int] = []   # [left, right]
var _ribs: Array[int] = []     # their roots [left, right]
## The desk she stands at (secret_room.gd sets it): its shape (secret_desk.gd's Shape: top,
## inside(p, m), edge_near(from), clear(p, from, gap); world metres). Null: no desk.
var desk: Object
## Desk contact on (1) or off (0); always on, as gravity.
var desk_on := 1.0
var _hands := {}               # limb -> its hand's bones (_setup_desk)
## How long a hand or elbow takes to settle onto the desk (s) as it comes to it, or to let go as it
## leaves (each part of the contact eased in and out over it, not all at once). Tune row.
var contact_ease := 0.12
var _hand_w := {}              # limb -> how far its hand's desk contact is on (0..1, eased)
var _elbow_w := {}             # limb -> its elbow's
var _front: Array = []         # [bone, m ahead] (FRONT)
var _b_axis: Array[int] = []   # each breast bone's own axis out of her chest
var _b_out: Array[Vector3] = []
## Each limited joint: bone, its kind and ranges, set up from LIMITS (_setup_limits).
var _lims: Array[Dictionary] = []
var _lim_of := {}       # bone -> index in _lims
## Her arms' and legs' own axes (OWN_AXES), in each bone's own frame: [toward its front (Bend),
## sideways (Tilt), along it the way Turn twists, along it toward its child].
var _own := {}
## Arms and legs turn about their own axes (false: her body's, as the desk fidgets were made;
## tests/_desk_fidgets.gd sets it).
var own_axes := true
## Her limbs, for Move on a hand, foot, elbow or knee: [upper, lower, end bone, end's part,
## middle's part, side (1 left, -1 right), leg], and each one's elbow or knee axis (in its upper
## bone's frame, from the last pose it was bent in).
var _limbs: Array = []
var _hinge: Array[Vector3] = []
var _limb_part := {}    # part -> [limb, true if its end (hand or foot)]
var _body := Vector3.ZERO
var _part := 0
## "Axis lines" (1 on): see _update_axes.
var axis_lines := 1.0
var _axes: MeshInstance3D
var _axes_im: ImmediateMesh
var _axes_at := [-1, Vector3.ZERO, Vector3.ZERO, Basis()]   # (drawn for: part, turn, joint, her turn)
var _axes_free: Array[float] = [1.0, 1.0, 1.0]   # (each slider's, as last drawn: _free)
var _shown := -1        # the key frame Load showed last
var _ghost_i := 0       # the key frame the ghost shows (0: none)
var _ghost: Node3D      # (made when first shown)
var _seen := true
var _main: Node
## Her animation preview (guest_anim.gd, set by secret_guest.gd).
var anim: Node
## Her face's shapes (guest_face.gd, set by secret_guest.gd): kept in key frames too.
var face: Node


func setup(sk: Skeleton3D, ap: AnimationPlayer, main: Node) -> void:
	_sk = sk
	_ap = ap
	var parts: Array = MIDDLE.duplicate()
	for side: String in ["L", "R"]:
		for p: Array in SIDED:
			var bones: Array = []
			for b: String in p[1]:
				bones.append(side + "_" + b)
			parts.append(["%s %s" % [side, p[0]], bones])
	for p: Array in parts:
		var ids := PackedInt32Array()
		for b: String in p[1]:
			var i := _find("CC_Base_" + b)
			if i >= 0:
				ids.append(i)
		if not ids.is_empty():
			_names.append(p[0])
			_bones.append(ids)
	_hip = _find("CC_Base_Hip")
	for side: String in ["L", "R"]:
		for leg in [false, true]:
			var chain: Array = ["Thigh", "Calf", "Foot"] if leg else ["Upperarm", "Forearm", "Hand"]
			var ids := []
			for b: String in chain:
				ids.append(_find("CC_Base_%s_%s" % [side, b]))
			var end := _names.find("%s %s" % [side, "foot" if leg else "hand"])
			var mid := _names.find("%s %s" % [side, "calf" if leg else "forearm"])
			if ids.has(-1) or end < 0 or mid < 0:
				continue
			_limb_part[end] = [_limbs.size(), true]
			_limb_part[mid] = [_limbs.size(), false]
			_limbs.append([ids[0], ids[1], ids[2], end, mid, 1.0 if side == "L" else -1.0, leg])
			_hinge.append(Vector3.ZERO)
	_setup_limits()
	_setup_curl()
	_chest = _find("CC_Base_Spine02")
	if _chest >= 0:
		_chest_rest = _sk.get_bone_global_rest(_chest).basis.get_rotation_quaternion()
	for side: String in ["L", "R"]:
		_breast.append(_find("CC_Base_%s_Breast" % side))
		_ribs.append(_find("CC_Base_%s_RibsTwist" % side))
	_setup_desk()
	if _chest >= 0 and not _breast.has(-1) and not _ribs.has(-1):
		_grav = Gravity.new()
		_grav.poser = self
		_grav.active = false   # (on while she's seen: secret_guest.gd calls seen())
		_sk.add_child(_grav)
	if main == null or main.get("tune") == null:
		return
	var t: Node = main.tune
	t.add_action(SECTION, "Her clip", self, "toggle", [], "Play / pause", true)
	t.add_action(SECTION, _save_label(), self, "save_key", [], "Save key frame", true)
	t.add_choice(SECTION, "Part to move", self, "part", _names, true)
	t.add(SECTION, "Bend (the red line; arms, legs: toward the front, palm; deg)", self, "bend", -180.0, 180.0, 1.0, true)
	t.add(SECTION, "Turn (the green line; arms, legs: twist; deg)", self, "turn", -180.0, 180.0, 1.0, true)
	t.add(SECTION, "Tilt (the blue line; arms, legs: sideways; deg)", self, "tilt", -180.0, 180.0, 1.0, true)
	t.add(SECTION, "Axis lines on the part, paused (1 on)", self, "axis_lines", 0.0, 1.0, 1.0, true)
	t.add(SECTION, "Curl toward the palm (hand, fingers, thumb; deg)", self, "curl", -30.0, 100.0, 1.0, true)
	t.add(SECTION, "Spread sideways (hand, fingers, thumb; deg)", self, "spread", -30.0, 30.0, 1.0, true)
	t.add(SECTION, "Reach left (cm; hand, foot, forearm, calf)", self, "move_x", -40.0, 40.0, 0.5, true)
	t.add(SECTION, "Reach up (cm)", self, "move_y", -40.0, 40.0, 0.5, true)
	t.add(SECTION, "Reach ahead (cm)", self, "move_z", -40.0, 40.0, 0.5, true)
	t.add_action(SECTION, "Saved key frames", self, "load_next", [], "Load next", true)
	t.add_action(SECTION, "Saved key frames, back", self, "load_prev", [], "Load previous", true)
	t.add_action(SECTION, _shown_label(), self, "replace_key", [], "Replace with this", true)
	t.add_action(SECTION, _shown_label(), self, "delete_key", [], "Delete key frame", true)
	t.add_action(SECTION, "Key frames the same as another", self, "remove_duplicates", [], "Remove duplicates", true)
	t.add_choice(SECTION, "Ghost (a key frame to pose against)", self, "ghost", _ghost_names(), true)
	t.add_action(SECTION, "Every part", self, "reset_pose", [], "Reset pose", true)
	t.add_action(SECTION, "Her pose and face, as in a mirror", self, "mirror_pose", [], "Mirror pose", true)
	t.add_action(SECTION, "Her hands flat on the desk, leaning on it", self, "hands_on_desk", [], "Hands on desk", true)
	t.add_choice(SECTION, "Desk contact (always on)", self, "desk_on", PackedStringArray(["Off", "On"]), true)
	t.add(SECTION, "Hands onto the desk, over (s)", self, "contact_ease", 0.0, 0.5, 0.01, true)
	t.add(SECTION, "Body up (m)", self, "body_y", -0.8, 0.4, 0.005, true)
	t.add(SECTION, "Body ahead (m)", self, "body_z", -0.6, 0.6, 0.005, true)
	t.add(SECTION, "Body left (m)", self, "body_x", -0.6, 0.6, 0.005, true)
	t.add(SECTION_B, "Together (cm)", self, "b_together", -2.0, 4.0, 0.1, true)
	t.add(SECTION_B, "Up (cm)", self, "b_up", -4.0, 4.0, 0.1, true)
	t.add(SECTION_B, "Forward (cm)", self, "b_forward", -2.0, 3.0, 0.1, true)
	t.add(SECTION_B, "Push-up", self, "b_pushup", 0.0, 1.0, 0.05, true)
	t.add(SECTION_B, "Fullness (%)", self, "b_full", 80.0, 130.0, 1.0, true)
	t.add(SECTION_B, "Gravity (always on)", self, "gravity", 0.0, 2.0, 0.05, true)
	t.add(SECTION_B, "Jiggle (always on)", self, "jiggle", 0.0, 3.0, 0.05, true)
	t.add(SECTION_B, "Size against arms and desk (cm)", self, "breast_cm", 3.0, 10.0, 0.1, true)
	t.add(SECTION_B, "Arm thickness (cm)", self, "arm_cm", 2.0, 8.0, 0.1, true)
	t.add(SECTION_B, "Arms push aside, most (cm)", self, "arm_push_cm", 0.0, 10.0, 0.1, true)
	_main = main




## A bone's index by its name without the model's numeric suffix (-1 if none).
func _find(bone: String) -> int:
	for i in _sk.get_bone_count():
		var n := _sk.get_bone_name(i)
		var u := n.rfind("_")
		if n == bone or (u > 0 and n.substr(0, u) == bone and n.substr(u + 1).is_valid_int()):
			return i
	return -1


func _get(property: StringName) -> Variant:
	var o: Vector3 = _off.get(_part, Vector3.ZERO)
	match property:
		&"part": return float(_part)
		&"ghost": return float(_ghost_i)
		&"bend": return o.x
		&"turn": return o.y
		&"tilt": return o.z
		&"curl": return (_fing.get(_part, Vector2.ZERO) as Vector2).x
		&"spread": return (_fing.get(_part, Vector2.ZERO) as Vector2).y
		&"body_x": return _body.x
		&"body_y": return _body.y
		&"body_z": return _body.z
		&"move_x": return (_mov.get(_part, Vector3.ZERO) as Vector3).x
		&"move_y": return (_mov.get(_part, Vector3.ZERO) as Vector3).y
		&"move_z": return (_mov.get(_part, Vector3.ZERO) as Vector3).z
		&"b_together", &"b_up", &"b_forward", &"b_pushup":
			return float(_bst.get(String(property), 0.0))
		&"b_full": return float(_bst.get("b_full", 100.0))
	return null


func _set(property: StringName, value: Variant) -> bool:
	var v := float(value)
	match property:
		&"part":
			_part = clampi(roundi(v), 0, _names.size() - 1)
			return true
		&"ghost":
			_ghost_i = clampi(roundi(v), 0, _count())
			_show_ghost()
			return true
		&"bend", &"turn", &"tilt":
			if _curl_parts.get(_part, 0) == 2:
				print("Guest pose: fingers and thumbs move by Curl and Spread")
				return true
			_edit()
			var o: Vector3 = _off.get(_part, Vector3.ZERO)
			o[["bend", "turn", "tilt"].find(String(property))] = v
			_off[_part] = o
			_pose_all()
			return true
		&"body_x", &"body_y", &"body_z":
			_edit()
			_body[["body_x", "body_y", "body_z"].find(String(property))] = v
			_pose_all()
			return true
		&"move_x", &"move_y", &"move_z":
			if not _limb_part.has(_part):
				print("Guest pose: Reach moves a hand, foot, forearm or calf (pick one in Part to move)")
				return true
			_edit()
			var m: Vector3 = _mov.get(_part, Vector3.ZERO)
			m[["move_x", "move_y", "move_z"].find(String(property))] = v
			_mov[_part] = m
			_pose_all()
			return true
		&"curl", &"spread":
			if not _curl_parts.has(_part):
				print("Guest pose: Curl and Spread move a hand, its fingers or thumb (pick one in Part to move)")
				return true
			_edit()
			var f: Vector2 = _fing.get(_part, Vector2.ZERO)
			f[0 if property == &"curl" else 1] = v
			_fing[_part] = f
			_pose_all()
			return true
		&"b_together", &"b_up", &"b_forward", &"b_pushup", &"b_full":
			_edit()
			_bst[String(property)] = v
			_pose_all()
			return true
	return false


## Play / pause.
func toggle() -> void:
	if paused:
		play()
	else:
		pause()


## Stops her clip and takes the pose as it is now as the one to change.
func pause() -> void:
	if paused:
		return
	if face != null:
		face.quiet()   # (her mouth's and eyes' own movement isn't part of the pose)
	paused = true
	_capture()
	print("Guest pose: paused at %s %.2f s" % [_ap.current_animation, _ap.current_animation_position])


## Her clip on again from where it stopped (the pose's changes dropped), on her own spot.
func play() -> void:
	if not paused:
		return
	if anim != null:
		anim.home()
	reset_pose()
	if face != null:
		face.reset()
	# Every bone as its rest has it: her clip turns most bones but moves and sizes none (bar
	# her hips), so a moved, sized or loaded pose would stay on the rest.
	_sk.reset_bone_poses()
	paused = false


## Her clip on again from where it paused, as she is (a fidget brought her back to its pose).
func resume() -> void:
	paused = false


## Where her clip is (s).
func clip_time() -> float:
	return _ap.current_animation_position if _ap.current_animation != &"" else 0.0


## "Mirror pose": her pose and face as in a mirror (her left side's on her right), standing where
## she stands; that's the pose to change from now (Reset pose comes back to it).
func mirror_pose() -> void:
	_edit()
	if anim != null:
		anim.mirror_now()
	if face != null:
		face.set_all(face.mirror_weights(face.weights))
	_capture()


## Before a change: a sequence playing stops where it is (that's the pose to change), else her
## clip pauses.
func _edit() -> void:
	if anim != null and anim.playing:
		anim.stop()
	pause()


## Takes the pose she's in now (a sequence stopped there) as the one to change, paused.
func adopt() -> void:
	paused = true
	_capture()


## Skeleton units a metre (her skeleton is in centimetres).
func _unit() -> float:
	var guest := get_parent() as Node3D
	if guest == null or not is_inside_tree():
		return 100.0
	return 1.0 / (guest.global_transform.affine_inverse() * _sk.global_transform).basis.get_scale().x


## Back to the pose as paused or loaded.
func reset_pose() -> void:
	if anim != null and anim.playing:
		anim.stop()
	if not paused:
		return
	_off.clear()
	_mov.clear()
	_fing.clear()
	_bst.clear()
	_body = Vector3.ZERO
	_pose_all()


func _capture() -> void:
	var n := _sk.get_bone_count()
	_rot.resize(n)
	_pos.resize(n)
	_scl.resize(n)
	_glob.resize(n)
	for b in n:
		_rot[b] = _sk.get_bone_pose_rotation(b)
		_pos[b] = _sk.get_bone_pose_position(b)
		_scl[b] = _sk.get_bone_pose_scale(b)
		_glob[b] = _sk.get_bone_global_pose(b).basis
	_off.clear()
	_mov.clear()
	_fing.clear()
	_bst.clear()
	_body = Vector3.ZERO


## The pose as paused or loaded with every change on it: each part's turn, her body's move, her
## breasts, the limbs bent to reach (Reach on a hand, foot, forearm or calf), then every joint
## touched held to its limits. Run after any change (all from the paused pose, so nothing builds
## up).
func _pose_all() -> void:
	if _rot.size() != _sk.get_bone_count():
		return
	for b in _rot.size():
		_sk.set_bone_pose_rotation(b, _rot[b])
		_sk.set_bone_pose_position(b, _pos[b])
		_sk.set_bone_pose_scale(b, _scl[b])
	for part: int in _off:
		_apply_part(part)
	_apply_body()
	var cm := _unit() / 100.0
	_breasts(cm)
	for li in _limbs.size():
		_reach(li, cm)
	for part: int in _fing:
		_curl(part)
	# The joints touched, parents first, held to what they can do.
	var touched := {}
	for part: int in _fing:
		if _fing[part] != Vector2.ZERO:
			for b in _bones[part]:
				touched[b] = true
	for part: int in _off:
		if _off[part] != Vector3.ZERO:
			for b in _bones[part]:
				touched[b] = true
	for li in _limbs.size():
		var l: Array = _limbs[li]
		if _mov.get(l[3], Vector3.ZERO) != Vector3.ZERO or _mov.get(l[4], Vector3.ZERO) != Vector3.ZERO:
			for k in 3:
				touched[l[k]] = true
	var order: Array = touched.keys()
	order.sort()
	for b: int in order:
		if _lim_of.has(b):
			limit(_lims[_lim_of[b]])


## Moves bone b by d (skeleton units, her axes), its children with it.
func _shift(b: int, d: Vector3) -> void:
	var p := _sk.get_bone_parent(b)
	var into := Basis(_sk.get_bone_global_pose(p).basis.get_rotation_quaternion()).inverse() if p >= 0 else Basis.IDENTITY
	_sk.set_bone_pose_position(b, _sk.get_bone_pose_position(b) + into * d)


## Bends limb li to reach: its hand or foot (end) moved by its part's Move, keeping the way it
## faces, its elbow or knee swung toward where its middle part's Move puts it (else staying on
## its side of the line from shoulder or hip to hand or foot). Two bones, solved exactly; a
## reach too far stops with the limb straight.
func _reach(li: int, cm: float) -> void:
	var l: Array = _limbs[li]
	var to_end: Vector3 = _mov.get(l[3], Vector3.ZERO)
	var to_mid: Vector3 = _mov.get(l[4], Vector3.ZERO)
	if to_end == Vector3.ZERO and to_mid == Vector3.ZERO:
		return
	_two_bone(li, _sk.get_bone_global_pose(l[2]).origin + to_end * cm, to_mid * cm)


## Bends limb li to put its hand or foot at t (skeleton space), keeping the way it faces, its
## elbow or knee swung toward hint from where it is (_reach).
func _two_bone(li: int, t: Vector3, hint_move: Vector3) -> void:
	var l: Array = _limbs[li]
	var u: int = l[0]
	var f: int = l[1]
	var h: int = l[2]
	var gu := _sk.get_bone_global_pose(u)
	var gf := _sk.get_bone_global_pose(f)
	var gh := _sk.get_bone_global_pose(h)
	var s := gu.origin
	var e := gf.origin
	var w := gh.origin
	var qu := gu.basis.get_rotation_quaternion()
	var qf := gf.basis.get_rotation_quaternion()
	var qh := gh.basis.get_rotation_quaternion()
	var a := s.distance_to(e)
	var b := e.distance_to(w)
	var c := clampf(s.distance_to(t), absf(a - b) + 0.01 * a, (a + b) * 0.9995)
	var d := (t - s).normalized()
	if d == Vector3.ZERO:
		return
	t = s + d * c
	# The elbow's (knee's) axis: from its bend now, or as last bent (kept in the upper bone's
	# frame), or across her (an arm bends its hand forward, a leg its foot back).
	var axis := (e - s).cross(w - e)
	if axis.length() > 0.05 * a * b:
		axis = axis.normalized()
		_hinge[li] = qu.inverse() * axis
	elif _hinge[li] != Vector3.ZERO:
		axis = (qu * _hinge[li]).normalized()
	else:
		axis = Vector3(1.0 if l[6] else -1.0, 0.0, 0.0)
	# Bend the elbow to the angle that makes shoulder to hand c (the way that gets there).
	var want := acos(clampf((a * a + b * b - c * c) / (2.0 * a * b), -1.0, 1.0))
	var now := (s - e).angle_to(w - e)
	var bend := Quaternion(axis, now - want)
	if absf(s.distance_to(e + Quaternion(axis, want - now) * (w - e)) - c) < absf(s.distance_to(e + bend * (w - e)) - c):
		bend = Quaternion(axis, want - now)
	var qf2 := bend * qf
	var w1 := e + bend * (w - e)
	# Then the whole limb turned about the shoulder: hand onto t, elbow toward its pole.
	var hint := e + hint_move
	var pole := _perp(hint - s, d)
	if pole == Vector3.ZERO:
		pole = _perp(e - s, d)
	if pole == Vector3.ZERO:
		pole = _perp(Vector3(0, 0, 1.0 if l[6] else -1.0), d)
	var from := _frame(w1 - s, e - s)
	var to := _frame(t - s, pole)
	var turn := (to * from.inverse()).get_rotation_quaternion()
	var qu2 := turn * qu
	var qf3 := turn * qf2
	var p := _sk.get_bone_parent(u)
	var qp := _sk.get_bone_global_pose(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	_sk.set_bone_pose_rotation(u, (qp.inverse() * qu2).normalized())
	_sk.set_bone_pose_rotation(f, (qu2.inverse() * qf3).normalized())
	_sk.set_bone_pose_rotation(h, (qf3.inverse() * qh).normalized())


## v's part across d (unit), as a unit vector (zero if v lies along d).
static func _perp(v: Vector3, d: Vector3) -> Vector3:
	var o := v - d * v.dot(d)
	return o.normalized() if o.length() > 1e-4 else Vector3.ZERO


## A basis with x along a and y toward b.
static func _frame(a: Vector3, b: Vector3) -> Basis:
	var x := a.normalized()
	var y := _perp(b, x)
	if y == Vector3.ZERO:
		y = _perp(Vector3.UP, x)
	return Basis(x, y, x.cross(y))


## Turns a part's bones by its offset about her axes: each bone's new global rotation is the
## offset times its old one, with its parent as it was (so a moved parent carries it along).
func _apply_part(part: int) -> void:
	var o: Vector3 = _off.get(part, Vector3.ZERO) * (PI / 180.0)
	var q := _turn_of(part, o)
	if _breast.has(_bones[part][0]):
		# (A breast tips BREAST_TURN at most.)
		var ang := wrapf(q.get_angle(), -PI, PI)
		if absf(ang) > deg_to_rad(BREAST_TURN):
			q = Quaternion(q.get_axis(), signf(ang) * deg_to_rad(BREAST_TURN))
	for b in _bones[part]:
		if _breast.has(b):
			# A breast tips about her chest wall, so the whole of it goes, not just its tip.
			move_breast(_breast.find(b), Vector3.ZERO, q)
			continue
		var p := _sk.get_bone_parent(b)
		var pq := _glob[p].get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
		_sk.set_bone_pose_rotation(b, (pq.inverse() * q * pq * _rot[b]).normalized())


## The part's own axes as paused (skeleton space), if it turns about them (an arm or leg):
## [front, side, twist, along it]; else empty.
func _own_axes(part: int) -> Array:
	if not own_axes or part < 0 or part >= _bones.size() or _bones[part].size() != 1:
		return []
	var b: int = _bones[part][0]
	if not _own.has(b) or b >= _glob.size():
		return []
	var gq := _glob[b].get_rotation_quaternion()
	var l: Array = _own[b]
	return [gq * (l[0] as Vector3), gq * (l[1] as Vector3), gq * (l[2] as Vector3), gq * (l[3] as Vector3)]


## A part's turn (skeleton space) from its Bend, Turn and Tilt (o, radians): her body's YXZ
## Euler turn, or on an arm or leg a swing toward its front (Bend) and side (Tilt) at once,
## after a twist along it (Turn).
func _turn_of(part: int, o: Vector3) -> Quaternion:
	var ax := _own_axes(part)
	if ax.is_empty():
		return Quaternion.from_euler(o)
	return _swing(ax, o) * Quaternion(ax[2], o.y)


## The swing of an arm's or leg's turn: its line toward its front by o.x and its side by o.z.
static func _swing(ax: Array, o: Vector3) -> Quaternion:
	var t: Vector3 = ax[3]
	var v := t.cross(ax[0]).normalized() * o.x + t.cross(ax[1]).normalized() * o.z
	return Quaternion(v / v.length(), v.length()) if v.length() > 1e-6 else Quaternion.IDENTITY


## Each slider's axis now (skeleton space, Bend, Turn, Tilt) for the part at o (radians).
func _slider_axes(part: int, o: Vector3) -> Array:
	var ax := _own_axes(part)
	if ax.is_empty():
		# Euler YXZ is the turn Y * X * Z: Turn's is y, Bend's x turned by Turn, Tilt's z turned
		# by Turn and Bend.
		var qy := Quaternion(Vector3.UP, o.y)
		return [qy * Vector3.RIGHT, Vector3.UP, qy * Quaternion(Vector3.RIGHT, o.x) * Vector3.BACK]
	var t: Vector3 = ax[3]
	return [t.cross(ax[0]).normalized(), _swing(ax, o) * (ax[2] as Vector3), t.cross(ax[1]).normalized()]


func _apply_body() -> void:
	if _hip < 0:
		return
	var p := _sk.get_bone_parent(_hip)
	var into := _glob[p].inverse() if p >= 0 else Basis.IDENTITY
	_sk.set_bone_pose_position(_hip, _pos[_hip] + into * (_body * _unit()))


# ---------------------------------------------------------------- breasts and gravity

## Her chest's turn from as she stands at rest (her axes as her chest has them now).
func _chest_now() -> Quaternion:
	if _chest < 0:
		return Quaternion.IDENTITY
	return _sk.get_bone_global_pose(_chest).basis.get_rotation_quaternion() * _chest_rest.inverse()


## The Guest breasts settings on the pose: each breast moved as a whole (in her chest's axes) and
## fuller.
func _breasts(cm: float) -> void:
	if _bst.is_empty() or _breast.size() < 2:
		return
	var pu := float(_bst.get("b_pushup", 0.0))
	var tog := float(_bst.get("b_together", 0.0)) + PUSHUP[0] * pu
	var up := float(_bst.get("b_up", 0.0)) + PUSHUP[1] * pu
	var fwd := float(_bst.get("b_forward", 0.0)) + PUSHUP[2] * pu
	var full := float(_bst.get("b_full", 100.0)) / 100.0 * lerpf(1.0, PUSHUP[3], pu)
	var ch := _chest_now()
	for side in 2:
		var sg := 1.0 if side == 0 else -1.0
		move_breast(side, ch * (Vector3(-sg * tog, up, fwd) * cm), Quaternion.IDENTITY)
		if not is_equal_approx(full, 1.0):
			_sk.set_bone_pose_scale(_breast[side], _sk.get_bone_pose_scale(_breast[side]) * full)


## Moves breast side (0 her left) by d and turns it by q (skeleton axes) about her chest wall
## (PIVOT_BACK behind the breast bone). Her model hangs each breast on two bones, the breast
## bone (its middle and nipple) and its rib root (about a third of the rest of it, and the side
## of her chest): the root's moved and turned, so the breast bone and all of it go together.
func move_breast(side: int, d: Vector3, q: Quaternion) -> void:
	var rb := _ribs[side]
	if q != Quaternion.IDENTITY:
		var pivot := _sk.get_bone_global_pose(_breast[side]).origin + _chest_now() * Vector3(0, 0, -PIVOT_BACK * _unit() / 100.0)
		var o := _sk.get_bone_global_pose(rb).origin
		d += pivot + q * (o - pivot) - o
		var p := _sk.get_bone_parent(rb)
		var pq := _sk.get_bone_global_pose(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
		var gq := _sk.get_bone_global_pose(rb).basis.get_rotation_quaternion()
		_sk.set_bone_pose_rotation(rb, (pq.inverse() * q * gq).normalized())
	_shift(rb, d)


## secret_guest.gd, each frame: gravity and jiggle run only while she's seen (and turned up).
func seen(shown: bool) -> void:
	if _grav != null:
		_grav.active = shown and (gravity > 0.0 or jiggle > 0.0 or _desk_live())
	_update_axes(shown)
	if shown != _seen:
		_seen = shown
		_show_ghost()


## Gravity and jiggle (the modifier, each frame, on whatever pose she's in; never stored: the
## skeleton puts its poses back after its modifiers). Gravity: as her chest tips from upright
## her breasts, all of each, hang straight toward the floor (GRAV_SAG at a quarter turn). (Not a
## swing: her model has her standing sag built in, toward her feet, so turning them toward the
## floor in her chest's frame undid it when she bent over and pushed them toward her head, which
## is ahead of her then.) Jiggle: each breast is a weight on a spring
## (JIGGLE_HZ, JIGGLE_DAMP) hung where her pose puts it, in the world, so any move of her
## upper body (her clip, a sequence, a walk, a slider) leaves it lagging and bouncing back. It
## lags at most JIGGLE_MAX: there it stops, as against the rest of her, and springs back (a hop
## would take it 15 cm; cutting off only what it showed, it sat at the most and then flicked
## across in two frames).
func _soft(dt: float) -> void:
	var on := _desk_live()
	if on:
		var cold := Engine.get_process_frames() - _jig_frame > 2   # (just seen: no easing in)
		_desk_body()
		for li in _limbs.size():
			if not _limbs[li][6]:
				_desk_arm(li, dt, cold)
	var ch := _chest_now()
	var down := (_sk.global_transform.basis.inverse() * Vector3.DOWN).normalized()
	var hang := ch * down   # where down was in her chest, standing
	var d := down * (GRAV_SAG * gravity * (1.0 - hang.dot(down)) * _unit() / 100.0)
	var to_sk := _sk.global_transform.affine_inverse()
	var fresh := Engine.get_process_frames() - _jig_frame > 2   # (not seen just before)
	_jig_frame = Engine.get_process_frames()
	for side in 2:
		var j := Vector3.ZERO
		if jiggle > 0.0:
			var most := JIGGLE_MAX * _unit() / 100.0
			var reach := (_sk.global_transform.basis * Vector3(most, 0, 0)).length() / jiggle   # (world)
			j = to_sk.basis * _spring(side, _sk.global_transform * _sk.get_bone_global_pose(_breast[side]).origin, dt, fresh, reach) * jiggle
			if j.length() > most:
				j = j.normalized() * most
		move_breast(side, d + j, Quaternion.IDENTITY)
		_arm_breast(side)
		if on and side < _b_axis.size():
			_desk_breast(side)


## The axis lines (a part's turn sliders, "Axis lines"): from the joint of the part picked, for
## Bend, Turn and Tilt (red, green, blue) a line AXIS_LEN along the axis that slider turns it
## about as the part is now, a curved arrow round its end the way a positive value turns (right
## hand: thumb along the line, fingers curling). Over everything (no depth test), so a part
## inside her shows too, and longer on a bigger part (AXIS_LEN, by its bone to its children).
## Only while she's paused and seen and the part turns by them (not fingers or thumbs); one
## small mesh (about 700 triangles, one draw call), drawn again only when the part, its turn or
## where she is changes. Greyed (AXIS_DIM of the way to grey) where its joint's limits stop that slider turning it
## (_free: a +2 degree nudge turns it less than half that, or about another axis).
const AXIS_DIM := 0.75
const AXIS_LEN := Vector2(0.12, 0.3)   # (m: shortest, longest; 1.6 times the part's bone)
const AXIS_COLORS := [Color(1.0, 0.2, 0.2), Color(0.2, 1.0, 0.3), Color(0.3, 0.5, 1.0)]

func _update_axes(shown: bool) -> void:
	var want: bool = shown and paused and axis_lines > 0.5 and _part >= 0 and _part < _bones.size() \
		and _bones[_part].size() > 0 and _curl_parts.get(_part, 0) != 2 and not (anim != null and anim.playing)
	if not want:
		if _axes != null and _axes.visible:
			_axes.visible = false
			_axes_at[0] = -1
		return
	if _axes == null:
		_make_axes()
	var b: int = _bones[_part][0]
	var g := _sk.global_transform
	var piv := g * _sk.get_bone_global_pose(b).origin
	var o: Vector3 = _off.get(_part, Vector3.ZERO) * (PI / 180.0)
	if _axes_at[0] == _part and (_axes_at[1] as Vector3).is_equal_approx(o) and (_axes_at[2] as Vector3).distance_to(piv) < 0.001 \
			and (_axes_at[3] as Basis).is_equal_approx(g.basis):
		return
	_axes_at = [_part, o, piv, g.basis]
	_axes.visible = true
	var axes := _slider_axes(_part, o)   # (each slider's axis now, skeleton space)
	var big := 0.0
	for c in _sk.get_bone_children(b):
		big = maxf(big, (g * _sk.get_bone_global_pose(c).origin).distance_to(piv))
	var l := clampf(big * 1.6, AXIS_LEN.x, AXIS_LEN.y)
	var w := 0.002 + l * 0.012
	var gq := g.basis.get_rotation_quaternion()
	for i in 3:
		var fr := _free(i, o, (axes[i] as Vector3).normalized())
		_axes_free[i] = fr[0]
		axes[i] = fr[1]   # (where its limits take it, the way it does turn it)
	_axes_im.clear_surfaces()
	_axes_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	# (An arm's or leg's twist mirrors left to right, so on one side its axis points back up
	# it: drawn down the limb all the same, its curved arrow still the way it turns.)
	var own := _own_axes(_part)
	var twist_back := not own.is_empty() and (own[2] as Vector3).dot(own[3]) < 0.0
	for i in 3:
		var a: Vector3 = (gq * (axes[i] as Vector3)).normalized()
		var d := -a if i == 1 and twist_back else a   # (the way the line is drawn)
		var col: Color = AXIS_COLORS[i]
		if _axes_free[i] < 0.5:
			col = col.lerp(Color(0.6, 0.6, 0.6), AXIS_DIM)
		var tip := piv + d * l
		_axes_seg(piv, tip, w, col)
		# Its arrowhead.
		var u := a.cross(Vector3.UP if absf(a.y) < 0.9 else Vector3.RIGHT).normalized()
		_axes_seg(tip, tip - d * l * 0.12 + u * l * 0.06, w, col)
		_axes_seg(tip, tip - d * l * 0.12 - u * l * 0.06, w, col)
		# The way a positive value turns: round a, from u toward a x u, three quarters of a turn.
		var v := a.cross(u)
		var c := piv + d * l * 0.7
		var r := l * 0.13
		var last := c + u * r
		for k in range(1, 19):
			var th := 1.5 * PI * k / 18.0
			var p := c + (u * cos(th) + v * sin(th)) * r
			_axes_seg(last, p, w, col)
			last = p
		var along := (-u * sin(1.5 * PI) + v * cos(1.5 * PI)).normalized()   # (the way it goes there)
		var back := last - along * r * 0.45
		_axes_seg(last, back + a * r * 0.3, w, col)
		_axes_seg(last, back - a * r * 0.3, w, col)
	_axes_im.surface_end()


## What slider i (its axis ax, skeleton space) does to the part picked from o (its turn,
## radians): [how freely, the axis it turns it about]. A 2 degree nudge: 1 and ax if its first
## bone turns by that about ax; where its joint's limits take it, the axis it does turn about
## and less (by how far it turns, and how far off ax; 0 if it doesn't). Only the part's turn and
## its limits, worked out twice (at o and at o nudged) and put back.
func _free(i: int, o: Vector3, ax: Vector3) -> Array:
	var bones: PackedInt32Array = _bones[_part]
	var b: int = bones[0]
	if not _lim_of.has(b) or _breast.has(b):
		return [1.0, ax]
	var keep: Array[Quaternion] = []
	for bb in bones:
		keep.append(_sk.get_bone_pose_rotation(bb))
	var had := _off.has(_part)
	var was: Vector3 = _off.get(_part, Vector3.ZERO)
	var got: Array[Quaternion] = []
	for nudge in 2:
		var o2 := o * (180.0 / PI)
		if nudge == 1:
			o2[i] += 2.0
		_off[_part] = o2
		_apply_part(_part)
		for bb in bones:
			if _lim_of.has(bb):
				limit(_lims[_lim_of[bb]])
		got.append(_sk.get_bone_pose_rotation(b))
	if had:
		_off[_part] = was
	else:
		_off.erase(_part)
	for k in bones.size():
		_sk.set_bone_pose_rotation(bones[k], keep[k])
	var p := _sk.get_bone_parent(b)
	var pq := _sk.get_bone_global_pose(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	var d := (pq * got[1] * got[0].inverse() * pq.inverse()).normalized()
	if d.w < 0.0:
		d = -d
	var ang := d.get_angle()
	if ang < 1e-5:
		return [0.0, ax]
	var turned := d.get_axis().normalized()
	return [clampf(ang / deg_to_rad(2.0), 0.0, 1.0) * clampf(turned.dot(ax), 0.0, 1.0), turned]


func _make_axes() -> void:
	_axes_im = ImmediateMesh.new()
	_axes = MeshInstance3D.new()
	_axes.mesh = _axes_im
	_axes.top_level = true
	_axes.layers = Kit.VIS_SECRET
	_axes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_axes.extra_cull_margin = 1.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA   # (drawn after her, over her)
	m.no_depth_test = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = 100
	_axes.material_override = m
	get_parent().add_child(_axes)
	_axes.global_transform = Transform3D.IDENTITY


## A line a to b in the axis lines: a square rod w thick (a line itself is a pixel wide in the
## headset).
func _axes_seg(a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var d := b - a
	if d.length() < 1e-5:
		return
	d = d.normalized()
	var p1 := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized() * w * 0.5
	var p2 := d.cross(p1).normalized() * w * 0.5
	var corners := [p1 + p2, p1 - p2, -p1 - p2, -p1 + p2]
	_axes_im.surface_set_color(col)
	for k in 4:
		var c0: Vector3 = corners[k]
		var c1: Vector3 = corners[(k + 1) % 4]
		for v: Vector3 in [a + c0, b + c0, b + c1, a + c0, b + c1, a + c1]:
			_axes_im.surface_add_vertex(v)


## A breast (side) pushed aside by her arms where they'd go into it (her elbows down on the desk,
## her arms crossed in front of her): the breast a ball (breast_cm, BREAST_AHEAD in front of its
## bone), each upper arm and forearm a capsule (arm_cm), the breast moved off each by as much as
## they overlap (arm_push_cm at most). Standing, her arms stay well clear (16 cm or more).
func _arm_breast(side: int) -> void:
	var g := _sk.global_transform
	var u := _unit()
	var c := g * (_sk.get_bone_global_pose(_breast[side]).origin + _chest_now() * Vector3(0, 0, BREAST_AHEAD * u))
	var push := Vector3.ZERO
	for l: Array in _limbs:
		if l[6]:
			continue
		var a := g * _sk.get_bone_global_pose(l[0]).origin
		for k in 2:
			var b := g * _sk.get_bone_global_pose(l[1 + k]).origin
			var ab := b - a
			var q := a + ab * clampf((c + push - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			var away := c + push - q
			var need: float = (breast_cm + arm_cm * (1.0 if k == 0 else FOREARM)) / 100.0 - away.length()
			if need > 0.0 and away.length() > 1e-4:
				push += away.normalized() * need
			a = b
	if push.length_squared() < 1e-8:
		return
	push = push.limit_length(arm_push_cm / 100.0)
	move_breast(side, g.basis.inverse() * push, Quaternion.IDENTITY)


## Breast side's spring: its weight's lag behind anchor (where her pose has the breast, world
## metres) this frame, at most reach (world m: the weight stops there, its speed away dropped).
## Starts at rest when she's first seen again or jumps (a teleport, a Play).
func _spring(side: int, anchor: Vector3, dt: float, fresh: bool, reach := INF) -> Vector3:
	if fresh or (_jig_x[side] as Vector3).distance_to(anchor) > 0.3:
		_jig_x[side] = anchor
		_jig_v[side] = Vector3.ZERO
		_jig_a[side] = anchor
	var w := TAU * JIGGLE_HZ
	var x: Vector3 = _jig_x[side]
	var v: Vector3 = _jig_v[side]
	var a0: Vector3 = _jig_a[side]
	var steps := clampi(ceili(dt * 120.0), 1, 6)
	var h := clampf(dt, 0.0, 0.05) / steps
	for s in steps:
		# (The anchor moves smoothly across the frame's substeps.)
		var at := a0.lerp(anchor, float(s + 1) / steps)
		var av := (anchor - a0) / maxf(dt, 1e-4)
		v += (-w * w * (x - at) - 2.0 * JIGGLE_DAMP * w * (v - av)) * h
		x += v * h
		var off := x - at
		if off.length() > reach:
			var n := off.normalized()
			x = at + n * reach
			v -= n * maxf((v - av).dot(n), 0.0)
	_jig_x[side] = x
	_jig_v[side] = v
	_jig_a[side] = anchor
	return x - anchor


## Turns the gravity modifier's calls into _soft().
class Gravity extends SkeletonModifier3D:
	var poser: Node

	func _process_modification() -> void:
		poser._soft(get_process_delta_time())


# ---------------------------------------------------------------- the desk

## Whether her desk contact runs (there's a desk and it's on).
func _desk_live() -> bool:
	return desk_on > 0.5 and desk != null


## Her desk contact (each frame, from the modifier, after her clip, sequence or pose; never in a
## key frame): her front (hips, belly, knees) kept off the desk's edge on her side, all of her
## moved back by her hips. Then her arms (_desk_arm).
func _desk_body() -> void:
	var g := _sk.global_transform
	var u := _unit()
	var hip := g * _sk.get_bone_global_pose(_hip).origin
	var most := Vector3.ZERO
	for pt: Array in _front:
		var b: int = pt[0]
		var gp := _sk.get_bone_global_pose(b)
		var fwd := (gp.basis.get_rotation_quaternion() * _rest_q(b).inverse()) * Vector3(0, 0, 1)
		var mv: Vector3 = desk.clear(g * (gp.origin + fwd * float(pt[1]) * u), hip, BODY_GAP)
		if mv.length() > most.length():
			most = mv
	if most != Vector3.ZERO:
		_shift(_hip, g.basis.inverse() * most)


## Her arm li on the desk: a hand coming down on its top lies flat on it (its palm turned down,
## its fingers straightened and held up off the glass) instead of going through, and an elbow
## coming down on it rests there (the arm swung about the line from shoulder to hand, which
## keeps the hand where it is). Only from above: a hand THROUGH or more under the top is
## reaching under it, and is left alone.
func _desk_arm(li: int, dt: float, cold: bool) -> void:
	var l: Array = _limbs[li]
	var bits: Dictionary = _hands.get(li, {})
	if bits.is_empty():
		return
	var g := _sk.global_transform
	var gi := g.affine_inverse()
	var top: float = desk.top
	if (g * _sk.get_bone_global_pose(l[0]).origin).y < top:
		return   # (her shoulder's below it: she's under it)
	var palm := _palm_w(l[2], bits.mid)
	var touch := _inside(palm, 0.0) and palm.y < top + PALM_H + NEAR and palm.y > top - THROUGH
	var wh := _ease(_hand_w, li, touch, dt, cold)
	if wh > 0.0:
		var f := clampf((top + PALM_H + NEAR - palm.y) / NEAR, 0.0, 1.0) * wh
		# Palm down (from facing down at all: a palm up stays up, on its back).
		var h: int = l[2]
		var gh := _sk.get_bone_global_pose(h)
		var side := 1.0 if l[5] > 0.0 else -1.0
		var nrm := (g.basis * ((gh.origin - _bone_o(bits.idx)).cross(gh.origin - _bone_o(bits.pinky)) * -side)).normalized()
		if nrm.dot(Vector3.DOWN) > -0.2:
			var q := Quaternion(nrm, Vector3.DOWN)
			_turn_global(h, _to_sk(Quaternion.IDENTITY.slerp(q, f), gi))
		# Fingers and thumb straighter, then each lifted off the glass by its knuckle.
		for chain: PackedInt32Array in bits.chains:
			for b in chain:
				var rest := _sk.get_bone_rest(b).basis.get_rotation_quaternion()
				_sk.set_bone_pose_rotation(b, _sk.get_bone_pose_rotation(b).slerp(rest, 0.6 * f))
		# Her thumb, which her rest pose lays along her index finger (it pointed ahead under it),
		# swung out from her fingers in the palm's plane, as a hand rests on a table.
		var t1: int = (bits.chains as Array)[-1][0]
		if _spread_ax.has(t1):
			var qt := Quaternion(_spread_ax[t1], deg_to_rad(THUMB_OUT * f)) * Quaternion(_curl_ax[t1], deg_to_rad(THUMB_CURL * f))
			_sk.set_bone_pose_rotation(t1, (qt * _sk.get_bone_pose_rotation(t1)).normalized())
		# Then its palm put back as high as it was (turning it flat about the wrist moves it), or
		# onto the top if that was through it: the arm bent to put it there, the hand as it now faces.
		var want := lerpf(palm.y, maxf(palm.y, top + PALM_H), wh)
		palm = _palm_w(l[2], bits.mid)
		if absf(palm.y - want) > 0.0005:
			_two_bone(li, _bone_o(h) + gi.basis * Vector3(0, want - palm.y, 0), Vector3.ZERO)
		# And higher still if a knuckle's through it (a hand on its side, or tipped).
		var low := INF
		for chain: PackedInt32Array in bits.chains:
			low = minf(low, (g * _bone_o(chain[0])).y)
		if low < top + FINGER_H:
			_two_bone(li, _bone_o(h) + gi.basis * Vector3(0, (top + FINGER_H - low) * wh, 0), Vector3.ZERO)
		for chain: PackedInt32Array in bits.chains:
			_finger_up(chain, g, gi, top, wh)
	# The elbow.
	var e := g * _bone_o(l[1])
	var we := _ease(_elbow_w, li, _inside(e, 0.0) and e.y < top + ELBOW_H and e.y > top - THROUGH, dt, cold)
	if we > 0.0:
		var s := g * _bone_o(l[0])
		var w := g * _bone_o(l[2])
		var axis := (w - s).normalized()
		var c := s + axis * (e - s).dot(axis)
		var r0 := e - c
		var a := r0.y
		var b := axis.cross(r0).y
		var r := sqrt(a * a + b * b)
		if r > 1e-4:
			var tm := atan2(b, a)
			var k := top + ELBOW_H - c.y
			var ang := tm
			if k < r:
				var d := acos(clampf(k / r, -1.0, 1.0))
				ang = tm - d if absf(tm - d) < absf(tm + d) else tm + d
			var keep := _sk.get_bone_global_pose(l[2]).basis.get_rotation_quaternion()
			_turn_global(l[0], _to_sk(Quaternion(axis, ang * we), gi))
			var qf := _sk.get_bone_global_pose(l[1]).basis.get_rotation_quaternion()
			_sk.set_bone_pose_rotation(l[2], (qf.inverse() * keep).normalized())


## A finger (or thumb) chain kept FINGER_H over the top (its lowest joint or its tip): its first
## bone turned up about its knuckle as far as that takes.
func _finger_up(chain: PackedInt32Array, g: Transform3D, gi: Transform3D, top: float, w := 1.0) -> void:
	var k := g * _bone_o(chain[0])
	var last := _bone_o(chain[-1])
	var tip := g * (last + (last - _bone_o(chain[-2])).normalized() * FINGER_TIP * _unit())
	for j in range(1, chain.size()):
		var p := g * _bone_o(chain[j])
		if p.y < tip.y:
			tip = p
	if tip.y >= top + FINGER_H or not _inside(tip, 0.02):
		return
	var v := tip - k
	var len := v.length()
	var axis := v.cross(Vector3.UP)
	if len < 1e-4 or axis.length() < 1e-5:
		return
	var ang := asin(clampf((top + FINGER_H - k.y) / len, -1.0, 1.0)) - asin(clampf(v.y / len, -1.0, 1.0))
	_turn_global(chain[0], _to_sk(Quaternion(axis.normalized(), ang * w), gi))


## A contact's weight for k in ws, eased toward on (1) or off (0) over contact_ease (smoothed);
## cold (she's just been seen again): straight to it.
func _ease(ws: Dictionary, k: int, on: bool, dt: float, cold: bool) -> float:
	var to := 1.0 if on else 0.0
	var w: float = to if cold else move_toward(float(ws.get(k, 0.0)), to, dt / maxf(contact_ease, 0.001))
	ws[k] = w
	return smoothstep(0.0, 1.0, w)


## A breast (side) resting on the desk: lifted onto its top, and flattened against it as far as
## it lies over (squashed out of her chest, spread across it).
func _desk_breast(side: int) -> void:
	var g := _sk.global_transform
	var top: float = desk.top
	var b := _breast[side]
	var gp := _sk.get_bone_global_pose(b)
	var o := g * gp.origin
	var pen := top + 0.002 - (o.y - (breast_cm / 100.0))
	if pen <= 0.0 or o.y < top - 0.1 or not _inside(o, 0.03):
		return
	var out := (g.basis * (gp.basis.get_rotation_quaternion() * _b_out[side])).normalized()
	var lie := maxf(out.dot(Vector3.DOWN), 0.0)
	var c := clampf(0.45 * pen * lie / (breast_cm / 100.0), 0.0, 0.35)
	move_breast(side, g.basis.inverse() * Vector3(0, pen - c * (breast_cm / 100.0), 0), Quaternion.IDENTITY)
	# Squashed along the bone's own axis that points out of her chest.
	var sq := Vector3.ONE * (1.0 + 0.5 * c)
	sq[_b_axis[side]] = 1.0 - c
	_sk.set_bone_pose_scale(b, _sk.get_bone_pose_scale(b) * sq)


## "Hands on the desk": she leans over it (her waist and chest bent forward) with both hands flat
## on its top in front of her, a shoulder's width apart (her hands' and forearms' reaches set to
## put them there): a pose to start from (the desk contact lays them flat).
func hands_on_desk() -> void:
	if desk == null:
		return
	_edit()
	reset_pose()
	# Leaning further (LEAN, then a quarter more each try) till both hands reach.
	for k in 6:
		for lean: Array in LEAN:
			var p := _names.find(lean[0])
			if p >= 0:
				_off[p] = Vector3(float(lean[1]) * (1.0 + 0.25 * k), 0, 0)
		for li in _limbs.size():
			_mov.erase(_limbs[li][3])
		_pose_all()
		if _hands_to_desk() < 0.01:
			break
	print("Guest pose: hands on the desk")


## Sets her hands' reaches to put them flat on the desk in front of her (hands_on_desk); how far
## the furthest is still short of it (m).
func _hands_to_desk() -> float:
	var g := _sk.global_transform
	var gi := g.affine_inverse()
	var cm := _unit() / 100.0
	var hip := g * _sk.get_bone_global_pose(_hip).origin
	var edge: Array = desk.edge_near(hip)
	var n: Vector3 = edge[1]
	var left := (g.basis * Vector3(1, 0, 0)).normalized()
	var at: Vector3 = edge[0] - n * HANDS_IN
	for li in _limbs.size():
		var l: Array = _limbs[li]
		if l[6] or not _hands.has(li):
			continue
		# Her wrist, where it is with the hand flat there (the desk contact turns it flat).
		var target: Vector3 = at + left * (HANDS_APART * 0.5 * l[5]) + n * WRIST_BACK
		target.y = desk.top + WRIST_H
		_mov[l[3]] = (gi * target - _bone_o(l[2])) / cm
	_pose_all()
	var short := 0.0
	for li in _limbs.size():
		if _hands.has(li) and not _limbs[li][6]:
			short = maxf(short, (g * _bone_o(_limbs[li][2])).y - (desk.top + WRIST_H))
	return short


## Whether p is over the desk's top (with margin m).
func _inside(p: Vector3, m: float) -> bool:
	return desk.inside(p, m)


## Her palm's middle (world), between her wrist and her middle finger's knuckle.
func _palm_w(hand: int, mid: int) -> Vector3:
	return _sk.global_transform * _bone_o(hand).lerp(_bone_o(mid), 0.55)


func _bone_o(b: int) -> Vector3:
	return _sk.get_bone_global_pose(b).origin


func _rest_q(b: int) -> Quaternion:
	return _sk.get_bone_global_rest(b).basis.get_rotation_quaternion()


## A world turn as a turn in her skeleton's space.
static func _to_sk(q: Quaternion, gi: Transform3D) -> Quaternion:
	var ang := q.get_angle()
	var axis := gi.basis * q.get_axis()
	if absf(ang) < 1e-6 or axis.length_squared() < 1e-12:   # (a turn too small to have an axis)
		return Quaternion.IDENTITY
	return Quaternion(axis.normalized(), ang)


## Turns bone b by q (skeleton space) about its own joint, its children with it.
func _turn_global(b: int, q: Quaternion) -> void:
	var p := _sk.get_bone_parent(b)
	var pq := _sk.get_bone_global_pose(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	var gq := _sk.get_bone_global_pose(b).basis.get_rotation_quaternion()
	_sk.set_bone_pose_rotation(b, (pq.inverse() * q * gq).normalized())


## The bones the desk contact needs, found once (setup).
func _setup_desk() -> void:
	for li in _limbs.size():
		var l: Array = _limbs[li]
		if l[6]:
			continue
		var sd := "L" if l[5] > 0.0 else "R"
		var chains: Array[PackedInt32Array] = []
		for f: String in ["Index", "Mid", "Ring", "Pinky", "Thumb"]:
			var c := PackedInt32Array()
			for k in 3:
				c.append(_find("CC_Base_%s_%s%d" % [sd, f, k + 1]))
			if not c.has(-1):
				chains.append(c)
		var mid := _find("CC_Base_%s_Mid1" % sd)
		var idx := _find("CC_Base_%s_Index1" % sd)
		var pinky := _find("CC_Base_%s_Pinky1" % sd)
		if mid >= 0 and idx >= 0 and pinky >= 0:
			_hands[li] = {"mid": mid, "idx": idx, "pinky": pinky, "chains": chains}
	for pt: Array in FRONT:
		var b := _find("CC_Base_" + str(pt[0]))
		if b >= 0:
			_front.append([b, pt[1]])
	# Each breast bone's own axis that points most out of her chest (+z), at rest.
	for side in _breast.size():
		if _breast[side] < 0:
			continue
		var bb := _sk.get_bone_global_rest(_breast[side]).basis.orthonormalized()
		var best := 0
		for a in 3:
			if absf(bb[a].z) > absf(bb[best].z):
				best = a
		_b_axis.append(best)
		var out := Vector3.ZERO
		out[best] = signf(bb[best].z)
		_b_out.append(out)


# ---------------------------------------------------------------- joint limits

func _setup_limits() -> void:
	var table := LIMITS.duplicate()
	for f: String in FINGERS:
		if f.ends_with("1"):
			table["*_" + f] = ["ball", "palm", Vector3(0, 0, 1), [90, 45, 15, 15], 8, Vector3.ZERO]
		elif f.ends_with("2"):
			table["*_" + f] = ["hinge", "palm", [-15, 100], 12, 18]
		else:
			table["*_" + f] = ["hinge", "palm", [-25, 85], 12, 18]
	for key: String in table:
		var spec: Array = table[key]
		for side: String in (["L", "R"] if key.begins_with("*_") else [""]):
			var b := _find("CC_Base_" + (side + key.substr(1) if side != "" else key))
			if b < 0:
				continue
			var p := _sk.get_bone_parent(b)
			var prest := _sk.get_bone_global_rest(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
			var lrest := _sk.get_bone_rest(b).basis.get_rotation_quaternion()
			var grest := prest * lrest
			var mx := Vector3(-1, 1, 1) if side == "R" else Vector3.ONE
			var t0 := _toward_child(b)
			if spec[0] == "ball" and spec[5] != Vector3.ZERO:
				t0 = (spec[5] as Vector3) * mx
			if t0 == Vector3.ZERO:
				continue
			var e1: Vector3 = _palm(side) if spec[1] is String else (spec[1] as Vector3) * mx
			var L := {"b": b, "prest": prest, "lrest": lrest, "t0": t0, "a": (grest.inverse() * t0).normalized(),
				"twist": deg_to_rad(spec[4] if spec[0] == "ball" else spec[3])}
			if spec[0] == "ball":
				var u := _perp(e1, t0)
				var w := _perp((spec[2] as Vector3) * mx - u * ((spec[2] as Vector3) * mx).dot(u), t0)
				if u == Vector3.ZERO or w == Vector3.ZERO:
					continue
				var r: Array = spec[3]
				L.merge({"hinge": false, "e1": u, "e2": w, "lims": [deg_to_rad(r[0]), deg_to_rad(r[1]), deg_to_rad(r[2]), deg_to_rad(r[3])]})
			else:
				# Bends about k (t0 toward e1); straight is in line with its parent.
				var k := t0.cross(_perp(e1, t0)).normalized()
				var par := _toward_child(p, b)
				var pp := _perp(par - k * par.dot(k), Vector3.ZERO) if par != Vector3.ZERO else t0
				var straight := atan2(t0.cross(pp).dot(k), t0.dot(pp))
				var r: Array = spec[2]
				L.merge({"hinge": true, "k": k, "lims": [straight + deg_to_rad(r[0]), straight + deg_to_rad(r[1])],
					"lean": deg_to_rad(spec[4])})
			if key in OWN_AXES:
				# Its front (e1; a hinge's, the way it bends) and side (e2; a hinge's, its lean,
				# mirrored on the right), at rest, into its own frame.
				var d1: Vector3
				var d2: Vector3
				if L.hinge:
					d1 = (L.k as Vector3).cross(t0).normalized()
					d2 = (L.k as Vector3) * (-1.0 if side == "R" else 1.0)
				else:
					d1 = L.e1
					d2 = L.e2
				var gi := grest.inverse()
				_own[b] = [gi * d1, gi * d2, gi * d1.cross(d2).normalized(), L.a]
			_lim_of[b] = _lims.size()
			_lims.append(L)


## Curl and Spread's axes, found once: each hand, finger and thumb bone curls about the line
## square to it and to her palm (toward the palm: as the joint limits' hinges bend); a hand and
## each knuckle spread about the palm's normal (+: toward the thumb's side). Both kept in the
## bone's parent's frame, so they go with the hand however it's posed.
func _setup_curl() -> void:
	for side: String in ["L", "R"]:
		var idx := _find("CC_Base_%s_Index1" % side)
		var pinky := _find("CC_Base_%s_Pinky1" % side)
		if idx < 0 or pinky < 0 or _find("CC_Base_%s_Hand" % side) < 0:
			continue
		var palm := _palm(side)
		var thumbward := (_sk.get_bone_global_rest(idx).origin - _sk.get_bone_global_rest(pinky).origin).normalized()
		for key: String in ["Hand"] + FINGERS + THUMB:
			var b := _find("CC_Base_%s_%s" % [side, key])
			var t0 := _toward_child(b) if b >= 0 else Vector3.ZERO
			var k := t0.cross(_perp(palm, t0)).normalized()
			if k == Vector3.ZERO:
				continue
			var p := _sk.get_bone_parent(b)
			var into := _sk.get_bone_global_rest(p).basis.get_rotation_quaternion().inverse() if p >= 0 else Quaternion.IDENTITY
			_bone_key[b] = key
			_curl_ax[b] = (into * k).normalized()
			if SPREAD.has(key):
				var s := palm if palm.cross(t0).dot(thumbward) > 0.0 else -palm
				_spread_ax[b] = (into * s).normalized()
	for part in _names.size():
		var all := true
		var any := false
		for b in _bones[part]:
			all = all and _curl_ax.has(b)
			any = any or _curl_ax.has(b)
		if all and any:
			_curl_parts[part] = 1 if _bone_key.get(_bones[part][0], "") == "Hand" else 2


## A part's Curl and Spread on its bones (from the pose as turned and reached; the joint limits
## after): each joint turned about its curl axis by its share of the curl, each knuckle (or the
## hand) about its spread axis (all the fingers: each by its SPREAD; one finger alone: away from
## the middle one).
func _curl(part: int) -> void:
	var f: Vector2 = _fing.get(part, Vector2.ZERO)
	if f == Vector2.ZERO or not _curl_parts.has(part):
		return
	var many := _bones[part].size() > 3
	for b in _bones[part]:
		var key: String = _bone_key.get(b, "")
		var q := Quaternion(_curl_ax[b], deg_to_rad(f.x * float(CURL_SHARE.get(key.right(1), 1.0))))
		if _spread_ax.has(b) and f.y != 0.0:
			var w: float = SPREAD[key]
			q = q * Quaternion(_spread_ax[b], deg_to_rad(f.y * (w if many else (signf(w) if w < 0.0 else 1.0))))
		_sk.set_bone_pose_rotation(b, (q * _sk.get_bone_pose_rotation(b)).normalized())


## A bone's direction at rest (her axes): toward its child (the one given, else the furthest);
## a bone with none, its own line from its parent.
func _toward_child(b: int, child := -1) -> Vector3:
	var g := _sk.get_bone_global_rest(b).origin
	var best := Vector3.ZERO
	for c in _sk.get_bone_children(b):
		var o := _sk.get_bone_global_rest(c).origin - g
		if (child < 0 and o.length() > best.length()) or c == child:
			best = o
	if best.length() < 1e-3:
		var p := _sk.get_bone_parent(b)
		best = g - _sk.get_bone_global_rest(p).origin if p >= 0 else Vector3.ZERO
	return best.normalized() if best.length() > 1e-3 else Vector3.ZERO


## Out of her palm at rest (her axes), side "L" or "R".
func _palm(side: String) -> Vector3:
	var h := _sk.get_bone_global_rest(_find("CC_Base_%s_Hand" % side)).origin
	var i := _sk.get_bone_global_rest(_find("CC_Base_%s_Index1" % side)).origin
	var k := _sk.get_bone_global_rest(_find("CC_Base_%s_Pinky1" % side)).origin
	return (i - h).cross(k - h).normalized() * (-1.0 if side == "L" else 1.0)


## Holds joint L to its limits: its direction (as if its parent stood at rest) kept within its
## range, then its twist along itself.
func limit(L: Dictionary) -> void:
	var b: int = L.b
	var prest: Quaternion = L.prest
	var t0: Vector3 = L.t0
	var lims: Array = L.lims
	var l := _sk.get_bone_pose_rotation(b)
	var v := prest * l * (L.a as Vector3)
	var v2 := v
	if L.hinge:
		var k: Vector3 = L.k
		var vp := v - k * k.dot(v)
		var ang := atan2(t0.cross(vp).dot(k), t0.dot(vp)) if vp.length() > 1e-4 else 0.0
		var lean := clampf(asin(clampf(k.dot(v), -1.0, 1.0)), -L.lean, L.lean)
		v2 = (Quaternion(k, clampf(ang, lims[0], lims[1])) * t0) * cos(lean) + k * sin(lean)
	else:
		var ang := t0.angle_to(v)
		var off := _perp(v, t0)
		if ang > 1e-4 and off != Vector3.ZERO:
			var c1 := off.dot(L.e1)
			var c2 := off.dot(L.e2)
			var l1: float = lims[0] if c1 >= 0.0 else lims[1]
			var l2: float = lims[2] if c2 >= 0.0 else lims[3]
			var most := 1.0 / sqrt(pow(c1 / maxf(l1, 0.01), 2.0) + pow(c2 / maxf(l2, 0.01), 2.0))
			if ang > most:
				v2 = Quaternion(t0.cross(v).normalized(), most) * t0
	if v.angle_to(v2) > 1e-4:
		l = (prest.inverse() * Quaternion(v, v2) * prest * l).normalized()
	# Twist along the bone, from its rest.
	var lrest: Quaternion = L.lrest
	var a: Vector3 = L.a
	var d := lrest.inverse() * l
	var pr := a * Vector3(d.x, d.y, d.z).dot(a)
	var tw := Quaternion(pr.x, pr.y, pr.z, d.w)
	if tw.length() > 1e-6:
		tw = tw.normalized()
		var t := wrapf(2.0 * atan2(Vector3(tw.x, tw.y, tw.z).dot(a), tw.w), -PI, PI)
		if absf(t) > L.twist:
			d = d * tw.inverse() * Quaternion(a, clampf(t, -L.twist, L.twist))
			l = (lrest * d).normalized()
	_sk.set_bone_pose_rotation(b, l)


## Opens her jaw by w (0 to 1) of JAW_OPEN degrees: the Jaw part's Bend, a pose change like any
## other (so her clip pauses). guest_face.gd's "Mouth open" turns it with the jaw's shape.
func open_jaw(w: float) -> void:
	var j := _names.find("Jaw")
	if j < 0:
		return
	_edit()
	var o: Vector3 = _off.get(j, Vector3.ZERO)
	o.x = w * JAW_OPEN
	_off[j] = o
	_pose_all()


## How open the jaw's Bend has it (0 to 1).
func jaw_open() -> float:
	var j := _names.find("Jaw")
	return clampf((_off.get(j, Vector3.ZERO) as Vector3).x / JAW_OPEN, 0.0, 1.0) if j >= 0 else 0.0


## A face shape changed: a sequence playing stops there (it would set the face over it). Her
## clip runs on (it doesn't move her face).
func face_changed() -> void:
	if anim != null and anim.playing:
		anim.stop()


# ---------------------------------------------------------------- key frames

## Adds the pose as it is now to the key frames file.
func save_key() -> void:
	_edit()
	var count := _count() + 1
	var key := _key_now(count)
	var f := FileAccess.open(KEYFRAMES, FileAccess.READ_WRITE if FileAccess.file_exists(KEYFRAMES) else FileAccess.WRITE)
	if f == null:
		push_warning("Guest pose: can't write %s" % KEYFRAMES)
		return
	f.seek_end()
	f.store_line(JSON.stringify(key))
	f.close()
	print("Guest pose: saved key frame %d (%s)" % [count, ", ".join((key.edits as Dictionary).keys())])
	_relabel()
	if anim != null:
		anim.keys_changed()


## "Replace with this": the key frame last loaded becomes the pose as it is now (load one, change
## it, replace it). Sequences and fidgets that use it get the new pose.
func replace_key() -> void:
	var all := keys()
	if _shown < 0 or _shown >= all.size():
		print("Guest pose: load a key frame first (Load next), then change it and replace it")
		return
	_edit()
	var k := _key_now(_shown + 1)
	for m: String in ["fidget", "fidget_key"]:   # (whose copy it is: guest_anim._copies_of)
		if (all[_shown] as Dictionary).has(m):
			k[m] = all[_shown][m]
	all[_shown] = k
	_write_keys(all)
	print("Guest pose: replaced key frame %d" % (_shown + 1))


## "Delete key frame": the one last loaded. The ones after it move up a number; sequence and
## fidget steps that used it go (guest_anim.gd renumbers the rest).
func delete_key() -> void:
	var all := keys()
	if _shown < 0 or _shown >= all.size():
		print("Guest pose: load the key frame to delete first (Load next)")
		return
	var n := _shown + 1
	all.remove_at(_shown)
	_write_keys(all)
	_shown -= 1   # (Load next shows the one that took its place)
	print("Guest pose: deleted key frame %d (%d left)" % [n, all.size()])
	if anim != null:
		anim.key_deleted(n)
	_relabel()


## "Remove duplicates": key frames the same as another (the same pose, face and changes; when and
## from where they were saved aside) made one, the ones after moving up; the sequence's and your
## fidgets' steps renumbered to match, so nothing plays differently. "Edit it" made them, a copy of
## a baked fidget's key frames each time (before it took you back to the ones it made). Kept
## apart: a baked fidget's own copies (guest_anim._copies_of, one per fidget and key frame) from
## each other and from the ones a step uses (so changing one never changes the other); an unused
## one goes into whichever is kept.
func remove_duplicates() -> void:
	if anim != null and anim.playing:
		anim.stop()
	var all := keys()
	var used := {}
	if anim != null:
		used = anim.keys_used()
	# Each key frame's survivor: for a marked one, the first with its look and its mark; for one a
	# step uses, the first used one with its look; for an unused one, the first kept with its look.
	var into: Array[int] = []
	into.resize(all.size())
	var first_mark := {}
	var first_used := {}
	var first_any := {}
	for i in all.size():
		var k: Dictionary = all[i]
		var look := _look(k)
		if k.has("fidget"):
			into[i] = first_mark.get(look + "|%s|%s" % [k.fidget, k.get("fidget_key", 0)], i)
			first_mark[look + "|%s|%s" % [k.fidget, k.get("fidget_key", 0)]] = into[i]
		elif used.has(i + 1):
			into[i] = first_used.get(look, i)
			first_used[look] = into[i]
		else:
			into[i] = -1
		if into[i] == i and not first_any.has(look):
			first_any[look] = i
	for i in all.size():
		if into[i] < 0:
			into[i] = first_any.get(_look(all[i]), i)
			if into[i] == i:
				first_any[_look(all[i])] = i
	# Numbered again: map[old - 1] = new.
	var map: Array[int] = []
	map.resize(all.size())
	var out := []
	for i in all.size():
		if into[i] == i:
			out.append(all[i])
			map[i] = out.size()
	for i in all.size():
		map[i] = map[into[i]]
	var gone := all.size() - out.size()
	if gone == 0:
		print("Guest pose: no key frame is the same as another (%d)" % all.size())
		return
	_write_keys(out)
	if _shown >= 0 and _shown < all.size():
		_shown = map[_shown] - 1
	if _ghost_i > 0 and _ghost_i <= all.size():
		_ghost_i = map[_ghost_i - 1]
	print("Guest pose: removed %d key frames the same as another (%d to %d)" % [gone, all.size(), out.size()])
	if anim != null:
		anim.keys_renumbered(map)
	_relabel()
	_show_ghost()


## What a key frame looks like (and was changed by): all but its number, when and from where it
## was saved, and whose copy it is.
static func _look(k: Dictionary) -> String:
	var c := k.duplicate()
	for f: String in ["key", "saved", "clip", "clip_time", "fidget", "fidget_key"]:
		c.erase(f)
	return JSON.stringify(c, "", true)


## The key frames file written as all (guest_anim.edit_fidget: a baked fidget's key frames added or
## put back), and the animation told.
func write_keys(all: Array) -> void:
	_write_keys(all)
	if anim != null:
		anim.keys_changed()


## Writes the key frames file again (numbered 1 up).
func _write_keys(all: Array) -> void:
	var f := FileAccess.open(KEYFRAMES, FileAccess.WRITE)
	if f == null:
		push_warning("Guest pose: can't write %s" % KEYFRAMES)
		return
	for i in all.size():
		var k: Dictionary = all[i]
		k["key"] = i + 1
		f.store_line(JSON.stringify(k))
	f.close()
	_relabel()


## The pose as it is now, as key frame number count.
func _key_now(count: int) -> Dictionary:
	var pose := {}
	for b in _sk.get_bone_count():
		var r := _sk.get_bone_pose_rotation(b)
		var p := _sk.get_bone_pose_position(b)
		var k := {"r": _round([r.x, r.y, r.z, r.w]), "p": _round([p.x, p.y, p.z])}
		var sc := _sk.get_bone_pose_scale(b)
		if not sc.is_equal_approx(Vector3.ONE):
			k["s"] = _round([sc.x, sc.y, sc.z])
		pose[_sk.get_bone_name(b)] = k
	var edits := {}
	for part: int in _off:
		if _off[part] != Vector3.ZERO:
			var o: Vector3 = _off[part]
			edits[_names[part]] = [o.x, o.y, o.z]
	for part: int in _fing:
		if _fing[part] != Vector2.ZERO:
			var f: Vector2 = _fing[part]
			edits[_names[part] + " curl, spread"] = [f.x, f.y]
	var moves := {}
	for part: int in _mov:
		if _mov[part] != Vector3.ZERO:
			var o: Vector3 = _mov[part]
			moves[_names[part]] = [o.x, o.y, o.z]
	return {"key": count, "saved": Time.get_datetime_string_from_system(),
		"clip": str(_ap.current_animation), "clip_time": snappedf(_ap.current_animation_position, 0.001),
		"edits": edits, "moves": moves, "breasts": _bst.duplicate(), "body": _round([_body.x, _body.y, _body.z]),
		"pose": pose, "face": _face_weights()}


## Shows the next saved key frame (paused), as the pose to change from.
func load_next() -> void:
	_show(_shown + 1)


## Shows the one before.
func load_prev() -> void:
	_show(_shown - 1 if _shown > 0 else keys().size() - 1)


func _show(i: int) -> void:
	var all := keys()
	if all.is_empty():
		return
	_edit()
	_shown = posmod(i, all.size())
	var pose: Dictionary = all[_shown].get("pose", {})
	for b in _sk.get_bone_count():
		var k: Dictionary = pose.get(_sk.get_bone_name(b), {})
		if k.has("r"):
			var r: Array = k.r
			_sk.set_bone_pose_rotation(b, Quaternion(r[0], r[1], r[2], r[3]).normalized())
		if k.has("p"):
			var p: Array = k.p
			_sk.set_bone_pose_position(b, Vector3(p[0], p[1], p[2]))
		var sc: Array = k.get("s", [1.0, 1.0, 1.0])
		_sk.set_bone_pose_scale(b, Vector3(sc[0], sc[1], sc[2]))
	_capture()
	if face != null:
		face.set_all(all[_shown].get("face", {}))
	print("Guest pose: showing key frame %d of %d" % [_shown + 1, all.size()])
	_relabel()


## The face's shapes as set now, rounded (key -> weight).
func _face_weights() -> Dictionary:
	var out := {}
	if face != null:
		for k: String in face.weights:
			out[k] = snappedf(float(face.weights[k]), 0.001)
	return out


func keys() -> Array:
	var out := []
	if not FileAccess.file_exists(KEYFRAMES):
		return out
	for line in FileAccess.get_file_as_string(KEYFRAMES).split("\n", false):
		var d: Variant = JSON.parse_string(line)
		if d is Dictionary:
			out.append(d)
	return out


func _count() -> int:
	if not FileAccess.file_exists(KEYFRAMES):
		return 0
	return FileAccess.get_file_as_string(KEYFRAMES).split("\n", false).size()


func _save_label() -> String:
	var n := _count()
	return "This pose (%d saved)" % n if n > 0 else "This pose"


func _relabel() -> void:
	if _main == null:
		return
	_main.tune.set_names(self, "ghost", _ghost_names())
	_ghost_i = mini(_ghost_i, _count())
	_show_ghost()   # (its key frame may have been replaced or deleted)
	_main.tune.relabel_action(self, "save_key", _save_label())
	var n := _count()
	_main.tune.relabel_action(self, "load_next", "Saved key frames (%d of %d)" % [_shown + 1, n] if _shown >= 0 else "Saved key frames")
	_main.tune.relabel_action(self, "replace_key", _shown_label())
	_main.tune.relabel_action(self, "delete_key", _shown_label())


## "Off", then each saved key frame.
func _ghost_names() -> PackedStringArray:
	var out := PackedStringArray(["Off"])
	for i in _count():
		out.append("Key frame %d" % (i + 1))
	return out


## The ghost as chosen: made the first time, posed as its key frame, hidden when off or when
## she isn't seen (room_cull doesn't know it: it's made after startup).
func _show_ghost() -> void:
	var on := _ghost_i > 0 and _seen
	if on and _ghost == null and _sk.owner != null:
		var model := _sk.owner as Node3D
		_ghost = Ghost.new()
		_ghost.setup(model.scene_file_path, model.transform, Kit.VIS_SECRET)
		for mi: MeshInstance3D in _ghost.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh != null and mi.mesh.surface_get_material(0) != null and mi.mesh.surface_get_material(0).resource_name == "Std_Skin_Body":
				weight_breasts(mi)   # (as hers)
		model.get_parent().add_child(_ghost)
	if _ghost == null:
		return
	_ghost.visible = on
	if on:
		var all := keys()
		if _ghost_i <= all.size():
			_ghost.show_key(all[_ghost_i - 1])


func _shown_label() -> String:
	return "Key frame %d (the one loaded)" % (_shown + 1) if _shown >= 0 else "The key frame loaded (none yet)"


## Gives each breast's whole mound to its breast bone, once as she's made (her model drives only
## its middle and nipple from it: the underside and the slopes hang on her chest bones, so
## moving the bone moved the nipple and stretched the rest). Over an ellipse round the mound
## (MOUND, her mesh's metres) the breast and its rib root together take all of a vertex at its
## middle, easing to none at its edge; her arms' skin and her back are left alone. A new mesh
## (the model's is shared), blend shapes kept. Her shirt copies her body's weights as it's
## fitted, so this goes first (secret_guest.gd; the ghost's too).
static func weight_breasts(mi: MeshInstance3D) -> void:
	var am := mi.mesh as ArrayMesh
	if am == null or mi.skin == null:
		return
	var bind := {}
	for i in mi.skin.get_bind_count():
		var nm := str(mi.skin.get_bind_name(i))
		var u := nm.rfind("_")
		bind[nm.substr(8, u - 8) if u > 8 and nm.substr(u + 1).is_valid_int() else nm.substr(8)] = i   # ("CC_Base_" off)
	var torso := []
	for k: String in ["Waist", "Spine01", "Spine02", "L_RibsTwist", "R_RibsTwist", "L_Breast", "R_Breast"]:
		if bind.has(k):
			torso.append(bind[k])
	var arr := am.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bo: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var we: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bo.size() / v.size()
	for side in 2:
		var sg := 1.0 if side == 0 else -1.0
		var bb: int = bind.get(("L" if side == 0 else "R") + "_Breast", -1)
		var rb: int = bind.get(("L" if side == 0 else "R") + "_RibsTwist", -1)
		if bb < 0:
			continue
		for i in v.size():
			var p := v[i]
			if p.z < MOUND_FRONT:
				continue
			var dx := (p.x * sg - MOUND.x)
			var dy := p.y - MOUND.y
			var q := Vector2(dx / (MOUND_R.y if dx > 0.0 else MOUND_R.x), dy / (MOUND_R.w if dy > 0.0 else MOUND_R.z)).length()
			var f := 1.0 - smoothstep(MOUND_CORE, 1.0, q)
			if f <= 0.0:
				continue
			var tsum := 0.0
			var cur := 0.0
			var slot := -1
			var low := 0
			for k in per:
				var bi := bo[i * per + k]
				var w := we[i * per + k]
				if torso.has(bi):
					tsum += w
				if bi == bb:
					slot = k
				if bi == bb or bi == rb:
					cur += w
				if w < we[i * per + low]:
					low = k
			f *= clampf((tsum - 0.6) / 0.3, 0.0, 1.0)   # (none where her arm's skin takes over)
			if f <= cur:
				continue
			if slot < 0:
				slot = low
				bo[i * per + slot] = bb
				we[i * per + slot] = 0.0
			# The breast's share up to f; the other bones (bar its rib root) keep their proportions.
			var keep := (1.0 - f) / (1.0 - cur) if cur < 0.9999 else 0.0
			for k in per:
				if k != slot and bo[i * per + k] != rb:
					we[i * per + k] *= keep
			we[i * per + slot] += f - cur
	arr[Mesh.ARRAY_BONES] = bo
	arr[Mesh.ARRAY_WEIGHTS] = we
	var out := ArrayMesh.new()
	out.blend_shape_mode = am.blend_shape_mode
	for i in am.get_blend_shape_count():
		out.add_blend_shape(am.get_blend_shape_name(i))
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, am.surface_get_blend_shape_arrays(0))
	out.surface_set_material(0, am.surface_get_material(0))
	out.surface_set_name(0, am.surface_get_name(0))
	mi.mesh = out


static func _round(a: Array) -> Array:
	var out := []
	for x: float in a:
		out.append(snappedf(x, 0.00001))
	return out


## For a screenshot (main.gd's "secret_guest_reach" view): her hands up in front of her chest
## and her elbows swung in to her sides (Move on her hands and forearms).
func demo_reach() -> void:
	pause()
	reset_pose()
	var mid := (_sk.get_bone_global_pose(_find("CC_Base_L_RibsTwist")).origin + _sk.get_bone_global_pose(_find("CC_Base_R_RibsTwist")).origin) / 2.0
	var cm := _unit() / 100.0
	for side in 2:
		var sg := 1.0 if side == 0 else -1.0
		var end := _names.find("L hand" if side == 0 else "R hand")
		var w := _sk.get_bone_global_pose(_bones[end][0]).origin
		var to := mid + Vector3(sg * 5.0, 2.0, 11.0) * cm
		_mov[end] = (to - w) / cm
		_mov[_names.find("L forearm" if side == 0 else "R forearm")] = Vector3(-sg * 7.0, 0.0, 0.0)
	_pose_all()
