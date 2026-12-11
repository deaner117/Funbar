extends Node
## The secret room guest's face: her expression shapes (blend shapes), set from her big Tune
## panel (section "Guest face"), kept in her key frames and blended by her animations
## (guest_poser.gd, guest_anim.gd). secret_guest.gd makes it. On the panel, top down:
## - "Expression" picks a ready-made one (PRESETS: happy, laugh, smirk, wink, kiss, surprised,
##   shy, flirty, thinking, sad, annoyed, sleepy) or one of yours, and "Expression amount"
##   puts it on her face, scaled (another one picked takes its place at the same amount; shapes
##   set by hand stay). A few open her jaw too (by its bone, so her clip pauses).
## - "Save as mine" keeps her face as it is (its shapes and her jaw) as an expression of yours,
##   "Mine 1", "Mine 2"..., in user://guest_expressions.json (on the headset: adb shell run-as
##   com.homebrew.hangoutmansion cat files/guest_expressions.json); "Delete it" forgets the one
##   picked if it's yours. Copy one into PRESETS to keep it for good.
## - Quick sliders (Blink, Smile, Mouth open, Brows up, Frown, Pucker, Tongue out), then any one shape ("Shape", "Its
##   amount"), and "Reset face".
## - "Blinking by herself": she blinks every 2 to 6 s (now and then twice) while she's alive (her
##   clip or a sequence playing), over her face's own shapes, never saved in them; not while
##   she's paused to pose. "Eye darts": while her clip plays her eyes jump a few degrees now and
##   then (secret_guest.gd calls before_clip / after_clip round its step, so the turn never
##   piles up; her clip doesn't move her eyes). "Mouth moving": while her clip plays her mouth
##   eases between shut and MOUTH open (its shape and her jaw bone, on top the same way: her clip
##   doesn't move her jaw), never saved in her face; quiet() takes darts and mouth off before
##   she's paused to pose or a sequence or fidget starts.
## - Her default face (DEFAULT, Happy at 0.5) is on from the start, and comes back with her
##   clip's Play and with "Reset face".
##
## Her model is a Character Creator one, and its face has CC's "Extended" set of 148 shapes, but
## Sketchfab dropped their names: each mesh numbers its own (morph_<n>, the glTF target's
## index). Her skin (head, body, arms, legs), nails and lashes were one glTF mesh, so they share
## one numbering (NAMES, worked out from where each shape moves her face, in CC's order); the
## tongue, eyes and the thin overlays round the eyes (shadow, wetness) number theirs apart.
## OVERLAY says which overlay shape goes with each face shape (found by matching how they move,
## 2026-12-09); the tongue's first 8 are the speech shapes, as the face's; TONGUE and EYES are
## their own. L and R are her left and right.
##
## Weights are keyed "f<n>" (a face shape), "t<n>" (the tongue's own) and "e<n>" (the eyes').
## Setting one sets it on every mesh it moves (only those: MOVED lists the few the head's
## shapes move elsewhere, so a smile doesn't blend her arms' 4700 vertices for nothing). Costs
## nothing until a shape is set (then her skinning blends it in, on the GPU, while she's drawn).

