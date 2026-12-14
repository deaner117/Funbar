extends "res://src/characters/hot_tub_sitter.gd"
## A hot tub guest on a bench: from "Beautiful Realistic Undressed Girls - 14 Anims" by
## Polygonal Studios (Sketchfab, CC-BY 4.0, see CREDITS.md). The file holds 15 copies of one
## character, each on its own Mixamo rig with its own animation; one copy is kept and the rest
## are freed. One body mesh (20k triangles, one 2048x1024 texture), hair-and-face cards and a
## scalp: about 29k triangles in all.
##
## She comes undressed, so a bikini is painted onto her skin by BIKINI_SHADER (top with cups,
## an under-bust band and halter straps, and bottoms), worked out from each vertex's rest-pose
## position (CUSTOM0, skinned on the CPU at setup since the mesh's bind pose isn't its rest
## pose) and from landmarks found in the mesh: the bust's front-most points, the crease under
## it, the crotch and the hips' width. Arm and head vertices are masked out (CUSTOM0.w).
##
## Her Mixamo bones are looked up under the Character Creator names that hot_tub_guest.gd and
## hot_tub_sitter.gd pose by (ALIASES). Posed on a bench at HotTub.seat_transform(): sitting
## back, her left arm up along the lip, her right hand on her thigh under the water.

const BATHER_SCENE := "res://models/hottub4/realistic_character_model_14_anims.glb"
const KEEP := "Armature_133"    # the copy kept (its meshes are "Body", "HairFace", "Scalp")
## Her eyeballs are painted on her body's image (2048 x 1024 px): the iris there, its own average
## brightness (0.153), and her iris colour, a soft grey-blue (see hot_tub_guest.gd TEAL_EYES; the
## face and hair image has only the sockets).
const IRIS_BATHER := {"px": Vector2(2048, 1024), "c": Vector2(1546, 888.5), "r": 47.0}
const IRIS_BATHER_MEAN := 0.153
const BATHER_EYES := Vector3(0.535, 0.2, 0.3)   # hue, saturation, brightness (set on the headset)
## Her fidgets ([kind, side], picked at random; see hot_tub_guest.gd TEAL_FIDGETS).
const BATHER_FIDGETS := [["lip", -1.0], ["thigh", 1.0], ["kick", -1.0], ["kick", 1.0], ["hair", 1.0], ["sigh", 1.0]]
## Her fidgets' timing (seconds: into it, held, back out; see hot_tub_guest.gd TEAL_TIMES).
const BATHER_TIMES := {"lip": Vector3(0.65, 0.75, 0.75), "thigh": Vector3(1.0, 2.8, 2.0),
	"kick": Vector3(0.65, 4.5, 0.75), "hair": Vector3(1.2, 0.8, 2.0), "sigh": Vector3(0.8, 1.6, 2.2)}
const BIKINI := Color(0.9, 0.8748, 0.27)   # (hue 0.16, saturation 0.7, value 0.9: set on the headset)
## Mixamo bone name (without "mixamorig_", the side and the number) -> the name used here.
const ALIASES := {
	"Hips": "Hip", "Spine": "Waist", "Spine1": "Spine01", "Spine2": "Spine02",
	"Neck": "NeckTwist01", "Head": "Head",
	"Shoulder": "Clavicle", "Arm": "Upperarm", "ForeArm": "Forearm", "Hand": "Hand",
	"HandMiddle1": "Mid1", "HandIndex1": "Index1", "HandPinky1": "Pinky1",
	"UpLeg": "Thigh", "Leg": "Calf", "Foot": "Foot", "ToeBase": "ToeBase", "Toe_End": "BigToe1",
}
## How far each finger of her hands bends toward the palm at each of its three joints (radians,
## measured from the line of the bone before it: Hand to knuckle for the first), set outright
## rather than added to the rig's rest, which is curled like a claw (about 40 and 30 degrees at
## the first two joints). The teal guest's relaxed hands bend about 20 and 25; see _curl_fingers.
const FINGER_BEND := {"Index": [0.30, 0.32, 0.13], "Middle": [0.35, 0.42, 0.19],
	"Ring": [0.38, 0.47, 0.2], "Pinky": [0.14, 0.12, 0.2]}
