extends Node3D
## A realistic guest in the hot tub: "Realistic Female" by Biviyt (Sketchfab, CC-BY-SA 4.0,
## see CREDITS.md), a Character Creator model with a full rig (102 bones), textured skin, eyes,
## lashes, brows, teeth and four layers of hair cards.
##
## Dressed for the tub here: the crop tee, denim shorts and heels are left off. The underwear
## becomes bikini bottoms (one plain colour, SUIT), and a matching bikini top is painted onto
## the torso's skin by TOP_SHADER, from each vertex's rest position (copied into CUSTOM0).
## Her see-through parts (hair, brows, lashes) are switched from blended to alpha-tested with
## alpha-to-coverage, which is far cheaper on the Quest and still soft-edged with MSAA.
##
## Posed in code like bartender.gd (the model's only animation is its rest pose): she sits on a
## bench at HotTub.seat_transform() leaning back with her elbows up on the lip and her forearms
## along it (placed on the lip itself, so they rest on it rather than in it), knees bent, feet
## kept off the tub floor. She breathes and looks around casually (gaze.gd): at whoever comes
## near, then round the tub, at the other guest and the bartender, and back now and then. Her
## neck, head and eyes share each turn. Local only: nothing is networked.

const Kit := preload("res://kit.gd")
const Gaze := preload("res://gaze.gd")
const SCENE := "res://models/hottub1/realistic_female.glb"
const SUIT := Color(0.1, 0.5, 0.58)
const LEAN := 0.05
## Materials of parts she doesn't wear in the tub, or that never show (the tongue).
const LEAVE_OFF := ["Female_T_Shirt", "Denim_shorts", "High_Heels", "Std_Tongue"]
## Hair cards and the like: cut out instead of blended.
const CUTOUT := ["Hair_Transparency", "Scalp_Transparency", "Brow", "Eyelash"]
## Thin blended overlays round the eyes (shadow and wetness).
const OVERLAY := ["Tearline", "Eye_Occlusion"]

var main: Node
## Other characters in the tub worth a glance (they have head_position()).
var buddies: Array = []

var _tub: Node3D                   # hot_tub.gd
var _model: Node3D
var _sk: Skeleton3D
var _b := {}                       # bone name without "CC_Base_" and the number -> index
var _to_sk := Basis.IDENTITY       # directions in this node's frame -> skeleton space
var _t := 0.0
var _gaze := Gaze.new()
var _look := Vector3.ZERO          # smoothed look target (world)


## Seats her at seat (a HotTub.seat_transform: origin on the bench's front edge, -z facing the
## middle of the tub, the wall 0.28 m behind) in tub.
func setup(seat: Transform3D, tub: Node3D) -> void:
	global_transform = seat
	_tub = tub
	var ps := load(SCENE) as PackedScene
	if ps == null:
		push_warning("Hot tub guest model missing")
		return
	_model = ps.instantiate() as Node3D
	add_child(_model)
	for ap in _model.find_children("*", "AnimationPlayer", true, false):
		ap.free()   # its one clip is the rest pose; we pose her ourselves
	for s: Skeleton3D in _model.find_children("*", "Skeleton3D", true, false):
		if _sk == null or s.get_bone_count() > _sk.get_bone_count():
			_sk = s
	for i in _sk.get_bone_count():
		var n := _sk.get_bone_name(i).trim_prefix("CC_Base_")
		_b[n.substr(0, n.rfind("_"))] = i
	_to_sk = _sk.global_basis.inverse() * global_basis
	_dress()
	# She faces -z like the seat. Hip joint 10 cm above the seat and 8 cm in front of the
	# seat's origin, so her back and seat clear the wall and the lip's overhang.
	var hip := _model.global_transform.affine_inverse() * (_sk.global_transform * _sk.get_bone_global_rest(_b["Hip"]).origin)
	_model.position = Vector3(0, 0.10, 0.08) - hip
	_pose(0.0)


## Her head (world), for other characters to glance at.
func head_position() -> Vector3:
	return _wpos("Head") + global_basis.y * 0.08 if _sk else global_position + Vector3(0, 0.7, 0)


# ---------------------------------------------------------------- dressing

