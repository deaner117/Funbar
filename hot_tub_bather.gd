extends "res://hot_tub_sitter.gd"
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
const BIKINI := Color(0.86, 0.3, 0.33)
## Mixamo bone name (without "mixamorig_", the side and the number) -> the name used here.
const ALIASES := {
	"Hips": "Hip", "Spine": "Waist", "Spine1": "Spine01", "Spine2": "Spine02",
	"Neck": "NeckTwist01", "Head": "Head",
	"Shoulder": "Clavicle", "Arm": "Upperarm", "ForeArm": "Forearm", "Hand": "Hand",
	"HandMiddle1": "Mid1", "HandIndex1": "Index1", "HandPinky1": "Pinky1",
	"UpLeg": "Thigh", "Leg": "Calf", "Foot": "Foot", "ToeBase": "ToeBase", "Toe_End": "BigToe1",
}
## Bones whose vertices are never painted (arms and head).
const UNPAINTED := ["Shoulder", "Arm", "ForeArm", "Hand", "Neck", "Head"]


func setup(seat: Transform3D, tub: Node3D) -> void:
	global_transform = seat
	_tub = tub
	_thigh_top = 0.09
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
uniform float neck_y;   // where the halter straps reach the neck
uniform float mid_z;    // front/back divide
uniform float crotch_y;
uniform float hip_y;    // top of the bottoms at the side
uniform float hip_w;    // half the hips' width there
uniform mat3 to_world;  // her frame (which the rest pose shares) to world

varying vec4 rp;        // rest-pose position (y up, front -z); w 0 where never painted

void vertex() {
	rp = CUSTOM0;
	// Under the fabric the nipples flatten: push the skin in a few millimetres right round the
	// bust's front-most points.
	float d = length(vec2(abs(CUSTOM0.x), CUSTOM0.y) - apex.xy);
	VERTEX -= NORMAL * 0.01 * smoothstep(0.03, 0.0, d) * CUSTOM0.w * step(CUSTOM0.z, mid_z);
}

float lt(float v, float e, float f) { return 1.0 - smoothstep(e - f, e + f, v); }

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

void fragment() {
	vec3 p = rp.xyz;
	vec2 q = vec2(abs(p.x), p.y);
	float f = max(length(fwidth(p)) * 0.7, 0.0008);
	float front = lt(p.z, mid_z, 0.01);
	// Top: a band right round under the bust; cups (round below, to a point above); a small
	// centre knot; halter straps from the cups' points up to the neck.
	float band = lt(abs(p.y - band_y), 0.012, f);
	vec2 c = q - apex.xy;
	float rx = apex.x - 0.012;
	float ry = apex.y - band_y;
	vec2 r2 = vec2(c.x > 0.0 ? rx * 0.82 : rx, ry);   // narrower toward the side, so it rounds off
	float lower = lt(length(c / r2), 1.0, f * 10.0);
	float upper = lt(c.y / (ry * 1.25) + abs(c.x + 0.006) / (rx * 0.92), 1.0, f * 10.0);
	float cup = (c.y < 0.0 ? lower : upper) * front;
	float knot = lt(q.x, 0.016, f) * lt(abs(p.y - (band_y + ry * 0.6)), ry * 0.6, f) * front;
	vec2 peak = vec2(apex.x - 0.006, apex.y + ry * 1.2);
	float strap = lt(seg(q, peak, vec2(0.05, neck_y)), 0.007, f) * front;
	float top = max(max(band, cup), max(knot, strap)) * step(band_y - 0.03, p.y);
	// Bottoms: up to hip_y (a touch lower in front, 5 cm higher at the back), and down from a
	// leg line that runs from the crotch out and up to the hip.
	float back = 1.0 - front;
	float t = clamp((q.x - 0.03) / (hip_w - 0.03), 0.0, 1.0);
	float leg = mix(crotch_y - 0.02, hip_y - mix(0.035, 0.03, back), t * t * (3.0 - 2.0 * t) * 0.85 + t * 0.15);
	float bottoms = lt(p.y, hip_y - 0.01 * front + 0.05 * back, f) * (1.0 - lt(p.y, leg, f));
	float suit_mask = max(top, bottoms) * rp.w;
	vec3 skin = texture(albedo_tex, UV).rgb;
	ALBEDO = mix(skin, suit, suit_mask);
	// The cups shade as smooth moulded shells rather than the skin under them.
	vec3 cc = vec3(sign(p.x) * apex.x, apex.y, apex.z + rx * 0.9);
	vec3 n = (p - cc) / vec3(rx * rx, ry * ry * 1.2, rx * rx * 0.8);
	vec3 shell = normalize((VIEW_MATRIX * vec4(to_world * normalize(n), 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, shell, cup * rp.w * 0.7));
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
	var hip_y := crotch_y + 0.1   # the bottoms reach this high in front, higher at the back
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
	mat.set_shader_parameter("suit", BIKINI)
	mat.set_shader_parameter("apex", apex)
	mat.set_shader_parameter("band_y", band_y)
	mat.set_shader_parameter("neck_y", neck.y - 0.01)
	mat.set_shader_parameter("mid_z", hips.z)
	mat.set_shader_parameter("crotch_y", crotch_y)
	mat.set_shader_parameter("hip_y", hip_y)
	mat.set_shader_parameter("hip_w", hip_w)
	mat.set_shader_parameter("to_world", global_basis)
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
	for s: float in [-1.0, 1.0]:
		_bench_legs(s, 0.08)
	_arm_on_lip(-1.0)
	_hand_on_thigh(1.0)
	_look_around(delta)


## The front-most depth of the body (z) at height y, in a strip at the bust's |x|.
static func _front_at(pts: PackedVector3Array, paint: PackedByteArray, apex: Vector3, y: float) -> float:
	var front := INF
	for i in pts.size():
		var p := pts[i]
		if paint[i] == 1 and absf(p.y - y) < 0.004 and absf(absf(p.x) - apex.x) < 0.02:
			front = minf(front, p.z)
	return front
