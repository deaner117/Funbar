extends Node
## The secret room guest's clothes (secret_guest.gd makes it): a fitted long-sleeved shirt, a
## miniskirt and glasses. All of it is built in code round her own body and skinned to her own
## skeleton, so it moves with her through her clip and through any pose or animation added
## later, with no work of its own per frame.
##
## The fabric is sheer: how see-through each garment is and how open its net is (a diamond
## mesh, from none to fishnet) are on the Tune page, as are every size and colour.
##
## How it fits:
## - The shirt is her own skin, lifted off it: the triangles of her body and arm meshes (and
##   her head's, at the base of her neck), cut cleanly along its hem, neckline (and "on the
##   shoulders" line) and cuffs, moved out along their normals by its ease. Each
##   of its vertices keeps the bones and weights of the skin under it, so it follows her exactly.
##   "Shirt: stretch" pulls it straight across the hollows (between and under her breasts, down
##   her spine) instead of into them, toward her convex outline at each height.
## - The skirt is rings of fabric. At each height a ring follows the convex outline of her hips
##   and legs plus an ease, and up and down each side it runs straight between her fullest
##   points; it flares toward its hem. Each vertex is skinned like the nearest few vertices of
##   her skin (K_NEAR of them, closer ones counting more), so it swings with both thighs.
## - The glasses follow her head bone alone, their temples fitted along the sides of her head.
##   Their lenses' shape (square to round), how far the frame goes round them (none to all the
##   way) and their size and place are on the Tune page.
##
## Settings: every number in look, on the menu's Tune page under "Guest outfit" (see TUNE). The
## colours, see-through and net change at once; the shapes refit on a worker thread and swap in
## when done. "Shirt", "Skirt" and "Glasses" at 0 leave that piece off. Keep the Tune entries
## (unlike other tuned values, these stay on the page): the owner is still changing her outfits.
##
## Outfits: she has OUTFIT_NAMES.size() of them. The first is look as written here, each other
## one OTHER_OUTFITS' changes on it. worn is the one she has on (wear(); the secret bottle in
## the cellar, secret_room.gd, steps through them for everyone); the Tune rows show and change
## that one. Every change to them is saved on this headset (SAVED: each outfit's settings that
## differ from the project's, so a project change to the rest still comes through), so the owner
## can set the outfits up on the headset; to make them everyone's, copy them from the headset's
## file into look and OTHER_OUTFITS. "Outfit back to the project's" drops the worn one's saved
## changes. Which one she wears isn't saved: she starts in the first.
##
## Cost: 4 draw calls: the shirt and skirt in one see-through mesh, drawn twice (its inside, then
## its outside: mostly one layer of blending over her, as the inside is mostly behind her), the
## glasses' frame, and their lenses (faint, see-through).
## About 9,000 triangles, skinned on the GPU with the rest of her; a refit takes about 0.2 s
## on a worker thread (PC).

const Kit := preload("res://src/core/kit.gd")

