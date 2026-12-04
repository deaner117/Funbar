extends Node3D
## A guest relaxing in the hot tub (proof of concept: one of them, on one bench seat).
##
## The model is models/hottub2: a plain standing base mesh of a woman (about 5k triangles)
## with no rig, no UVs and no materials, facing +z with her feet at y 0. Everything else is
## made here, so the whole guest is one skinned mesh and one draw call:
##  - Rig: a small skeleton (BONES, placed by measuring the mesh) and skin weights from where
##    each vertex is: its nearest bone (distance divided by that limb's thickness), blended
##    with the next bone across each joint.
##  - Look: one shader paints skin, swimsuit, face (eyes, lashes, brows, lips, blush) and hair
##    from each vertex's rest-pose position, which rides along in UV/UV2. The hair is a shell
##    copied from the scalp and pushed out along the normals, plus a bun.
##  - Pose: seated on a bench at HotTub.seat_transform(), leaning back with her hands on her
##    thighs; she breathes and looks around casually (gaze.gd).
## Purely local: nothing is networked. Set the colours before setup().

const Kit := preload("res://kit.gd")
const Gaze := preload("res://gaze.gd")
const MESH := "res://models/hottub2/person_2500_BaseMesh.glb"

const HIPS := 0
const SPINE := 1
const CHEST := 2
const NECK := 3
const HEAD := 4
const UPPER_ARM := 5   # then forearm, hand, thigh, shin, foot; the left side (+x) first, the right +6

var main: Node
## Other characters in the tub worth a glance (they have head_position()).
var buddies: Array = []
var skin := Color(0.93, 0.74, 0.62)
var suit := Color(0.9, 0.3, 0.38)
var trim := Color(0.98, 0.95, 0.9)
var hair := Color(0.28, 0.16, 0.09)
var iris := Color(0.32, 0.47, 0.34)
var lips := Color(0.76, 0.38, 0.42)

var _sk: Skeleton3D
var _bones: Array = []           # [name, parent, head, tail, radius] in the rest pose
var _rest_dir: Array[Vector3] = []
var _t := 0.0
var _yaw := 0.0                  # head turn, smoothed
var _pitch := 0.0
var _gaze := Gaze.new()


func _init() -> void:
	_bones = [
		["hips", -1, Vector3(0, 0.86, -0.01), Vector3(0, 1.02, -0.01), 0.15],
		["spine", HIPS, Vector3(0, 1.02, -0.01), Vector3(0, 1.20, -0.01), 0.13],
		["chest", SPINE, Vector3(0, 1.20, -0.01), Vector3(0, 1.40, -0.025), 0.14],
		["neck", CHEST, Vector3(0, 1.40, -0.025), Vector3(0, 1.47, -0.01), 0.06],
		["head", NECK, Vector3(0, 1.47, -0.01), Vector3(0, 1.66, 0.0), 0.09],
	]
	for s: float in [1.0, -1.0]:
		var b := _bones.size()
		var side := ".L" if s > 0.0 else ".R"
		_bones.append_array([
			["upper_arm" + side, CHEST, Vector3(s * 0.15, 1.33, -0.045), Vector3(s * 0.205, 1.10, -0.06), 0.045],
			["forearm" + side, b, Vector3(s * 0.205, 1.10, -0.06), Vector3(s * 0.262, 0.905, -0.015), 0.04],
			["hand" + side, b + 1, Vector3(s * 0.262, 0.905, -0.015), Vector3(s * 0.32, 0.77, 0.0), 0.04],
			["thigh" + side, HIPS, Vector3(s * 0.085, 0.85, -0.01), Vector3(s * 0.11, 0.47, -0.04), 0.085],
			["shin" + side, b + 3, Vector3(s * 0.11, 0.47, -0.04), Vector3(s * 0.117, 0.09, -0.05), 0.06],
			["foot" + side, b + 4, Vector3(s * 0.117, 0.09, -0.05), Vector3(s * 0.125, 0.02, 0.09), 0.05],
		])