## How far her hand on the lip bends down at the wrist (radians; hot_tub_guest.gd's DROOP): less
## than the teal guest's, so her hand stays near the forearm's line with the thumb along it.
const BATHER_DROOP := 0.15
## Her legs (degrees; set on the headset's Tune page): the leg settings hot_tub_guest.gd
## declares (LEFT_HIP and the rest), which _legs_on_bench poses.
const LEGS := {
	"LEFT_HIP": 24.0, "RIGHT_HIP": 12.5, "LEFT_KNEE": 45.0, "RIGHT_KNEE": 100.0,
	"KNEES_APART": -2.5, "TOE_POINT": 28.0,
	"LEFT_HIP_TWIST": 10.0, "RIGHT_HIP_TWIST": 3.0, "LEFT_FOOT_OUT": -13.0, "RIGHT_FOOT_OUT": -20.0,
}
## Bones whose vertices are never painted (arms and head).
const UNPAINTED := ["Arm", "ForeArm", "Hand", "Head"]


func setup(seat: Transform3D, tub: Node3D) -> void:
	global_transform = seat
	_tub = tub
	droop = BATHER_DROOP
	_fid_times = BATHER_TIMES
	for k: String in LEGS:
		set(k, LEGS[k])
	_thigh_top = 0.10  # her hand flat on her thigh, clear of it (tests/_multi.gd checks)
	var ps := load(BATHER_SCENE) as PackedScene
	if ps == null:
		push_warning("Hot tub bather model missing")
		return
	_model = ps.instantiate() as Node3D
	add_child(_model)
	for ap in _model.find_children("*", "AnimationPlayer", true, false):
		ap.free()
	for s: Skeleton3D in _model.find_children("*", "Skeleton3D", true, false):
		var armature := s.get_parent().get_parent()
		if armature.name == KEEP:
			_sk = s
		else:
			armature.free()
	if _sk == null:
		push_warning("Hot tub bather: no %s in the model" % KEEP)
		return
	for i in _sk.get_bone_count():
		var n := _sk.get_bone_name(i).trim_prefix("mixamorig_")
		n = n.substr(0, n.rfind("_"))
		var side := ""
		for pre: String in ["Left", "Right"]:
			if n.begins_with(pre):
				side = "L_" if pre == "Left" else "R_"
				n = n.trim_prefix(pre)
		if ALIASES.has(n):
			_b[side + ALIASES[n]] = i
	# Turn her to face -z: her toes point the way she faces.
	var to_node := global_transform.affine_inverse() * _sk.global_transform
	var f := Vector3.ZERO
	for side: String in ["L_", "R_"]:
		f += to_node.basis * (_sk.get_bone_global_rest(_b[side + "ToeBase"]).origin - _sk.get_bone_global_rest(_b[side + "Foot"]).origin)
	_model.transform = Transform3D(Basis(Vector3.UP, PI - atan2(f.x, f.z)), Vector3.ZERO)
	# Hip joint 10 cm above the seat and 8 cm in front of its origin, as hot_tub_guest.gd.
	var hip := global_transform.affine_inverse() * (_sk.global_transform * _sk.get_bone_global_rest(_b["Hip"]).origin)
	_model.position = Vector3(0, 0.10, 0.08) - hip
	_to_sk = _sk.global_basis.inverse() * global_basis
	_dress_bather()
	for s: float in [-1.0, 1.0]:
		var side := _side(s)
		var h := _sk.get_bone_global_rest(_b[side + "Hand"]).origin
		var n := (_sk.get_bone_global_rest(_b[side + "Index1"]).origin - h).cross(
			_sk.get_bone_global_rest(_b[side + "Pinky1"]).origin - h).normalized()
		if n.dot(_to_sk * Vector3(-s, 0, 0)) < 0.0:
			n = -n
		_palm[side] = n
	_pose(0.0)


