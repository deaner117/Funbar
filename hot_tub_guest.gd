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
## Her face is alive: it plays the model's own clip, an 18 s Character Creator facial
## performance (brows, lids, cheeks and lips), with her own blinks and a soft smile for whoever
## she's looking at (_face_update). (The clip's own head moves are left out: they read as a wobble.)
##
## Posed in code like bartender.gd (the clip's body motion is a standing one): she sits on a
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
	for ap: AnimationPlayer in _model.find_children("*", "AnimationPlayer", true, false):
		# We pose her body ourselves; her face plays the clip's expressions (_face_setup).
		if _clip == null and not ap.get_animation_list().is_empty():
			_clip = ap.get_animation(ap.get_animation_list()[0])
			_clip_root = ap.get_node(ap.root_node)
		ap.free()
	for s: Skeleton3D in _model.find_children("*", "Skeleton3D", true, false):
		if _sk == null or s.get_bone_count() > _sk.get_bone_count():
			_sk = s
	for i in _sk.get_bone_count():
		var n := _sk.get_bone_name(i).trim_prefix("CC_Base_")
		_b[n.substr(0, n.rfind("_"))] = i
	_to_sk = _sk.global_basis.inverse() * global_basis
	_dress()
	_face_setup()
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


## Under the tube top the skin is painted the suit's colour too, so wherever skin pokes
## through the fabric as she moves it doesn't show.
const TOP_SHADER := """
shader_type spatial;
render_mode cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.0;
uniform float rough = 0.9;
uniform float spec = 0.5;
uniform vec3 suit : source_color;
uniform float lo;    // the tube top's hems (rest-pose heights, metres)
uniform float hi;

varying vec4 rp;     // rest-pose position (y up, her front -z); w 0 on her arms

void vertex() {
	rp = CUSTOM0;
}

void fragment() {
	float f = max(length(fwidth(rp.xyz)) * 0.7, 0.0008);
	float top = smoothstep(lo + 0.008 - f, lo + 0.008 + f, rp.y) * (1.0 - smoothstep(hi - 0.008 - f, hi - 0.008 + f, rp.y)) * rp.w;
	ALBEDO = mix(texture(albedo_tex, UV).rgb, suit * 0.8, top);
	NORMAL_MAP = mix(texture(normal_tex, UV).rgb, vec3(0.5, 0.5, 1.0), top);
	NORMAL_MAP_DEPTH = normal_scale;
	ROUGHNESS = mix(rough, 0.6, top);
	SPECULAR = mix(spec, 0.3, top);
}
"""

## The tube top's fabric: plain, a little darker at the hems.
const TUBE_SHADER := """
shader_type spatial;
render_mode cull_disabled;

uniform vec3 suit : source_color;

void fragment() {
	// COLOR.r: darker toward the hems.

	ALBEDO = suit * mix(0.82, 1.0, COLOR.r);
	ROUGHNESS = 0.58;
	SPECULAR = 0.35;
	if (!FRONT_FACING) {
		ALBEDO *= 0.6;   // the inside, seen over the top hem
	}
}
"""

const TUBE_GAP := 0.004      # fabric this far off the skin where it touches
const TUBE_RING := 0.008     # height between the tube's rings
const TUBE_HEM_UP := 0.05    # the bottom hem, this far above the crease under the bust
const TUBE_TOP_DOWN := 0.02  # the top hem, this far below where it first was (6.5 cm over the bust)
const TUBE_SIDES := 56


