extends "res://src/characters/hot_tub_guest.gd"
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
const SEAT_H := 0.07              # hip joints above the lip's top (set on the headset)
const LEAN_SEAT_H := 0.05         # the same at the fullest of her forward lean (eased between)
var _seat_at := 0.0              # the seat height her model was last placed for
## Parts she doesn't wear sitting on the edge of a hot tub.
const SITTER_OFF := ["Cloth", "Lace", "Sandals"]
## Her fidgets ([kind, side], picked at random; see hot_tub_guest.gd TEAL_FIDGETS).
const EDGE_FIDGETS := [["splash", -1.0], ["splash", 1.0], ["hair", -1.0], ["hair", 1.0], ["stretch", 1.0], ["lean", 1.0], ["lean", 1.0], ["glance", 1.0]]
## Her fidgets' timing (seconds: into it, held, back out; see hot_tub_guest.gd TEAL_TIMES).
const EDGE_TIMES := {"splash": Vector3(0.65, 4.2, 1.0), "hair": Vector3(1.4, 0.75, 0.9),
	"stretch": Vector3(1.0, 2.75, 1.7), "lean": Vector3(2.2, 3.8, 3.5), "glance": Vector3(0.4, 1.3, 1.8)}
const SITTER_CUTOUT := ["Hair", "Eyelashes", "Scrunchie", "Bikini", "Clock"]
const SITTER_OVERLAY := ["Moles", "Eye_Shadows"]

var _palm := {}                  # side -> palm normal in the rest pose (skeleton space)
var _thigh_top := 0.105          # a hand on a thigh: its wrist this far above the thigh bone
## Her hands on her thighs (the edge guest sets hers in setup, as set on the headset; the red
## bather keeps these):
## the shoulders lifted and swung forward (degrees, at the collarbones); where the elbows point
## (the arm's bend toward her side, ELBOW_OUT, and behind her, ELBOW_BACK); how far along each
## thigh the hand rests (a share of hip to knee); how far out from the thigh's line (m); and how
## far the fingers turn in from along the thigh (degrees). The wrist's height over the thigh is
## _thigh_top.
var SHOULDER_LIFT := 0.0
var SHOULDER_FWD := 0.0
var ELBOW_OUT := 1.0
var ELBOW_BACK := 0.6
var LEFT_HAND_ALONG := 0.45
var RIGHT_HAND_ALONG := 0.6
var HAND_OUT := 0.01
var HAND_TURN := 8.53
## How dark the veil over her eyes is (its opacity, black; set on the headset).
const EYE_SHADE := 0.05
## Her lean forward (a fidget; set on the headset): the hips and the
## spine tip forward this far (degrees), her head tips back up this far (degrees, to keep looking
## ahead), and her hands slide this far down her thighs (a share of hip to knee).
const LEAN_HIP := 35.0
const LEAN_SPINE := -10.0
const LEAN_HEAD := -16.0
const LEAN_SLIDE := 0.05
var _lean := 0.0                 # how far into a lean she is now (0 to 1)


## Sits her at edge (a HotTub.edge_transform: origin on the lip's top under her hips, -z facing
## the middle of the tub) in tub.
func setup(edge: Transform3D, tub: Node3D) -> void:
	global_transform = edge
	_fid_times = EDGE_TIMES
	_tub = tub
	# Her legs (hot_tub_guest.gd's leg settings, set on the headset's Tune page; see _pose for how
	# she uses them).
	LEFT_HIP = 9.5
	RIGHT_HIP = 5.71
	LEFT_KNEE = -24.5  # her shins' swing forward from hanging straight down
	RIGHT_KNEE = 16.5
	KNEES_APART = 4.5
	TOE_POINT = 29.0
	LEFT_HIP_TWIST = -5.5
	RIGHT_HIP_TWIST = -1.0
	LEFT_FOOT_OUT = -23.5
	RIGHT_FOOT_OUT = -6.5
	# Her arms (the hand settings declared above; set on the headset).
	SHOULDER_LIFT = -7.0
	SHOULDER_FWD = -12.0
	ELBOW_OUT = 0.7
	ELBOW_BACK = 1.3
	LEFT_HAND_ALONG = 0.5
	RIGHT_HAND_ALONG = 0.5
	_thigh_top = 0.12
	HAND_TURN = -2.0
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
	_seat_at = SEAT_H
	_pose(0.0)


## Where her hand on side s rests (its wrist, world): on top of her thigh, part way (f) from
## hip to knee.
func _thigh_spot(s: float) -> Vector3:
	var side := _side(s)
	var f := (LEFT_HAND_ALONG if s < 0.0 else RIGHT_HAND_ALONG) + LEAN_SLIDE * _lean
	return _wpos(side + "Thigh").lerp(_wpos(side + "Calf"), f) + global_basis.y * _thigh_top + global_basis.x * s * HAND_OUT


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
			if mname == "Eye_Shadows":
				# A veil over each eye. As it came (near white, 12%) it greyed her irises and pupils
				# to a cloudy look; black, it's a soft shadow and they read clearly.
				m.albedo_color = Color(0, 0, 0, EYE_SHADE)
		elif mname == "Body" or mname == "Head":
			m.metallic_specular = 0.35   # less of an oiled sheen
		mi.set_surface_override_material(0, m)


