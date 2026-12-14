extends Node3D
## A realistic guest in the hot tub: "Realistic Female" by Biviyt (Sketchfab, CC-BY-SA 4.0,
## see CREDITS.md), a Character Creator model with a full rig (102 bones), textured skin, eyes,
## lashes, brows, teeth and four layers of hair cards.
##
## Dressed for the tub here: the crop tee, denim shorts and heels are left off. The underwear
## becomes bikini bottoms (one plain colour, SUIT), with a matching tube top: its own skinned
## mesh fitted round her torso (_tube_top), over her own skin.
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

const Kit := preload("res://src/core/kit.gd")
const Gaze := preload("res://src/characters/gaze.gd")
const SCENE := "res://models/hottub1/realistic_female.glb"
const SUIT := Color(0.0975, 0.5506, 0.65)   # (hue 0.53, saturation 0.85, value 0.65: set on the headset)
## How she sits: leaning back (rad); her
## shoulders' lift and how far back they swing (the collarbones' aim, up and back); how far onto
## the lip her elbows rest (m, from its inner edge); and where her wrists go (m, from the tub
## wall's inside face: further out bends her elbows more). See _arm_on_lip.
const LEAN := 0.1
const ARM_SHRUG := 0.06
const ARM_BACK := 0.35
const ARM_ELBOW_IN := 0.1
const ARM_WRIST_IN := -0.055
## Legs, in degrees, for all three guests (on the menu's Tune page while they're being set;
## hot_tub_sitter.gd and hot_tub_bather.gd set their own): each thigh's slope below level; each
## knee's bend from straight (on a bench, below 0 at first: then the first pose bends it to take
## the feet near the floor and keeps that; hot_tub_sitter.gd: the shin's swing forward from
## hanging straight down); the knees' spread apart; how far the toes point (on a bench, past
## where the floor stops them); each hip's twist (the shin swings in toward the other leg, so
## one can cross over the other; below 0, out); and each foot's turn about the shin (toes out to
## her side; below 0, in).
var LEFT_HIP := 21.5
var RIGHT_HIP := 15.0
var LEFT_KNEE := 61.0
var RIGHT_KNEE := 74.5
var KNEES_APART := 1.5
var TOE_POINT := 0.0
var LEFT_HIP_TWIST := 0.0
var RIGHT_HIP_TWIST := 0.0
var LEFT_FOOT_OUT := 0.0
var RIGHT_FOOT_OUT := 0.0
## Materials of parts she doesn't wear in the tub, or that never show (the tongue).
const LEAVE_OFF := ["Female_T_Shirt", "Denim_shorts", "High_Heels", "Std_Tongue"]
## Hair cards and the like: cut out instead of blended.
const CUTOUT := ["Hair_Transparency", "Scalp_Transparency", "Brow", "Eyelash"]
## Thin blended overlays round the eyes (shadow and wetness).
const OVERLAY := ["Tearline", "Eye_Occlusion"]
## Her eyes and corneas (the corneas, opaque and a little larger, are what shows): drawn with
## IRIS_SHADER so their irises take TEAL_EYES.
const EYES := ["Std_Eye_L", "Std_Eye_R", "Std_Cornea_L", "Std_Cornea_R"]
## Her iris colour (set on the headset; a soft hazel): hue (0 to 1, round the colour wheel),
## saturation, and the iris's average brightness. The iris keeps its pattern's light and dark,
## darker toward its rim, and the pupil stays dark.
const TEAL_EYES := Vector3(0.18, 0.3, 0.25)

## Recolours the iris in a texture: a disc at iris_c (pixels) of radius iris_r, in an image
## tex_px in size, whose own average brightness (sRGB) is iris_mean. Used by IRIS_SHADER here and
## the bather's body shader.
const IRIS_GLSL := """
uniform vec2 tex_px;
uniform vec2 iris_c;
uniform float iris_r;
uniform float iris_mean;
uniform vec3 iris_hsv;   // hue, saturation, average brightness

vec3 iris_tint(vec3 col, vec2 uv) {
	float d = length(uv * tex_px - iris_c) / iris_r;
	float w = 1.0 - smoothstep(0.97, 1.04, d);   // (a soft edge into the white)
	if (w <= 0.0) {
		return col;
	}
	vec3 s = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
	float lum = dot(s, vec3(0.2126, 0.7152, 0.0722));
	float v = clamp(lum * iris_hsv.z / max(iris_mean, 0.01), 0.0, 1.0) * mix(1.0, 0.3, smoothstep(0.8, 1.0, d));
	vec4 k = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(vec3(iris_hsv.x) + k.xyz) * 6.0 - k.www);
	vec3 q = v * mix(k.xxx, clamp(p - k.xxx, 0.0, 1.0), iris_hsv.y);
	return mix(col, pow(q, vec3(2.2)), w);
}
"""
const IRIS_SHADER := """
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rough;
""" + IRIS_GLSL + """
void fragment() {
	ALBEDO = iris_tint(texture(albedo_tex, UV).rgb, UV);
	ROUGHNESS = rough;
}
"""
## The teal guest's eye images: 1024 px, the iris at the middle, 128 px across; their irises'
## own average brightness (the eyes' 0.177, the corneas' 0.160).
const IRIS_TEAL := {"px": Vector2(1024, 1024), "c": Vector2(512, 512), "r": 128.0}
static var _iris_shader: Shader