func _dress() -> void:
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		var mname := src.resource_name if src else ""
		if _matches(mname, LEAVE_OFF):
			mi.free()
			continue
		mi.layers = Kit.VIS_OUTDOOR
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if src == null:
			continue
		if mname == "Std_Skin_Body":
			_bikini_top(mi, src)
			continue
		var m := src.duplicate() as BaseMaterial3D
		if _matches(mname, CUTOUT):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.4
			m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			if mname.contains("Hair"):
				# The converted specular-glossiness made the strands shine white.
				m.metallic = 0.0
				m.metallic_specular = 0.25
				m.roughness = 0.75
		elif _matches(mname, OVERLAY):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		elif mname == "Underwear_Bottoms":
			# Bikini bottoms: the same cut, one plain colour (the fabric's normal map stays).
			m.albedo_texture = null
			m.albedo_color = SUIT
			m.roughness = 0.55
			m.metallic = 0.0
		mi.set_surface_override_material(0, m)


static func _matches(mname: String, keys: Array) -> bool:
	for k: String in keys:
		if mname.contains(k):
			return true
	return false


const TOP_SHADER := """
shader_type spatial;
render_mode cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.0;
uniform float rough = 0.9;
uniform float spec = 0.5;
uniform vec3 suit : source_color;
uniform vec3 apex;   // the bust's front-most point: |x|, height, depth (rest pose, metres)
uniform mat3 to_world;   // her frame (which the rest pose shares) to world

varying vec3 rp;     // rest-pose position: y up, her front -z

void vertex() {
	rp = CUSTOM0.xyz;
}

float lt(float v, float e, float f) { return 1.0 - smoothstep(e - f, e + f, v); }

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

void fragment() {
	vec3 p = rp;
	vec2 q = vec2(abs(p.x), p.y);
	float f = max(length(fwidth(p)) * 0.7, 0.0008);
	// A band right round under the bust, cups over it (round below, coming to a point above),
	// a centre panel between them, and straps over the shoulders down to the band at the back.
	float band = 1.0 - smoothstep(0.0, f, abs(p.y - 1.209) - 0.017);
	vec2 c = q - apex.xy;
	float lower = lt(length(c / vec2(0.074, apex.y - 1.212)), 1.0, f * 14.0);
	float upper = lt(c.y / 0.092 + abs(c.x + 0.008) / 0.072, 1.0, f * 14.0);
	float front = lt(p.z, 0.01, 0.01);
	float cup = (c.y < 0.0 ? lower : upper) * front;
	float centre = lt(q.x, 0.024, f) * lt(p.y, apex.y - 0.03, f) * step(1.2, p.y) * front;
	vec2 peak = vec2(apex.x - 0.008, apex.y + 0.09);
	vec2 shoulder = vec2(0.07, 1.452);
	float strap = lt(seg(q, peak, shoulder), 0.0085, f) * front;
	strap = max(strap, lt(seg(q, shoulder, vec2(0.075, 1.22)), 0.0085, f) * (1.0 - front));
	float top = max(max(band, cup), max(centre, strap));
	vec3 skin = texture(albedo_tex, UV).rgb;
	ALBEDO = mix(skin, suit, top);
	NORMAL_MAP = mix(texture(normal_tex, UV).rgb, vec3(0.5, 0.5, 1.0), top);
	// The cups shade as smooth moulded shells (an ellipsoid round each), not the skin under them.
	vec3 cc = vec3(sign(p.x) * apex.x, apex.y, apex.z + 0.065);
	vec3 n = (p - cc) / vec3(0.075 * 0.075, 0.08 * 0.08, 0.065 * 0.065);
	vec3 shell = normalize((VIEW_MATRIX * vec4(to_world * normalize(n), 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, shell, cup * 0.9));
	NORMAL_MAP_DEPTH = normal_scale;
	ROUGHNESS = mix(rough, 0.5, top);
	SPECULAR = mix(spec, 0.4, top);
}
"""