const SECTION := "Guest face"
const NAMES := {
	0: "Speech: ah", 1: "Speech: b m p", 2: "Speech: f v", 3: "Speech: oo", 4: "Speech: w",
	5: "Speech: ee", 6: "Speech: ch sh", 7: "Speech: lips apart",
	8: "Brow inner up L", 9: "Brow inner up R", 10: "Brow outer up L", 11: "Brow outer up R",
	12: "Brow down L", 13: "Brow down R", 14: "Brow squeeze L", 15: "Brow squeeze R",
	16: "Blink L", 17: "Blink R", 18: "Squint L", 19: "Squint R", 20: "Eye wide L", 21: "Eye wide R",
	22: "Lids look left (L eye)", 23: "Lids look left (R eye)", 24: "Lids look right (L eye)",
	25: "Lids look right (R eye)", 26: "Lids look up (L eye)", 27: "Lids look up (R eye)",
	28: "Lids look down (L eye)", 29: "Lids look down (R eye)",
	30: "Upper lashes up L", 31: "Upper lashes down L", 32: "Upper lashes up R", 33: "Upper lashes down R",
	34: "Lower lashes up L", 35: "Lower lashes down L", 36: "Lower lashes up R", 37: "Lower lashes down R",
	38: "Ear up L", 39: "Ear up R", 40: "Ear down L", 41: "Ear down R", 42: "Ear out L", 43: "Ear out R",
	44: "Nose sneer L", 45: "Nose sneer R", 46: "Nostril up L", 47: "Nostril up R",
	48: "Nostril flare L", 49: "Nostril flare R", 50: "Nose crease L", 51: "Nose crease R",
	52: "Nostril down L", 53: "Nostril down R", 54: "Nostril in L", 55: "Nostril in R",
	56: "Nose tip left", 57: "Nose tip right", 58: "Nose tip up", 59: "Nose tip down",
	60: "Cheek raise L", 61: "Cheek raise R", 62: "Cheek suck L", 63: "Cheek suck R",
	64: "Mouth corner in L", 65: "Mouth corner in R",
	66: "Smile L", 67: "Smile R", 68: "Smile sharp L", 69: "Smile sharp R", 70: "Frown L", 71: "Frown R",
	72: "Mouth stretch L", 73: "Mouth stretch R", 74: "Dimple L", 75: "Dimple R",
	76: "Lips press L", 77: "Lips press R", 78: "Lips tighten L", 79: "Lips tighten R",
	80: "Lips blow L", 81: "Lips blow R", 82: "Pucker upper L", 83: "Pucker upper R",
	84: "Pucker lower L", 85: "Pucker lower R", 86: "Funnel upper L", 87: "Funnel upper R",
	88: "Funnel lower L", 89: "Funnel lower R", 90: "Upper lip roll in L", 91: "Upper lip roll in R",
	92: "Lower lip roll in L", 93: "Lower lip roll in R", 94: "Upper lip roll out L", 95: "Upper lip roll out R",
	96: "Lower lip roll out L", 97: "Lower lip roll out R", 98: "Upper lip push L", 99: "Upper lip push R",
	100: "Lower lip push L", 101: "Lower lip push R", 102: "Upper lip pull L", 103: "Upper lip pull R",
	104: "Lower lip pull L", 105: "Lower lip pull R", 106: "Mouth up", 107: "Mouth down",
	108: "Mouth to her left", 109: "Mouth to her right", 110: "Upper lip to her left",
	111: "Upper lip to her right", 112: "Lower lip to her left", 113: "Lower lip to her right",
	114: "Upper lip shrug", 115: "Lower lip shrug", 116: "Upper lip drop", 117: "Lower lip drop",
	118: "Upper lip raise L", 119: "Upper lip raise R", 120: "Lower lip down L", 121: "Lower lip down R",
	122: "Chin up", 123: "Mouth close", 124: "Mouth contract", 125: "Cheek puff L", 126: "Cheek puff R",
	127: "Jaw open", 128: "Jaw forward", 129: "Jaw back", 130: "Jaw to her left", 131: "Jaw to her right",
	132: "Jaw up", 133: "Lips drop", 134: "Swallow up", 135: "Swallow down",
	136: "Neck tighten L", 137: "Neck tighten R",
	138: "Neck: head up", 139: "Neck: head down", 140: "Neck: head turn left", 141: "Neck: head turn right",
	142: "Neck: head tilt left", 143: "Neck: head tilt right", 144: "Neck: head left",
	145: "Neck: head right", 146: "Neck: head forward", 147: "Neck: head back",
}
## The tongue's own shapes (its 0 to 7 go with the face's speech shapes).
const TONGUE := {
	9: "Tongue out", 27: "Tongue far out", 10: "Tongue in", 28: "Tongue back", 11: "Tongue middle up",
	12: "Tongue middle down", 13: "Tongue root up", 14: "Tongue tip up", 15: "Tongue tip down",
	16: "Tongue down", 17: "Tongue forward, low", 18: "Tongue flat", 19: "Tongue tip to her left",
	20: "Tongue tip to her right", 21: "Tongue to her left", 22: "Tongue to her right",
	23: "Tongue curl, right up", 24: "Tongue curl, left up", 25: "Tongue twist left", 26: "Tongue twist right",
}
const EYES := {0: "Pupils wide", 1: "Pupils small"}
## The face's shapes that move the meshes sharing its numbering besides the head (by more than
## 0.2 mm; measured 2026-12-09). Her nails have the shapes but none moves them.
const MOVED := {
	"Std_Eyelash": [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
		30, 31, 32, 33, 34, 35, 36, 37, 44, 45, 56, 57, 60, 61, 64, 65, 66, 67, 68, 69, 108, 109, 133],
	"Std_Skin_Body": [130, 131, 147],
	"Std_Skin_Arm": [5, 118, 119, 128, 130, 131, 132, 136, 137, 147],
	"Std_Skin_Leg": [125, 126],
}
## Face shape -> the overlay's own shape that goes with it.
const OVERLAY := {
	"Std_Eye_Occlusion_L": {8: 0, 10: 2, 12: 4, 14: 6, 16: 8, 18: 10, 19: 11, 20: 12, 22: 14, 23: 15, 24: 16, 26: 18, 28: 20, 44: 24, 60: 30, 66: 39, 68: 41, 125: 63, 126: 64, 127: 65},
	"Std_Eye_Occlusion_R": {9: 1, 11: 3, 13: 5, 15: 7, 17: 9, 18: 10, 19: 11, 21: 13, 23: 15, 25: 17, 27: 19, 29: 21, 61: 34, 67: 40, 69: 42, 109: 37, 125: 63, 126: 64, 127: 65},
	"Std_Tearline_L": {8: 0, 10: 2, 12: 4, 14: 5, 16: 7, 18: 9, 19: 10, 20: 11, 22: 13, 23: 14, 24: 15, 26: 17, 28: 19, 44: 23, 60: 33, 66: 38, 68: 40, 108: 50, 127: 62},
	"Std_Tearline_R": {9: 1, 11: 3, 15: 6, 17: 8, 18: 9, 19: 10, 21: 12, 23: 14, 24: 15, 25: 16, 27: 18, 29: 20, 45: 24, 61: 34, 67: 39, 69: 41, 109: 51, 126: 61, 127: 62},
}
## Ready-made expressions: [name, {key: weight}] ("jaw": how far her jaw opens, 0 to 1, by its
## bone: guest_poser.open_jaw). "Expression amount" scales the whole set. Made from the shapes
## (her model has none of its own); yours, saved from the panel, follow them.
const PRESETS := [
	["Happy", {"f66": 0.7, "f67": 0.7, "f60": 0.5, "f61": 0.5, "f18": 0.2, "f19": 0.2, "f8": 0.15, "f9": 0.15}],
	["Laugh", {"f66": 1.0, "f67": 1.0, "f60": 0.8, "f61": 0.8, "f18": 0.5, "f19": 0.5, "f8": 0.25, "f9": 0.25,
		"f127": 0.5, "jaw": 0.5, "t10": 0.8}],
	["Smirk", {"f66": 0.75, "f68": 0.35, "f60": 0.35, "f10": 0.3, "f19": 0.15, "f12": 0.1}],
	["Wink", {"f16": 1.0, "f60": 0.6, "f12": 0.3, "f66": 0.65, "f67": 0.3}],
	["Kiss", {"f82": 1.0, "f83": 1.0, "f84": 1.0, "f85": 1.0, "f86": 0.3, "f87": 0.3, "f16": 0.35, "f17": 0.35,
		"f8": 0.2, "f9": 0.2}],
	["Surprised", {"f20": 0.8, "f21": 0.8, "f8": 0.9, "f9": 0.9, "f10": 0.9, "f11": 0.9, "f127": 0.35, "jaw": 0.35, "t10": 0.8}],
	["Shy", {"f66": 0.35, "f67": 0.35, "f28": 0.5, "f29": 0.5, "f8": 0.35, "f9": 0.35, "f16": 0.15, "f17": 0.15}],
	["Flirty", {"f16": 0.3, "f17": 0.3, "f66": 0.4, "f67": 0.3, "f10": 0.25, "f28": 0.2, "f29": 0.2,
		"f92": 0.35, "f93": 0.35}],
	["Thinking", {"f12": 0.4, "f9": 0.35, "f108": 0.3, "f78": 0.3, "f79": 0.3, "f26": 0.35, "f27": 0.35}],
	["Sad", {"f8": 0.8, "f9": 0.8, "f70": 0.6, "f71": 0.6, "f115": 0.3, "f16": 0.15, "f17": 0.15}],
	["Annoyed", {"f12": 0.6, "f13": 0.6, "f14": 0.4, "f15": 0.4, "f76": 0.4, "f77": 0.4, "f18": 0.3, "f19": 0.3,
		"f44": 0.2, "f45": 0.2}],
	["Sleepy", {"f16": 0.6, "f17": 0.6, "f8": 0.1, "f9": 0.1, "f133": 0.15}],
]
## Expressions saved from the panel ("Save this face"), kept across runs: [{name, face}, ...].
const MINE := "user://guest_expressions.json"
## Sliders for the shapes used most: [label, prop, the keys it sets together].
const QUICK := [
	["Blink", "q_blink", ["f16", "f17"]],
	["Smile", "q_smile", ["f66", "f67"]],
	["Mouth open", "q_open", ["f127"]],
	["Brows up", "q_brows", ["f8", "f9", "f10", "f11"]],
	["Frown", "q_frown", ["f70", "f71"]],
	["Pucker", "q_pucker", ["f82", "f83", "f84", "f85"]],
	["Tongue out", "q_tongue", ["t27"]],
]
## Blinking by itself: every BLINK_EVERY seconds or so (random), closing in BLINK_CLOSE s and
## opening in BLINK_OPEN s, now and then twice.
const BLINK_EVERY := Vector2(2.0, 6.0)
const BLINK_CLOSE := 0.07
const BLINK_OPEN := 0.13
const BLINK_TWICE := 0.15
## Eye darts: her eyes jump to a new spot (up to DART degrees about her head's y and x) every
## DART_EVERY seconds or so, in DART_TIME s.
## Her face when nothing else sets it (at the start, back to her clip, "Reset face"): an
## expression and its amount.
const DEFAULT := ["Happy", 0.5]
## Her mouth while her clip plays: it eases to a new opening ("Mouth open", 0 to MOUTH) every
## MOUTH_EVERY s or so (random), on top of her face, never saved in it.
const MOUTH := 0.15
const MOUTH_EVERY := Vector2(0.5, 1.8)
const MOUTH_KEY := "f127"   # (the "Mouth open" shape)
const DART := Vector2(4.0, 2.5)
const DART_EVERY := Vector2(0.5, 2.5)
const DART_TIME := 0.04