## Sets m's (a material with IRIS_GLSL's uniforms) iris: at iris ({px, c, r}), its own average
## brightness mean, to become hsv (hue, saturation, brightness).
static func _set_iris(m: ShaderMaterial, iris: Dictionary, mean: float, hsv: Vector3) -> void:
	m.set_shader_parameter("tex_px", iris.px)
	m.set_shader_parameter("iris_c", iris.c)
	m.set_shader_parameter("iris_r", iris.r)
	m.set_shader_parameter("iris_mean", mean)
	m.set_shader_parameter("iris_hsv", hsv)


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
			_fit_tube_top(mi)   # her skin keeps its own material
			continue
		if mname in EYES:
			if _iris_shader == null:
				_iris_shader = Shader.new()
				_iris_shader.code = IRIS_SHADER
			var em := ShaderMaterial.new()
			em.shader = _iris_shader
			em.set_shader_parameter("albedo_tex", src.albedo_texture)
			em.set_shader_parameter("rough", src.roughness)
			_set_iris(em, IRIS_TEAL, 0.160 if mname.begins_with("Std_Cornea") else 0.177, TEAL_EYES)
			mi.set_surface_override_material(0, em)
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

const TUBE_GAP := 0.006      # fabric this far off the skin where it touches
const TUBE_RING := 0.008     # height between the tube's rings
const TUBE_HEM_UP := 0.044   # the bottom hem, this far above the crease under the bust
const TUBE_TOP_DOWN := 0.03  # the top hem, this far below where it first was (6.5 cm over the bust)
const TUBE_SIDES := 66


## Fits a separate tube top (_tube_top) round the torso, which keeps its own skin (it used to be
## painted the suit's colour under the top, which showed as blue skin wherever you could see
## under the fabric). The body mesh is rebuilt without its blend shapes.
func _fit_tube_top(mi: MeshInstance3D) -> void:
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
	# The body's blend shapes (unused facial morphs) cost GPU time every frame: drop them.
	var mat := mi.mesh.surface_get_material(0)
	var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	m.surface_set_material(0, mat)
	mi.mesh = m
	# A narrower band (set on the headset): the bottom hem up, the top down.
	_tube_top(mi, pts, torso, bones, weights, per, lo + TUBE_HEM_UP, hi - TUBE_TOP_DOWN, to_model)
	if OS.is_debug_build():
		print("guest tube top: apex %s, %.3f to %.3f (armpit %.3f)" % [apex, lo + TUBE_HEM_UP, hi - TUBE_TOP_DOWN, armpit])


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
## The lip is a circle, so this is worked out exactly: the points reach from p are where
## cos(a - phi) = c0 (two at most); out of reach (|c0| > 1) the nearest is the point straight
## toward p (or away, if reach is past the far side). If not exactly one answer is on her side
## and within 1.2 rad of a0, _on_lip_search looks for the nearest instead. (The search alone
## took about 0.27 ms a call on the desktop, four calls a frame for the teal guest.)
func _on_lip(p: Vector3, reach: float, s: float, a0: float, r: float, y: float) -> Array:
	var l: Vector3 = _tub.global_transform.affine_inverse() * p
	var qx := l.x
	var qz := l.z - float(_tub.ZC)
	var h := float(_tub.LIP_TOP) + y - l.y
	var rho := sqrt(qx * qx + qz * qz)
	if rho > 1e-6:
		var c0 := (r * r + rho * rho + h * h - reach * reach) / (2.0 * r * rho)
		var phi := atan2(qx, qz)
		var tries: Array[float] = []
		if c0 > 1.0:
			tries = [phi]          # can't reach the lip: its nearest point
		elif c0 < -1.0:
			tries = [phi + PI]     # reaches past it: its farthest
		else:
			tries = [phi - acos(c0), phi + acos(c0)]
		var side := global_basis.x * s
		var found: Array = []
		for a in tries:
			a += TAU * roundf((a0 - a) / TAU)
			if a >= a0 - 1.2 and a < a0 + 1.2:
				var q: Vector3 = _tub.lip_point(a, r, y)
				if (q - p).dot(side) > 0.02:
					found.append([q, a])
		if found.size() == 1:
			return found[0]
	return _on_lip_search(p, reach, s, a0, r, y)


## _on_lip by searching round the lip in 0.005 rad steps, then refining between the steps
## either side of the best: for when there's no exact answer (out of reach) or two.
func _on_lip_search(p: Vector3, reach: float, s: float, a0: float, r: float, y: float) -> Array:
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
	_layered("body")   # (a layered fidget's body turns, before her arms and legs: LAYERED)
	for s: float in [-1.0, 1.0]:   # her left is -x
		_legs_on_bench(s)
		_arm_on_lip(s, ARM_ELBOW_IN, ARM_BACK, ARM_WRIST_IN, ARM_SHRUG)
	_fidget(delta, TEAL_FIDGETS)
	if _fid_kind == "hug":
		_hug(_fid_w(), _fid_s)
	_look_around(delta)
	_layered("head")