## The torso keeps its skin texture, with the top painted over it: a copy of the mesh with
## every vertex's rest position (in the model's frame, metres) in CUSTOM0. Its blend shapes
## (unused facial morphs) are dropped.
func _bikini_top(mi: MeshInstance3D, src: BaseMaterial3D) -> void:
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var to_model := _model.global_transform.affine_inverse() * mi.global_transform
	var rest := PackedFloat32Array()
	var apex := Vector3(0.07, 1.3, -0.11)
	var front := INF
	for p in v:
		var r := to_model * p
		rest.append_array([r.x, r.y, r.z])
		if r.x < -0.02 and r.y > 1.2 and r.y < 1.4 and r.z < front:
			front = r.z
			apex = Vector3(-r.x, r.y, r.z)
	arr[Mesh.ARRAY_CUSTOM0] = rest
	var flags := Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	if bones.size() == v.size() * 8:
		flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	mi.mesh = m
	var sh := Shader.new()
	sh.code = TOP_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_tex", src.albedo_texture)
	mat.set_shader_parameter("normal_tex", src.normal_texture)
	mat.set_shader_parameter("normal_scale", src.normal_scale)
	mat.set_shader_parameter("rough", src.roughness)
	mat.set_shader_parameter("spec", src.metallic_specular)
	mat.set_shader_parameter("suit", SUIT)
	mat.set_shader_parameter("apex", apex)
	mat.set_shader_parameter("to_world", global_basis)
	mi.set_surface_override_material(0, mat)


# ---------------------------------------------------------------- pose

## A bone's position now (world).
func _wpos(bone: String) -> Vector3:
	return _sk.global_transform * _sk.get_bone_global_pose(_b[bone]).origin


## The rest-pose distance between two bones (world, metres).
func _len(a: String, b: String) -> float:
	var d := _sk.get_bone_global_rest(_b[b]).origin - _sk.get_bone_global_rest(_b[a]).origin
	return (_sk.global_basis * d).length()


## Aims bone so the direction to its child points along dir (this node's frame: -z is her
## front, +x her right). Called parent before child, from the rest pose.
func _aim(bone: String, child: String, dir: Vector3) -> void:
	_aim_sk(bone, child, _to_sk * dir)


## The same with dir in world space.
func _aim_world(bone: String, child: String, dir: Vector3) -> void:
	_aim_sk(bone, child, _sk.global_basis.inverse() * dir)


func _aim_sk(bone: String, child: String, want: Vector3) -> void:
	var b: int = _b[bone]
	var cur := (_sk.get_bone_global_pose(_b[child]).origin - _sk.get_bone_global_pose(b).origin).normalized()
	want = want.normalized()
	if cur.dot(want) > 0.9999:
		return
	_rotate(b, Quaternion(cur, want))


## Turns bone by angle about axis (this node's frame), about its own position.
func _turn(bone: String, axis: Vector3, angle: float) -> void:
	_rotate(_b[bone], Quaternion((_to_sk * axis).normalized(), angle))


func _rotate(b: int, q: Quaternion) -> void:
	var g := _sk.get_bone_global_pose(b)
	var parent := _sk.get_bone_parent(b)
	var pg := _sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	_sk.set_bone_pose_rotation(b, (pg.inverse() * (Basis(q) * g.basis)).get_rotation_quaternion())


## A point on the lip (radius r, height y above its top) on her side s (-1 left, +1 right)
## that is reach from p, going on round the tub from angle a0. Returns [point, angle].
func _on_lip(p: Vector3, reach: float, s: float, a0: float, r: float, y: float) -> Array:
	var side := global_basis.x * s
	var best: Array = [_tub.lip_point(a0, r, y), a0]
	var err := INF
	var a := a0 - 1.2
	while a < a0 + 1.2:
		var q: Vector3 = _tub.lip_point(a, r, y)
		if (q - p).dot(side) > 0.02:
			var e := absf(q.distance_to(p) - reach)
			if e < err:
				err = e
				best = [q, a]
		a += 0.005
	return best


func _pose(delta: float) -> void:
	_sk.reset_bone_poses()
	# Sitting back, breathing.
	_turn("Hip", Vector3.RIGHT, LEAN)
	_turn("Spine02", Vector3.RIGHT, -0.03 + 0.012 * sin(_t * 1.5))
	for s: float in [-1.0, 1.0]:   # her left is -x
		_bench_legs(s, 0.12)
		_arm_on_lip(s)
	_look_around(delta)