## The shapes set now: key -> weight (0 to 1). What a key frame saves.
var weights := {}
## Blinking and eye darts by themselves (Tune choices: 0 off, 1 on).
var auto_blink := 1.0
var eye_darts := 1.0
var mouth_moves := 1.0
var _targets := {}      # key -> [[MeshInstance3D, its shape's index], ...]
var _keys := PackedStringArray()     # the Shape choice's keys, in order
var _twin := {}         # key -> its other side's key (mirror_weights)
var _own := {}          # prefix (f, t, e) -> the mesh whose shapes stand for those keys (baking)
var _labels := PackedStringArray()
var _pick := 0
var on_change: Callable  # called after a slider changes a shape (the poser: stop a sequence)
## Her poser (guest_poser.gd): "Mouth open" opens her jaw with it (her jaw opens by its bone;
## the face's "Jaw open" shape, 127, only reshapes her chin for it), as do expressions with "jaw".
var poser: Node
var _main: Node
var _mine: Array = []    # your expressions ([{name, face}])
var _expr := 0           # the expression picked (PRESETS, then yours)
var _expr_amount := 0.0
var _applied := {}       # what the expression set last (key -> weight), to take off for another
var _sk: Skeleton3D
var _eyes := PackedInt32Array()
var _dart_turn := Quaternion.IDENTITY   # a dart's turn of an eye's local rotation (her head's axes)
var _dart_on := Quaternion.IDENTITY     # the turn on the eyes now (taken off before the clip moves them)
var _dart_from := Quaternion.IDENTITY
var _dart_to := Quaternion.IDENTITY
var _dart_t := 1.0
var _dart_next := 1.0
var _blink_next := 3.0
var _blink_t := -1.0     # time into a blink (< 0: none)
var _blink_twice := false
var _blink_v := 0.0      # how shut the blink has her eyes (over her face's own weights)
var _jaw := -1
var _talk_v := 0.0       # how open her mouth is by itself (over her face's own Mouth open)
var _talk_on := 0.0      # how much of that is on her jaw bone now
var _talk_from := 0.0
var _talk_to := 0.0
var _talk_t := 1.0
var _talk_len := 1.0