## The arm bones the "hug" fidget moves (each side's, after "L_" or "R_"; those the rig lacks are
## skipped), fingers included.
const HUG_BONES := ["Clavicle", "Upperarm", "UpperarmTwist01", "UpperarmTwist02", "Forearm",
	"ForearmTwist01", "ForearmTwist02", "Hand", "Thumb1", "Thumb2", "Thumb3", "Index1", "Index2",
	"Index3", "Mid1", "Mid2", "Mid3", "Ring1", "Ring2", "Ring3", "Pinky1", "Pinky2", "Pinky3"]
## Her arms crossed (the "hug" fidget; its numbers were set on the headset with the Tune page).
## Where each wrist goes, from the middle between her shoulders (m: x across her body to
## the other side, y up, z back): the arm on top (it reaches across to the other elbow) and the
## one underneath (tucked in, its hand round the other forearm).
const HUG_TOP_X := -0.155
const HUG_TOP_Y := -0.185
const HUG_TOP_Z := -0.09
const HUG_UNDER_X := -0.16
const HUG_UNDER_Y := -0.175
const HUG_UNDER_Z := -0.11
## Where her elbows point (the arms' bend: out to her side, down, back).
const HUG_ELBOW_OUT := 0.58
const HUG_ELBOW_DOWN := -1.1
const HUG_ELBOW_BACK := 1.54
## Her shoulders (degrees, at the collarbones): lifted, and swung forward; her upper back
## rounded forward (degrees, at Spine02); and her bend forward at the waist (degrees, at Waist).
const HUG_SHRUG := -19.0
const HUG_SHOULDER_FWD := -2.0
const HUG_HUNCH := -11.0
const HUG_WAIST := 35.0
## Her hands: how far the fingers curl round the other forearm (times their relaxed curl), each
## hand's roll about its forearm (degrees, the one on top and the one underneath) and the bend
## at the wrist (degrees, toward the palm).
const HUG_GRIP := 0.55
const HUG_ROLL_TOP := 91.0
const HUG_ROLL_UNDER := -13.0
const HUG_WRIST_BEND := 12.0
## As her arms cross, her upper arms press her breasts in toward the middle, up and forward (m,
## at full weight).
const HUG_SQUEEZE_IN := 0.036
const HUG_SQUEEZE_UP := 0.015
const HUG_SQUEEZE_FWD := 0.01


## Brings both arms down off the lip into the water and crosses them in front of her waist, each
## hand holding the other forearm near its elbow, by w (0 to 1: _fid_w); the arm on side s goes
## on top. Blended bone by bone from the pose on the lip, so it eases in and back out.
func _hug(w: float, s: float) -> void:
	if w <= 0.0:
		return
	var lip := {}
	for side: String in ["L_", "R_"]:
		for bone: String in HUG_BONES:
			if _b.has(side + bone):
				lip[_b[side + bone]] = _sk.get_bone_pose_rotation(_b[side + bone])
	if HUG_WAIST != 0.0 and _b.has("Waist"):
		_turn("Waist", Vector3.RIGHT, -deg_to_rad(HUG_WAIST) * w)
	if HUG_HUNCH != 0.0:
		_turn("Spine02", Vector3.RIGHT, -deg_to_rad(HUG_HUNCH) * w)
	var mid := (_wpos("L_Upperarm") + _wpos("R_Upperarm")) / 2.0
	var inv := _sk.global_basis.inverse()
	for k: float in [s, -s]:   # top arm first
		var side := "L_" if k < 0.0 else "R_"
		var top := k == s
		for bone: String in HUG_BONES:   # from the rest pose
			if _b.has(side + bone):
				_sk.set_bone_pose_rotation(_b[side + bone], _sk.get_bone_rest(_b[side + bone]).basis.get_rotation_quaternion())
		_turn(side + "Clavicle", Vector3.BACK, k * deg_to_rad(HUG_SHRUG))
		_turn(side + "Clavicle", Vector3.UP, k * deg_to_rad(HUG_SHOULDER_FWD))
		var off := Vector3(HUG_TOP_X, HUG_TOP_Y, HUG_TOP_Z) if top else Vector3(HUG_UNDER_X, HUG_UNDER_Y, HUG_UNDER_Z)
		# x across her body: the wrist goes to the other side of the middle.
		var target := mid + global_basis * Vector3(-k * off.x, off.y, off.z)
		var pole := global_basis * Vector3(k * HUG_ELBOW_OUT, -HUG_ELBOW_DOWN, HUG_ELBOW_BACK)
		_reach(side + "Upperarm", side + "Forearm", side + "Hand", target, pole.normalized(), Vector3.FORWARD)
		# The hand round the other forearm: palm down onto it (the one underneath: palm to her),
		# rolled and bent at the wrist as set, fingers curled about it.
		var el := _wpos(side + "Forearm")
		var wr := _wpos(side + "Hand")
		var axis := (wr - el).normalized()
		var cur := _palm_normal(side, k)
		var want := Vector3.DOWN if top else global_basis.z
		cur = (cur - axis * cur.dot(axis)).normalized()
		want = (want - axis * want.dot(axis)).normalized()
		var roll := cur.signed_angle_to(want, axis) + k * deg_to_rad(HUG_ROLL_TOP if top else HUG_ROLL_UNDER)
		_rotate(_b[side + "Hand"], Quaternion((inv * axis).normalized(), roll))
		if HUG_WRIST_BEND != 0.0:
			var bend := (_wpos(side + "Mid1") - wr).normalized().cross(_palm_normal(side, k))
			if bend.length() > 0.0001:
				_rotate(_b[side + "Hand"], Quaternion((inv * bend).normalized(), deg_to_rad(HUG_WRIST_BEND)))
		_relax_fingers(side, _palm_normal(side, k), HUG_GRIP)
	for b: int in lip:
		_sk.set_bone_pose_rotation(b, (lip[b] as Quaternion).slerp(_sk.get_bone_pose_rotation(b), w))
	for k: float in [-1.0, 1.0]:
		var bone := ("L_" if k < 0.0 else "R_") + "Breast"
		if not _b.has(bone):
			continue
		var b: int = _b[bone]
		var p := _sk.get_bone_parent(b)
		var gp := _sk.get_bone_global_pose(b)
		gp.origin += _to_sk * (Vector3(-k * HUG_SQUEEZE_IN, HUG_SQUEEZE_UP, -HUG_SQUEEZE_FWD) * w)
		_sk.set_bone_pose_position(b, (_sk.get_bone_global_pose(p).affine_inverse() * gp).origin)


