extends Node
## The secret room guest's clothes (secret_guest.gd makes it): a miniskirt, a suit jacket with
## long sleeves, one button and lapels, and glasses. All of it is built in code round her own
## body and skinned to her own skeleton, so it moves with her through her clip and through any
## pose or animation added later, with no work of its own per frame.
##
## How it fits: the skirt and the jacket are rings of fabric. At each height a ring follows the
## convex outline of her body there plus an ease (so it bridges hollows as cloth does instead of
## dipping into them), and up and down each side it runs straight between her fullest points
## (the skirt fully, the jacket as much as "Jacket boxy" says, so it can still take in at the
## waist). The skirt flares toward its hem; the jacket stays outside the skirt where they
## overlap, opens in a V from its button up to the collar, and a little below the button too.
## Each sleeve is rings round her arm's bones, fitted to her arm the same way. Each vertex of
## the cloth is skinned like the nearest few vertices of her own skin (K_NEAR of them, closer
## ones counting more), from the part of her it covers: the skirt from her hips and legs, the
## jacket from her body, the sleeves from her arms. The glasses follow her head bone alone,
## their temples fitted along the sides of her head.
##
## Settings: every number in look, on the menu's Tune page under "Guest outfit" (see TUNE). The
## colours change at once; the shapes rebuild on the next frame (a short hitch while you drag
## one). "Skirt", "Jacket" and "Glasses" at 0 leave that piece off. Nothing is saved: once the
## values are settled, write them into look.
##
## Cost: the skirt, jacket and glasses frame are one mesh with one material (2 draw calls with
## the lenses, which are a second, faintly see-through one), about 5,000 triangles, skinned on
## the GPU with the rest of her. Built once at startup (and again only when a shape is tuned).

const Kit := preload("res://src/core/kit.gd")

## Every setting (bind-pose metres, her mesh's own frame: y up from her soles, +z her front).
var look := {
	"skirt": 1.0,
	"skirt_top": 1.14,       # the waistband's top
	"skirt_len": 0.31,       # waistband to hem
	"skirt_flare": 0.035,    # extra width at the hem (A-line)
	"skirt_ease": 0.007,     # how far it stands off her skin
	"skirt_h": 0.62, "skirt_s": 0.14, "skirt_v": 0.17,
	"jacket": 1.0,
	"jacket_hem": 0.99,
	"jacket_button": 1.2,    # where the V starts
	"jacket_v": 0.07,        # the V's half-width at the collar (it narrows straight down to the button)
	"jacket_open": 14.0,     # how far it opens below the button, at the hem (degrees)
	"jacket_boxy": 0.55,     # 0 follows her waist in, 1 falls straight from bust to hips
	"jacket_ease": 0.013,
	"lapel": 0.04,           # lapel width
	"sleeve_len": 0.5,       # shoulder to cuff (the wrist is at about 0.52)
	"jacket_h": 0.62, "jacket_s": 0.14, "jacket_v_col": 0.22,
	"glasses": 1.0,
	"lens_w": 0.05,
	"lens_h": 0.031,
	"lens_apart": 0.064,     # between the lenses' centres
	"cat_eye": 0.5,          # how far the outer top corners sweep up
	"glasses_up": 0.0,
	"glasses_fwd": 0.0,
	"rim": 0.0022,           # the frame's thickness (radius)
	"frame_h": 0.05, "frame_s": 0.55, "frame_v": 0.1,
	"lens_alpha": 0.12,
}
## The Tune page's entries: [key, label, low, high, step].
const TUNE := [
	["skirt", "Skirt (0 off, 1 on)", 0.0, 1.0, 1.0],
	["skirt_top", "Skirt: waistband height (m)", 0.98, 1.28, 0.005],
	["skirt_len", "Skirt: length (m)", 0.12, 0.6, 0.005],
	["skirt_flare", "Skirt: flare at hem (m)", -0.03, 0.15, 0.005],
	["skirt_ease", "Skirt: ease (m)", 0.0, 0.03, 0.001],
	["skirt_h", "Skirt: hue", 0.0, 1.0, 0.01],
	["skirt_s", "Skirt: saturation", 0.0, 1.0, 0.01],
	["skirt_v", "Skirt: brightness", 0.0, 1.0, 0.01],
	["jacket", "Jacket (0 off, 1 on)", 0.0, 1.0, 1.0],
	["jacket_hem", "Jacket: hem height (m)", 0.85, 1.25, 0.005],
	["jacket_button", "Jacket: button height (m)", 1.05, 1.45, 0.005],
	["jacket_v", "Jacket: V width at collar (m)", 0.0, 0.14, 0.005],
	["jacket_open", "Jacket: open below button (deg)", 0.0, 45.0, 1.0],
	["jacket_boxy", "Jacket: boxy (0 waisted)", 0.0, 1.0, 0.05],
	["jacket_ease", "Jacket: ease (m)", 0.004, 0.04, 0.001],
	["lapel", "Jacket: lapel width (m)", 0.0, 0.08, 0.005],
	["sleeve_len", "Jacket: sleeve length (m)", 0.06, 0.56, 0.01],
	["jacket_h", "Jacket: hue", 0.0, 1.0, 0.01],
	["jacket_s", "Jacket: saturation", 0.0, 1.0, 0.01],
	["jacket_v_col", "Jacket: brightness", 0.0, 1.0, 0.01],
	["glasses", "Glasses (0 off, 1 on)", 0.0, 1.0, 1.0],
	["lens_w", "Glasses: lens width (m)", 0.03, 0.07, 0.001],
	["lens_h", "Glasses: lens height (m)", 0.015, 0.05, 0.001],
	["lens_apart", "Glasses: lens spacing (m)", 0.05, 0.08, 0.001],
	["cat_eye", "Glasses: cat-eye", 0.0, 1.0, 0.05],
	["glasses_up", "Glasses: up (m)", -0.02, 0.02, 0.001],
	["glasses_fwd", "Glasses: forward (m)", -0.01, 0.025, 0.001],
	["rim", "Glasses: frame thickness (m)", 0.001, 0.005, 0.0002],
	["frame_h", "Glasses: frame hue", 0.0, 1.0, 0.01],
	["frame_s", "Glasses: frame saturation", 0.0, 1.0, 0.01],
	["frame_v", "Glasses: frame brightness", 0.0, 1.0, 0.01],
	["lens_alpha", "Glasses: lens tint", 0.0, 0.6, 0.02],
]
## Settings that only recolour (no rebuild).
const COLOUR_KEYS := ["skirt_h", "skirt_s", "skirt_v", "jacket_h", "jacket_s", "jacket_v_col",
	"frame_h", "frame_s", "frame_v", "lens_alpha"]