func setup(model: Node, main: Node) -> void:
	_main = main
	var by := {}
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi.mesh.surface_get_material(0) if mi.mesh else null
		if m != null:
			by[m.resource_name] = mi
	for n: int in NAMES:
		var t := []
		_add(t, by.get("Std_Skin_Head"), n)
		for s: String in MOVED:
			if n in MOVED[s]:
				_add(t, by.get(s), n)
		for o: String in OVERLAY:
			if OVERLAY[o].has(n):
				_add(t, by.get(o), OVERLAY[o][n])
		if n < 8:
			_add(t, by.get("Std_Tongue"), n)
		_targets["f%d" % n] = t
		_keys.append("f%d" % n)
		_labels.append(NAMES[n])
	for n: int in TONGUE:
		var t := []
		_add(t, by.get("Std_Tongue"), n)
		_targets["t%d" % n] = t
		_keys.append("t%d" % n)
		_labels.append(TONGUE[n])
	for n: int in EYES:
		var t := []
		for s: String in ["Std_Eye_L", "Std_Eye_R", "Std_Cornea_L", "Std_Cornea_R"]:
			_add(t, by.get(s), n)
		_targets["e%d" % n] = t
		_keys.append("e%d" % n)
		_labels.append(EYES[n])
	_own = {"f": by.get("Std_Skin_Head"), "t": by.get("Std_Tongue"), "e": by.get("Std_Eye_L")}
	# Each shape's twin on her other side, by name (L / R, left / right swapped).
	var by_label := {}
	for i in _keys.size():
		by_label[_labels[i]] = _keys[i]
	for i in _keys.size():
		var t: String = by_label.get(_flip(_labels[i]), "")
		if t != "" and t != _keys[i]:
			_twin[_keys[i]] = t
	# Her eyes' bones, for the darts: turned about her head's axes (their parent's at rest).
	var sks := model.find_children("*", "Skeleton3D", true, false)
	if not sks.is_empty():
		_sk = sks[0]
		for i in _sk.get_bone_count():
			var bn := _sk.get_bone_name(i)
			if bn.begins_with("CC_Base_L_Eye") or bn.begins_with("CC_Base_R_Eye"):
				_eyes.append(i)
			if bn.begins_with("CC_Base_JawRoot"):
				_jaw = i
	_load_mine()
	_blink_next = randf_range(BLINK_EVERY.x, BLINK_EVERY.y)
	default_face()
	if main == null or main.get("tune") == null:
		return
	var tn: Node = main.tune
	tn.add_choice(SECTION, "Expression", self, "expression", _expr_names(), true)
	tn.add(SECTION, "Expression amount", self, "expr_amount", 0.0, 1.0, 0.05, true)
	tn.add_action(SECTION, "This face (the shapes, and the jaw)", self, "save_mine", [], "Save as mine", true)
	tn.add_action(SECTION, "The expression picked, if it's yours", self, "delete_mine", [], "Delete it", true)
	for q: Array in QUICK:
		tn.add(SECTION, q[0], self, q[1], 0.0, 1.0, 0.02, true)
	tn.add_choice(SECTION, "Shape", self, "shape", _labels, true)
	tn.add(SECTION, "Its amount", self, "amount", 0.0, 1.0, 0.02, true)
	tn.add_action(SECTION, "Every shape", self, "reset_face", [], "Reset face", true)
	tn.add_choice(SECTION, "Blinking by herself", self, "auto_blink", PackedStringArray(["Off", "On"]), true)
	tn.add_choice(SECTION, "Eye darts (while her clip plays)", self, "eye_darts", PackedStringArray(["Off", "On"]), true)
	tn.add_choice(SECTION, "Mouth moving (while her clip plays)", self, "mouth_moves", PackedStringArray(["Off", "On"]), true)