# ---------------------------------------------------------------- pose

func _pose(delta: float) -> void:
	_sk.reset_bone_poses()
	# Now and then she fidgets (picked here, posed below): kicks a foot up out of the water,
	# lifts a hand to tuck her hair behind her ear, stretches both arms up over her head, or leans
	# forward.
	_fidget(delta, EDGE_FIDGETS)
	var w := _fid_w()
	var stretch := w if _fid_kind == "stretch" else 0.0
	# Now and then she leans well forward for a while, her hands sliding down her thighs toward
	# her knees (_lean, read by _thigh_spot), and sits back up.
	_lean = w if _fid_kind == "lean" else 0.0
	# Her height on the lip: SEAT_H, eased to LEAN_SEAT_H as she leans.
	var seat := lerpf(SEAT_H, LEAN_SEAT_H, _lean)
	if not is_equal_approx(seat, _seat_at):
		_model.position.y += seat - _seat_at
		_seat_at = seat
	# Sitting up, leaning forward a little (upright in a stretch, well forward in a lean), breathing.
	_turn("Hip", Vector3.RIGHT, -0.1 + 0.1 * stretch - deg_to_rad(LEAN_HIP) * _lean)
	_turn("Spine02", Vector3.RIGHT, 0.02 + 0.012 * sin(_t * 1.5) + 0.12 * stretch - deg_to_rad(LEAN_SPINE) * _lean)
	_layered("body")
	for s: float in [-1.0, 1.0]:   # her left is -x
		var side := _side(s)
		# Thighs out over the edge, knees a little apart; shins hanging into the water, each
		# swinging slowly in its own time; feet relaxed, toes pointing down a little. (The leg
		# settings: LEFT_KNEE is how far forward her shin swings from hanging straight down.)
		var left := s < 0.0
		_aim(side + "Thigh", side + "Calf", Vector3(s * tan(deg_to_rad(KNEES_APART)),
			-tan(deg_to_rad(LEFT_HIP if left else RIGHT_HIP)), -1.0))
		var swing := deg_to_rad(LEFT_KNEE if left else RIGHT_KNEE) + 0.13 * sin(_t * 0.7 + s * 1.9) + 0.04 * sin(_t * 1.9 + s)
		var kick := w if _fid_kind == "splash" and s == _fid_s else 0.0
		swing += (1.0 + 0.15 * sin(_t * 9.0)) * kick
		_aim(side + "Calf", side + "Foot", Vector3(s * 0.06, -cos(swing), -sin(swing)))
		_hip_twist(s)
		_turn(side + "Foot", Vector3.RIGHT, -deg_to_rad(TOE_POINT) + 0.08 * sin(_t * 0.7 + s * 1.9 - 0.6) - 0.3 * kick)
		_foot_out(s)
	for s: float in [-1.0, 1.0]:
		# Elbows out a little, hands resting on her thighs (the right one nearer the knee).
		var up := stretch if stretch > 0.0 else (w if _fid_kind == "hair" and s == _fid_s else 0.0)
		_hand_on_thigh(s, up, stretch > 0.0)
	_look_around(delta)
	_layered("head")
	if _lean > 0.0 and LEAN_HEAD != 0.0:
		_turn("Head", Vector3.RIGHT, deg_to_rad(LEAN_HEAD) * _lean)


## Puts her hand on side s on her thigh (_thigh_spot): elbow out, palm down, fingers along it.
## up (0 to 1) lifts it off, on an arc out in front of her, to beside her ear (tucking her hair
## back) or, in a stretch, up over her head; the hand comes out of its lie on the thigh as it
## goes.
func _hand_on_thigh(s: float, up := 0.0, stretch := false) -> void:
	var side := _side(s)
	if SHOULDER_LIFT != 0.0 or SHOULDER_FWD != 0.0:
		_turn(side + "Clavicle", Vector3.BACK, s * deg_to_rad(SHOULDER_LIFT))
		_turn(side + "Clavicle", Vector3.UP, s * deg_to_rad(SHOULDER_FWD))
	_reach_up(s, up, stretch)
	var fingers := (_wpos(side + "Calf") - _wpos(side + "Thigh")).normalized()
	_lay_hand(side, (fingers + global_basis.x * -s * tan(deg_to_rad(HAND_TURN))).normalized())
	_hand_free(side, up)


## Reaches the arm on side s for its hand's spot on the thigh, or lifted off it by up (see
## _hand_on_thigh).
func _reach_up(s: float, up: float, stretch: bool) -> void:
	var side := _side(s)
	var goal := _thigh_spot(s)
	var pole := global_basis * Vector3(s * ELBOW_OUT, -0.2, ELBOW_BACK)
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