## Her meshes, by what they cover (a bit each, so the cloth can say whose skin it follows).
const PART_BODY := 1
const PART_ARM := 2
const PART_LEG := 4
const PART_UNDER := 8
const PART_HEAD := 16
## Her arm mesh's vertices over her shoulder and the top of her chest (not yet along the arm):
## the jacket's body covers these too.
const PART_SHOULDER := 32
const SHOULDER_ALONG := 0.06
const PARTS := {"Std_Skin_Body": PART_BODY, "Std_Skin_Arm": PART_ARM, "Std_Skin_Leg": PART_LEG,
	"Underwear_Bottoms": PART_UNDER, "Std_Skin_Head": PART_HEAD}
## Skinned like the nearest this many vertices of her skin.
const K_NEAR := 6
## The outline is measured at this many angles round her (0: her front, +z; then toward +x).
const COLS := 96
## Vertices round the skirt and jacket, and round each sleeve.
const SIDES := 48
const SLEEVE_SIDES := 16
## Ring spacing up and down (m), and along the sleeves.
const RING := 0.015
## The jacket's top, at the base of her neck (m), and the collar's height above it.
const NECK_TOP := 1.55
const COLLAR := 0.022
## Shading kept in the vertex colours' red (folds and seams); green says which piece it is.
const ID_SKIRT := 0.0
const ID_JACKET := 0.5
const ID_FRAME := 1.0

const CLOTH_SHADER := """
shader_type spatial;
render_mode cull_disabled;

uniform vec3 skirt_col : source_color;
uniform vec3 jacket_col : source_color;
uniform vec3 frame_col : source_color;
uniform sampler2D weave : filter_linear_mipmap, repeat_enable;

void fragment() {
	float id = COLOR.g;
	vec3 c = id < 0.25 ? skirt_col : (id < 0.75 ? jacket_col : frame_col);
	float cloth = id < 0.75 ? 1.0 : 0.0;
	// A fine weave (UV is in metres), and a darker lining inside.
	float w = texture(weave, UV * vec2(9.0, 9.0)).r * 0.6 + texture(weave, UV * 31.0).r * 0.4;
	c *= mix(1.0, 0.78 + 0.3 * w, cloth);
	c *= COLOR.r * (FRONT_FACING ? 1.0 : mix(1.0, 0.55, cloth));
	ALBEDO = c;
	ROUGHNESS = mix(0.3, 0.82, cloth);
	METALLIC = 0.0;
}
"""

var main: Node
var _sk: Skeleton3D
var _skin: Skin
var _cloth: MeshInstance3D
var _lens: MeshInstance3D
var _cloth_mat: ShaderMaterial
var _lens_mat: StandardMaterial3D
var _dirty := false
var _task := -1        # the worker fitting the clothes (-1: none)
var _L := {}           # the settings it's fitting to (a copy of look, taken as it starts)
var _out: Array = []   # what it made: the cloth's and the lenses' mesh arrays (empty: none)

# Her skin, every vertex of the meshes in PARTS (bind pose): position, which part, and its
# 4 bones and weights.
var _pts := PackedVector3Array()
var _part := PackedByteArray()
var _vb := PackedInt32Array()
var _vw := PackedFloat32Array()
var _grid := {}        # Vector3i cell -> PackedInt32Array (for the nearest vertices)
const CELL := 0.02
var _ybin := {}        # int (y / 5 mm) -> PackedInt32Array (for outlines at a height)
const YBIN := 0.005
var _cz := 0.0         # the depth her rings are centred on (x is 0)
var _head_bind := -1
var _arm := {}         # "L"/"R" -> [shoulder, elbow, wrist] (bind pose)
var _clav := {}        # "L"/"R" -> where that collarbone starts, by her neck
var _arm_s := {}       # "L"/"R" -> PackedFloat32Array: each vertex's distance along that arm
var _arm_bins := {}    # "L"/"R" -> int (distance along / ARM_BIN) -> PackedInt32Array of its arm's vertices
const ARM_BIN := 0.005
## Each sleeve runs in along the collarbone to over the shoulder (the jacket's yoke), from where
## the collarbone is this far out (m); up to YOKE_END past the shoulder it's fitted to her body
## too (within YOKE_R of the bone), beyond that to her arm alone.
const YOKE_IN := 0.085
const YOKE_END := 0.04
const YOKE_R := 0.075