static func _add(t: Array, mi: MeshInstance3D, n: int) -> void:
	if mi == null:
		return
	var i := mi.find_blend_shape_by_name("morph_%d" % n)
	if i >= 0:
		t.append([mi, i])


## Sets shape key to w (0 to 1) on every mesh it moves.
func set_weight(key: String, w: float) -> void:
	w = clampf(w, 0.0, 1.0)
	if w < 0.001:
		w = 0.0
		weights.erase(key)
	else:
		weights[key] = w
	if _blink_v > 0.0 and (key == "f16" or key == "f17"):
		w = maxf(w, _blink_v)   # (mid-blink)
	if _talk_v > 0.0 and key == MOUTH_KEY:
		w = maxf(w, _talk_v)
	for t: Array in _targets.get(key, []):
		(t[0] as MeshInstance3D).set_blend_shape_value(t[1], w)


## Sets every shape to what's in to (those not in it to 0). It's no longer an expression's.
func set_all(to: Dictionary) -> void:
	for k: String in weights.keys():
		if not to.has(k):
			set_weight(k, 0.0)
	for k: String in to:
		set_weight(k, float(to[k]))
	_applied = {}
	_expr_amount = 0.0


## Her default face (DEFAULT): every other shape to 0.
func reset() -> void:
	default_face()