# ---------------------------------------------------------------- dressing

func _dress_bather() -> void:
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mi.layers = Kit.VIS_OUTDOOR
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		if src == null:
			continue
		if src.resource_name == "Body":
			_paint_bikini(mi, src)
			continue
		var m := src.duplicate() as BaseMaterial3D
		if src.resource_name == "HairFace":
			# Hair cards and the face share a texture: cut out instead of blended.
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.4
			m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.metallic = 0.0
		m.metallic_specular = 0.3
		m.roughness = maxf(m.roughness, 0.6)
		mi.set_surface_override_material(0, m)


const BIKINI_SHADER := """
shader_type spatial;
render_mode cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 suit : source_color;
uniform vec3 apex;      // the bust's front-most point: |x|, height, depth (rest pose, metres)
uniform float band_y;   // the crease under the bust
uniform float neck_y;   // the base of the neck
uniform float neck_z;   // the neck's middle, front to back
uniform float mid_z;    // front/back divide
uniform float crotch_y;
uniform float hip_y;    // top of the old full-cut bottoms at the side
uniform float hip_w;    // half the hips' width there

varying vec4 rp;        // rest-pose position (y up, front -z); w 0 where never painted

// (Set on the headset with the Tune page.)
const float string_w = 0.008;     // half the width of every string and strap
// The nipples sit a little outside the bust's front-most point, so the cups are centred this far
// further out (metres).
const float cup_out = 0.005;
const float cup_scale = 0.9;     // cup width against the first, smaller cut
const float cup_bulge = 0.015;   // how far the outer side of each cup bows out (metres)
const float string_drop = 0.006;  // the hip string, this far below the old bottoms' top at the side
const float panel_low = 0.004;    // the bottoms' panels reach this far below the crotch
const float front_w = 0.6;        // the front panel's width at the string (a share of the hips')
const float back_w = 0.1;         // the back panel's

void vertex() {
	rp = CUSTOM0;
	// Under the fabric the nipples flatten: push the skin in a few millimetres right round the
	// bust's front-most points.
	float d = length(vec2(abs(CUSTOM0.x) - cup_out, CUSTOM0.y) - apex.xy);
	VERTEX -= NORMAL * 0.001 * smoothstep(0.03, 0.0, d) * CUSTOM0.w * step(CUSTOM0.z, mid_z);
}

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

// Signed distance into the triangle abc (positive inside, metres), for a counter-clockwise abc.
// The edge bc bows outward by up to `bulge` metres at its middle, so a cup's outer side follows
// the round of the breast instead of cutting straight across it.
float tri(vec2 p, vec2 a, vec2 b, vec2 c, float bulge) {
	vec2 e0 = normalize(b - a);
	vec2 e1 = normalize(c - b);
	vec2 e2 = normalize(a - c);
	float t = clamp(dot(p - b, c - b) / dot(c - b, c - b), 0.0, 1.0);
	float d0 = e0.x * (p.y - a.y) - e0.y * (p.x - a.x);
	float d1 = e1.x * (p.y - b.y) - e1.y * (p.x - b.x) + bulge * 4.0 * t * (1.0 - t);
	float d2 = e2.x * (p.y - c.y) - e2.y * (p.x - c.x);
	return min(d0, min(d1, d2));
}
""" + IRIS_GLSL + """
void fragment() {
	vec3 p = rp.xyz;
	vec2 q = vec2(abs(p.x), p.y);
	float f = max(length(fwidth(p)) * 0.6, 0.0006);
	bool front = p.z < mid_z;
	// Every piece is a distance into it (metres, positive inside), so they all share one edge
	// and one trim, and join without seams.
	// Top: a string band right round under the bust; a triangle cup over each breast; halter
	// strings from the cups' points up the sides of the neck and round the back of it.
	float d = string_w - abs(p.y - (band_y + 0.002));
	float ry = apex.y - band_y;
	// Each cup is scaled cup_scale across about its centre and a little less in height (its
	// bottom stays on the band).
	float cx = apex.x + cup_out;
	float cb = band_y - 0.002;
	vec2 c0 = vec2(cx - (apex.x - 0.012) * cup_scale, cb);
	vec2 c1 = vec2(cx + (apex.x - 0.012) * 0.68 * cup_scale, cb);
	vec2 peak = vec2(cx - 0.006 * cup_scale, cb + (apex.y + ry * 0.85 - cb) * (1.0 + (cup_scale - 1.0) * 0.5));
	vec2 tie = vec2(0.04, neck_y + 0.03);
	if (front) {
		d = max(d, tri(q, c0, c1, peak, cup_bulge));
		d = max(d, string_w - seg(q, peak, tie));
	}
	if (p.z > neck_z - 0.035 && q.x < 0.065) {
		d = max(d, string_w - abs(p.y - tie.y));
	}
	// Bottoms: a string round the hips, and a small panel front and back narrowing down to the
	// crotch.
	float sy = hip_y - string_drop;
	d = max(d, string_w - abs(p.y - sy));
	float bottom = crotch_y - panel_low;
	float t = clamp((p.y - bottom) / (sy - bottom), 0.0, 1.0);
	float wide = mix(0.02, hip_w * (front ? front_w : back_w), t * t * 0.4 + t * 0.6);
	d = max(d, min(sy + string_w - p.y, min(wide - q.x, p.y - bottom)));
	float suit_mask = smoothstep(-f, f, d) * rp.w;
	// A slightly darker trim along every edge.
	float trim = mix(0.78, 1.0, smoothstep(0.0012, 0.003, d));
	vec3 skin = iris_tint(texture(albedo_tex, UV).rgb, UV);
	ALBEDO = mix(skin, suit * trim, suit_mask);
	ROUGHNESS = mix(0.6, 0.5, suit_mask);
	SPECULAR = mix(0.3, 0.4, suit_mask);
}
"""


