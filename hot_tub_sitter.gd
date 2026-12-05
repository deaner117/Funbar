extends "res://hot_tub_guest.gd"
## A third hot tub guest, sitting up on the lip with her feet in the water: "Sayuri Dans" by
## Vasian-Digital3D (Sketchfab, CC-BY 4.0, see CREDITS.md), another Character Creator model
## (the same rig as hot_tub_guest.gd, so this reuses its posing and looking around).
##
## She came in a bikini with a lace wrap skirt and sandals over it: the skirt and sandals are
## left off. Her see-through parts (hair, lashes, the frilled bikini, scrunchie) are alpha-tested
## with alpha-to-coverage rather than blended, as for the other guest.
##
## Posed in code: she sits on the lip at HotTub.edge_transform(), facing the middle, thighs out
## over the inner edge and her shins hanging down into the water, swinging slowly. She leans
## forward a little with her hands resting on her thighs. (Her arms are short for her height: too
## short to prop herself on the lip, which was tried first.)

const SITTER_SCENE := "res://models/hottub3/sayuri_dans_2k.glb"
const SITTER_SCALE := 0.56       # the model is 2.9 units tall: about 1.63 m
const SEAT_H := 0.085            # hip joints above the lip's top
## Parts she doesn't wear sitting on the edge of a hot tub.
const SITTER_OFF := ["Cloth", "Lace", "Sandals"]
const SITTER_CUTOUT := ["Hair", "Eyelashes", "Scrunchie", "Bikini", "Clock"]
const SITTER_OVERLAY := ["Moles", "Eye_Shadows"]

var _palm := {}                  # side -> palm normal in the rest pose (skeleton space)
var _thigh_top := 0.105          # a hand on a thigh: its wrist this far above the thigh bone


## Sits her at edge (a HotTub.edge_transform: origin on the lip's top under her hips, -z facing
## the middle of the tub) in tub.
func setup(edge: Transform3D, tub: Node3D) -> void:
	global_transform = edge
	_tub = tub
	var ps := load(SITTER_SCENE) as PackedScene
	if ps == null:
		push_warning("Hot tub sitter model missing")
		return
	_model = ps.instantiate() as Node3D
	add_child(_model)
	for ap in _model.find_children("*", "AnimationPlayer", true, false):
		ap.free()   # a dance; we pose her ourselves
	# The model faces +z: turn her round to face -z like this node, and scale her down.
	_model.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * SITTER_SCALE), Vector3.ZERO)
	for s: Skeleton3D in _model.find_children("*", "Skeleton3D", true, false):
		if _sk == null or s.get_bone_count() > _sk.get_bone_count():
			_sk = s
	for i in _sk.get_bone_count():
		var n := _sk.get_bone_name(i)
		if n.contains("scaleCompensation"):
			continue
		n = n.trim_prefix("CC_Base_")
		_b[n.substr(0, n.rfind("_"))] = i
	_to_sk = _sk.global_basis.inverse() * global_basis
	_dress_sitter()
	# Palm normals in the rest pose, pointing out of the palm (toward her body: arms hang at her
	# sides there).
	for s: float in [-1.0, 1.0]:
		var side := _side(s)
		var h := _sk.get_bone_global_rest(_b[side + "Hand"]).origin
		var n := (_sk.get_bone_global_rest(_b[side + "Index1"]).origin - h).cross(
			_sk.get_bone_global_rest(_b[side + "Pinky1"]).origin - h).normalized()
		if n.dot(_to_sk * Vector3(-s, 0, 0)) < 0.0:
			n = -n
		_palm[side] = n
	_place()


static func _side(s: float) -> String:
	return "L_" if s < 0.0 else "R_"


## Poses her and moves the model so her hip joints sit SEAT_H above the lip.
func _place() -> void:
	_pose(0.0)
	var hips := global_transform.affine_inverse() * ((_wpos("L_Thigh") + _wpos("R_Thigh")) / 2.0)
	_model.position += Vector3(0, SEAT_H, 0) - hips
	_pose(0.0)