# ---------------------------------------------------------------- face

## The meshes that move with her face (by material): the clip's shapes are played on these. The
## skin of her body, arms and legs has the same shapes but they don't move it.
const FACE_MESHES := ["Skin_Head", "Eyelash", "Brow", "Tearline", "Eye_Occlusion"]
const FACE_RANGE := 6.0          # beyond this (m) her face holds still
## Her face's shapes are set once every this many frames (see _face_update).
const FACE_EVERY := 2
const BLINK := [16, 17]          # head shapes: eyes shut, left and right
const SMILE := [66, 67]          # head shapes: mouth corners up
const SMILE_W := 0.25            # (set on the headset; past about 0.6 a dark patch shows on her cheeks)
## Head shapes that part her lips as the clip moves them: the upper lip up (each side, and its
## middle), the lower lip down (each side), the jaw down. MOUTH_OPEN scales what the clip does
## with them (Tune page): 1 as it is, 0 lips kept together, more shows more of her teeth.
const MOUTH := [118, 119, 120, 121, 123, 127]
const MOUTH_OPEN := 0.0          # (set on the headset: her lips stay together)
const BLINK_LEN := 0.22
const BLINK_GAP := Vector2(2.0, 6.0)
## Her upper lids never sit above the tops of her irises (lid_floor), so she doesn't stare when
## her eyes turn down: the iris's edge, as an angle from the eye's centre line, and how far over
## it the lid comes at least (a share of the eye's radius, about 0.5 mm). The owner set these
## on the headset with the Tune page.
const IRIS := 0.28
const LID_OVER := 0.03
const LID_MAX := 0.7             # (the most the rule shuts them; a blink goes on to 1)

var _clip: Animation
var _clip_root: Node
var _face := []                  # [mesh, shape, track]: the shapes the clip moves
var _blinks := []                # [mesh, shape, track, eye]: shut her eyes (head and lashes, lids, brows)
var _lids := []                  # per eye (left, right), for lid_floor: see _lid_setup
var _head_mesh: MeshInstance3D
var _smiles := []                # [mesh, shape, track]: lift the corners of her mouth
var _mouth := []                 # [mesh, shape, track]: part her lips (MOUTH)
var _face_t := 0.0
var _face_n := 0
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
	for k in BLINK.size():
		for e: Array in by_keys.get(head_keys.get(BLINK[k], ""), []):
			_blinks.append([e[0], e[1], e[2], k])
	for s: int in SMILE:
		_smiles.append_array(by_keys.get(head_keys.get(s, ""), []))
	for s: int in MOUTH:
		_mouth.append_array(by_keys.get(head_keys.get(s, ""), []))
	_lid_setup()