## Paints the bikini: a copy of the body mesh with each vertex's rest-pose position (this
## node's frame) in CUSTOM0, and the landmarks the shader draws around.
func _paint_bikini(mi: MeshInstance3D, src: BaseMaterial3D) -> void:
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / v.size()
	var skin := mi.skin
	var to_node := global_transform.affine_inverse() * _sk.global_transform
	var bind_xf: Array[Transform3D] = []
	var bind_painted: Array[bool] = []
	for i in skin.get_bind_count():
		var bone := skin.get_bind_bone(i)
		if bone < 0:
			bone = _sk.find_bone(skin.get_bind_name(i))
		bind_xf.append(to_node * _sk.get_bone_global_rest(bone) * skin.get_bind_pose(i))
		var bname := _sk.get_bone_name(bone).trim_prefix("mixamorig_")
		var painted := true
		for k: String in UNPAINTED:
			if bname.begins_with(k) or bname.begins_with("Left" + k) or bname.begins_with("Right" + k):
				painted = false
		bind_painted.append(painted)
	var rest := PackedFloat32Array()
	rest.resize(v.size() * 4)
	var pts := PackedVector3Array()
	pts.resize(v.size())
	var paint := PackedByteArray()
	paint.resize(v.size())
	for i in v.size():
		var p := Vector3.ZERO
		var top_w := 0.0
		var top_b := 0
		for k in per:
			var w := weights[i * per + k]
			if w <= 0.0:
				continue
			p += (bind_xf[bones[i * per + k]] * v[i]) * w
			if w > top_w:
				top_w = w
				top_b = bones[i * per + k]
		pts[i] = p
		paint[i] = 1 if bind_painted[top_b] else 0
		rest[i * 4] = p.x
		rest[i * 4 + 1] = p.y
		rest[i * 4 + 2] = p.z
		rest[i * 4 + 3] = paint[i]
	arr[Mesh.ARRAY_CUSTOM0] = rest
	# Landmarks.
	var apex := Vector3(0.08, 0.0, INF)
	for i in pts.size():
		var p := pts[i]
		if paint[i] == 1 and absf(p.x) > 0.03 and absf(p.x) < 0.16 and p.z < apex.z and _between(p.y, _rest_y("Spine1"), _rest_y("Neck")):
			apex = Vector3(absf(p.x), p.y, p.z)
	# The crease under the bust: going down from the apex, the first height where the front of
	# the body is back to the ribcage (its depth 16 cm below the apex).
	var band_y := apex.y - 0.08
	var rib := _front_at(pts, paint, apex, apex.y - 0.16)
	var y := apex.y - 0.02
	while y > apex.y - 0.16:
		if _front_at(pts, paint, apex, y) > rib - 0.012:
			band_y = y
			break
		y -= 0.004
	var crotch_y := INF
	for i in pts.size():
		if absf(pts[i].x) < 0.012 and pts[i].y > _rest_y("UpLeg") - 0.2 and paint[i] == 1:
			crotch_y = minf(crotch_y, pts[i].y)
	var hip_y := crotch_y + 0.15   # the bottoms reach this high in front, higher at the back
	var hip_w := 0.0
	for i in pts.size():
		if paint[i] == 1 and absf(pts[i].y - hip_y) < 0.01:
			hip_w = maxf(hip_w, absf(pts[i].x))
	var hips := global_transform.affine_inverse() * (_sk.global_transform * _sk.get_bone_global_rest(_b["Spine02"]).origin)
	var neck := global_transform.affine_inverse() * (_sk.global_transform * _sk.get_bone_global_rest(_b["NeckTwist01"]).origin)
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if per == 8:
		flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	mi.mesh = m
	var sh := Shader.new()
	sh.code = BIKINI_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_tex", src.albedo_texture)
	_set_iris(mat, IRIS_BATHER, IRIS_BATHER_MEAN, BATHER_EYES)
	mat.set_shader_parameter("suit", BIKINI)
	mat.set_shader_parameter("apex", apex)
	mat.set_shader_parameter("band_y", band_y)
	mat.set_shader_parameter("neck_y", neck.y - 0.01)
	mat.set_shader_parameter("neck_z", neck.z)
	mat.set_shader_parameter("mid_z", hips.z)
	mat.set_shader_parameter("crotch_y", crotch_y)
	mat.set_shader_parameter("hip_y", hip_y)
	mat.set_shader_parameter("hip_w", hip_w)
	mi.set_surface_override_material(0, mat)
	if OS.is_debug_build():
		print("bather bikini: apex %s band %.3f crotch %.3f hips %.3f wide %.3f neck %.3f mid z %.3f" % [apex, band_y, crotch_y, hip_y, hip_w, neck.y, hips.z])