## Dresses the model: sk is her skeleton, body her body mesh (its skin is shared by all her
## meshes). The fitting runs on a worker thread and the clothes appear when it's done (a frame
## or so), or before this returns if now.
func setup(sk: Skeleton3D, body: MeshInstance3D, now := false) -> void:
	set_process(false)
	_sk = sk
	_skin = body.skin
	_read_body()
	_cloth = _instance("Outfit")
	_lens = _instance("OutfitLenses")
	var sh := Shader.new()
	sh.code = CLOTH_SHADER
	_cloth_mat = ShaderMaterial.new()
	_cloth_mat.shader = sh
	_cloth_mat.set_shader_parameter("weave", Kit.tex("fabric"))
	_cloth.material_override = _cloth_mat
	_lens_mat = StandardMaterial3D.new()
	_lens_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lens_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_lens_mat.roughness = 0.08
	_lens.material_override = _lens_mat
	_colours()
	_rebuild(now)
	if main != null and main.get("tune") != null:
		for t: Array in TUNE:
			main.tune.add("Guest outfit", t[1], self, t[0], t[2], t[3], t[4])


func _instance(n: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.skin = _skin
	mi.layers = Kit.VIS_SECRET
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sk.add_child(mi)
	mi.skeleton = NodePath("..")   # skinned by her skeleton, its parent
	return mi


func _get(property: StringName) -> Variant:
	if look.has(String(property)):
		return look[String(property)]
	return null


func _set(property: StringName, value: Variant) -> bool:
	var key := String(property)
	if not look.has(key):
		return false
	look[key] = float(value)
	if key in COLOUR_KEYS:
		_colours()
	else:
		_dirty = true
		set_process(true)
	return true


func _process(_delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_apply()
	if _dirty:
		_dirty = false
		_rebuild()
		return
	set_process(false)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _colours() -> void:
	var L := look
	_cloth_mat.set_shader_parameter("skirt_col", Color.from_hsv(L.skirt_h, L.skirt_s, L.skirt_v))
	_cloth_mat.set_shader_parameter("jacket_col", Color.from_hsv(L.jacket_h, L.jacket_s, L.jacket_v_col))
	_cloth_mat.set_shader_parameter("frame_col", Color.from_hsv(L.frame_h, L.frame_s, L.frame_v))
	_lens_mat.albedo_color = Color(0.75, 0.8, 0.85, L.lens_alpha)


# ---------------------------------------------------------------- her body

func _read_body() -> void:
	for mi: MeshInstance3D in _sk.find_children("*", "MeshInstance3D", false, false):
		var m: Material = mi.mesh.surface_get_material(0) if mi.mesh != null else null
		if m == null or not PARTS.has(m.resource_name) or mi.skin != _skin:
			continue
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var b: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var per := b.size() / v.size()
		var part: int = PARTS[m.resource_name]
		for i in v.size():
			_pts.append(v[i])
			_part.append(part)
			for k in 4:
				_vb.append(b[i * per + k] if k < per else 0)
				_vw.append(w[i * per + k] if k < per else 0.0)
	var zsum := 0.0
	var zn := 0
	for i in _pts.size():
		var p := _pts[i]
		var c := Vector3i(floori(p.x / CELL), floori(p.y / CELL), floori(p.z / CELL))
		# (A packed array comes out of a dictionary as a copy: append, then put it back.)
		var cell: PackedInt32Array = _grid.get(c, PackedInt32Array())
		cell.append(i)
		_grid[c] = cell
		var yb := floori(p.y / YBIN)
		var bin: PackedInt32Array = _ybin.get(yb, PackedInt32Array())
		bin.append(i)
		_ybin[yb] = bin
		if _part[i] == PART_BODY and p.y > 0.95 and p.y < 1.4:
			zsum += p.z
			zn += 1
	_cz = zsum / maxi(zn, 1)
	_head_bind = _bind("CC_Base_Head")
	for s: String in ["L", "R"]:
		var pts: Array[Vector3] = []
		for bone: String in ["Upperarm", "Forearm", "Hand"]:
			pts.append(_skin.get_bind_pose(_bind("CC_Base_%s_%s" % [s, bone])).affine_inverse().origin)
		_arm[s] = pts
		_clav[s] = _skin.get_bind_pose(_bind("CC_Base_%s_Clavicle" % s)).affine_inverse().origin
		var along := PackedFloat32Array()
		along.resize(_pts.size())
		var bins := {}
		for i in _pts.size():
			along[i] = -1.0
			if _part[i] == PART_ARM and signf(_pts[i].x) == (1.0 if s == "L" else -1.0):
				along[i] = _along(pts, _pts[i])
				if along[i] < SHOULDER_ALONG:
					_part[i] |= PART_SHOULDER
				var bi := floori(along[i] / ARM_BIN)
				var bin: PackedInt32Array = bins.get(bi, PackedInt32Array())
				bin.append(i)
				bins[bi] = bin
		_arm_s[s] = along
		_arm_bins[s] = bins



## The skin's bind index for a bone (its name without the model's numeric suffix).
func _bind(bone: String) -> int:
	for i in _skin.get_bind_count():
		var n := str(_skin.get_bind_name(i))
		var u := n.rfind("_")
		if n == bone or (u > 0 and n.substr(0, u) == bone and n.substr(u + 1).is_valid_int()):
			return i
	push_warning("Guest outfit: no bone %s" % bone)
	return 0


## How far along the arm (shoulder, elbow, wrist) p's nearest point is (m from the shoulder).
static func _along(arm: Array[Vector3], p: Vector3) -> float:
	var best := INF
	var out := 0.0
	var start := 0.0
	for k in 2:
		var a := arm[k]
		var b := arm[k + 1]
		var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		var d := p.distance_squared_to(a.lerp(b, t))
		if d < best:
			best = d
			out = start + t * a.distance_to(b)
		start += a.distance_to(b)
	return out


## The point and direction at distance s along an arm from the shoulder (below 0, in along
## the collarbone from clav; past the wrist, straight on).
static func _arm_at(clav: Vector3, arm: Array[Vector3], s: float) -> Array[Vector3]:
	var l1 := arm[0].distance_to(arm[1])
	var d0 := (arm[0] - clav).normalized()
	var d1 := (arm[1] - arm[0]).normalized()
	var d2 := (arm[2] - arm[1]).normalized()
	var p := arm[0] + d0 * s if s < 0.0 else (arm[0] + d1 * s if s < l1 else arm[1] + d2 * (s - l1))
	# Round the shoulder and the elbow the rings turn gradually, so they don't cross.
	var d := d0.lerp(d1, smoothstep(-0.03, 0.03, s)).lerp(d2, smoothstep(l1 - 0.04, l1 + 0.04, s)).normalized()
	return [p, d]


## Her outline at height y, from the parts in mask: its convex hull's reach at each of COLS
## angles round (0, _cz), or an empty array if there's nothing there.
func _outline(y: float, mask: int, max_x := 0.32) -> PackedFloat32Array:
	var slab := PackedVector2Array()
	# (Everything within a ring's spacing above and below: so the fabric between two rings, a
	# straight line, stays outside her too.)
	for yb in range(floori((y - RING) / YBIN), floori((y + RING) / YBIN) + 1):
		if not _ybin.has(yb):
			continue
		for i: int in _ybin[yb]:
			if _part[i] & mask and absf(_pts[i].y - y) < RING and absf(_pts[i].x) < max_x:
				slab.append(Vector2(_pts[i].x, _pts[i].z))
	if slab.size() < 3:
		return PackedFloat32Array()
	return _hull_radii(Geometry2D.convex_hull(slab), Vector2(0.0, _cz), COLS)


## How far a closed convex hull reaches from centre at each of n angles (0: +y of the 2D
## frame, which is her front; then toward +x).
static func _hull_radii(hull: PackedVector2Array, centre: Vector2, n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for k in n:
		var a := TAU * k / n
		var dir := Vector2(sin(a), cos(a))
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
		out[k] = best
	return out


## The upper convex envelope of points sorted by x.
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


## Smooths each row of radii[ring][col] by its envelope down the column: amount 1 runs
## straight between the fullest points, 0 leaves the outline as it is.
static func _straighten(ys: PackedFloat32Array, radii: Array[PackedFloat32Array], amount: float) -> void:
	if amount <= 0.0:
		return
	var n := radii[0].size()
	for k in n:
		var col := PackedVector2Array()
		for j in ys.size():
			col.append(Vector2(ys[j], radii[j][k]))
		var env := _upper_envelope(col)
		for j in ys.size():
			var row := radii[j]
			row[k] = lerpf(row[k], _envelope_at(env, ys[j]), amount)
			radii[j] = row


## A table's radius at height y and angle a (between its rings and columns).
static func _r_at(ys: PackedFloat32Array, radii: Array[PackedFloat32Array], y: float, a: float) -> float:
	var n := radii[0].size()
	var f := fposmod(a, TAU) / TAU * n
	var k0 := floori(f) % n
	var k1 := (k0 + 1) % n
	var t := f - floorf(f)
	var j := 0
	while j < ys.size() - 2 and y > ys[j + 1]:
		j += 1
	var u := clampf((y - ys[j]) / maxf(ys[j + 1] - ys[j], 1e-6), 0.0, 1.0) if ys.size() > 1 else 0.0
	var j1 := mini(j + 1, ys.size() - 1)
	var r0 := lerpf(radii[j][k0], radii[j][k1], t)
	var r1 := lerpf(radii[j1][k0], radii[j1][k1], t)
	return lerpf(r0, r1, u)


## Rings of outline from lo to hi (every RING), each from the parts in mask; a height with
## nothing found copies its neighbour.
func _table(lo: float, hi: float, mask: int) -> Array:
	var ys := PackedFloat32Array()
	var radii: Array[PackedFloat32Array] = []
	var n := maxi(2, ceili((hi - lo) / RING) + 1)
	for j in n:
		var y := lerpf(lo, hi, float(j) / (n - 1))
		ys.append(y)
		radii.append(_outline(y, mask))
	for j in n:
		if radii[j].is_empty():
			for d in range(1, n):
				if j - d >= 0 and not radii[j - d].is_empty():
					radii[j] = radii[j - d].duplicate()
					break
				if j + d < n and not radii[j + d].is_empty():
					radii[j] = radii[j + d].duplicate()
					break
	if radii[0].is_empty():
		var z := PackedFloat32Array()
		z.resize(COLS)
		z.fill(0.1)
		for j in n:
			radii[j] = z.duplicate()
	return [ys, radii]


# ---------------------------------------------------------------- building

## A mesh being built: its vertices (bind pose), and for each which parts of her skin it
## follows (0: her head bone alone).
class Geo:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var mask := PackedByteArray()
	var idx := PackedInt32Array()

	func add(p: Vector3, nrm: Vector3, t: Vector2, shade: float, id: float, m: int) -> int:
		v.append(p)
		n.append(nrm)
		uv.append(t)
		col.append(Color(shade, id, 0.0))
		mask.append(m)
		return v.size() - 1

	## A triangle, wound to face its vertices' normals (Godot's front faces are clockwise).
	func tri(a: int, b: int, c: int) -> void:
		if (v[b] - v[a]).cross(v[c] - v[a]).dot(n[a] + n[b] + n[c]) > 0.0:
			idx.append_array([a, c, b])
		else:
			idx.append_array([a, b, c])

	## A sheet from rows of points (each row the same length, in order), shaded per row;
	## centres[r] is a point inside row r, to turn its normals outward. closed: each row's last
	## point is its first again.
	func sheet(rows: Array[PackedVector3Array], centres: PackedVector3Array, shades: PackedFloat32Array,
			id: float, m: int, closed: bool, masks := PackedByteArray()) -> void:
		var base := v.size()
		var w := rows[0].size()
		var vdist := 0.0
		for r in rows.size():
			var row := rows[r]
			if r > 0:
				vdist += row[w / 2].distance_to(rows[r - 1][w / 2])
			var udist := 0.0
			for i in w:
				var p := row[i]
				var up := rows[mini(r + 1, rows.size() - 1)][i] - rows[maxi(r - 1, 0)][i]
				var i0 := i - 1
				var i1 := i + 1
				if closed:
					i0 = w - 2 if i == 0 else i - 1
					i1 = 1 if i == w - 1 else i + 1
				var around := row[mini(i1, w - 1)] - row[maxi(i0, 0)]
				var nrm := around.cross(up).normalized()
				if nrm.dot(p - centres[r]) < 0.0:
					nrm = -nrm
				if i > 0:
					udist += p.distance_to(row[i - 1])
				add(p, nrm, Vector2(udist, vdist), shades[r], id, masks[r] if not masks.is_empty() else m)
		for r in rows.size() - 1:
			for i in w - 1:
				var a := base + r * w + i
				tri(a, a + 1, a + w + 1)
				tri(a, a + w + 1, a + w)

	## A tube along path (open, or closed if its last point is its first), of radius r.
	func tube(path: PackedVector3Array, r: float, sides: int, shade: float, id: float, m: int) -> void:
		var closed := path.size() > 2 and path[0].distance_to(path[-1]) < 1e-5
		var rows: Array[PackedVector3Array] = []
		var centres := PackedVector3Array()
		var shades := PackedFloat32Array()
		var ref := Vector3.UP
		for k in path.size():
			var d: Vector3
			if closed and (k == 0 or k == path.size() - 1):
				d = path[1] - path[-2]
			else:
				d = path[mini(k + 1, path.size() - 1)] - path[maxi(k - 1, 0)]
			d = d.normalized()
			var u := (ref - d * d.dot(ref))
			if u.length() < 1e-3:
				u = Vector3.FORWARD - d * d.dot(Vector3.FORWARD)
			u = u.normalized()
			var w := d.cross(u)
			var row := PackedVector3Array()
			for s in sides + 1:
				var a := TAU * s / sides
				row.append(path[k] + (u * cos(a) + w * sin(a)) * r)
			rows.append(row)
			centres.append(path[k])
			shades.append(shade)
		sheet(rows, centres, shades, id, m, true)
		if not closed:
			# Capped ends.
			for e in 2:
				var k := 0 if e == 0 else path.size() - 1
				var c := add(path[k], (path[k] - path[1 if e == 0 else path.size() - 2]).normalized(), Vector2.ZERO, shade, id, m)
				var first := v.size()
				for s in sides + 1:
					add(rows[k][s], n[c], Vector2.ZERO, shade, id, m)
				for s in sides:
					tri(c, first + s, first + s + 1)


## Refits the clothes to look: on the worker (or here and now if now).
func _rebuild(now := false) -> void:
	if _task >= 0:
		_dirty = true   # (again once this one's done)
		set_process(true)
		return
	_L = look.duplicate()
	if now:
		_fit()
		_apply()
		return
	_task = WorkerThreadPool.add_task(_fit, false, "Guest outfit")
	set_process(true)


## The worker: fits everything to _L into _out. Touches nothing but its own data.
func _fit() -> void:
	var L := _L
	var g := Geo.new()
	var skirt := []
	if L.skirt > 0.5:
		skirt = _skirt(g)
	if L.jacket > 0.5:
		_jacket(g, skirt)
		for s: String in ["L", "R"]:
			_sleeve(g, s)
	var lens := Geo.new()
	if L.glasses > 0.5:
		_glasses(g, lens)
	_out = [_commit(g), _commit(lens) if L.lens_alpha > 0.001 else []]


func _apply() -> void:
	_cloth.mesh = _mesh(_out[0])
	_lens.mesh = _mesh(_out[1])
	_out = []


static func _mesh(arr: Array) -> ArrayMesh:
	if arr.is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


## The skirt: returns its table [ys, radii] (for the jacket to stay outside it).
func _skirt(g: Geo) -> Array:
	var L := _L
	var top: float = L.skirt_top
	var hem: float = top - L.skirt_len
	var t := _table(hem, top, PART_BODY | PART_LEG | PART_UNDER)
	var ys: PackedFloat32Array = t[0]
	var radii: Array[PackedFloat32Array] = []
	radii.assign(t[1])
	_straighten(ys, radii, 1.0)
	# Flared from the hips (her widest) down, and eased off her skin.
	var hip := 0
	var widest := 0.0
	for j in ys.size():
		var sum := 0.0
		for r in radii[j]:
			sum += r
		if sum > widest:
			widest = sum
			hip = j
	for j in ys.size():
		var f: float = L.skirt_flare * clampf((ys[hip] - ys[j]) / maxf(ys[hip] - hem, 0.01), 0.0, 1.0)
		var row := radii[j]
		for k in COLS:
			row[k] += L.skirt_ease + f
		radii[j] = row
	# Rows, hem up: the hem turned up inside, the body, a seam under the waistband, and the
	# waistband's top folded in. [height, radius change, shade]
	var rows: Array = [[hem + 0.014, -0.004, 0.45], [hem + 0.001, -0.002, 0.6], [hem + 0.003, 0.0, 0.85]]
	for y in ys:
		if y > hem + 0.006 and y < top - 0.006:
			var shade := 1.0
			if absf(y - (top - 0.032)) < 0.004:
				shade = 0.8
			rows.append([y, 0.0, shade])
	rows.append_array([[top - 0.034, 0.0015, 0.75], [top - 0.03, 0.0025, 0.95], [top - 0.002, 0.0025, 0.92], [top, 0.0, 0.7], [top - 0.006, -0.004, 0.5]])
	var grid: Array[PackedVector3Array] = []
	var centres := PackedVector3Array()
	var shades := PackedFloat32Array()
	for row: Array in rows:
		var y: float = row[0]
		var ring := PackedVector3Array()
		for i in SIDES + 1:
			var a := TAU * (i % SIDES) / SIDES
			var r := _r_at(ys, radii, y, a) + float(row[1])
			ring.append(Vector3(sin(a) * r, y, _cz + cos(a) * r))
		grid.append(ring)
		centres.append(Vector3(0.0, y, _cz))
		shades.append(row[2])
	g.sheet(grid, centres, shades, ID_SKIRT, PART_BODY | PART_LEG | PART_UNDER, true)
	return [ys, radii]


## The jacket's body: from its hem to the base of her neck, open in a V above the button, then
## the collar round the back of her neck.
func _jacket(g: Geo, skirt: Array) -> void:
	var L := _L
	var hem: float = L.jacket_hem
	var button: float = clampf(L.jacket_button, hem + 0.02, NECK_TOP - 0.04)
	var t := _table(hem, NECK_TOP, PART_BODY | PART_SHOULDER)
	var ys: PackedFloat32Array = t[0]
	var radii: Array[PackedFloat32Array] = []
	radii.assign(t[1])
	_straighten(ys, radii, L.jacket_boxy)
	for j in ys.size():
		var row := radii[j]
		for k in COLS:
			var r: float = row[k] + L.jacket_ease
			if not skirt.is_empty() and ys[j] < (skirt[0] as PackedFloat32Array)[-1] + 0.004:
				r = maxf(r, _r_at(skirt[0], skirt[1], ys[j], TAU * k / COLS) + 0.0065)
			row[k] = r
		radii[j] = row
	# The front's opening at each height (half-angle) and the lapel's width there.
	var open := func(y: float) -> float:
		if y < button:
			return deg_to_rad(L.jacket_open) * clampf((button - y) / maxf(button - hem, 0.01), 0.0, 1.0)
		var vx: float = L.jacket_v * clampf((y - button) / (NECK_TOP - button), 0.0, 1.0)
		# The angle round where the ring is vx out to the side (bisected: the ring's x grows with it).
		var lo := 0.0
		var hi := PI * 0.6
		for it in 14:
			var mid := (lo + hi) / 2.0
			if sin(mid) * _r_at(ys, radii, y, mid) < vx:
				lo = mid
			else:
				hi = mid
		return lo
	var lapel := func(y: float) -> float:
		return L.lapel * smoothstep(button, button + 0.07, y)
	# Rows, hem up: the hem turned up inside, the body, then the collar standing up round the
	# back of her neck and folding over (it tapers away into the lapels at the front). [height,
	# radius change, shade]
	var rows: Array = [[hem + 0.012, -0.004, 0.45], [hem + 0.001, -0.002, 0.6], [hem + 0.003, 0.0, 0.88]]
	for y in ys:
		if y > hem + 0.006:
			rows.append([y, 0.0, 1.0])
	rows.append_array([[NECK_TOP + COLLAR, 0.004, 0.85], [NECK_TOP + COLLAR - 0.007, 0.012, 0.95]])
	var grid: Array[PackedVector3Array] = []
	var centres := PackedVector3Array()
	var shades := PackedFloat32Array()
	for row: Array in rows:
		var y: float = row[0]
		var collar := y > NECK_TOP + 0.001
		var ry := minf(y, NECK_TOP)
		var a0: float = open.call(ry)
		var lw: float = lapel.call(ry)
		var la := minf(lw / maxf(_r_at(ys, radii, ry, a0), 0.05), (PI - a0) * 0.3)
		# Angles round: the lapel's 3 steps each side, the rest even.
		var angles := PackedFloat32Array()
		var inner := SIDES - 6
		for i in 4:
			angles.append(a0 + la * i / 3.0)
		for i in range(1, inner):
			angles.append(lerpf(a0 + la, TAU - a0 - la, float(i) / inner))
		for i in 4:
			angles.append(TAU - a0 - la + la * i / 3.0)
		var ring := PackedVector3Array()
		for i in angles.size():
			var a := angles[i]
			var r := _r_at(ys, radii, ry, a)
			var vy := y
			var edge := mini(i, angles.size() - 1 - i)
			if collar:
				var taper := smoothstep(0.0, 0.7, minf(a - a0, TAU - a0 - a))
				vy = NECK_TOP + (y - NECK_TOP) * taper
				r += float(row[1]) * taper
			else:
				r += float(row[1])
				# The lapels: turned back over the front, standing a little proud; the very
				# edge rolled.
				if la > 0.001 and edge <= 3:
					r += 0.0035 if edge > 0 else 0.002
			ring.append(Vector3(sin(a) * r, vy, _cz + cos(a) * r))
		grid.append(ring)
		centres.append(Vector3(0.0, ry, _cz))
		shades.append(row[2])
	g.sheet(grid, centres, shades, ID_JACKET, PART_BODY | PART_SHOULDER, false)
	# Shade the lapels (their own vertices: the first and last 4 of each ring) a touch darker,
	# and the edges more, as a crease.
	var w := SIDES + 1
	var base := g.v.size() - grid.size() * w
	for r in grid.size():
		for i in w:
			var edge := mini(i, w - 1 - i)
			if edge <= 3:
				var c := g.col[base + r * w + i]
				c.r *= 0.82 if edge == 0 or edge == 3 else 0.94
				g.col[base + r * w + i] = c
	# The button, just below the V.
	var by := button - 0.012
	var br := _r_at(ys, radii, by, 0.0) + 0.004
	var bc := Vector3(0.0, by, _cz + br)
	var path := PackedVector3Array()
	for i in 13:
		var a := TAU * i / 12.0
		path.append(bc + Vector3(cos(a) * 0.006, sin(a) * 0.006, 0.0))
	g.tube(path, 0.0022, 6, 0.9, ID_FRAME, PART_BODY)


## A sleeve on side "L" or "R": rings round the arm from inside the shoulder to sleeve_len.
func _sleeve(g: Geo, side: String) -> void:
	var L := _L
	var arm: Array[Vector3] = []
	arm.assign(_arm[side])
	var clav: Vector3 = _clav[side]
	var along: PackedFloat32Array = _arm_s[side]
	var bins: Dictionary = _arm_bins[side]
	var start := -(absf(arm[0].x) - YOKE_IN) / maxf(absf((arm[0] - clav).normalized().x), 0.3)
	var end: float = L.sleeve_len
	var n := maxi(3, ceili((end - start) / RING) + 1)
	var ss := PackedFloat32Array()
	var radii: Array[PackedFloat32Array] = []
	var frames: Array = []   # [centre, dir, u, w]
	var masks := PackedByteArray()
	for j in n:
		var s := lerpf(start, end, float(j) / (n - 1))
		ss.append(s)
		var at := _arm_at(clav, arm, s)
		var c := at[0]
		var d := at[1]
		var u := (Vector3.UP - d * d.dot(Vector3.UP)).normalized()
		var w := d.cross(u)
		frames.append([c, d, u, w])
		var yoke := s < YOKE_END
		masks.append(PART_BODY | PART_ARM if yoke else PART_ARM)
		var cand := PackedInt32Array()
		if yoke:
			for yb in range(floori((c.y - 0.09) / YBIN), floori((c.y + 0.09) / YBIN) + 1):
				cand.append_array(_ybin.get(yb, PackedInt32Array()))
		else:
			for bi in range(floori((s - 0.008) / ARM_BIN), floori((s + 0.008) / ARM_BIN) + 1):
				cand.append_array(bins.get(bi, PackedInt32Array()))
		var slab := PackedVector2Array()
		for i in cand:
			if yoke and not (_part[i] & (PART_BODY | PART_ARM)):
				continue
			if not yoke and absf(along[i] - s) > 0.008:
				continue
			var q := _pts[i] - c
			if absf(q.dot(d)) > 0.008:
				continue
			var p2 := Vector2(q.dot(w), q.dot(u))
			if p2.length() < (YOKE_R if yoke else 0.11):
				slab.append(p2)
		radii.append(_hull_radii(Geometry2D.convex_hull(slab), Vector2.ZERO, SLEEVE_SIDES) if slab.size() >= 3 else PackedFloat32Array())
	for j in n:
		if radii[j].is_empty():
			for d in range(1, n):
				if j + d < n and not radii[j + d].is_empty():
					radii[j] = radii[j + d].duplicate()
					break
				if j - d >= 0 and not radii[j - d].is_empty():
					radii[j] = radii[j - d].duplicate()
					break
	if radii[0].is_empty():
		return
	_straighten(ss, radii, 1.0)
	var ease: float = L.jacket_ease * 0.8
	# Rows, shoulder out: the body, then the cuff turned in. [index, radius change, shade]
	var rows: Array = []
	for j in n:
		rows.append([j, ease, 1.0 if j < n - 2 else 0.85])
	rows.append_array([[n - 1, ease - 0.003, 0.6, -0.002], [n - 1, ease - 0.004, 0.45, -0.014]])
	var grid: Array[PackedVector3Array] = []
	var centres := PackedVector3Array()
	var shades := PackedFloat32Array()
	for row: Array in rows:
		var j: int = row[0]
		var f: Array = frames[j]
		var c: Vector3 = f[0] + (f[1] as Vector3) * (float(row[3]) if row.size() > 3 else 0.0)
		var ring := PackedVector3Array()
		for i in SLEEVE_SIDES + 1:
			var k := i % SLEEVE_SIDES
			var a := TAU * k / SLEEVE_SIDES
			var r: float = radii[j][k] + float(row[1])
			ring.append(c + ((f[3] as Vector3) * sin(a) + (f[2] as Vector3) * cos(a)) * r)
		grid.append(ring)
		centres.append(c)
		shades.append(row[2])
	var row_masks := PackedByteArray()
	for row: Array in rows:
		row_masks.append(masks[row[0]])
	g.sheet(grid, centres, shades, ID_JACKET, PART_ARM, true, row_masks)


## The glasses: two rims, a bridge and the temples back over her ears (the frame into g), and
## the lenses (into lens). All on her head bone.
func _glasses(g: Geo, lens: Geo) -> void:
	var L := _L
	var w: float = L.lens_w
	var h: float = L.lens_h
	var yc: float = 1.712 + L.glasses_up
	var z0: float = 0.089 + L.glasses_fwd
	var rim: float = L.rim
	var front := func(x: float) -> float:
		return z0 - 1.6 * x * x   # wrapped a little round her face
	for side: float in [1.0, -1.0]:
		var cx: float = side * L.lens_apart / 2.0
		var outline := PackedVector3Array()
		var inner := PackedVector3Array()
		for i in 33:
			var a := TAU * (i % 32) / 32.0
			var ca := cos(a)
			var sa := sin(a)
			var ox := signf(ca) * pow(absf(ca), 0.6) * w / 2.0
			var oy := signf(sa) * pow(absf(sa), 0.6) * h / 2.0
			# Cat-eye: the outer top corner swept up and out.
			var outward := maxf(0.0, ox * side / (w / 2.0))
			if oy > 0.0:
				oy += L.cat_eye * 0.009 * outward * outward * (oy / (h / 2.0))
				ox += side * L.cat_eye * 0.003 * outward * (oy / (h / 2.0))
			var x := cx + ox
			outline.append(Vector3(x, yc + oy, front.call(x)))
			var shrink := 1.0 - rim / minf(w, h) * 1.2
			var xi := cx + ox * shrink
			inner.append(Vector3(xi, yc + oy * shrink, front.call(xi) - 0.0005))
		g.tube(outline, rim, 6, 1.0, ID_FRAME, 0)
		# The lens: a fan.
		var c := lens.add(Vector3(cx, yc, front.call(cx) - 0.0005), Vector3.BACK, Vector2.ZERO, 1.0, 0.0, 0)
		var first := lens.v.size()
		for p in inner:
			lens.add(p, Vector3.BACK, Vector2.ZERO, 1.0, 0.0, 0)
		for i in 32:
			lens.tri(c, first + i, first + i + 1)
		# The temple: from the rim's outer edge back along the side of her head, then down
		# behind the ear.
		var hx: float = cx + side * (w / 2.0 + rim * 0.5)
		var hy: float = yc + h * 0.28
		var temple := PackedVector3Array([Vector3(hx, hy, front.call(hx)), Vector3(hx + side * 0.004, hy, front.call(hx) - 0.008)])
		var z: float = front.call(hx) - 0.02
		while z > -0.055:
			var hw := _head_width(hy, z)
			temple.append(Vector3(side * maxf(absf(hx) + 0.004, hw + 0.005), hy - maxf(0.0, 0.03 - z) * 0.05, z))
			z -= 0.012
		var last := temple[-1]
		temple.append(last + Vector3(-side * 0.003, -0.012, -0.01))
		temple.append(last + Vector3(-side * 0.007, -0.03, -0.008))
		g.tube(temple, rim * 0.9, 5, 0.9, ID_FRAME, 0)
	# The bridge: an arch over her nose between the lenses' inner tops.
	var bx: float = L.lens_apart / 2.0 - w / 2.0 * 0.95
	var by := yc + h * 0.2
	var bridge := PackedVector3Array()
	for i in 7:
		var t := float(i) / 6.0
		var x := lerpf(-bx, bx, t)
		bridge.append(Vector3(x, by + sin(t * PI) * 0.004, front.call(x) + sin(t * PI) * 0.002))
	g.tube(bridge, rim * 0.85, 5, 1.0, ID_FRAME, 0)


## How far the side of her head reaches (|x|) at height y and depth z.
func _head_width(y: float, z: float) -> float:
	var best := 0.06
	for yb in range(floori((y - 0.012) / YBIN), floori((y + 0.012) / YBIN) + 1):
		if not _ybin.has(yb):
			continue
		for i: int in _ybin[yb]:
			if _part[i] & PART_HEAD and absf(_pts[i].z - z) < 0.008:
				best = maxf(best, absf(_pts[i].x))
	return best


## The finished mesh: each vertex skinned like the nearest few of her skin's vertices in its
## parts (or to her head bone).
func _commit(g: Geo) -> Array:
	if g.idx.is_empty():
		return []
	var vb := PackedInt32Array()
	var vw := PackedFloat32Array()
	vb.resize(g.v.size() * 4)
	vw.resize(g.v.size() * 4)
	for i in g.v.size():
		if g.mask[i] == 0:
			vb[i * 4] = _head_bind
			vw[i * 4] = 1.0
			continue
		var acc := _weights_near(g.v[i], g.mask[i])
		var keys := acc.keys()
		keys.sort_custom(func(a: int, b: int) -> bool: return acc[a] > acc[b])
		var sum := 0.0
		for k in mini(4, keys.size()):
			sum += acc[keys[k]]
		for k in mini(4, keys.size()):
			vb[i * 4 + k] = keys[k]
			vw[i * 4 + k] = acc[keys[k]] / sum
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = g.v
	arr[Mesh.ARRAY_NORMAL] = g.n
	arr[Mesh.ARRAY_TEX_UV] = g.uv
	arr[Mesh.ARRAY_COLOR] = g.col
	arr[Mesh.ARRAY_BONES] = vb
	arr[Mesh.ARRAY_WEIGHTS] = vw
	arr[Mesh.ARRAY_INDEX] = g.idx
	return arr


## Bone -> weight, blended from the K_NEAR skin vertices in mask nearest p (closer ones count
## more).
func _weights_near(p: Vector3, mask: int) -> Dictionary:
	var c := Vector3i(floori(p.x / CELL), floori(p.y / CELL), floori(p.z / CELL))
	var best_i := PackedInt32Array()
	var best_d := PackedFloat32Array()
	for reach in [1, 2, 4]:
		best_i.clear()
		best_d.clear()
		for dx in range(-reach, reach + 1):
			for dy in range(-reach, reach + 1):
				for dz in range(-reach, reach + 1):
					var cell := c + Vector3i(dx, dy, dz)
					if not _grid.has(cell):
						continue
					for i: int in _grid[cell]:
						if not (_part[i] & mask):
							continue
						var d := p.distance_squared_to(_pts[i])
						if best_d.size() < K_NEAR or d < best_d[-1]:
							var at := best_d.bsearch(d)
							best_d.insert(at, d)
							best_i.insert(at, i)
							if best_d.size() > K_NEAR:
								best_d.resize(K_NEAR)
								best_i.resize(K_NEAR)
		if best_d.size() == K_NEAR:
			break
	var acc := {}
	for n in best_i.size():
		var f := 1.0 / (best_d[n] + 1e-6)
		var i := best_i[n]
		for k in 4:
			var wgt := _vw[i * 4 + k]
			if wgt > 0.0:
				var b := _vb[i * 4 + k]
				acc[b] = acc.get(b, 0.0) + wgt * f
	if acc.is_empty():
		acc[_head_bind] = 1.0
	return acc