## The torso keeps its skin texture under a separate tube top (_tube_top). A copy of the mesh
## carries every vertex's rest position (in the model's frame, metres) in CUSTOM0, with w 0 on
## the arms. Its blend shapes (unused facial morphs) are dropped.
func _bikini_top(mi: MeshInstance3D, src: BaseMaterial3D) -> void:
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / v.size()
	var to_model := _model.global_transform.affine_inverse() * mi.global_transform
	# Which of the skin's binds belong to an arm (the upper arm and everything below it).
	var arm_bind: Array[bool] = []
	for i in mi.skin.get_bind_count():
		var b := mi.skin.get_bind_bone(i)
		if b < 0:
			b = _sk.find_bone(mi.skin.get_bind_name(i))
		var arm := false
		while b >= 0 and not arm:
			arm = b == _b["L_Upperarm"] or b == _b["R_Upperarm"]
			b = _sk.get_bone_parent(b)
		arm_bind.append(arm)
	var rest := PackedFloat32Array()
	rest.resize(v.size() * 4)
	var pts := PackedVector3Array()
	pts.resize(v.size())
	var torso := PackedByteArray()
	torso.resize(v.size())
	var apex := Vector3(0.07, 1.3, -0.11)
	var front := INF
	var armpit := INF
	for i in v.size():
		var r := to_model * v[i]
		var best := 0
		for k in per:
			if weights[i * per + k] > weights[i * per + best]:
				best = k
		var on_arm := arm_bind[bones[i * per + best]]
		pts[i] = r
		torso[i] = 0 if on_arm else 1
		rest[i * 4] = r.x
		rest[i * 4 + 1] = r.y
		rest[i * 4 + 2] = r.z
		rest[i * 4 + 3] = 0.0 if on_arm else 1.0
		if on_arm:
			if absf(r.x) < 0.24 and r.y > 1.1:
				armpit = minf(armpit, r.y)
		elif r.x < -0.02 and r.y > 1.2 and r.y < 1.4 and r.z < front:
			front = r.z
			apex = Vector3(-r.x, r.y, r.z)
	# The tube top runs from the crease under the bust (where the front is back to the
	# ribcage's depth) to a little above the bust, and stays clear of the armpits.
	var rib := _torso_front(pts, torso, apex, apex.y - 0.16)
	var lo := apex.y - 0.08
	var y := apex.y - 0.02
	while y > apex.y - 0.16:
		if _torso_front(pts, torso, apex, y) > rib - 0.012:
			lo = y
			break
		y -= 0.004
	lo = maxf(lo - 0.004, apex.y - 0.1)   # snug under the bust
	var hi := minf(apex.y + 0.065, armpit - 0.03)
	# A narrower band (the owner's request): the bottom hem up, the top down.
	lo += TUBE_HEM_UP
	hi -= TUBE_TOP_DOWN
	arr[Mesh.ARRAY_CUSTOM0] = rest
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if per == 8:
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
	mat.set_shader_parameter("lo", lo)
	mat.set_shader_parameter("hi", hi)
	mi.set_surface_override_material(0, mat)
	_tube_top(mi, pts, torso, bones, weights, per, lo, hi, to_model)
	if OS.is_debug_build():
		print("guest tube top: apex %s, %.3f to %.3f (armpit %.3f)" % [apex, lo, hi, armpit])