func default_face() -> void:
	set_all({})
	for i in PRESETS.size():
		if PRESETS[i][0] == DEFAULT[0]:
			_expr = i
			_apply_expr(float(DEFAULT[1]))


## "Reset face": her default face, and the jaw shut if "Mouth open" or an expression opened it.
func reset_face() -> void:
	reset()
	if poser != null and poser.jaw_open() > 0.0:
		poser.open_jaw(0.0)


## The mesh a baked animation keeps key's weight on (its own shape "morph_<n>"), and back.
func mesh_of(key: String) -> MeshInstance3D:
	return _own.get(key.left(1))


func key_of(mi: MeshInstance3D, shape: String) -> String:
	for p: String in _own:
		if _own[p] == mi and shape.begins_with("morph_"):
			var k := p + shape.substr(6)
			return k if _targets.has(k) else ""
	return ""


## A shape's name with her sides swapped.
static func _flip(s: String) -> String:
	for p: Array in [["left", "right"], ["(L eye)", "(R eye)"]]:
		s = s.replace(p[0], "").replace(p[1], p[0]).replace("", p[1])
	if s.ends_with(" L"):
		return s.left(-2) + " R"
	if s.ends_with(" R"):
		return s.left(-2) + " L"
	return s


## A face (key -> weight) as in a mirror: each side's shapes on the other side.
func mirror_weights(d: Dictionary) -> Dictionary:
	var out := {}
	for k: String in d:
		out[_twin.get(k, k)] = d[k]
	return out


# ---------------------------------------------------------------- expressions

func _expr_names() -> PackedStringArray:
	var out := PackedStringArray()
	for p: Array in PRESETS:
		out.append(p[0])
	for m: Dictionary in _mine:
		out.append(str(m.name))
	return out


## The expression picked: {key: weight} ("jaw" too).
func _expr_set() -> Dictionary:
	if _expr < PRESETS.size():
		return PRESETS[_expr][1]
	return _mine[_expr - PRESETS.size()].get("face", {})


## Puts the expression picked on her face at amount a: what the last one set is taken off,
## the rest of her face (shapes set by hand) left as it is.
func _apply_expr(a: float) -> void:
	var s := _expr_set()
	var was_jaw := _applied.has("jaw")
	for k: String in _applied:
		if k != "jaw" and not s.has(k):
			set_weight(k, 0.0)
	var now := {}
	for k: String in s:
		now[k] = float(s[k]) * a
		if k != "jaw":
			set_weight(k, now[k])
	_applied = now
	_expr_amount = a
	_changed()
	if poser != null and (s.has("jaw") or was_jaw):
		poser.open_jaw(now.get("jaw", 0.0))


## Keeps her face as it is now (its shapes, and how open her jaw is) as an expression of yours,
## and picks it.
func save_mine() -> void:
	var f := {}
	for k: String in weights:
		f[k] = snappedf(float(weights[k]), 0.001)
	if poser != null and poser.jaw_open() > 0.0:
		f["jaw"] = snappedf(poser.jaw_open(), 0.001)
	if f.is_empty():
		return
	var n := 1
	var names := _expr_names()
	while names.has("Mine %d" % n):
		n += 1
	_mine.append({"name": "Mine %d" % n, "face": f})
	_save_mine()
	_expr = PRESETS.size() + _mine.size() - 1
	_applied = f.duplicate()
	_expr_amount = 1.0
	_renamed()
	print("Guest face: saved \"Mine %d\": %s" % [n, JSON.stringify(f)])