## A Mixamo bone's rest height (this node's frame), by its Mixamo name.
func _rest_y(mixamo: String) -> float:
	var i := _sk.find_bone("")
	for k in _sk.get_bone_count():
		if _sk.get_bone_name(k).trim_prefix("mixamorig_").begins_with(mixamo + "_") or _sk.get_bone_name(k).trim_prefix("mixamorig_").begins_with("Left" + mixamo + "_"):
			i = k
			break
	return (global_transform.affine_inverse() * (_sk.global_transform * _sk.get_bone_global_rest(i).origin)).y


static func _between(v: float, a: float, b: float) -> bool:
	return v > minf(a, b) and v < maxf(a, b)


# ---------------------------------------------------------------- pose

func _pose(delta: float) -> void:
	_sk.reset_bone_poses()
	# Sitting back, breathing; her left arm up along the lip, her right hand on her thigh.
	_turn("Hip", Vector3.RIGHT, 0.06)
	_turn("Spine02", Vector3.RIGHT, -0.03 + 0.012 * sin(_t * 1.5 + 1.0))
	_layered("body")
	for s: float in [-1.0, 1.0]:
		_legs_on_bench(s)
	# Elbow just onto the lip's inner edge and the collarbone straight out, so the upper arm goes
	# out to her side (about 45 degrees back) rather than straight behind her; the elbow bent so
	# the wrist is 6 cm out over the water and the hand dangles clear of the edge.
	_arm_on_lip(-1.0, 0.04, 0.0, -0.06)
	_hand_on_thigh(1.0, _fid_w() if _fid_kind == "hair" else 0.0)   # now and then up to her hair
	_fidget(delta, BATHER_FIDGETS)
	_look_around(delta)
	_layered("head")