## Her leg on side s on the bench: the thigh forward along it, sloping down a little, knee out
## by spread; the shin down to just above the floor (dangling if it can't reach), then the foot
## turned up until the toes clear the floor.
func _bench_legs(s: float, spread: float) -> void:
	var side := "L_" if s < 0.0 else "R_"
	var floor_y: float = _tub.floor_height()
	_aim(side + "Thigh", side + "Calf", Vector3(s * spread, -0.17, -1.0))
	var drop := _wpos(side + "Calf").y - (floor_y + 0.1)
	var shin := _len(side + "Calf", side + "Foot")
	var fwd := sqrt(maxf(shin * shin - drop * drop, 0.0)) / shin if drop < shin else 0.1
	_aim(side + "Calf", side + "Foot", Vector3(s * 0.03, -sqrt(1.0 - fwd * fwd), -fwd))
	for i in 12:
		if minf(_wpos(side + "BigToe1").y, _wpos(side + "ToeBase").y) > floor_y + 0.035:
			break
		_turn(side + "Foot", Vector3.RIGHT, 0.08)


## Her arm on side s (-1 left) up on the lip: shoulder up a touch, then the elbow back on the lip
## behind her, the forearm along it angling in to the inner edge, and the hand draped over that
## edge.
func _arm_on_lip(s: float) -> void:
	var side := "L_" if s < 0.0 else "R_"
	_aim(side + "Clavicle", side + "Upperarm", Vector3(s * 0.95, 0.1, 0.22))
	var sh := _wpos(side + "Upperarm")
	var a0: float = _tub.lip_angle(sh)
	var elbow: Array = _on_lip(sh, _len(side + "Upperarm", side + "Forearm"), s, a0, 1.47, 0.035)
	_aim_world(side + "Upperarm", side + "Forearm", (elbow[0] as Vector3) - sh)
	var el := _wpos(side + "Forearm")
	var wrist: Array = _on_lip(el, _len(side + "Forearm", side + "Hand"), s, elbow[1], 1.36, 0.03)
	_aim_world(side + "Forearm", side + "Hand", (wrist[0] as Vector3) - el)
	var wr := _wpos(side + "Hand")
	var tip: Vector3 = _tub.lip_point(float(wrist[1]) + (float(wrist[1]) - float(elbow[1])) * 0.4, 1.29, -0.03)
	_aim_world(side + "Hand", side + "Mid1", tip - wr)


## Neck, head and eyes toward what she's looking at (gaze.gd), within a comfortable range.
func _look_around(delta: float) -> void:
	var people := []
	if main:
		if main.camera:
			people.append(["me", main.camera.global_position])
		for s: int in main.avatars:
			people.append([s, main.avatars[s].head_position()])
	var spots := []
	for b: Node3D in buddies:
		spots.append(b.head_position())
	if main and main.modules.has("bt2"):
		spots.append((main.modules["bt2"] as Node3D).global_position + Vector3(0, 1.55, 0))
	var head := _wpos("Head")
	var target: Vector3 = _gaze.update(delta, head, -global_basis.z, people, spots)
	_look = target if _look == Vector3.ZERO or delta == 0.0 else _look.lerp(target, minf(1.0, delta * 2.5))
	var fwd := _to_sk * Vector3.FORWARD
	for part: Array in [["NeckTwist01", 0.35, 0.5], ["Head", 1.0, 0.8]]:
		var b: int = _b[part[0]]
		var g := _sk.get_bone_global_pose(b)
		var to := (_sk.global_transform.affine_inverse() * _look - g.origin).normalized()
		var cur := ((g.basis * _sk.get_bone_global_rest(b).basis.inverse()) * fwd).normalized()
		var ang := cur.angle_to(to)
		if ang > 0.001:
			_rotate(b, Quaternion(cur.cross(to).normalized(), minf(ang * float(part[1]), float(part[2]))))
	# The eyes take up what the head left.
	for eye: String in ["L_Eye", "R_Eye"]:
		if not _b.has(eye):
			continue   # a rig without eye bones (hot_tub_bather.gd)
		var b: int = _b[eye]
		var g := _sk.get_bone_global_pose(b)
		var to := (_sk.global_transform.affine_inverse() * _look - g.origin).normalized()
		var cur := ((g.basis * _sk.get_bone_global_rest(b).basis.inverse()) * fwd).normalized()
		var ang := cur.angle_to(to)
		if ang > 0.001:
			_rotate(b, Quaternion(cur.cross(to).normalized(), minf(ang, 0.3)))


func _process(delta: float) -> void:
	if _sk == null:
		return
	_t += delta
	# Only animate when someone could see the detail.
	if main and main.camera and main.camera.global_position.distance_to(global_position) > 15.0:
		return
	_pose(delta)