## For each eye: the middle of the upper lid's edge (the head vertex nearest the eye's centre
## of those over it that the blink moves most), where it is with no shapes on, how the shapes
## the clip moves shift it, and the eye's centre and radius. All in the skeleton's rest space,
## which is the head mesh's own (its binds are the bones' rests).
func _lid_setup() -> void:
	for e: Array in _face:
		if (e[0] as MeshInstance3D).mesh.surface_get_material(0).resource_name.contains("Skin_Head"):
			_head_mesh = e[0]
	if _head_mesh == null or not (_b.has("L_Eye") and _b.has("R_Eye") and _b.has("Head")):
		return
	var m := _head_mesh.mesh as ArrayMesh
	var base: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var shapes := m.surface_get_blend_shape_arrays(0)
	var fwd := (_to_sk * Vector3.FORWARD).normalized()
	var up := (_to_sk * Vector3.UP).normalized()
	for k in 2:
		var eye_bone: int = _b["L_Eye" if k == 0 else "R_Eye"]
		var c := _sk.get_bone_global_rest(eye_bone).origin
		# The eye's radius: its mesh's front from its centre.
		var r := 0.0
		for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
			var mat := mi.mesh.surface_get_material(0) if mi.mesh else null
			if mat and mat.resource_name == ("Std_Eye_L" if k == 0 else "Std_Eye_R"):
				for p: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					r = maxf(r, (p - c).dot(fwd))
		var shut: PackedVector3Array = shapes[BLINK[k]][Mesh.ARRAY_VERTEX]
		var most := 0.0
		for i in base.size():
			most = maxf(most, (shut[i] - base[i]).length())
		var side := fwd.cross(up)
		var edge := -1
		var near := INF
		for i in base.size():
			var p := base[i] - c
			if (shut[i] - base[i]).length() > 0.7 * most and p.dot(up) > 0.0 and absf(p.dot(side)) < 0.1 * r and p.length() < near:
				near = p.length()
				edge = i
		if edge < 0 or r <= 0.0:
			_lids.clear()
			return
		var moves := []          # [shape, shift at full weight]
		for e: Array in _face:
			if e[0] == _head_mesh:
				var d: Vector3 = (shapes[e[1]][Mesh.ARRAY_VERTEX] as PackedVector3Array)[edge] - base[edge]
				if d.length() > 0.0001 * r:
					moves.append([e[1], d])
		_lids.append({"eye": eye_bone, "c": c, "r": r, "edge": base[edge], "moves": moves,
			"shut": shut[edge] - base[edge], "blink": BLINK[k]})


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
	# The shapes are set every FACE_EVERY frames (45 a second at 90 Hz, plenty for a face; the
	# timers above still run every frame): it halves the CPU this takes, and the GPU's blend
	# shape work, which redoes only when a value changes.
	_face_n += 1
	if _face_n % FACE_EVERY != 0:
		return
	for e: Array in _face:
		(e[0] as MeshInstance3D).set_blend_shape_value(e[1], _clip.blend_shape_track_interpolate(e[2], _face_t))
	# Her upper lids never sit above the tops of her irises (more shut as her eyes look down),
	# then any blink on top.
	var floors := [lid_floor(0), lid_floor(1)] if not _lids.is_empty() else [0.0, 0.0]
	for e: Array in _blinks:
		(e[0] as MeshInstance3D).set_blend_shape_value(e[1],
			minf(1.0, maxf(_clip.blend_shape_track_interpolate(e[2], _face_t), float(floors[e[3]])) + blink))
	if _smile_w > 0.0:
		for e: Array in _smiles:
			(e[0] as MeshInstance3D).set_blend_shape_value(e[1],
				minf(1.0, _clip.blend_shape_track_interpolate(e[2], _face_t) + _smile_w))
	if MOUTH_OPEN != 1.0:
		for e: Array in _mouth:
			(e[0] as MeshInstance3D).set_blend_shape_value(e[1],
				minf(1.0, _clip.blend_shape_track_interpolate(e[2], _face_t) * MOUTH_OPEN))


## The least weight eye k's (0 left, 1 right) blink shapes need, with the clip's shapes as they
## are now on her head, for its upper lid to come LID_OVER over the top of the iris. (0 when
## it's already over it.)
func lid_floor(k: int) -> float:
	var m := _lid_measure(k)
	var over: float = m[0] + LID_OVER * float(_lids[k].r)
	if over <= 0.0 or m[1] <= 0.0:
		return 0.0
	return minf(_head_mesh.get_blend_shape_value(_lids[k].blink) + over / m[1], LID_MAX)


## How far eye k's upper lid edge is above the top of its iris now, as a share of the eye's
## radius (negative: the lid is down over the iris).
func lid_gap(k: int) -> float:
	return _lid_measure(k)[0] / float(_lids[k].r)


## For eye k, with her head, eye and face as they are now: how far its upper lid's edge is above
## the top of its iris, and how far down a whole blink would take the edge. Both along her
## head's up, in the rig's units.
func _lid_measure(k: int) -> Array:
	var l: Dictionary = _lids[k]
	var head := _sk.get_bone_global_pose(_b["Head"]) * _sk.get_bone_global_rest(_b["Head"]).affine_inverse()
	var eye := _sk.get_bone_global_pose(l.eye) * _sk.get_bone_global_rest(l.eye).affine_inverse()
	var edge: Vector3 = l.edge
	for mv: Array in l.moves:
		edge += mv[1] * _head_mesh.get_blend_shape_value(mv[0])
	var fwd := (_to_sk * Vector3.FORWARD).normalized()
	var up := (_to_sk * Vector3.UP).normalized()
	var iris: Vector3 = eye * (l.c + float(l.r) * (fwd * cos(IRIS) + up * sin(IRIS)))
	var up_now := (head.basis * up).normalized()
	return [(head * edge - iris).dot(up_now), -(head.basis * (l.shut as Vector3)).dot(up_now)]


# ---------------------------------------------------------------- fidgets