## Her hand on side s resting on her thigh in a relaxed, neutral way: the wrist almost in line
## with the forearm, the palm turned down onto the thigh, the fingers pointing on toward the knee
## and curled a little. (hot_tub_sitter.gd's version turns the palm back and bends the wrist to
## lay it flat, which on this rig left the hand on its edge with the wrist cocked.) up lifts it
## off, as in hot_tub_sitter.gd.
func _hand_on_thigh(s: float, up := 0.0, stretch := false) -> void:
	var side := _side(s)
	_reach_up(s, up, stretch)
	var inv := _sk.global_basis.inverse()
	var fore := (_wpos(side + "Hand") - _wpos(side + "Forearm")).normalized()
	var thigh := (_wpos(side + "Calf") - _wpos(side + "Thigh")).normalized()
	# The palm faces down, tipped a little toward her other leg (round the top of the thigh).
	var palm := (-global_basis.y + global_basis.x * -s * 0.25).normalized()
	var dir := fore * 0.45 + thigh * 0.55
	dir = (dir - palm * dir.dot(palm) * 0.8).normalized()
	_orient(_b[side + "Hand"], inv * (_wpos(side + "Mid1") - _wpos(side + "Hand")), _palm[side], inv * dir, inv * palm)
	_hand_free(side, up)
	_curl_fingers(side, inv * palm)


## Her hand hanging off the lip: fingers relaxed her rig's own way (_curl_fingers), the bones
## named by the Mixamo rig rather than hot_tub_guest.gd's.
func _relax_fingers(side: String, palm: Vector3, _amount := 1.0) -> void:
	_curl_fingers(side, _sk.global_basis.inverse() * palm)


## Out of the palm of her hand on side, as it is now (world): her rest palm (_palm, the one that
## lays her hand on her thigh) turned with the hand.
func _palm_normal(side: String, _s: float) -> Vector3:
	var b: int = _b[side + "Hand"]
	var turn := _sk.get_bone_global_pose(b).basis * _sk.get_bone_global_rest(b).basis.inverse()
	return (_sk.global_basis * (turn * _palm[side])).normalized()


## Turns bone b (skeleton space) so its direction to its child, cur_dir, goes to want_dir, and
## the palm (rest_palm, a direction fixed to the bone in the rest pose) to want_palm, as far as
## it can with want_dir held.
func _orient(b: int, cur_dir: Vector3, rest_palm: Vector3, want_dir: Vector3, want_palm: Vector3) -> void:
	var g := _sk.get_bone_global_pose(b)
	var cur_palm := (g.basis * _sk.get_bone_global_rest(b).basis.inverse()) * rest_palm
	var a := _frame(cur_dir, cur_palm)
	var w := _frame(want_dir, want_palm)
	_rotate(b, (w * a.inverse()).get_rotation_quaternion())


## An orthonormal basis with x along dir and y as near to up as it can be.
static func _frame(dir: Vector3, up: Vector3) -> Basis:
	var x := dir.normalized()
	var y := (up - x * up.dot(x)).normalized()
	return Basis(x, y, x.cross(y))


## The way her thumb points, from the forearm's line (x), out to the index finger's side (y) and
## toward the palm (z); see _place_thumb.
const THUMB_DIR := Vector3(0.85, 0.3, 0.22)
## How much each joint of her thumb bends toward the palm past that, from the base out.
const THUMB_BEND := [0.2, 0.1, 0.1]