## The tube top: its own skinned mesh round her torso from lo to hi (rest-pose heights). At
## each height it follows the torso's convex outline, so it bridges the cleavage instead of
## dipping into it; up and down it runs straight from the bust's fullest point to each hem, as
## stretched fabric does. Each of its vertices is skinned like the nearest torso vertex, so it
## moves with her. pts: every body vertex's rest position (model frame); torso: 1 where it
## isn't on an arm.
func _tube_top(body: MeshInstance3D, pts: PackedVector3Array, torso: PackedByteArray, bones: PackedInt32Array,
		weights: PackedFloat32Array, per: int, lo: float, hi: float, to_model: Transform3D) -> void:
	var near := PackedInt32Array()   # torso vertices near the tube's height range
	var cz := 0.0
	for i in pts.size():
		if torso[i] == 1 and pts[i].y > lo - 0.02 and pts[i].y < hi + 0.02 and absf(pts[i].x) < 0.3:
			near.append(i)
			cz += pts[i].z
	if near.size() < 100:
		push_warning("Hot tub guest: no torso found for the tube top")
		return
	var centre := Vector2(0.0, cz / near.size())
	var rings := maxi(3, ceili((hi - lo) / TUBE_RING) + 1)
	var ys: Array[float] = []
	var radius: Array[PackedFloat32Array] = []    # [ring][side]
	for j in rings:
		var ry := lerpf(lo, hi, float(j) / (rings - 1))
		ys.append(ry)
		var slab := PackedVector2Array()
		for i in near:
			if absf(pts[i].y - ry) < 0.005:
				slab.append(Vector2(pts[i].x, pts[i].z))
		radius.append(_hull_radii(Geometry2D.convex_hull(slab), centre))
	# Up and down each side: the outermost straight-line envelope of the outline.
	var outline := radius.duplicate(true)
	radius.clear()
	for j in rings:
		var row := PackedFloat32Array()
		row.resize(TUBE_SIDES)
		radius.append(row)
	for k in TUBE_SIDES:
		var col := PackedVector2Array()
		for j in rings:
			col.append(Vector2(ys[j], (outline[j] as PackedFloat32Array)[k]))
		var env := _upper_envelope(col)
		for j in rings:
			var row: PackedFloat32Array = radius[j]
			row[k] = _envelope_at(env, ys[j]) + TUBE_GAP
			radius[j] = row
	# Rings (bottom to top), each hem rolled in a little: [height, radius change, shade].
	var rows: Array = [[lo + 0.002, -0.004, 0.0], [lo, -0.0015, 0.2]]
	for j in rings:
		var hem := 1.0 - (smoothstep(0.0, 0.012, ys[j] - lo) * smoothstep(0.0, 0.012, hi - ys[j]))
		rows.append([ys[j], 0.0, 1.0 - hem * 0.6, j])
	rows.append_array([[hi, -0.0015, 0.2], [hi - 0.002, -0.004, 0.0]])
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var vb := PackedInt32Array()
	var vw := PackedFloat32Array()
	var grid: Array[PackedVector3Array] = []
	for row: Array in rows:
		var j: int = row[3] if row.size() > 3 else (0 if float(row[0]) < (lo + hi) / 2.0 else rings - 1)
		var ring := PackedVector3Array()
		for k in TUBE_SIDES:
			var a := TAU * k / TUBE_SIDES
			var r: float = radius[j][k] + float(row[1])
			ring.append(Vector3(centre.x + sin(a) * r, float(row[0]), centre.y - cos(a) * r))
		grid.append(ring)
	# Skinned like the nearest torso vertex at about the same height.
	for ri in grid.size():
		var ring := grid[ri]
		var cand := PackedInt32Array()
		for i in near:
			if absf(pts[i].y - ring[0].y) < 0.008:
				cand.append(i)
		if cand.is_empty():
			cand = near
		var perim := 0.0
		for k in TUBE_SIDES:
			var p := ring[k]
			var best := cand[0]
			var bd := INF
			for i in cand:
				var d := pts[i].distance_squared_to(p)
				if d < bd:
					bd = d
					best = i
			for n in per:
				vb.append(bones[best * per + n])
				vw.append(weights[best * per + n])
			var up := grid[mini(ri + 1, grid.size() - 1)][k] - grid[maxi(ri - 1, 0)][k]
			var around := ring[(k + 1) % TUBE_SIDES] - ring[(k + TUBE_SIDES - 1) % TUBE_SIDES]
			var n3 := around.cross(up).normalized()
			if n3.dot(Vector3(p.x - centre.x, 0.0, p.z - centre.y)) < 0.0:
				n3 = -n3
			verts.append(to_model.affine_inverse() * p)
			norms.append((to_model.basis.inverse() * n3).normalized())
			uvs.append(Vector2(perim, p.y - lo))
			perim += p.distance_to(ring[(k + 1) % TUBE_SIDES])
			var shade: float = rows[ri][2]
			cols.append(Color(shade, shade, shade))
	var idx := PackedInt32Array()
	for ri in grid.size() - 1:
		for k in TUBE_SIDES:
			var a := ri * TUBE_SIDES + k
			var b := ri * TUBE_SIDES + (k + 1) % TUBE_SIDES
			idx.append_array([a, b, b + TUBE_SIDES, a, b + TUBE_SIDES, a + TUBE_SIDES])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_BONES] = vb
	arr[Mesh.ARRAY_WEIGHTS] = vw
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
	var sh := Shader.new()
	sh.code = TUBE_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("suit", SUIT)
	mesh.surface_set_material(0, mat)
	var tube := MeshInstance3D.new()
	tube.name = "TubeTop"
	tube.mesh = mesh
	tube.skin = body.skin
	tube.layers = Kit.VIS_OUTDOOR
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.get_parent().add_child(tube)
	tube.transform = body.transform
	tube.skeleton = body.skeleton


## How far the convex outline hull (closed, as Geometry2D.convex_hull gives it) reaches from
## centre at each of TUBE_SIDES angles (0 = her front, -z; then toward +x).
static func _hull_radii(hull: PackedVector2Array, centre: Vector2) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in TUBE_SIDES:
		var a := TAU * k / TUBE_SIDES
		var dir := Vector2(sin(a), -cos(a))
		var best := 0.0
		for e in hull.size() - 1:
			var p := hull[e] - centre
			var q := hull[e + 1] - centre
			var s := q - p
			var den := dir.x * s.y - dir.y * s.x
			if absf(den) < 1e-9:
				continue
			var t := (p.x * s.y - p.y * s.x) / den
			var u := (p.x * dir.y - p.y * dir.x) / den
			if t > 0.0 and u >= -1e-6 and u <= 1.0 + 1e-6:
				best = maxf(best, t)
		out.append(best)
	return out