## Where her hand on side s rests (its wrist, world): on top of her thigh, part way (f) from
## hip to knee.
func _thigh_spot(s: float) -> Vector3:
	var side := _side(s)
	var f := 0.45 if s < 0.0 else 0.6
	return _wpos(side + "Thigh").lerp(_wpos(side + "Calf"), f) + global_basis.y * _thigh_top + global_basis.x * s * 0.01


func _dress_sitter() -> void:
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		var mname := src.resource_name if src else ""
		if _matches(mname, SITTER_OFF):
			mi.free()
			continue
		mi.layers = Kit.VIS_OUTDOOR
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if src == null:
			continue
		var m := src.duplicate() as BaseMaterial3D
		if _matches(mname, SITTER_CUTOUT):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.4
			m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			if mname == "Hair":
				m.metallic_specular = 0.3
				m.roughness = 0.7
		elif _matches(mname, SITTER_OVERLAY):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		elif mname == "Body" or mname == "Head":
			m.metallic_specular = 0.35   # less of an oiled sheen
		mi.set_surface_override_material(0, m)


# ---------------------------------------------------------------- pose

## Turns bone b about axis (skeleton space) so that ref, a direction fixed to the bone (given in
## the rest pose), lines up with want as far as that turn can. Returns the angle turned.
func _roll(b: int, axis: Vector3, ref: Vector3, want: Vector3) -> float:
	var g := _sk.get_bone_global_pose(b)
	var cur := (g.basis * _sk.get_bone_global_rest(b).basis.inverse()) * ref
	axis = axis.normalized()
	cur = (cur - axis * cur.dot(axis)).normalized()
	want = (want - axis * want.dot(axis)).normalized()
	if cur == Vector3.ZERO or want == Vector3.ZERO:
		return 0.0
	var ang := cur.signed_angle_to(want, axis)
	_rotate(b, Quaternion(axis, ang))
	return ang