## Now and then (every FIDGET_GAP seconds or so) she moves for a moment, as if playing in the
## water: lifts a forearm off the lip, swishes a hand, or kicks a foot out, then settles back.
## Off for tests that check her resting pose.
var fidgets := true
var _fid_kind := ""
var _fid_s := 0.0
var _fid_t := 0.0
var _fid_len := 0.0
var _fid_ph := Vector3.ONE       # the one under way's timing (into it, held, back out)
var _fid_hold := false           # held at its fullest (hold_fidget)
var _fid_wait := randf_range(3.0, 8.0)
const FIDGET_GAP := Vector2(4.0, 11.0)
## The teal guest's fidgets ([kind, side]; picked at random, a kind listed twice comes twice as
## often).
const TEAL_FIDGETS := [["lip", -1.0], ["lip", 1.0], ["kick", -1.0], ["kick", 1.0], ["hug", -1.0], ["hug", 1.0], ["laugh", 1.0]]
## How long each of her fidgets takes (seconds, set on the headset): easing into it, held at its
## fullest, easing back out. Each guest has her own (her class's setup sets _fid_times); kinds
## not listed take FIDGET_TIME_SHORT. Each time, each of the three is stretched or shortened by
## up to FIDGET_VARY (a share), so no two are quite alike.
const TEAL_TIMES := {"lip": Vector3(0.8, 1.0, 1.5), "kick": Vector3(0.65, 2.0, 0.75),
	"hug": Vector3(2.0, 1.0, 3.0), "laugh": Vector3(0.3, 1.4, 1.8)}
const FIDGET_TIME_SHORT := Vector3(0.65, 0.75, 0.75)
const FIDGET_VARY := 0.3
var _fid_times: Dictionary = TEAL_TIMES


## A fidget's timing: [into it, held, back out] in seconds, before FIDGET_VARY.
func fidget_time(kind: String) -> Vector3:
	return _fid_times.get(kind, FIDGET_TIME_SHORT)


## Starts a fidget now: kind ("lip", "thigh" or "kick" here; hot_tub_sitter.gd has its own) on
## side s.
func start_fidget(kind: String, s: float) -> void:
	_fid_kind = kind
	_fid_hold = false
	_fid_s = s
	_fid_t = 0.0
	_fid_ph = fidget_time(kind)
	for i in 3:
		_fid_ph[i] *= randf_range(1.0 - FIDGET_VARY, 1.0 + FIDGET_VARY)
	_fid_len = _fid_ph.x + _fid_ph.y + _fid_ph.z
	_lay_prev = -1.0


## Starts kind on side s and holds it at its fullest; called again while it's held, lets it
## finish (the Tune page's buttons, to tune a fidget while it holds still).
func hold_fidget(kind: String, s: float) -> void:
	if _fid_hold and _fid_kind == kind and _fid_s == s:
		_fid_hold = false
		return
	start_fidget(kind, s)
	_fid_hold = true


## How far into the fidget under way she is: 0 at rest, 1 all the way into it.
func _fid_w() -> float:
	if _fid_kind == "":
		return 0.0
	var into := maxf(_fid_ph.x, 0.01)
	var held := into + _fid_ph.y
	if _fid_t < into:
		return smoothstep(0.0, into, _fid_t)
	if _fid_t <= held:
		return 1.0
	return 1.0 - smoothstep(held, held + maxf(_fid_ph.z, 0.01), _fid_t)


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
	if _fid_hold:
		_fid_t = minf(_fid_t, _fid_ph.x + _fid_ph.y * 0.5)   # (at its fullest)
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


# ---------------------------------------------------------------- layered fidgets