## Forgets the expression picked, if it's one of yours.
func delete_mine() -> void:
	var i := _expr - PRESETS.size()
	if i < 0 or i >= _mine.size():
		return
	print("Guest face: deleted \"%s\"" % _mine[i].name)
	_mine.remove_at(i)
	_save_mine()
	_expr = 0
	_applied = {}
	_expr_amount = 0.0
	_renamed()


func _renamed() -> void:
	if _main != null and _main.get("tune") != null:
		_main.tune.set_names(self, "expression", _expr_names())


func _load_mine() -> void:
	if not FileAccess.file_exists(MINE):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(MINE))
	if d is Array:
		for m: Variant in d:
			if m is Dictionary and m.has("name") and m.get("face") is Dictionary:
				_mine.append(m)


func _save_mine() -> void:
	var f := FileAccess.open(MINE, FileAccess.WRITE)
	if f == null:
		push_warning("Guest face: can't write %s" % MINE)
		return
	f.store_string(JSON.stringify(_mine, "\t"))
	f.close()


# ---------------------------------------------------------------- the panel's numbers

func _get(property: StringName) -> Variant:
	match property:
		&"shape": return float(_pick)
		&"amount": return float(weights.get(_keys[_pick], 0.0))
		&"expression": return float(_expr)
		&"expr_amount": return _expr_amount
		&"q_open":
			if poser != null:
				return poser.jaw_open()
	for q: Array in QUICK:
		if property == StringName(q[1]):
			var sum := 0.0
			for k: String in q[2]:
				sum += float(weights.get(k, 0.0))
			return sum / q[2].size()
	return null


func _set(property: StringName, value: Variant) -> bool:
	var v := float(value)
	match property:
		&"shape":
			_pick = clampi(roundi(v), 0, _keys.size() - 1)
			return true
		&"amount":
			set_weight(_keys[_pick], v)
			_changed()
			return true
		&"expression":
			# Another expression: it takes the last one's place at the same amount.
			_expr = clampi(roundi(v), 0, PRESETS.size() + _mine.size() - 1)
			if _expr_amount > 0.0:
				_apply_expr(_expr_amount)
			return true
		&"expr_amount":
			_apply_expr(v)
			return true
	for q: Array in QUICK:
		if property == StringName(q[1]):
			for k: String in q[2]:
				set_weight(k, v)
			_changed()
			if property == &"q_open" and poser != null:
				poser.open_jaw(v)
			return true
	return false


func _changed() -> void:
	if on_change.is_valid():
		on_change.call()


# ---------------------------------------------------------------- blinking and eye darts

## Blinks now and then while she's alive (her clip or a sequence playing, and drawn): over her
## face's own blink weights, never saved in them. Off while she's paused to pose.
func _process(delta: float) -> void:
	var live: bool = auto_blink > 0.5 and _drawn() and poser != null and \
		(not poser.paused or (poser.anim != null and poser.anim.playing))
	if not live:
		if _blink_v > 0.0:
			_set_blink(0.0)
		_blink_t = -1.0
		return
	if _blink_t < 0.0:
		_blink_next -= delta
		if _blink_next > 0.0:
			return
		_blink_t = 0.0
		_blink_twice = randf() < BLINK_TWICE
	_blink_t += delta
	var b := BLINK_CLOSE + BLINK_OPEN
	if _blink_t < BLINK_CLOSE:
		_set_blink(_blink_t / BLINK_CLOSE)
	elif _blink_t < b:
		_set_blink(1.0 - (_blink_t - BLINK_CLOSE) / BLINK_OPEN)
	else:
		_set_blink(0.0)
		_blink_t = -1.0
		_blink_next = 0.1 if _blink_twice else randf_range(BLINK_EVERY.x, BLINK_EVERY.y)
		_blink_twice = false


func _set_blink(v: float) -> void:
	_blink_v = clampf(v, 0.0, 1.0)
	for k: String in ["f16", "f17"]:
		var w := maxf(float(weights.get(k, 0.0)), _blink_v)
		for t: Array in _targets.get(k, []):
			(t[0] as MeshInstance3D).set_blend_shape_value(t[1], w)