## Seats her at seat (a HotTub.seat_transform: origin on the bench's front edge, -z facing the
## middle of the tub, the wall 0.28 m behind).
func setup(seat: Transform3D) -> void:
	global_transform = seat
	var src := _source_mesh()
	if src == null:
		push_warning("Hot tub guest model missing")
		return
	_sk = Skeleton3D.new()
	# The model faces +z; the seat's front is -z. Hip joint 9 cm above the seat, 13 cm in front
	# of the wall.
	_sk.rotation.y = PI
	_sk.position = Vector3(0, 0.09, 0.15) - Basis(Vector3.UP, PI) * (_bones[HIPS][2] as Vector3)
	add_child(_sk)
	for i in _bones.size():
		var b: Array = _bones[i]
		_sk.add_bone(b[0])
		var parent: int = b[1]
		_sk.set_bone_parent(i, parent)
		var origin: Vector3 = b[2] - (_bones[parent][2] if parent >= 0 else Vector3.ZERO)
		_sk.set_bone_rest(i, Transform3D(Basis.IDENTITY, origin))
		_rest_dir.append(((b[3] as Vector3) - (b[2] as Vector3)).normalized())
	_sk.reset_bone_poses()
	var mi := MeshInstance3D.new()
	mi.mesh = _build_mesh(src)
	mi.material_override = _material(src)
	mi.layers = Kit.VIS_OUTDOOR
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Skinning moves her far from the rest pose's bounds (her thighs stick out forward).
	mi.custom_aabb = AABB(Vector3(-1, -0.2, -1), Vector3(2, 2.2, 2))
	_sk.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.skin = _sk.create_skin_from_rest_transforms()
	_pose(0.0)


func _source_mesh() -> ArrayMesh:
	var ps := load(MESH) as PackedScene
	if ps == null:
		return null
	var root := ps.instantiate()
	var found := root.find_children("*", "MeshInstance3D", true, false)
	var m: ArrayMesh = (found[0] as MeshInstance3D).mesh if not found.is_empty() else null
	root.free()
	return m


# ---------------------------------------------------------------- rig

## Distance from p to bone i's segment, divided by the limb's radius (the torso is flatter
## front to back than side to side, so its depth counts more).
func _bone_dist(p: Vector3, i: int) -> float:
	var a: Vector3 = _bones[i][2]
	var ab: Vector3 = (_bones[i][3] as Vector3) - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	var d := p - (a + ab * t)
	if i <= CHEST:
		d.z *= 1.3
	return d.length() / float(_bones[i][4])


## Up to two [bone, weight] pairs for a rest-pose point.
func _skin_weights(p: Vector3) -> Array:
	# The head and neck take everything above the shoulders; nothing else reaches the head.
	var head_zone := p.y > 1.43 and absf(p.x) < 0.11
	var best := -1
	var bd := INF
	for i in _bones.size():
		if (head_zone and i != HEAD and i != NECK) or (not head_zone and i == HEAD):
			continue
		var d := _bone_dist(p, i)
		if d < bd:
			bd = d
			best = i
	const BZ := 0.05   # half the width of the blend across a joint
	var dir: Vector3 = _rest_dir[best]
	# Near the bone's own joint: blend with its parent.
	var parent: int = _bones[best][1]
	var u := (p - (_bones[best][2] as Vector3)).dot(dir)
	if parent >= 0 and u < BZ:
		var w := smoothstep(-BZ, BZ, u)
		return [[best, w], [parent, 1.0 - w]]
	# Near a child's joint: blend with that child.
	var child := -1
	var cd := INF
	for c in _bones.size():
		if _bones[c][1] == best:
			var d := p.distance_to(_bones[c][2])
			if d < cd:
				cd = d
				child = c
	if child >= 0 and _bone_dist(p, child) < 1.6:
		var uc := (p - (_bones[child][2] as Vector3)).dot(_rest_dir[child])
		if uc > -BZ:
			var w := smoothstep(-BZ, BZ, uc)
			return [[child, w], [best, 1.0 - w]]
	return [[best, 1.0]]