## Two-bone reach: upper and lower aimed so end lands on target (world), bending toward pole
## (world), with the upper bone rolled so the joint bends the way it does in the rest pose.
func _reach(upper: String, lower: String, end: String, target: Vector3, pole: Vector3, front: Vector3) -> void:
	var a := _wpos(upper)
	var l1 := _len(upper, lower)
	var l2 := _len(lower, end)
	var d := target - a
	var dist := clampf(d.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var dir := d.normalized()
	var ca := (l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist)
	var bend := (pole - dir * pole.dot(dir)).normalized()
	var joint := a + dir * l1 * ca + bend * l1 * sqrt(maxf(0.0, 1.0 - ca * ca))
	_aim_world(upper, lower, joint - a)
	var inv := _sk.global_basis.inverse()
	_roll(_b[upper], inv * (joint - a), _to_sk * front, inv * -pole)
	_aim_world(lower, end, a + dir * dist - _wpos(lower))


func _pose(delta: float) -> void:
	_sk.reset_bone_poses()
	# Now and then she fidgets (picked here, posed below): kicks a foot up out of the water,
	# lifts a hand to tuck her hair behind her ear, or stretches both arms up over her head.
	_fidget(delta, [["splash", -1.0], ["splash", 1.0], ["hair", -1.0], ["hair", 1.0], ["stretch", 1.0]])
	var w := _fid_w()
	var stretch := w if _fid_kind == "stretch" else 0.0
	# Sitting up, leaning forward a little (upright in a stretch), breathing.
	_turn("Hip", Vector3.RIGHT, -0.1 + 0.1 * stretch)
	_turn("Spine02", Vector3.RIGHT, 0.02 + 0.012 * sin(_t * 1.5) + 0.12 * stretch)
	for s: float in [-1.0, 1.0]:   # her left is -x
		var side := _side(s)
		# Thighs out over the edge, knees a little apart; shins hanging into the water, each
		# swinging slowly in its own time; feet relaxed, toes pointing down a little.
		_aim(side + "Thigh", side + "Calf", Vector3(s * 0.13, -0.1, -1.0))
		var swing := 0.16 + 0.13 * sin(_t * 0.7 + s * 1.9) + 0.04 * sin(_t * 1.9 + s)
		var kick := w if _fid_kind == "splash" and s == _fid_s else 0.0
		swing += (1.0 + 0.15 * sin(_t * 9.0)) * kick
		_aim(side + "Calf", side + "Foot", Vector3(s * 0.06, -cos(swing), -sin(swing)))
		_turn(side + "Foot", Vector3.RIGHT, -0.4 + 0.08 * sin(_t * 0.7 + s * 1.9 - 0.6) - 0.3 * kick)
	for s: float in [-1.0, 1.0]:
		# Elbows out a little, hands resting on her thighs (the right one nearer the knee).
		var up := stretch if stretch > 0.0 else (w if _fid_kind == "hair" and s == _fid_s else 0.0)
		_hand_on_thigh(s, up, stretch > 0.0)
	_look_around(delta)


## Puts her hand on side s on her thigh (_thigh_spot): elbow out, palm down, fingers along it.
## up (0 to 1) lifts it off, on an arc out in front of her, to beside her ear (tucking her hair
## back) or, in a stretch, up over her head; the hand comes out of its lie on the thigh as it
## goes.
func _hand_on_thigh(s: float, up := 0.0, stretch := false) -> void:
	var side := _side(s)
	_reach_up(s, up, stretch)
	var fingers := (_wpos(side + "Calf") - _wpos(side + "Thigh")).normalized()
	_lay_hand(side, (fingers + global_basis.x * -s * 0.15).normalized())
	_hand_free(side, up)


## Reaches the arm on side s for its hand's spot on the thigh, or lifted off it by up (see
## _hand_on_thigh).
func _reach_up(s: float, up: float, stretch: bool) -> void:
	var side := _side(s)
	var goal := _thigh_spot(s)
	var pole := global_basis * Vector3(s * 1.0, -0.2, 0.6)
	if up > 0.0:
		var head := _wpos("Head")
		var to := head + global_basis * (Vector3(s * 0.07, 0.36, 0.02) if stretch else Vector3(s * 0.1, 0.05, 0.03))
		var arc := global_basis * Vector3(s * 0.08, 0.0, -0.12) * 4.0 * up * (1.0 - up)
		goal = goal.lerp(to, up) + arc
		pole = pole.lerp(global_basis * (Vector3(s, 0.1, 0.25) if stretch else Vector3(s, -0.6, -0.3)), up)
	_reach(side + "Upperarm", side + "Forearm", side + "Hand", goal, pole.normalized(), Vector3.FORWARD)


## Takes the hand on side out of its lie on the thigh by up: back toward the hand's rest, in line
## with the forearm.
func _hand_free(side: String, up: float) -> void:
	if up <= 0.0:
		return
	for bone: String in ["Hand", "ForearmTwist01", "ForearmTwist02"]:
		if _b.has(side + bone):
			var b: int = _b[side + bone]
			_sk.set_bone_pose_rotation(b, _sk.get_bone_pose_rotation(b).slerp(
				_sk.get_bone_rest(b).basis.get_rotation_quaternion(), up))


## Lays the hand on side flat, palm down, fingers along fingers (world). The palm is turned to
## face back along the fingers, so that bending the wrist back lays it flat; the forearm's twist
## bones (if the rig has them) take a share of the turn, as a real forearm does.
func _lay_hand(side: String, fingers: Vector3) -> void:
	var inv := _sk.global_basis.inverse()
	var axis := inv * (_wpos(side + "Hand") - _wpos(side + "Forearm"))
	var ang := _roll(_b[side + "Hand"], axis, _palm[side], inv * -fingers)
	if _b.has(side + "ForearmTwist01"):
		_rotate(_b[side + "ForearmTwist01"], Quaternion(axis.normalized(), ang / 3.0))
		_rotate(_b[side + "ForearmTwist02"], Quaternion(axis.normalized(), ang * 2.0 / 3.0))
	var wr := _wpos(side + "Hand")
	var knuckles := wr + fingers * _len(side + "Hand", side + "Mid1") - global_basis.y * 0.015
	_aim_world(side + "Hand", side + "Mid1", knuckles - wr)