func _drawn() -> bool:
	var g := get_parent()
	return g == null or not g.has_method("_shown") or g._shown()


## secret_guest.gd calls these round her clip's step each frame: the dart's turn comes off her
## eyes before (the clip may not move them, and the turn mustn't pile up) and goes back on after;
## the same for her mouth's opening on her jaw bone.
func before_clip() -> void:
	_set_dart(Quaternion.IDENTITY)
	_turn_jaw(0.0)


func after_clip(delta: float) -> void:
	_talk(delta)
	if eye_darts < 0.5 or _eyes.is_empty():
		return
	_dart_next -= delta
	if _dart_next <= 0.0:
		_dart_next = randf_range(DART_EVERY.x, DART_EVERY.y)
		_dart_from = _dart_turn
		var e := Vector3(randf_range(-DART.y, DART.y), randf_range(-DART.x, DART.x), 0.0) * (PI / 180.0)
		_dart_to = Quaternion.from_euler(e)
		_dart_t = 0.0
	if _dart_t < 1.0:
		_dart_t = minf(_dart_t + delta / DART_TIME, 1.0)
		_dart_turn = _dart_from.slerp(_dart_to, _dart_t)
	_set_dart(_dart_turn)


## Takes what her clip's step put on (darts, her mouth by itself) off her face: before she's
## paused to pose, or a sequence or fidget starts (so it isn't kept in the pose).
func quiet() -> void:
	_set_dart(Quaternion.IDENTITY)
	_dart_turn = Quaternion.IDENTITY
	_dart_t = 1.0
	_turn_jaw(0.0)
	_set_talk(0.0)
	_talk_from = 0.0
	_talk_to = 0.0
	_talk_t = 1.0


## Her mouth by itself (while her clip plays): eases from one opening to the next.
func _talk(delta: float) -> void:
	if mouth_moves < 0.5:
		if _talk_v > 0.0:
			_set_talk(0.0)
		return
	_talk_t += delta / _talk_len
	if _talk_t >= 1.0:
		_talk_from = _talk_to
		_talk_to = randf_range(0.0, MOUTH)
		_talk_len = randf_range(MOUTH_EVERY.x, MOUTH_EVERY.y)
		_talk_t = 0.0
	var v := lerpf(_talk_from, _talk_to, smoothstep(0.0, 1.0, _talk_t))
	_set_talk(v)
	_turn_jaw(maxf(v - (poser.jaw_open() if poser != null else 0.0), 0.0))


## Her mouth's opening by itself v: its shape (over her face's own Mouth open).
func _set_talk(v: float) -> void:
	_talk_v = clampf(v, 0.0, 1.0)
	var w := maxf(float(weights.get(MOUTH_KEY, 0.0)), _talk_v)
	for t: Array in _targets.get(MOUTH_KEY, []):
		(t[0] as MeshInstance3D).set_blend_shape_value(t[1], w)


## Her jaw bone opened by v (of the poser's JAW_OPEN), about her head's x as she stands at rest,
## in place of the last.
func _turn_jaw(v: float) -> void:
	if _sk == null or _jaw < 0 or is_equal_approx(v, _talk_on):
		return
	var deg: float = poser.JAW_OPEN if poser != null else 22.0
	var p := _sk.get_bone_parent(_jaw)
	var pq := _sk.get_bone_global_rest(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
	var undo := pq.inverse() * Quaternion(Vector3.RIGHT, deg_to_rad(-_talk_on * deg)) * pq
	var turn := pq.inverse() * Quaternion(Vector3.RIGHT, deg_to_rad(v * deg)) * pq
	_sk.set_bone_pose_rotation(_jaw, (turn * undo * _sk.get_bone_pose_rotation(_jaw)).normalized())
	_talk_on = v


## Turns her eyes by q (about her head's axes, as she stands at rest), in place of the last turn.
func _set_dart(q: Quaternion) -> void:
	if _sk == null or q.is_equal_approx(_dart_on):
		return
	for b in _eyes:
		var p := _sk.get_bone_parent(b)
		var pq := _sk.get_bone_global_rest(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
		var undo := pq.inverse() * _dart_on.inverse() * pq
		var turn := pq.inverse() * q * pq
		_sk.set_bone_pose_rotation(b, (turn * undo * _sk.get_bone_pose_rotation(b)).normalized())
	_dart_on = q