## Fidgets where much of her moves at once (owner, 2026-12-14: one part moving alone looks rigid).
## Each part turns on a spring of its own, starting a little after the part that leads it, so the
## movement runs through her, overshoots and settles back. Per kind:
## - "parts": [bone, axis (this node's frame: +x her right, +y up, +z her back), degrees, delay
##   (s), hz, damping (1 none, less overshoots), phase]: the part heads for the turn from its delay
##   till the fidget's time on (into it and held) is over, then back, both on its spring;
## - "shakes": [bone, axis, degrees, hz, from (s), for (s), phase]: a quick wobble that dies away;
## - "smile": her smile while it's on (at most about 0.5: past 0.6 her cheeks darken);
## - "blinks": when she blinks (s).
## Phase "body" is turned before her arms and legs are posed (so hands on the lip or a thigh stay
## there), "head" after her look (so it adds to where she's looking). Bones a rig lacks are skipped.
## Cost: while one is on, a few exp and sin a part, a frame.
const LAYERED := {
	"laugh": {"smile": 0.5, "blinks": [0.05, 1.75], "parts": [
		["Spine02", Vector3.RIGHT, 8.0, 0.0, 1.6, 0.5, "body"],
		["Spine01", Vector3.RIGHT, 3.0, 0.05, 1.6, 0.55, "body"],
		["NeckTwist01", Vector3.RIGHT, 5.0, 0.08, 2.0, 0.5, "head"],
		["Head", Vector3.RIGHT, 16.0, 0.1, 2.2, 0.45, "head"],
		["Head", Vector3.UP, -14.0, 0.18, 1.8, 0.6, "head"],
		["Head", Vector3.BACK, -6.0, 0.22, 1.8, 0.6, "head"]],
		"shakes": [["Spine02", Vector3.RIGHT, 3.5, 5.0, 0.15, 1.4, "body"], ["Head", Vector3.RIGHT, 5.0, 5.0, 0.2, 1.4, "head"]]},
	"glance": {"smile": 0.4, "blinks": [0.0, 1.75], "parts": [
		["Head", Vector3.UP, 38.0, 0.0, 2.0, 0.55, "head"],
		["NeckTwist01", Vector3.UP, 12.0, 0.05, 2.0, 0.6, "head"],
		["Head", Vector3.RIGHT, -5.0, 0.05, 2.0, 0.6, "head"],
		["Spine02", Vector3.UP, 14.0, 0.12, 1.6, 0.6, "body"],
		["Spine01", Vector3.UP, 7.0, 0.2, 1.5, 0.65, "body"],
		["Spine02", Vector3.BACK, 4.0, 0.15, 1.6, 0.6, "body"]],
		"shakes": []},
	"sigh": {"smile": 0.45, "blinks": [0.7, 2.6], "parts": [
		["Spine02", Vector3.RIGHT, 8.0, 0.0, 1.2, 0.7, "body"],
		["Spine01", Vector3.RIGHT, 3.0, 0.1, 1.2, 0.7, "body"],
		["Hip", Vector3.RIGHT, 3.0, 0.3, 1.0, 0.8, "body"],
		["NeckTwist01", Vector3.RIGHT, 4.0, 0.12, 1.3, 0.65, "head"],
		["Head", Vector3.RIGHT, 14.0, 0.18, 1.3, 0.6, "head"],
		["Head", Vector3.BACK, 5.0, 0.3, 1.2, 0.7, "head"]],
		"shakes": [["Head", Vector3.UP, 7.0, 3.2, 2.5, 0.9, "head"], ["Spine02", Vector3.UP, 2.0, 3.2, 2.55, 0.8, "body"]]},
}


## A spring's way (hz, damping z) from 0 to 1 tau seconds after a step (0 before it).
static func _spring_step(tau: float, hz: float, z: float) -> float:
	if tau <= 0.0:
		return 0.0
	var w := TAU * hz
	var zz := minf(z, 0.999)
	var wd := w * sqrt(1.0 - zz * zz)
	return 1.0 - exp(-zz * w * tau) * (cos(wd * tau) + zz / sqrt(1.0 - zz * zz) * sin(wd * tau))


## The layered fidget under way (if it is one), its phase's parts turned.
func _layered(phase: String) -> void:
	var def: Dictionary = LAYERED.get(_fid_kind, {})
	if def.is_empty():
		return
	var t := _fid_t
	var on := _fid_ph.x + _fid_ph.y
	for p: Array in def.parts:
		if p[6] != phase or not _b.has(p[0]):
			continue
		var d := float(p[3])
		var e := _spring_step(t - d, p[4], p[5]) - _spring_step(t - d - on, p[4], p[5])
		if absf(e) > 0.0005:
			_turn(p[0], p[1], deg_to_rad(float(p[2])) * e)
	for s: Array in def.shakes:
		if s[6] != phase or not _b.has(s[0]):
			continue
		var u := (t - float(s[4])) / float(s[5])
		if u > 0.0 and u < 1.0:
			_turn(s[0], s[1], deg_to_rad(float(s[2])) * sin(TAU * float(s[3]) * (t - float(s[4]))) * sin(PI * u) * (1.0 - u))
	if phase == "head":
		_smile_w = maxf(_smile_w, float(def.smile) * clampf(_spring_step(t, 1.5, 0.9) - _spring_step(t - on, 1.0, 0.9), 0.0, 1.0))
		for bt: float in def.blinks:
			if _blink_t < 0.0 and t >= bt and _lay_prev < bt:
				_blink_t = 0.0
		_lay_prev = t


var _lay_prev := -1.0   # (the fidget's time at the last head phase: a blink starts as it passes)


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


## Turns bone (about itself) so that its from direction (world) points along to.
func _swing(bone: String, from: Vector3, to: Vector3) -> void:
	var inv := _sk.global_basis.inverse()
	var a := (inv * from).normalized()
	var b := (inv * to).normalized()
	if a.dot(b) < 0.99999:
		_rotate(_b[bone], Quaternion(a, b))


## Her leg on side s (-1 left) on a bench, from the leg settings (LEFT_HIP and the rest): thigh,
## knee, hip twist, toes pointed and foot turn.
func _legs_on_bench(s: float) -> void:
	var left := s < 0.0
	var knee: float = LEFT_KNEE if left else RIGHT_KNEE
	var bent := _bench_legs(s, tan(deg_to_rad(KNEES_APART)), tan(deg_to_rad(LEFT_HIP if left else RIGHT_HIP)),
		deg_to_rad(knee) if knee >= 0.0 else -1.0)
	if knee < 0.0:   # (the first pose: the bend that takes her feet near the floor)
		set("LEFT_KNEE" if left else "RIGHT_KNEE", snappedf(rad_to_deg(bent), 0.5))
	_hip_twist(s)
	_turn(("L_" if left else "R_") + "Foot", Vector3.RIGHT, -deg_to_rad(TOE_POINT))
	_foot_out(s)