## Every setting (bind-pose metres, her mesh's own frame: y up from her soles, +z her front).
var look := {
	"shirt": 1.0,
	"shirt_hem": 1.28,       # (below skirt_top: tucked in; above: cropped)
	"neck_depth": 0.12,      # how far the neckline dips in front, from the base of her neck
	"neck_width": 0.11,      # the neckline's half-width
	"neck_round": 0.4,       # 0 a V, 1 a scoop
	"shoulders": 0.82,       # how far up her shoulders its top comes: 1 all the way to her neck, 0 down by her armpits
	"sleeve_len": 0.38,      # shoulder to cuff (the wrist is at about 0.52)
	"shirt_ease": 0.003,     # how far it stands off her skin
	"shirt_stretch": 1.0,    # 0 into every hollow, 1 straight across them
	"shirt_opacity": 1.0,
	"shirt_net": 0.0,        # 0 solid fabric, toward 1 a net that's mostly holes
	"shirt_h": 0.59, "shirt_s": 0.85, "shirt_v": 0.65,
	"skirt": 1.0,
	"skirt_top": 1.16,       # the waistband's top
	"skirt_len": 0.405,      # waistband to hem
	"skirt_flare": 0.005,    # extra width at the hem (A-line)
	"skirt_ease": 0.004,
	"skirt_opacity": 1.0,
	"skirt_net": 0.0,
	"skirt_h": 0.0, "skirt_s": 1.0, "skirt_v": 0.1,
	"net_size": 125.0,       # net cells per metre (both garments)
	"glasses": 1.0,
	"lens_w": 0.049,
	"lens_h": 0.049,
	"lens_apart": 0.069,     # between the lenses' centres
	"lens_round": 1.0,       # 0 square, 1 oval
	"rim_cover": 1.0,        # how far round the lenses the frame goes: 1 all round, 0.5 the top half, 0 rimless
	"cat_eye": 0.0,          # how far the outer top corners sweep up
	"glasses_up": -0.006,
	"glasses_fwd": -0.005,
	"rim": 0.001,            # the frame's thickness (radius)
	"frame_h": 0.05, "frame_s": 0.53, "frame_v": 0.63,
	"lens_alpha": 0.1,
}
## Her other outfits: what each changes from the first (look). The owner set all three up on the
## headset (2026-12-10): a red off-the-shoulder top with short sleeves and a red skirt, no
## glasses, and a black net top over a sheer white skirt.
const OTHER_OUTFITS := [
	{"shirt_hem": 1.1, "neck_depth": 0.16, "neck_width": 0.095, "neck_round": 0.5, "shoulders": 0.08,
		"sleeve_len": 0.1, "shirt_ease": 0.005, "shirt_stretch": 0.05,
		"shirt_h": 1.0, "shirt_s": 0.75, "shirt_v": 0.45,
		"skirt_top": 1.225, "skirt_len": 0.38, "skirt_flare": 0.035,
		"skirt_h": 1.0, "skirt_s": 0.75, "skirt_v": 0.4, "net_size": 180.0, "glasses": 0.0},
	{"shirt_hem": 1.335, "neck_depth": 0.09, "neck_width": 0.14, "neck_round": 1.0, "sleeve_len": 0.51,
		"shirt_stretch": 0.9, "shirt_opacity": 0.86, "shirt_net": 0.4, "shirt_h": 0.0, "shirt_s": 0.0, "shirt_v": 0.04,
		"skirt_top": 1.18, "skirt_len": 0.3, "skirt_flare": 0.04, "skirt_opacity": 0.38, "skirt_net": 0.3,
		"skirt_s": 0.0, "skirt_v": 0.92, "net_size": 190.0,
		"lens_round": 0.4, "rim_cover": 0.5, "frame_h": 0.0, "frame_s": 0.95, "frame_v": 0.65, "lens_alpha": 0.2},
]
const OUTFIT_NAMES := ["First outfit", "Second outfit", "Third outfit"]
## The owner's changes to the outfits, on this headset: [{key: value}...], one per outfit.
const SAVED := "user://guest_outfits.json"
## The Tune page's entries: [key, label, low, high, step].
const TUNE := [
	["shirt", "Shirt (0 off, 1 on)", 0.0, 1.0, 1.0],
	["shirt_opacity", "Shirt: opacity (0 clear)", 0.0, 1.0, 0.02],
	["shirt_net", "Shirt: net holes", 0.0, 0.95, 0.02],
	["shirt_hem", "Shirt: hem height (m)", 0.95, 1.35, 0.005],
	["neck_depth", "Shirt: neckline depth (m)", 0.0, 0.25, 0.005],
	["neck_width", "Shirt: neckline width (m)", 0.03, 0.14, 0.005],
	["neck_round", "Shirt: neckline (0 V, 1 scoop)", 0.0, 1.0, 0.05],
	["shoulders", "Shirt: on the shoulders (1 to neck, 0 armpits)", 0.0, 1.0, 0.02],
	["sleeve_len", "Shirt: sleeve length (m)", 0.0, 0.52, 0.01],
	["shirt_ease", "Shirt: ease (m)", 0.001, 0.02, 0.001],
	["shirt_stretch", "Shirt: stretch over hollows", 0.0, 1.0, 0.05],
	["shirt_h", "Shirt: hue", 0.0, 1.0, 0.01],
	["shirt_s", "Shirt: saturation", 0.0, 1.0, 0.01],
	["shirt_v", "Shirt: brightness", 0.0, 1.0, 0.01],
	["skirt", "Skirt (0 off, 1 on)", 0.0, 1.0, 1.0],
	["skirt_opacity", "Skirt: opacity (0 clear)", 0.0, 1.0, 0.02],
	["skirt_net", "Skirt: net holes", 0.0, 0.95, 0.02],
	["skirt_top", "Skirt: waistband height (m)", 0.98, 1.28, 0.005],
	["skirt_len", "Skirt: length (m)", 0.12, 0.6, 0.005],
	["skirt_flare", "Skirt: flare at hem (m)", -0.03, 0.15, 0.005],
	["skirt_ease", "Skirt: ease (m)", 0.0, 0.03, 0.001],
	["skirt_h", "Skirt: hue", 0.0, 1.0, 0.01],
	["skirt_s", "Skirt: saturation", 0.0, 1.0, 0.01],
	["skirt_v", "Skirt: brightness", 0.0, 1.0, 0.01],
	["net_size", "Net: cells per metre", 15.0, 250.0, 5.0],
	["glasses", "Glasses (0 off, 1 on)", 0.0, 1.0, 1.0],
	["lens_round", "Glasses: roundness (0 square)", 0.0, 1.0, 0.05],
	["rim_cover", "Glasses: frame round lens (1 all)", 0.0, 1.0, 0.05],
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
## Settings that only change the materials (no refit).
const COLOUR_KEYS := ["shirt_h", "shirt_s", "shirt_v", "shirt_opacity", "shirt_net",
	"skirt_h", "skirt_s", "skirt_v", "skirt_opacity", "skirt_net", "net_size",
	"frame_h", "frame_s", "frame_v", "lens_alpha"]

## Her meshes, by what they cover (a bit each, so the cloth can say whose skin it follows).
const PART_BODY := 1
const PART_ARM := 2
const PART_LEG := 4
const PART_UNDER := 8
const PART_HEAD := 16
const PARTS := {"Std_Skin_Body": PART_BODY, "Std_Skin_Arm": PART_ARM, "Std_Skin_Leg": PART_LEG,
	"Underwear_Bottoms": PART_UNDER, "Std_Skin_Head": PART_HEAD}
## A vertex that carries its own bones and weights (the shirt's).
const OWN_WEIGHTS := 255
## The skirt is skinned like the nearest this many vertices of her skin.
const K_NEAR := 6
## The outline is measured at this many angles round her (0: her front, +z; then toward +x).
const COLS := 96
## Vertices round the skirt.
const SIDES := 48
## Ring spacing up and down (m).
const RING := 0.015
## The neckline: its height at the back of her neck and its top in front (before it dips).
const NECK_TOP := 1.555
const NECK_FRONT := 1.535
## Her head's mesh comes down to the base of her neck: the shirt can cover it below this.
const NECK_MESH := 1.575
## Her neck's middle (z, m): the neckline's front is what faces ahead from it.
const NECK_Z := -0.005
## Out past NECK_R (m) from the middle of her neck the neckline's back height climbs NECK_RISE m
## a metre, up over the backs of her shoulders.
const NECK_R := 0.065
const NECK_RISE := 2.0
## "Shirt: stretch" fades out up to here (m), below the tops of her shoulders.
const STRETCH_TOP := 1.47
## Off the shoulders ("shoulders" below 1): its top comes down from OFF_TOP, over the tops of
## her shoulders, to her armpits (ARMPIT, m up), level across her chest and back; round each upper arm it runs from her armpit up to the top of her
## arm SH_RING out from her shoulder joint (as if her arm's rings were heights, SH_TOP at the
## joint down to ARMPIT there).
const ARMPIT := 1.435
const SH_TOP := 1.55
const SH_RING := 0.08
const OFF_TOP := 1.6
## The net's pattern runs round her body at about this radius (m; how a shirt's angle round
## her turns into metres), and round her arms at ARM_R.
const BODY_R := 0.16
const ARM_R := 0.045
## Which garment a vertex is (the vertex colour's green); its shading is the red.
const ID_SKIRT := 0.0
const ID_SHIRT := 0.5
## The see-through things draw in this order (render_priority): the outfit's inside, her lace,
## then the outfit (outside) and the lenses, then her hair and lashes (secret_guest.gd sets
## hers). The inside first, so the outside goes over it (there's no depth between them) and the
## lace shows inside the skirt.
const INSIDE_PRIORITY := -1
const UNDER_PRIORITY := 0
const CLOTH_PRIORITY := 1
const OVER_PRIORITY := 2

const CLOTH_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque;

uniform vec3 skirt_col : source_color;
uniform vec3 shirt_col : source_color;
uniform float skirt_alpha = 1.0;
uniform float shirt_alpha = 1.0;
uniform float skirt_net = 0.0;
uniform float shirt_net = 0.0;
uniform float net_size = 70.0;
uniform sampler2D weave : filter_linear_mipmap, repeat_enable;

void fragment() {
	bool skirt = COLOR.g < 0.25;
	float hole = skirt ? skirt_net : shirt_net;
	// A diamond net (UV is in metres): in each cell a hole of hole times its size.
	vec2 q = UV * net_size;
	q = vec2(q.x + q.y, q.x - q.y) * 0.70710678;
	vec2 cell = abs(fract(q) - 0.5) * 2.0;
	float d = max(cell.x, cell.y);
	float aa = fwidth(d);
	float open = hole > 0.001 ? 1.0 - smoothstep(hole - aa, hole + aa, d) : 0.0;
	// Further off, where a cell is a pixel or two, its average (no shimmer).
	open = mix(open, hole * hole, smoothstep(0.25, 0.6, aa));
	float w = texture(weave, UV * 9.0).r * 0.6 + texture(weave, UV * 31.0).r * 0.4;
	ALBEDO = (skirt ? skirt_col : shirt_col) * (0.85 + 0.2 * w) * COLOR.r;
#ifdef INSIDE
	ALBEDO *= 0.75;   // (the inside: in her shade)
#endif
	ALPHA = (skirt ? skirt_alpha : shirt_alpha) * (1.0 - open);
	ROUGHNESS = 0.75;
	METALLIC = 0.0;
}
"""

var main: Node
var _sk: Skeleton3D
var _skin: Skin
var _cloth: MeshInstance3D
var _frame: MeshInstance3D
var _lens: MeshInstance3D
var _cloth_mat: ShaderMaterial
var _inside_mat: ShaderMaterial   # the same, its inside faces (_cloth_mat's next pass)
var _frame_mat: StandardMaterial3D
var _lens_mat: StandardMaterial3D
var _dirty := false
var _task := -1        # the worker fitting the clothes (-1: none)
var _L := {}           # the settings it's fitting to (a copy of look, taken as it starts)
var _out: Array = []   # what it made: the cloth's, the frame's and the lenses' mesh arrays
## Every outfit's settings (look is the worn one's), and the project's (without saved changes).
var outfits: Array[Dictionary] = []
var _project: Array[Dictionary] = []
var worn := 0
## Called with the outfit's number when it's changed from the Tune page (secret_room.gd tells
## everyone).
var on_worn: Callable
var _save_in := -1.0   # seconds till the changes are saved (-1: nothing to save)

# Her skin, every vertex of the meshes in PARTS (bind pose): position, normal, which part, its
# 4 bones and weights, and (arm vertices) how far along the arm it is.
var _pts := PackedVector3Array()
var _nrm := PackedVector3Array()
var _part := PackedByteArray()
var _vb := PackedInt32Array()
var _vw := PackedFloat32Array()
var _along := PackedFloat32Array()
var _tris := PackedInt32Array()   # her body's and arms' triangles (into _pts)
var _grid := {}        # Vector3i cell -> PackedInt32Array (for the nearest vertices)
const CELL := 0.02
var _ybin := {}        # int (y / 5 mm) -> PackedInt32Array (for outlines at a height)
const YBIN := 0.005
var _cz := 0.0         # the depth her rings are centred on (x is 0)
var _head_bind := -1
var _arm := {}         # "L"/"R" -> [shoulder, elbow, wrist] (bind pose)


## Dresses the model: sk is her skeleton, body her body mesh (its skin is shared by all her
## meshes). The fitting runs on a worker thread and the clothes appear when it's done (a frame
## or so), or before this returns if now.
func setup(sk: Skeleton3D, body: MeshInstance3D, now := false) -> void:
	set_process(false)
	_sk = sk
	_skin = body.skin
	_load_outfits()
	_read_body()
	_cloth = _instance("Outfit")
	_frame = _instance("OutfitFrame")
	_lens = _instance("OutfitLenses")
	var sh := Shader.new()
	sh.code = CLOTH_SHADER
	_cloth_mat = ShaderMaterial.new()
	_cloth_mat.shader = sh
	_cloth_mat.set_shader_parameter("weave", Kit.tex("fabric"))
	_cloth_mat.render_priority = CLOTH_PRIORITY
	# Its inside (seen down her neckline, up her hem, into a sleeve): back faces, a pass of its own
	# drawn first and a little darker.
	var ish := Shader.new()
	ish.code = CLOTH_SHADER.replace("cull_back", "cull_front").replace("shader_type spatial;", "shader_type spatial;
#define INSIDE")
	_inside_mat = ShaderMaterial.new()
	_inside_mat.shader = ish
	_inside_mat.set_shader_parameter("weave", Kit.tex("fabric"))
	_inside_mat.render_priority = INSIDE_PRIORITY
	_cloth_mat.next_pass = _inside_mat
	_cloth.material_override = _cloth_mat
	_frame_mat = StandardMaterial3D.new()
	_frame_mat.roughness = 0.3
	_frame.material_override = _frame_mat
	_lens_mat = StandardMaterial3D.new()
	_lens_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lens_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_lens_mat.roughness = 0.08
	_lens_mat.render_priority = CLOTH_PRIORITY
	_lens.material_override = _lens_mat
	_colours()
	_rebuild(now)
	if main != null and main.get("tune") != null:
		main.tune.add_choice("Guest outfit", "Outfit (she wears it; the rows below change it)", self, "wearing",
			PackedStringArray(OUTFIT_NAMES))
		main.tune.add_action("Guest outfit", "Outfit back to the project's (drops your changes to it)", self,
			"reset_outfit", [], "Reset")
		for t: Array in TUNE:
			main.tune.add("Guest outfit", t[1], self, t[0], t[2], t[3], t[4])


## Her outfits: the project's (look as written, then OTHER_OUTFITS on it), with this headset's
## saved changes on them; she wears the first.
func _load_outfits() -> void:
	_project.clear()
	outfits.clear()
	var saved: Variant = null
	if FileAccess.file_exists(SAVED):
		saved = JSON.parse_string(FileAccess.get_file_as_string(SAVED))
	for i in OUTFIT_NAMES.size():
		var p: Dictionary = look.duplicate()
		if i > 0:
			p.merge(OTHER_OUTFITS[i - 1], true)
		_project.append(p)
		var o: Dictionary = p.duplicate()
		if saved is Array and i < (saved as Array).size() and saved[i] is Dictionary:
			for k: String in saved[i]:
				if o.has(k):
					o[k] = float(saved[i][k])
		outfits.append(o)
	worn = 0
	look = outfits[0]


## Puts outfit i on her (refitting as any change does).
func wear(i: int) -> void:
	i = posmod(i, outfits.size())
	if i == worn and is_same(look, outfits[i]):
		return
	worn = i
	look = outfits[i]
	if _cloth_mat != null:
		_colours()
		_dirty = true
		set_process(true)


## Drops this headset's changes to the outfit she wears.
func reset_outfit() -> void:
	outfits[worn].merge(_project[worn], true)
	if _cloth_mat != null:
		_colours()
		_dirty = true
	_save_in = 0.0
	set_process(true)
	print("Guest outfit: %s back to the project's" % OUTFIT_NAMES[worn])


## Saves each outfit's settings that differ from the project's.
func _save_outfits() -> void:
	var out := []
	for i in outfits.size():
		var d := {}
		for k: String in outfits[i]:
			if not is_equal_approx(float(outfits[i][k]), float(_project[i][k])):
				d[k] = outfits[i][k]
		out.append(d)
	var f := FileAccess.open(SAVED, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out))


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
	if property == &"wearing":   # (the Tune row's; worn itself is a var, so set() wouldn't come here)
		return float(worn)
	if look.has(String(property)):
		return look[String(property)]
	return null


func _set(property: StringName, value: Variant) -> bool:
	if property == &"wearing":
		var i := roundi(float(value))
		if i != worn:
			wear(i)
			if on_worn.is_valid():
				on_worn.call(worn)
		return true
	var key := String(property)
	if not look.has(key):
		return false
	look[key] = float(value)
	_save_in = 1.0
	set_process(true)
	if key in COLOUR_KEYS:
		_colours()
	else:
		_dirty = true
		set_process(true)
	return true


func _process(delta: float) -> void:
	if _save_in >= 0.0:
		_save_in -= delta
		if _save_in < 0.0:
			_save_outfits()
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
	if _save_in < 0.0:
		set_process(false)


func _exit_tree() -> void:
	if _save_in >= 0.0:
		_save_outfits()
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _colours() -> void:
	var L := look
	for m: ShaderMaterial in [_cloth_mat, _inside_mat]:
		m.set_shader_parameter("shirt_col", Color.from_hsv(L.shirt_h, L.shirt_s, L.shirt_v))
		m.set_shader_parameter("skirt_col", Color.from_hsv(L.skirt_h, L.skirt_s, L.skirt_v))
		m.set_shader_parameter("shirt_alpha", L.shirt_opacity)
		m.set_shader_parameter("skirt_alpha", L.skirt_opacity)
		m.set_shader_parameter("shirt_net", L.shirt_net)
		m.set_shader_parameter("skirt_net", L.skirt_net)
		m.set_shader_parameter("net_size", L.net_size)
	_frame_mat.albedo_color = Color.from_hsv(L.frame_h, L.frame_s, L.frame_v)
	_lens_mat.albedo_color = Color(0.75, 0.8, 0.85, L.lens_alpha)


# ---------------------------------------------------------------- her body

func _read_body() -> void:
	for mi: MeshInstance3D in _sk.find_children("*", "MeshInstance3D", false, false):
		var m: Material = mi.mesh.surface_get_material(0) if mi.mesh != null else null
		if m == null or not PARTS.has(m.resource_name) or mi.skin != _skin:
			continue
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var b: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var per := b.size() / v.size()
		var part: int = PARTS[m.resource_name]
		var base := _pts.size()
		for i in v.size():
			_pts.append(v[i])
			_nrm.append(nr[i])
			_part.append(part)
			for k in 4:
				_vb.append(b[i * per + k] if k < per else 0)
				_vw.append(w[i * per + k] if k < per else 0.0)
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if part == PART_BODY or part == PART_ARM:
			for i in ix:
				_tris.append(base + i)
		elif part == PART_HEAD:
			# The base of her neck and the tops of her shoulders by it are her head's mesh.
			for k in range(0, ix.size(), 3):
				# (Any that reach below: some of its big triangles there run on up her neck.)
				if minf(v[ix[k]].y, minf(v[ix[k + 1]].y, v[ix[k + 2]].y)) < NECK_MESH:
					for e in 3:
						_tris.append(base + ix[k + e])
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
	_along.resize(_pts.size())
	_along.fill(-1.0)
	for s: String in ["L", "R"]:
		var pts: Array[Vector3] = []
		for bone: String in ["Upperarm", "Forearm", "Hand"]:
			pts.append(_skin.get_bind_pose(_bind("CC_Base_%s_%s" % [s, bone])).affine_inverse().origin)
		_arm[s] = pts
		for i in _pts.size():
			if _part[i] == PART_ARM and signf(_pts[i].x) == (1.0 if s == "L" else -1.0):
				_along[i] = _along_arm(pts, _pts[i])


## The skin's bind index for a bone (its name without the model's numeric suffix).
func _bind(bone: String) -> int:
	for i in _skin.get_bind_count():
		var n := str(_skin.get_bind_name(i))
		var u := n.rfind("_")
		if n == bone or (u > 0 and n.substr(0, u) == bone and n.substr(u + 1).is_valid_int()):
			return i
	push_warning("Guest outfit: no bone %s" % bone)
	return 0


## How far along the arm (shoulder, elbow, wrist) p's nearest point is (m from the shoulder;
## past the wrist, on into the hand).
static func _along_arm(arm: Array[Vector3], p: Vector3) -> float:
	var best := INF
	var out := 0.0
	var start := 0.0
	for k in 2:
		var a := arm[k]
		var b := arm[k + 1]
		# (Before her shoulder joint too, less than 0: her arm's mesh reaches over her shoulder.)
		var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), -1.0 if k == 0 else 0.0, 1.0 if k == 0 else 4.0)
		var d := p.distance_squared_to(a.lerp(b, t))
		if d < best:
			best = d
			out = start + t * a.distance_to(b)
		start += a.distance_to(b)
	return out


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
## follows (0: her head bone alone; OWN_WEIGHTS: the bones and weights given with it).
class Geo:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var mask := PackedByteArray()
	var eb := PackedInt32Array()     # 4 per vertex, for OWN_WEIGHTS
	var ew := PackedFloat32Array()
	var idx := PackedInt32Array()

	func add(p: Vector3, nrm: Vector3, t: Vector2, shade: float, id: float, m: int) -> int:
		v.append(p)
		n.append(nrm)
		uv.append(t)
		col.append(Color(shade, id, 0.0))
		mask.append(m)
		eb.append_array([0, 0, 0, 0])
		ew.append_array([0.0, 0.0, 0.0, 0.0])
		return v.size() - 1

	func add_weighted(p: Vector3, nrm: Vector3, t: Vector2, shade: float, id: float, bones: PackedInt32Array, weights: PackedFloat32Array) -> int:
		var i := add(p, nrm, t, shade, id, OWN_WEIGHTS)
		for k in 4:
			eb[i * 4 + k] = bones[k]
			ew[i * 4 + k] = weights[k]
		return i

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
			id: float, m: int, closed: bool) -> void:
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
				add(p, nrm, Vector2(udist, vdist), shades[r], id, m)
		for r in rows.size() - 1:
			for i in w - 1:
				var a := base + r * w + i
				tri(a, a + 1, a + w + 1)
				tri(a, a + w + 1, a + w)

	## A tube along path (open, or closed if its last point is its first), of radius r.
	func tube(path: PackedVector3Array, r: float, sides: int, shade: float, id: float, m: int) -> void:
		if path.size() < 2:
			return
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
	var cloth := Geo.new()
	# (The shirt first: drawn in order, the skirt then blends over its tucked-in hem.)
	if L.shirt > 0.5:
		_shirt(cloth)
	if L.skirt > 0.5:
		_skirt(cloth)
	var frame := Geo.new()
	var lens := Geo.new()
	if L.glasses > 0.5:
		_glasses(frame, lens)
	_out = [_commit(cloth), _commit(frame), _commit(lens)]


func _apply() -> void:
	_cloth.mesh = _mesh(_out[0])
	_frame.mesh = _mesh(_out[1])
	_lens.mesh = _mesh(_out[2])
	_out = []


static func _mesh(arr: Array) -> ArrayMesh:
	if arr.is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


## The shirt: her body's and arms' skin inside its hem, neckline and cuffs, lifted off by the
## ease (and, by stretch, straightened across her hollows), each vertex keeping her skin's
## weights there.
func _shirt(g: Geo) -> void:
	var L := _L
	var hem: float = L.shirt_hem
	var t := _table(hem - 0.03, NECK_TOP, PART_BODY | PART_HEAD)
	var ys: PackedFloat32Array = t[0]
	var radii: Array[PackedFloat32Array] = []
	radii.assign(t[1])
	_straighten(ys, radii, 1.0)
	# The net's rows run up her body by the length of her outline from its hem, not by height:
	# over the tops of her shoulders, nearly level, height hardly changes and its cells smeared.
	var arcs: Array[PackedFloat32Array] = []
	for j in ys.size():
		var row := PackedFloat32Array()
		row.resize(COLS)
		for k in COLS:
			row[k] = ys[0] if j == 0 else arcs[j - 1][k] + Vector2(ys[j] - ys[j - 1], radii[j][k] - radii[j - 1][k]).length()
		arcs.append(row)
	var off_y := lerpf(ARMPIT, OFF_TOP, L.shoulders) if L.shoulders < 0.999 else INF
	var n := _pts.size()
	var pos := PackedVector3Array()
	pos.resize(n)
	var inside := PackedFloat32Array()   # > 0 inside the shirt
	inside.resize(n)
	var uvs := PackedVector2Array()
	uvs.resize(n)
	var used := PackedByteArray()
	used.resize(n)
	for i in _tris:
		used[i] = 1
	var p_round := lerpf(1.0, 3.0, L.neck_round)
	for i in n:
		if used[i] == 0:
			continue
		var p := _pts[i]
		var dz := p.z - _cz
		# The neckline: low in front (a V or a scoop), up at the back of her neck. (Her arms'
		# mesh reaches up over her shoulders, so it's cut there too.)
		# (Only on the front of her, seen from her neck: over her shoulders it comes up to her neck.)
		var front := 1.0 - smoothstep(deg_to_rad(55.0), deg_to_rad(85.0), atan2(absf(p.x), p.z - NECK_Z))
		var dip: float = L.neck_depth * (1.0 - pow(clampf(absf(p.x) / L.neck_width, 0.0, 1.0), p_round))
		# (At the back and over her shoulders, NECK_TOP only round her neck: the backs of her
		# shoulders are higher than that.)
		var round_neck := NECK_TOP + maxf(Vector2(p.x, p.z - NECK_Z).length() - NECK_R, 0.0) * NECK_RISE
		var neck := lerpf(round_neck, NECK_FRONT - dip, front) - p.y
		# Off the shoulders (see ARMPIT).
		var h := p.y
		if _part[i] & PART_ARM:
			h = minf(h, lerpf(SH_TOP, ARMPIT, _along[i] / SH_RING))
		neck = minf(neck, off_y - h)
		if _part[i] & PART_ARM:
			inside[i] = minf(L.sleeve_len - _along[i], neck)
			uvs[i] = _arm_uv(i)
		else:
			# Straightened toward her outline at this height.
			var r := Vector2(p.x, dz).length()
			var a := atan2(p.x, dz)
			if p.y > ys[0] and p.y < ys[-1] and r > 1e-4:
				# (Not up over her shoulders: it would hold the shirt off the slope to her neck.)
				var st: float = L.shirt_stretch * (1.0 - smoothstep(STRETCH_TOP - 0.05, STRETCH_TOP, p.y))
				var r2 := lerpf(r, maxf(_r_at(ys, radii, p.y, a), r), st)
				p = Vector3(p.x * r2 / r, p.y, _cz + dz * r2 / r)
			inside[i] = minf(p.y - hem, neck)
			uvs[i] = Vector2(a * BODY_R, _r_at(ys, arcs, p.y, a) + maxf(p.y - ys[-1], 0.0) + minf(p.y - ys[0], 0.0))
		pos[i] = p
	# Normals of the lifted surface (shared where her meshes' vertices meet), then the ease.
	var acc := {}
	for k in range(0, _tris.size(), 3):
		var a := _tris[k]
		var b := _tris[k + 1]
		var c := _tris[k + 2]
		var fn := (pos[b] - pos[a]).cross(pos[c] - pos[a])
		if fn.dot(_nrm[a] + _nrm[b] + _nrm[c]) < 0.0:
			fn = -fn
		for i in [a, b, c]:
			var key := Vector3i((pos[i] * 10000.0).round())
			acc[key] = acc.get(key, Vector3.ZERO) + fn
	var nrm := PackedVector3Array()
	nrm.resize(n)
	for i in n:
		if used[i] == 1:
			var s: Vector3 = acc[Vector3i((pos[i] * 10000.0).round())]
			nrm[i] = s.normalized() if s.length() > 1e-12 else _nrm[i]
	for i in n:
		if used[i] == 1:
			pos[i] += nrm[i] * L.shirt_ease
	# Her triangles, each cut to the shirt.
	var shared := {}   # her vertex -> the shirt's (for the uncut ones)
	for k in range(0, _tris.size(), 3):
		var tri := [_tris[k], _tris[k + 1], _tris[k + 2]]
		if inside[tri[0]] < 0.0 and inside[tri[1]] < 0.0 and inside[tri[2]] < 0.0:
			continue
		# The net's pattern wraps round her: keep one triangle's u together across the seam.
		var period := TAU * (ARM_R if _part[tri[0]] & PART_ARM else BODY_R)
		var tuv := [uvs[tri[0]], uvs[tri[1]], uvs[tri[2]]]
		var wrapped := false
		var umin := minf(tuv[0].x, minf(tuv[1].x, tuv[2].x))
		var umax := maxf(tuv[0].x, maxf(tuv[1].x, tuv[2].x))
		if umax - umin > period / 2.0:
			wrapped = true
			for e in 3:
				if tuv[e].x < (umin + umax) / 2.0:
					tuv[e] = tuv[e] + Vector2(period, 0.0)
		# Clipped to inside >= 0: each corner [vertex a, vertex b, t] (t of the way a to b).
		var poly: Array = []
		for e in 3:
			var a: int = tri[e]
			var b: int = tri[(e + 1) % 3]
			var fa := inside[a]
			var fb := inside[b]
			if fa >= 0.0:
				poly.append([e, e, 0.0])
			if (fa >= 0.0) != (fb >= 0.0):
				poly.append([e, (e + 1) % 3, fa / (fa - fb)])
		var out := PackedInt32Array()
		for c: Array in poly:
			var ea: int = c[0]
			var eb: int = c[1]
			var tt: float = c[2]
			var a: int = tri[ea]
			var b: int = tri[eb]
			if tt == 0.0 and not wrapped and shared.has(a):
				out.append(shared[a])
				continue
			var p := pos[a].lerp(pos[b], tt)
			var nn := nrm[a].lerp(nrm[b], tt).normalized()
			var uv: Vector2 = (tuv[ea] as Vector2).lerp(tuv[eb], tt)
			var wb := PackedInt32Array()
			var ww := PackedFloat32Array()
			_blend_weights(a, b, tt, wb, ww)
			var vi := g.add_weighted(p, nn, uv, 1.0, ID_SHIRT, wb, ww)
			if tt == 0.0 and not wrapped:
				shared[a] = vi
			out.append(vi)
		for e in range(1, out.size() - 1):
			g.tri(out[0], out[e], out[e + 1])


## An arm vertex's place on the net's pattern: round the arm (m, about), and along it.
func _arm_uv(i: int) -> Vector2:
	var arm: Array[Vector3] = []
	arm.assign(_arm["L" if _pts[i].x > 0.0 else "R"])
	var s := _along[i]
	var l1 := arm[0].distance_to(arm[1])
	var d := (arm[1] - arm[0]).normalized() if s < l1 else (arm[2] - arm[1]).normalized()
	var c := arm[0] + d * s if s < l1 else arm[1] + d * (s - l1)
	var u := (Vector3.UP - d * d.dot(Vector3.UP)).normalized()
	var w := d.cross(u)
	var q := _pts[i] - c
	return Vector2(atan2(q.dot(w), q.dot(u)) * ARM_R, s)


## The bones and weights t of the way from her vertex a to b (the 4 strongest).
func _blend_weights(a: int, b: int, t: float, bones: PackedInt32Array, weights: PackedFloat32Array) -> void:
	var acc := {}
	for k in 4:
		if _vw[a * 4 + k] > 0.0:
			acc[_vb[a * 4 + k]] = acc.get(_vb[a * 4 + k], 0.0) + _vw[a * 4 + k] * (1.0 - t)
		if t > 0.0 and _vw[b * 4 + k] > 0.0:
			acc[_vb[b * 4 + k]] = acc.get(_vb[b * 4 + k], 0.0) + _vw[b * 4 + k] * t
	_top4(acc, bones, weights)


## The 4 strongest of bone -> weight, normalised, into bones and weights.
static func _top4(acc: Dictionary, bones: PackedInt32Array, weights: PackedFloat32Array) -> void:
	var keys := acc.keys()
	keys.sort_custom(func(x: int, y: int) -> bool: return acc[x] > acc[y])
	bones.resize(4)
	weights.resize(4)
	bones.fill(0)
	weights.fill(0.0)
	var sum := 0.0
	for k in mini(4, keys.size()):
		sum += acc[keys[k]]
	for k in mini(4, keys.size()):
		bones[k] = keys[k]
		weights[k] = acc[keys[k]] / sum


## The skirt: rings round her hips and legs from its waistband to its hem.
func _skirt(g: Geo) -> void:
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
	var rows: Array = [[hem + 0.012, -0.002, 0.6], [hem + 0.001, -0.001, 0.7], [hem + 0.002, 0.0, 0.9]]
	for y in ys:
		if y > hem + 0.006 and y < top - 0.006:
			var shade := 1.0
			if absf(y - (top - 0.032)) < 0.004:
				shade = 0.8
			rows.append([y, 0.0, shade])
	rows.append_array([[top - 0.034, 0.001, 0.8], [top - 0.03, 0.0015, 0.95], [top - 0.002, 0.0015, 0.92], [top, 0.0, 0.75], [top - 0.006, -0.002, 0.6]])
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


## A point on a lens's outline, at angle a round it (pi/2 at the top), from its centre.
func _lens_point(a: float, side: float, w: float, h: float, e: float, cat: float) -> Vector2:
	var ca := cos(a)
	var sa := sin(a)
	var ox := signf(ca) * pow(absf(ca), e) * w / 2.0
	var oy := signf(sa) * pow(absf(sa), e) * h / 2.0
	# Cat-eye: the outer top corner swept up and out.
	var outward := maxf(0.0, ox * side / (w / 2.0))
	if oy > 0.0:
		oy += cat * 0.009 * outward * outward * (oy / (h / 2.0))
		ox += side * cat * 0.003 * outward * (oy / (h / 2.0))
	return Vector2(ox, oy)


## The glasses: rims (as far round as rim_cover), a bridge and the temples back over her ears
## (into frame), and the lenses (into lens). All on her head bone.
func _glasses(frame: Geo, lens: Geo) -> void:
	var L := _L
	var w: float = L.lens_w
	var h: float = L.lens_h
	var yc: float = 1.712 + L.glasses_up
	var z0: float = 0.089 + L.glasses_fwd
	var rim: float = L.rim
	var e := lerpf(0.2, 1.0, L.lens_round)   # (the outline's power: low is square, 1 an oval)
	var cover: float = L.rim_cover
	var front := func(x: float) -> float:
		return z0 - 1.6 * x * x   # wrapped a little round her face
	for side: float in [1.0, -1.0]:
		var cx: float = side * L.lens_apart / 2.0
		# The rim: from the top centre round both ways, as far as cover (all round: closed).
		if cover > 0.02:
			var path := PackedVector3Array()
			var steps := maxi(2, ceili(32 * cover))
			for i in steps + 1:
				var a := PI / 2.0 - cover * PI + TAU * cover * i / steps
				if cover >= 0.999 and i == steps:
					a = PI / 2.0 - PI   # (exactly the first point: a closed loop)
				var o := _lens_point(a, side, w, h, e, L.cat_eye)
				path.append(Vector3(cx + o.x, yc + o.y, front.call(cx + o.x)))
			frame.tube(path, rim, 6, 1.0, 0.0, 0)
		# The lens: a fan, inside the rim.
		var shrink := 1.0 - rim / minf(w, h) * 1.2
		var c := lens.add(Vector3(cx, yc, front.call(cx) - 0.0005), Vector3.BACK, Vector2.ZERO, 1.0, 0.0, 0)
		var first := lens.v.size()
		for i in 33:
			var o := _lens_point(TAU * (i % 32) / 32.0, side, w, h, e, L.cat_eye) * shrink
			lens.add(Vector3(cx + o.x, yc + o.y, front.call(cx + o.x) - 0.0005), Vector3.BACK, Vector2.ZERO, 1.0, 0.0, 0)
		for i in 32:
			lens.tri(c, first + i, first + i + 1)
		# The temple: from the lens's outer edge back along the side of her head, then down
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
		frame.tube(temple, rim * 0.9, 5, 0.9, 0.0, 0)
	# The bridge: an arch over her nose between the lenses' inner tops.
	var bx: float = L.lens_apart / 2.0 - w / 2.0 * 0.95
	var by := yc + h * 0.2
	var bridge := PackedVector3Array()
	for i in 7:
		var t := float(i) / 6.0
		var x := lerpf(-bx, bx, t)
		bridge.append(Vector3(x, by + sin(t * PI) * 0.004, front.call(x) + sin(t * PI) * 0.002))
	frame.tube(bridge, rim * 0.85, 5, 1.0, 0.0, 0)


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


## The finished mesh's arrays (empty if there's nothing): each vertex skinned by its own
## weights, to her head bone, or like the nearest few of her skin's vertices in its parts.
func _commit(g: Geo) -> Array:
	if g.idx.is_empty():
		return []
	var vb := PackedInt32Array()
	var vw := PackedFloat32Array()
	vb.resize(g.v.size() * 4)
	vw.resize(g.v.size() * 4)
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i in g.v.size():
		match g.mask[i]:
			OWN_WEIGHTS:
				for k in 4:
					vb[i * 4 + k] = g.eb[i * 4 + k]
					vw[i * 4 + k] = g.ew[i * 4 + k]
			0:
				vb[i * 4] = _head_bind
				vw[i * 4] = 1.0
			_:
				_top4(_weights_near(g.v[i], g.mask[i]), bones, weights)
				for k in 4:
					vb[i * 4 + k] = bones[k]
					vw[i * 4 + k] = weights[k]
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