## The upper convex envelope of points sorted by x (Andrew's monotone chain, the upper half).
static func _upper_envelope(pts: PackedVector2Array) -> PackedVector2Array:
	var h := PackedVector2Array()
	for p in pts:
		while h.size() >= 2 and (h[-1] - h[-2]).cross(p - h[-2]) >= 0.0:
			h.remove_at(h.size() - 1)
		h.append(p)
	return h


static func _envelope_at(env: PackedVector2Array, x: float) -> float:
	for i in env.size() - 1:
		if x <= env[i + 1].x:
			return lerpf(env[i].y, env[i + 1].y, clampf((x - env[i].x) / maxf(env[i + 1].x - env[i].x, 1e-6), 0.0, 1.0))
	return env[-1].y


## The front-most depth of the torso (z) at height y, in a strip at the bust's |x|.
static func _torso_front(pts: PackedVector3Array, torso: PackedByteArray, apex: Vector3, y: float) -> float:
	var front := INF
	for i in pts.size():
		var p := pts[i]
		if torso[i] == 1 and absf(p.y - y) < 0.004 and absf(absf(p.x) - apex.x) < 0.02:
			front = minf(front, p.z)
	return front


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
	# Then exactly, between the steps either side: snapping to a step (9 mm round the lip) made
	# the arm jump sideways now and then as her breathing moved her shoulder.
	if err < INF:
		var lo := float(best[1]) - 0.005
		var hi := float(best[1]) + 0.005
		for i in 24:
			var m1 := lo + (hi - lo) / 3.0
			var m2 := hi - (hi - lo) / 3.0
			if absf((_tub.lip_point(m1, r, y) as Vector3).distance_to(p) - reach) < absf((_tub.lip_point(m2, r, y) as Vector3).distance_to(p) - reach):
				hi = m2
			else:
				lo = m1
		var am := (lo + hi) / 2.0
		best = [_tub.lip_point(am, r, y), am]
	return best


func _pose(delta: float) -> void:
	_sk.reset_bone_poses()
	# Sitting back, breathing.
	_turn("Hip", Vector3.RIGHT, LEAN)
	_turn("Spine02", Vector3.RIGHT, -0.03 + 0.012 * sin(_t * 1.5))
	for s: float in [-1.0, 1.0]:   # her left is -x
		_bench_legs(s, 0.12)
		_arm_on_lip(s)
	_fidget(delta, [["lip", -1.0], ["lip", 1.0], ["kick", -1.0], ["kick", 1.0]])
	_look_around(delta)


# ---------------------------------------------------------------- face

## The meshes that move with her face (by material): the clip's shapes are played on these. The
## skin of her body, arms and legs has the same shapes but they don't move it.
const FACE_MESHES := ["Skin_Head", "Eyelash", "Brow", "Tearline", "Eye_Occlusion"]
const FACE_RANGE := 6.0          # beyond this (m) her face holds still
const BLINK := [16, 17]          # head shapes: eyes shut, left and right
const SMILE := [66, 67]          # head shapes: mouth corners up
const SMILE_W := 0.45            # past about 0.6 a dark patch shows on her cheeks
const BLINK_LEN := 0.22
const BLINK_GAP := Vector2(2.0, 6.0)

var _clip: Animation
var _clip_root: Node
var _face := []                  # [mesh, shape, track]: the shapes the clip moves
var _blinks := []                # [mesh, shape, track]: shut her eyes (head and lashes, lids, brows)
var _smiles := []                # [mesh, shape, track]: lift the corners of her mouth
var _face_t := 0.0
var _blink_t := -1.0             # time into a blink (< 0: none under way)
var _blink_wait := 2.0
var _smile_w := 0.0