## Where the hair starts on the head (rest pose): above the forehead at the front, lower at
## the temples, down to the nape at the back.
static func hairline(p: Vector3) -> float:
	var front := 1.595 - 0.035 * smoothstep(0.03, 0.075, absf(p.x))
	return lerpf(front, 1.45, smoothstep(0.05, -0.03, p.z))


static func _on_scalp(p: Vector3) -> bool:
	return p.y > 1.40 and absf(p.x) < 0.12 and p.y > hairline(p)


func _build_mesh(src: ArrayMesh) -> ArrayMesh:
	var arr := src.surface_get_arrays(0)
	var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var si: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if si.is_empty():
		for i in sv.size():
			si.append(i)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var idx := PackedInt32Array()
	var add := func(p: Vector3, nrm: Vector3, rest: Vector3, region: float, bw: Array) -> void:
		v.append(p)
		n.append(nrm)
		uv.append(Vector2(rest.x, rest.y))
		uv2.append(Vector2(rest.z, region))
		for k in 4:
			bones.append(bw[k][0] if k < bw.size() else 0)
			weights.append(bw[k][1] if k < bw.size() else 0.0)
	# The body.
	var bw_of: Array = []
	for i in sv.size():
		var bw := _skin_weights(sv[i])
		bw_of.append(bw)
		# Region 2 marks the arms, so the swimsuit never paints onto them.
		var arm: int = bw[0][0]
		var on_arm := (arm >= UPPER_ARM and arm < UPPER_ARM + 3) or (arm >= UPPER_ARM + 6 and arm < UPPER_ARM + 9)
		add.call(sv[i], sn[i], sv[i], 2.0 if on_arm else 0.0, bw)
	idx.append_array(si)
	# The hair shell: the scalp's triangles again, pushed out along the normals, thin at the
	# hairline and fuller on top.
	var shell := {}
	for t in range(0, si.size(), 3):
		if not (_on_scalp(sv[si[t]]) and _on_scalp(sv[si[t + 1]]) and _on_scalp(sv[si[t + 2]])):
			continue
		for k in 3:
			var i := si[t + k]
			if not shell.has(i):
				shell[i] = v.size()
				var p := sv[i]
				var lift := 0.003 + 0.010 * smoothstep(hairline(p), hairline(p) + 0.05, p.y)
				add.call(p + sn[i] * lift, sn[i], p, 1.0, bw_of[i])
			idx.append(shell[i])
	# A bun at the back of the head.
	var sphere := SphereMesh.new()
	sphere.radius = 0.042
	sphere.height = 0.07
	sphere.radial_segments = 12
	sphere.rings = 6
	var sa := sphere.get_mesh_arrays()
	var centre := Vector3(0, 1.612, -0.098)
	var base := v.size()
	var sphv: PackedVector3Array = sa[Mesh.ARRAY_VERTEX]
	var sphn: PackedVector3Array = sa[Mesh.ARRAY_NORMAL]
	var tilt := Basis(Vector3.RIGHT, 0.5)
	for i in sphv.size():
		var p := centre + tilt * sphv[i]
		add.call(p, tilt * sphn[i], p, 1.0, [[HEAD, 1.0]])
	for i: int in sa[Mesh.ARRAY_INDEX]:
		idx.append(base + i)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = n
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_TEX_UV2] = uv2
	out[Mesh.ARRAY_BONES] = bones
	out[Mesh.ARRAY_WEIGHTS] = weights
	out[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return m


# ---------------------------------------------------------------- look

const SHADER := """
shader_type spatial;
render_mode cull_back;

uniform vec3 skin : source_color;
uniform vec3 suit : source_color;
uniform vec3 trim : source_color;
uniform vec3 hair : source_color;
uniform vec3 iris : source_color;
uniform vec3 lips : source_color;
uniform vec3 bust;   // the left breast's front-most point (rest pose)

varying vec3 rp;      // rest-pose position: every pattern is drawn in it
varying float shell;  // 1 on the hair shell and bun
varying float arms;   // 1 on the arms

void vertex() {
	rp = vec3(UV, UV2.x);
	shell = step(0.5, UV2.y) * step(UV2.y, 1.5);
	arms = step(1.5, UV2.y);
}

// 1 where v < e, with a soft edge f wide.
float lt(float v, float e, float f) { return 1.0 - smoothstep(e - f, e + f, v); }
float gt(float v, float e, float f) { return smoothstep(e - f, e + f, v); }

float hairline(vec3 p) {
	float front = 1.595 - 0.035 * smoothstep(0.03, 0.075, abs(p.x));
	return mix(front, 1.45, smoothstep(0.05, -0.03, p.z));
}

void fragment() {
	vec3 p = rp;
	float ax = abs(p.x);
	float f = max(length(fwidth(p)) * 0.7, 0.0003);   // edge softness: about a pixel
	vec3 col = skin;
	float rough = 0.42;

	// ---- swimsuit: a halter top (band, triangle cups, straps round the neck) and bottoms.
	float torso = lt(ax, 0.163, f);
	float band = torso * gt(p.y, 1.19, f) * lt(p.y, 1.214, f);
	vec2 c = vec2(ax - bust.x, p.y - bust.y);
	float cup = c.y < 0.0 ? lt(length(c / vec2(0.062, 0.06)), 1.0, f * 20.0)
			: lt(c.y / 0.058 + abs(c.x + 0.006) / 0.056, 1.0, f * 20.0);
	cup *= gt(p.z, 0.01, 0.01);
	vec2 s0 = vec2(bust.x - 0.006, bust.y + 0.056);
	vec2 s1 = vec2(0.045, 1.418);
	vec2 sd = vec2(ax, p.y) - s0;
	vec2 sv = s1 - s0;
	float strap = lt(length(sd - sv * clamp(dot(sd, sv) / dot(sv, sv), 0.0, 1.0)), 0.006, f) * gt(p.z, -0.005, 0.005);
	strap = max(strap, gt(p.y, 1.405, f) * lt(p.y, 1.419, f) * max(lt(p.z, -0.035, 0.005), gt(ax, 0.035, f)) * lt(ax, 0.07, f));
	float zf = smoothstep(-0.04, 0.04, p.z);
	float leg = mix(0.775 + 0.45 * max(ax - 0.02, 0.0), 0.778 + 0.75 * max(ax - 0.02, 0.0), zf);
	float waist = mix(0.972, 0.985, zf);
	float bottoms = lt(ax, 0.185, f) * gt(p.y, leg, f) * lt(p.y, waist, f);
	float trims = band * lt(p.y, 1.197, f) + bottoms * gt(p.y, waist - 0.007, f);
	float worn = max(max(band, cup), max(strap, bottoms)) * (1.0 - arms);
	trims *= 1.0 - arms;
	col = mix(col, suit, worn);
	col = mix(col, trim, min(trims, 1.0));
	rough = mix(rough, 0.6, worn);

	// ---- face (front of the head)
	float face = gt(p.y, 1.445, 0.005) * gt(p.z, 0.04, 0.01);
	// Eyes: an almond opening, white, a coloured iris with a dark rim, pupil, catchlight.
	vec2 e = vec2(ax - 0.033, p.y - 1.523);
	e.y -= 0.12 * e.x;   // outer corners up a touch
	float open = 0.0068 * max(1.0 - pow(e.x / 0.0145, 2.0), 0.0);
	float eye = lt(abs(e.y), open, f) * face;
	float r = length(e - vec2(-0.0008, 0.0006));
	vec3 ec = vec3(0.92, 0.91, 0.89);
	ec = mix(ec, iris * (0.55 + 0.7 * smoothstep(0.0062, 0.002, r)), lt(r, 0.006, f));
	ec = mix(ec, vec3(0.02), lt(r, 0.0024, f));
	float glint = lt(length(e - vec2(-0.0025, 0.0028)), 0.0011, f);
	ec = mix(ec, vec3(1.0), glint);
	col = mix(col, ec, eye);
	// Upper lash line with a little flick at the outer corner, a softer lower one, lid shadow.
	float span = lt(abs(e.x), 0.0152, f);
	float lash = lt(abs(e.y - open - 0.0005), 0.0009, f) * span * step(0.0, e.y + 0.001);
	lash = max(lash, lt(length(vec2(e.x - 0.0158, e.y - 0.0018)), 0.0013, f));
	float lower = lt(abs(-e.y - open), 0.0004, f) * span * step(e.y, 0.0) * 0.5;
	float lid = smoothstep(0.016, 0.004, length(vec2(e.x * 0.8, e.y - 0.0085))) * (1.0 - eye);
	col *= 1.0 - 0.12 * lid * face;
	col = mix(col, vec3(0.07, 0.04, 0.03), max(lash, lower) * face);
	// Brows: thick at the inside, arched, thin at the tail.
	float bx = (ax - 0.016) / 0.04;
	float by = 1.5435 + 0.0055 * sin(clamp(bx, 0.0, 1.0) * 2.6) - 0.002 * bx;
	float bh = mix(0.0032, 0.0014, clamp(bx, 0.0, 1.0));
	float brow = lt(abs(p.y - by), bh, f) * gt(bx, 0.0, 0.05) * lt(bx, 1.0, 0.05) * face;
	col = mix(col, hair * 0.6, brow);
	// Lips: upper with a cupid's bow, fuller lower, a darker line between.
	float my = p.y - 1.461;
	float up = 0.0058 * max(1.0 - pow(ax / 0.021, 2.0), 0.0) - 0.0012 * exp(-pow(ax / 0.004, 2.0)) + 0.0006;
	float lo = 0.0075 * max(1.0 - pow(ax / 0.019, 2.0), 0.0);
	float lip = (my > 0.0 ? lt(my, up, f) : lt(-my, lo, f)) * lt(ax, 0.022, f) * gt(p.z, 0.065, 0.005);
	col = mix(col, lips * (1.0 - 0.15 * step(0.0, my)), lip * 0.9);
	col = mix(col, lips * 0.35, lt(abs(my), 0.0006, f) * lt(ax, 0.019, f) * face);
	// Cheeks.
	col = mix(col, vec3(0.88, 0.47, 0.47), 0.13 * smoothstep(0.022, 0.006, length(vec2(ax - 0.047, p.y - 1.497))) * face);

	// ---- hair: the shell and bun, and the scalp under them.
	float scalp = gt(p.y, hairline(p), 0.003) * gt(p.y, 1.41, 0.005) * lt(ax, 0.12, 0.005);
	float h = max(shell, scalp);
	float strand = 0.8 + 0.2 * sin(atan(p.x, p.z) * 150.0 + sin(p.y * 80.0) * 3.0);
	col = mix(col, hair * strand, h);
	rough = mix(rough, 0.5, h);

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.45;
	EMISSION = vec3(0.25) * glint * eye;
	// A little light through the skin's edges, so it doesn't look like plastic.
	RIM = 0.25 * (1.0 - max(worn, h));
	RIM_TINT = 0.6;
}
"""


func _material(src: ArrayMesh) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	for k: String in ["skin", "suit", "trim", "hair", "iris", "lips"]:
		m.set_shader_parameter(k, get(k))
	# The front-most point of her left breast places the cups.
	var bust := Vector3(0.07, 1.26, 0.1)
	for p: Vector3 in src.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if p.x > 0.02 and p.y > 1.2 and p.y < 1.33 and p.z > bust.z:
			bust = p
	m.set_shader_parameter("bust", bust)
	return m


# ---------------------------------------------------------------- pose

## Bone i aimed along target (skeleton space), turning as little as it can from where its
## parent (global basis pg) carries it.
func _aim(i: int, pg: Basis, target: Vector3) -> Basis:
	var cur := (pg * _rest_dir[i]).normalized()
	return Basis(Quaternion(cur, target.normalized())) * pg


func _pose(delta: float) -> void:
	var g: Array[Basis] = []
	g.resize(_bones.size())
	var breathe := 0.012 * sin(_t * 1.5)
	g[HIPS] = Basis(Vector3.RIGHT, -0.12)
	g[SPINE] = Basis(Vector3.RIGHT, -0.09)
	g[CHEST] = Basis(Vector3.RIGHT, -0.05 - breathe)
	# Head: looking around casually (gaze.gd).
	var d := _sk.global_transform.affine_inverse() * _gaze_target(delta) - (_bones[HEAD][2] as Vector3)
	var want := Vector2(atan2(d.x, d.z), -atan2(d.y, Vector2(d.x, d.z).length()))
	want.x = clampf(want.x, -1.1, 1.1)
	want.y = clampf(want.y, -0.5, 0.35)
	var k := 1.0 - exp(-2.5 * delta) if delta > 0.0 else 1.0
	_yaw = lerpf(_yaw, want.x, k)
	_pitch = lerpf(_pitch, want.y, k)
	g[HEAD] = Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.FORWARD, 0.05 * sin(_t * 0.37))
	g[NECK] = g[CHEST].slerp(g[HEAD], 0.45)
	for side in 2:
		var s := 1.0 if side == 0 else -1.0
		var b := UPPER_ARM + side * 6
		# Arms relaxed at her sides, forearms forward, hands resting on her thighs.
		g[b] = _aim(b, g[CHEST], Vector3(s * 0.38, -0.9, -0.12))
		g[b + 1] = _aim(b + 1, g[b], Vector3(s * 0.08, -0.6, 0.8))
		g[b + 2] = _aim(b + 2, g[b + 1], Vector3(-s * 0.05, -0.55, 0.85))
		# Thighs forward along the bench, shins down, feet flat.
		g[b + 3] = _aim(b + 3, g[HIPS], Vector3(s * 0.12, -0.1, 1.0))
		g[b + 4] = _aim(b + 4, g[b + 3], Vector3(s * 0.05, -1.0, 0.15))
		g[b + 5] = g[b + 4]
	for i in _bones.size():
		var parent: int = _bones[i][1]
		var local := g[i] if parent < 0 else g[parent].inverse() * g[i]
		_sk.set_bone_pose_rotation(i, local.get_rotation_quaternion())


## Her head (world), for other characters to glance at.
func head_position() -> Vector3:
	if _sk == null:
		return global_position + Vector3(0, 0.7, 0)
	return _sk.global_transform * _sk.get_bone_global_pose(HEAD).origin + global_basis.y * 0.08


## What she's looking at (world): whoever comes near first, then wherever her eyes wander.
func _gaze_target(delta: float) -> Vector3:
	var people := []
	var spots := []
	if main:
		if main.camera:
			people.append(["me", main.camera.global_position])
		for s: int in main.avatars:
			people.append([s, main.avatars[s].head_position()])
		if main.modules.has("bt2"):
			spots.append((main.modules["bt2"] as Node3D).global_position + Vector3(0, 1.55, 0))
	for b: Node3D in buddies:
		spots.append(b.head_position())
	return _gaze.update(delta, head_position(), -global_basis.z, people, spots)


func _process(delta: float) -> void:
	if _sk == null:
		return
	_t += delta
	# Only animate when someone could see the detail.
	if main and main.camera and main.camera.global_position.distance_to(global_position) > 15.0:
		return
	_pose(delta)