## Twists her hip on side s about the thigh (LEFT_HIP_TWIST or RIGHT_HIP_TWIST): the shin swings
## in toward the other leg (or out).
func _hip_twist(s: float) -> void:
	var side := "L_" if s < 0.0 else "R_"
	var thigh := global_basis.inverse() * (_wpos(side + "Calf") - _wpos(side + "Thigh"))
	_turn(side + "Thigh", thigh.normalized(), s * deg_to_rad(LEFT_HIP_TWIST if s < 0.0 else RIGHT_HIP_TWIST))


## Turns her foot on side s about the shin (LEFT_FOOT_OUT or RIGHT_FOOT_OUT): toes out to her
## side (or in).
func _foot_out(s: float) -> void:
	var side := "L_" if s < 0.0 else "R_"
	var shin_up := global_basis.inverse() * (_wpos(side + "Calf") - _wpos(side + "Foot"))
	_turn(side + "Foot", shin_up.normalized(), -s * deg_to_rad(LEFT_FOOT_OUT if s < 0.0 else RIGHT_FOOT_OUT))


## Puts her leg settings on the menu's Tune page under section; knee is what the knee slider
## sets (from knee_lo to knee_hi degrees).
func _tune_legs(section: String, knee: String, knee_lo: float, knee_hi: float) -> void:
	var t: Node = main.tune
	t.add(section, "Left hip: thigh down (deg)", self, "LEFT_HIP", -20.0, 60.0, 0.5)
	t.add(section, "Right hip: thigh down (deg)", self, "RIGHT_HIP", -20.0, 60.0, 0.5)
	t.add(section, "Left %s (deg)" % knee, self, "LEFT_KNEE", knee_lo, knee_hi, 0.5)
	t.add(section, "Right %s (deg)" % knee, self, "RIGHT_KNEE", knee_lo, knee_hi, 0.5)
	t.add(section, "Left hip twist (deg, + shin in)", self, "LEFT_HIP_TWIST", -60.0, 60.0, 0.5)
	t.add(section, "Right hip twist (deg, + shin in)", self, "RIGHT_HIP_TWIST", -60.0, 60.0, 0.5)
	t.add(section, "Knees apart (deg)", self, "KNEES_APART", -10.0, 30.0, 0.5)
	t.add(section, "Left foot turn (deg, + toes out)", self, "LEFT_FOOT_OUT", -45.0, 45.0, 0.5)
	t.add(section, "Right foot turn (deg, + toes out)", self, "RIGHT_FOOT_OUT", -45.0, 45.0, 0.5)
	t.add(section, "Toes pointed (deg)", self, "TOE_POINT", -20.0, 60.0, 0.5)


## Her leg on side s on the bench: the thigh forward along it, sloping down by slope (a tangent:
## 0.17 is about 10 degrees), knee out by spread; the shin down to just above the floor (dangling
## if it can't reach), or bent knee radians from the thigh's line if knee is given; then the
## foot turned up until the toes clear the floor. Returns how far the knee bends (radians).
func _bench_legs(s: float, spread: float, slope := 0.17, knee := -1.0) -> float:
	var side := "L_" if s < 0.0 else "R_"
	var floor_y: float = _tub.floor_height()
	var thigh := Vector3(s * spread, -slope, -1.0)
	_aim(side + "Thigh", side + "Calf", thigh)
	var shin_dir: Vector3
	if knee < 0.0:
		var drop := _wpos(side + "Calf").y - (floor_y + 0.1)
		var shin := _len(side + "Calf", side + "Foot")
		var fwd := sqrt(maxf(shin * shin - drop * drop, 0.0)) / shin if drop < shin else 0.1
		shin_dir = Vector3(s * 0.03, -sqrt(1.0 - fwd * fwd), -fwd)
	else:
		shin_dir = thigh.normalized().rotated(thigh.cross(Vector3.UP).normalized(), -knee)
	_aim(side + "Calf", side + "Foot", shin_dir)
	for i in 12:
		if minf(_wpos(side + "BigToe1").y, _wpos(side + "ToeBase").y) > floor_y + 0.035:
			break
		_turn(side + "Foot", Vector3.RIGHT, 0.08)
	return thigh.angle_to(shin_dir)


## Her arm on side s (-1 left) up on the lip: shoulder up a touch, then the elbow back on the lip
## behind her, the forearm along it angling in to the inner edge, and the hand draped over that
## edge. elbow_in is how far onto the lip the elbow rests (from its inner edge) and clav_back how
## far back the collarbone swings: less of each brings the elbow round to her side, so the upper
## arm isn't pulled back behind her. wrist_in is where the wrist goes, measured from the tub wall's
## inside face (R; the lip overhangs it by 4 cm): by default 3 cm out past the lip's edge, so the
## hand hangs off it (_drape_hand); further out, the elbow bends more. clav_up lifts the shoulder.
func _arm_on_lip(s: float, elbow_in := 0.12, clav_back := 0.22, wrist_in := -0.07, clav_up := 0.1) -> void:
	var side := "L_" if s < 0.0 else "R_"
	_aim(side + "Clavicle", side + "Upperarm", Vector3(s * 0.95, clav_up, clav_back))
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