## Finds the clip's moving face shapes on the meshes she still has, and the twins of the blink
## and smile shapes on each face mesh: the meshes number their shapes differently, but the clip
## moves a shape and its twins with the same keys.
func _face_setup() -> void:
	if _clip == null or FileAccess.file_exists("user://noface"):
		return   # (noface: a still face, to measure what the face costs on the headset)
	var by_keys := {}            # a track's keys -> [[mesh, shape, track], ...]
	var head_keys := {}          # head shape -> its track's keys
	for t in _clip.get_track_count():
		var n := _clip.track_get_key_count(t)
		if n < 2 or _clip.track_get_type(t) != Animation.TYPE_BLEND_SHAPE:
			continue   # held still all through, or a bone's (her body is posed in code)
		var path := _clip.track_get_path(t)
		var mi := _clip_root.get_node_or_null(NodePath(str(path.get_concatenated_names()))) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue   # left off (_dress)
		var mat := mi.mesh.surface_get_material(0)
		if mat == null or not _matches(mat.resource_name, FACE_MESHES):
			continue
		var shape := mi.find_blend_shape_by_name(StringName(str(path.get_concatenated_subnames())))
		if shape < 0:
			continue
		var e := [mi, shape, t]
		_face.append(e)
		var keys := str(n)
		for i in 24:
			keys += ",%.4f" % float(_clip.track_get_key_value(t, i * (n - 1) / 23))
		if not by_keys.has(keys):
			by_keys[keys] = []
		by_keys[keys].append(e)
		if mat.resource_name.contains("Skin_Head"):
			head_keys[shape] = keys
	for s: int in BLINK:
		_blinks.append_array(by_keys.get(head_keys.get(s, ""), []))
	for s: int in SMILE:
		_smiles.append_array(by_keys.get(head_keys.get(s, ""), []))


## Her face at this moment: the clip's shapes, then a blink and her smile added on top.
func _face_update(delta: float) -> void:
	if _face.is_empty():
		return
	_face_t = fmod(_face_t + delta, _clip.length)
	# A blink every few seconds, quick, shut in the middle.
	var blink := 0.0
	if _blink_t >= 0.0:
		_blink_t += delta
		blink = sin(PI * minf(_blink_t / BLINK_LEN, 1.0))
		if _blink_t >= BLINK_LEN:
			_blink_t = -1.0
			_blink_wait = randf_range(BLINK_GAP.x, BLINK_GAP.y)
	else:
		_blink_wait -= delta
		if _blink_wait <= 0.0:
			_blink_t = 0.0
	# A soft smile for whoever she's looking at.
	_smile_w = move_toward(_smile_w, SMILE_W if _gaze._person != null else 0.0, delta * 0.5)
	if main and main.camera and main.camera.global_position.distance_to(global_position) > FACE_RANGE:
		return
	for e: Array in _face:
		(e[0] as MeshInstance3D).set_blend_shape_value(e[1], _clip.blend_shape_track_interpolate(e[2], _face_t))
	for pair: Array in [[_blinks, blink], [_smiles, _smile_w]]:
		if float(pair[1]) <= 0.0:
			continue
		for e: Array in pair[0]:
			(e[0] as MeshInstance3D).set_blend_shape_value(e[1],
				minf(1.0, _clip.blend_shape_track_interpolate(e[2], _face_t) + float(pair[1])))


# ---------------------------------------------------------------- fidgets

## Now and then (every FIDGET_GAP seconds or so) she moves for a moment, as if playing in the
## water: lifts a forearm off the lip, swishes a hand, or kicks a foot out, then settles back.
## Off for tests that check her resting pose.
var fidgets := true
var _fid_kind := ""
var _fid_s := 0.0
var _fid_t := 0.0
var _fid_len := 0.0
var _fid_wait := randf_range(3.0, 8.0)
const FIDGET_GAP := Vector2(4.0, 11.0)


## Starts a fidget now: kind ("lip", "thigh" or "kick" here; hot_tub_sitter.gd has its own) on
## side s.
func start_fidget(kind: String, s: float) -> void:
	_fid_kind = kind
	_fid_s = s
	_fid_t = 0.0
	_fid_len = randf_range(3.0, 3.8) if kind == "stretch" else randf_range(1.6, 2.6)


## How far into the fidget under way she is: 0 at rest, 1 all the way into it.
func _fid_w() -> float:
	if _fid_kind == "":
		return 0.0
	var u := _fid_t / _fid_len
	return smoothstep(0.0, 0.3, u) * (1.0 - smoothstep(0.65, 1.0, u))