## Eases the fingers of the hand on side toward a relaxed rest (palm: skeleton space): each
## finger bent only slightly toward the palm, a little more toward the little finger, and the
## thumb out on its own (_place_thumb).
func _curl_fingers(side: String, palm: Vector3) -> void:
	_place_thumb(side, palm)
	var lr := "Left" if side == "L_" else "Right"
	var hand: int = _b[side + "Hand"]
	for finger: String in FINGER_BEND:
		var chain: Array[int] = [hand]
		for i in [1, 2, 3, 4]:
			var b := _bone_named("mixamorig_%sHand%s%d" % [lr, finger, i])
			if b < 0:
				break
			chain.append(b)
		for i in range(1, chain.size() - 1):
			var at := _sk.get_bone_global_pose(chain[i]).origin
			var d_in := (at - _sk.get_bone_global_pose(chain[i - 1]).origin).normalized()
			var d_out := _sk.get_bone_global_pose(chain[i + 1]).origin - at
			var axis := d_in.cross(palm)
			if axis.length() < 0.01:
				continue
			axis = axis.normalized()
			var cur := d_in.signed_angle_to(d_out - axis * d_out.dot(axis), axis)
			_rotate(chain[i], Quaternion(axis, float(FINGER_BEND[finger][i - 1]) - cur))


## Her thumb on side out on its own, clear of her fingers: each of its bones aimed along the
## forearm's line, out to the index finger's side and a little toward the palm (THUMB_DIR), the
## outer joints bent slightly toward the palm (THUMB_BEND). (Left to the rig, it tucked in
## behind her fingers on the lip and lay against her index finger on her thigh.) palm: skeleton
## space.
func _place_thumb(side: String, palm: Vector3) -> void:
	var lr := "Left" if side == "L_" else "Right"
	var chain: Array[int] = []
	for i in [1, 2, 3, 4]:
		var b := _bone_named("mixamorig_%sHandThumb%d" % [lr, i])
		if b < 0:
			return
		chain.append(b)
	var hand := _sk.get_bone_global_pose(_b[side + "Hand"]).origin
	var fore := (hand - _sk.get_bone_global_pose(_b[side + "Forearm"]).origin).normalized()
	var out := _sk.get_bone_global_pose(_b[side + "Index1"]).origin - _sk.get_bone_global_pose(_b[side + "Pinky1"]).origin
	out = (out - fore * out.dot(fore)).normalized()
	var p := (palm - fore * palm.dot(fore) - out * palm.dot(out)).normalized()
	var want := (fore * THUMB_DIR.x + out * THUMB_DIR.y + p * THUMB_DIR.z).normalized()
	for i in 3:
		var dir := want.rotated(want.cross(p).normalized(), float(THUMB_BEND[i])) if i > 0 else want
		var cur := _sk.get_bone_global_pose(chain[i + 1]).origin - _sk.get_bone_global_pose(chain[i]).origin
		if cur.normalized().dot(dir) < 0.9999:
			_rotate(chain[i], Quaternion(cur.normalized(), dir))


var _named := {}


## A bone's index by its name before the rig's numeric suffix ("mixamorig_LeftHandIndex1"), or -1.
func _bone_named(prefix: String) -> int:
	if _named.is_empty():
		for k in _sk.get_bone_count():
			var n := _sk.get_bone_name(k)
			_named[n.substr(0, n.rfind("_"))] = k
	return _named.get(prefix, -1)


## The front-most depth of the body (z) at height y, in a strip at the bust's |x|.
static func _front_at(pts: PackedVector3Array, paint: PackedByteArray, apex: Vector3, y: float) -> float:
	var front := INF
	for i in pts.size():
		var p := pts[i]
		if paint[i] == 1 and absf(p.y - y) < 0.004 and absf(absf(p.x) - apex.x) < 0.02:
			front = minf(front, p.z)
	return front