## Called from _pose after the resting pose: picks one of kinds ([kind, side]) when it's time,
## and adds the one under way on top of the pose.
func _fidget(delta: float, kinds: Array) -> void:
	if _fid_kind == "":
		if not fidgets or delta == 0.0:
			return
		_fid_wait -= delta
		if _fid_wait <= 0.0:
			var k: Array = kinds.pick_random()
			start_fidget(k[0], k[1])
		return
	_fid_t += delta
	if _fid_t >= _fid_len:
		_fid_kind = ""
		_fid_wait = randf_range(FIDGET_GAP.x, FIDGET_GAP.y)
		return
	var w := _fid_w()
	var side := "L_" if _fid_s < 0.0 else "R_"
	match _fid_kind:
		"kick":
			# The knee straightens a little, swinging the foot forward, toes pointed.
			var knee := _wpos(side + "Calf")
			var shin := _wpos(side + "Foot") - knee
			_swing(side + "Calf", shin, shin.rotated(global_basis.x, (0.55 + 0.1 * sin(_t * 7.0)) * w))
			_turn(side + "Foot", Vector3.RIGHT, -0.35 * w)
		"lip":
			# The forearm comes up off the lip and in over the water, the hand waving a little.
			var el := _wpos(side + "Forearm")
			var fore := _wpos(side + "Hand") - el
			var inward: Vector3 = _tub.global_transform * Vector3(0, 0, _tub.ZC) - el
			inward.y = 0.0
			var lift := (fore.normalized() + inward.normalized() * 0.9 + Vector3.UP * 0.9).normalized() * fore.length()
			lift = lift.rotated(Vector3.UP, 0.18 * sin(_t * 4.5) * w)
			_swing(side + "Forearm", fore, fore.slerp(lift, w))
		"thigh":
			# The hand comes up off her thigh and swishes out to the side through the water.
			var el := _wpos(side + "Forearm")
			var fore := _wpos(side + "Hand") - el
			var out := (fore.normalized() + global_basis.x * _fid_s * 0.8 + Vector3.UP * 0.3).normalized() * fore.length()
			out = out.rotated(Vector3.UP, 0.3 * sin(_t * 3.5) * w)
			_swing(side + "Forearm", fore, fore.slerp(out, w))


## Turns bone (about itself) so that its from direction (world) points along to.
func _swing(bone: String, from: Vector3, to: Vector3) -> void:
	var inv := _sk.global_basis.inverse()
	var a := (inv * from).normalized()
	var b := (inv * to).normalized()
	if a.dot(b) < 0.99999:
		_rotate(_b[bone], Quaternion(a, b))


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
## edge. elbow_in is how far onto the lip the elbow rests (from its inner edge) and clav_back how
## far back the collarbone swings: less of each brings the elbow round to her side, so the upper
## arm isn't pulled back behind her. wrist_in is where the wrist goes, measured from the tub wall's
## inside face (R; the lip overhangs it by 4 cm): by default 3 cm out past the lip's edge, so the
## hand hangs off it (_drape_hand); further out, the elbow bends more.
func _arm_on_lip(s: float, elbow_in := 0.12, clav_back := 0.22, wrist_in := -0.07) -> void:
	var side := "L_" if s < 0.0 else "R_"
	_aim(side + "Clavicle", side + "Upperarm", Vector3(s * 0.95, 0.1, clav_back))
	var sh := _wpos(side + "Upperarm")
	var a0: float = _tub.lip_angle(sh)
	var r: float = _tub.R   # the lip's inner edge is just inside this
	var elbow: Array = _on_lip(sh, _len(side + "Upperarm", side + "Forearm"), s, a0, r + elbow_in, 0.035)
	_aim_world(side + "Upperarm", side + "Forearm", (elbow[0] as Vector3) - sh)
	var el := _wpos(side + "Forearm")
	var wrist: Array = _on_lip(el, _len(side + "Forearm", side + "Hand"), s, elbow[1], r + wrist_in, 0.03)
	_aim_world(side + "Forearm", side + "Hand", (wrist[0] as Vector3) - el)
	_drape_hand(side, s, el, _fid_w() if _fid_kind == "lip" and _fid_s == s else 0.0)


## Fingers' relaxed curl, per joint from the knuckle out (radians toward the palm): a little
## more toward the little finger, the thumb only a touch.
const DRAPE_CURL := {"Index": [0.25, 0.35, 0.2], "Mid": [0.3, 0.4, 0.25], "Ring": [0.35, 0.45, 0.3],
	"Pinky": [0.4, 0.5, 0.3], "Thumb": [0.05, 0.15, 0.15]}
## How far her relaxed hand bends down at the wrist (radians), and (negative: back up) where it
## goes as she lifts her forearm off the lip, as if starting to wave.
const DROOP := 1.0
const WAVE_FLEX := -0.5
## This guest's droop (DROOP unless her setup softens it).
var droop := DROOP
## How far her draped hand's thumb turns in toward the rest of the hand (radians, about 4 degrees).
const THUMB_IN := 0.07


## Her hand on side s hanging loosely from the wrist over the lip's inner edge (el: her elbow,
## world), the way a relaxed hand does: palm down in line with the forearm, so the thumb comes
## to her body's side when the forearm points forward and to the middle of the tub when it lies
## out along the lip (the forearm's twist bones share that turn, as a real forearm does), then
## bent down at the wrist (DROOP), the fingers curled loosely toward the palm. wave (0 to 1)
## brings the hand back up as she lifts her forearm off the lip (the "lip" fidget), the fingers
## straightening a little, then lets it droop again as she sets it down.
func _drape_hand(side: String, s: float, el: Vector3, wave := 0.0) -> void:
	var wr := _wpos(side + "Hand")
	var inv := _sk.global_basis.inverse()
	var axis := (wr - el).normalized()
	var cur := _palm_normal(side, s)
	var want := Vector3.DOWN
	cur = (cur - axis * cur.dot(axis)).normalized()
	want = (want - axis * want.dot(axis)).normalized()
	var ang := cur.signed_angle_to(want, axis)
	var sk_axis := (inv * axis).normalized()
	_rotate(_b[side + "Hand"], Quaternion(sk_axis, ang))
	if _b.has(side + "ForearmTwist01"):
		_rotate(_b[side + "ForearmTwist01"], Quaternion(sk_axis, ang / 3.0))
		_rotate(_b[side + "ForearmTwist02"], Quaternion(sk_axis, ang * 2.0 / 3.0))
	var fingers := (_wpos(side + "Mid1") - wr).normalized()
	var bend := fingers.cross(_palm_normal(side, s))   # turning about this tips the fingers toward the palm
	if bend.length() > 0.0001:
		_rotate(_b[side + "Hand"], Quaternion((inv * bend).normalized(), lerpf(droop, WAVE_FLEX, wave)))
	_relax_fingers(side, _palm_normal(side, s), 1.0 - 0.6 * wave)


## Out of the palm of her hand on side s, as it is now (world): Index1 to Pinky1 crossed with the
## hand's length, turned by side (checked against her fingernails, on the back of the hand).
func _palm_normal(side: String, s: float) -> Vector3:
	var across := _wpos(side + "Index1") - _wpos(side + "Pinky1")
	return (across.cross(_wpos(side + "Mid1") - _wpos(side + "Hand")) * s).normalized()


## Curls the fingers of the hand on side loosely toward palm (world), by DRAPE_CURL times amount.
func _relax_fingers(side: String, palm: Vector3, amount := 1.0) -> void:
	var inv := _sk.global_basis.inverse()
	for finger: String in DRAPE_CURL:
		var curl: Array = DRAPE_CURL[finger]
		for i in 3:
			var bone := "%s%s%d" % [side, finger, i + 1]
			if not _b.has(bone):
				break
			var b: int = _b[bone]
			var next := "%s%s%d" % [side, finger, i + 2]
			if not _b.has(next) and i == 0:
				break
			var d := (_wpos(next) - _wpos(bone)) if _b.has(next) else (_wpos(bone) - _wpos("%s%s%d" % [side, finger, i]))
			var a := d.cross(palm)
			if a.length() < 0.0001:
				continue
			_rotate(b, Quaternion((inv * a).normalized(), float(curl[i]) * amount))
	# The thumb angled in a touch toward the rest of the hand (THUMB_IN).
	if _b.has(side + "Thumb2") and _b.has(side + "Index1"):
		var t1 := _wpos(side + "Thumb1")
		var a := (_wpos(side + "Thumb2") - t1).cross(_wpos(side + "Index1") - t1)
		if a.length() > 0.0001:
			_rotate(_b[side + "Thumb1"], Quaternion((inv * a).normalized(), THUMB_IN))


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
	_face_update(delta)
