extends Node
## The secret room guest's makeup: foundation, eye shadow over and under her eyes, blush,
## eyeliner (with a wing), mascara and lipstick, each with an amount and a colour on the Tune
## page's "Guest makeup" section (beside her outfit's).
##
## How: her head's material becomes our own shader (her skin texture and normal map, as before,
## plus the makeup). Each item is worked out per pixel from where that bit of her face sits as
## she stands at rest (her head mesh's own vertex positions, copied into CUSTOM0 at load), so
## it stays put on her face through blinks, expressions and poses, and its edges are as sharp
## as the sliders say, whatever the mesh's density. The eye shapes come from her eye openings
## (EYE_*: measured off her model's eye occlusion meshes); the lips are where her skin texture
## is red, inside a box round her mouth (LIP_*). Mascara darkens her lashes and thickens them
## (a lower cutout threshold on their texture).
##
## Cost: none in draw calls (the same one draw for her head, with a few more sums per pixel on
## it); 16 bytes a vertex on her head (4,354 vertices). Nothing runs per frame.

## Her left eye's opening (head mesh metres; the right one mirrors it across x = 0): the
## middle's x, half its width, the line through its corners (y at the middle and its rise to
## the outer corner) and how far the upper and lower lid margins bow from that line.
const EYE_X := 0.02995
const EYE_HW := 0.01335
const EYE_Y := 1.7105
const EYE_TILT := 0.0006
const EYE_UP := 0.0055
const EYE_DOWN := 0.0034
## Her cheekbone (blush's middle, left side) and the middle of her face (foundation's).
const CHEEK := Vector2(0.040, 1.688)
const FACE := Vector2(0.0, 1.69)
## Her lips in her skin texture: the box round them (u0, v0, u1, v1) and the green to red
## ratios (linear) between which a texel turns from skin to lip.
const LIP_BOX := Vector4(0.43, 0.445, 0.57, 0.53)
const LIP_RATIO := Vector2(0.30, 0.45)

const SHADER := """shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_disabled;
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D texture_normal : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_scale = 1.0;
uniform float roughness = 0.33;
uniform vec4 foundation_col : source_color;
uniform float foundation = 0.0;
uniform vec4 lid_col : source_color;
uniform float lid = 0.0;
uniform float lid_h = 0.011;
uniform vec4 under_col : source_color;
uniform float under = 0.0;
uniform float under_h = 0.005;
uniform vec4 blush_col : source_color;
uniform float blush = 0.0;
uniform float blush_size = 1.0;
uniform vec4 liner_col : source_color;
uniform float liner = 0.0;
uniform float liner_w = 0.0012;
uniform float wing = 0.006;
uniform float wing_up = 0.35;
uniform float liner_low = 0.3;
uniform vec4 lip_col : source_color;
uniform float lip = 0.0;
uniform vec4 eye;     // EYE_X, EYE_HW, EYE_Y, EYE_TILT
uniform vec2 lids;    // EYE_UP, EYE_DOWN
uniform vec4 cheek_face;
uniform vec4 lip_box;
uniform vec2 lip_ratio;
varying vec3 rest;

void vertex() {
	rest = CUSTOM0.xyz;
}

float band(float d, float lo, float hi, float soft) {
	return smoothstep(lo - soft, lo + soft, d) * (1.0 - smoothstep(hi - soft, hi + soft, d));
}

float seg_dist(vec2 p, vec2 a, vec2 b, out float t) {
	vec2 ab = b - a;
	t = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
	return length(p - a - ab * t);
}

void fragment() {
	vec3 c = texture(texture_albedo, UV).rgb;
	vec2 p = vec2(abs(rest.x), rest.y);   // her left side; the right mirrors it
	bool front = rest.z > 0.0;
	// Foundation: her face evened toward one tone, keeping its light and dark.
	if (foundation > 0.0 && front) {
		vec2 f = (p - cheek_face.zw) / vec2(0.068, 0.105);
		float m = 1.0 - smoothstep(0.75, 1.0, length(f));
		float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
		float tl = max(dot(foundation_col.rgb, vec3(0.2126, 0.7152, 0.0722)), 0.001);
		vec3 even = foundation_col.rgb * mix(1.0, l / tl, 0.6);
		c = mix(c, even, foundation * m);
	}
	// Her eye's opening: u across it (-1 inner corner, 1 outer), the lid margins above and below.
	float u = (p.x - eye.x) / eye.y;
	float mid = eye.z + eye.w * u;
	float bow = max(1.0 - u * u, 0.0);
	float top = mid + lids.x * sqrt(bow);
	float bot = mid - lids.y * sqrt(bow);
	float near_eye = (front && rest.z > 0.035 && abs(p.y - eye.z) < 0.04 && u > -2.0 && u < 3.0) ? 1.0 : 0.0;
	if (near_eye > 0.0) {
		float above = p.y - top;
		float below = bot - p.y;
		// Eye shadow: an oval from the lid margin, a little toward her temple, deepest at the lashes.
		if (lid > 0.0 && above > -0.0005) {
			float q = length(vec2((u - 0.2) / 1.45, above / lid_h));
			float m = (1.0 - smoothstep(0.55, 1.0, q)) * smoothstep(-0.0005, 0.001, above) * (1.0 - 0.3 * clamp(above / lid_h, 0.0, 1.0));
			c = mix(c, lid_col.rgb, lid * m);
		}
		if (under > 0.0 && below > -0.0005) {
			float q = length(vec2((u - 0.1) / 1.25, below / under_h));
			float m = (1.0 - smoothstep(0.45, 1.0, q)) * smoothstep(-0.0005, 0.0008, below);
			c = mix(c, under_col.rgb, under * m);
		}
		if (liner > 0.0) {
			// Thicker toward the outer corner, then a wing out and up past it.
			float w = liner_w * (0.45 + 0.55 * smoothstep(-1.0, 1.0, u));
			float inner = smoothstep(-1.08, -0.9, u);
			float m = band(above, -0.0003, w, 0.00025) * inner * (1.0 - smoothstep(0.98, 1.05, u));
			m = max(m, band(below, -0.0003, w * 0.5, 0.0002) * inner * (1.0 - smoothstep(0.9, 1.0, u)) * liner_low);
			if (wing > 0.0) {
				vec2 a = vec2(eye.x + eye.y * 0.9, eye.z + eye.w * 0.9 + lids.x * sqrt(0.19));   // (on the upper lid, near the outer corner)
				vec2 b = vec2(eye.x + eye.y + wing, eye.z + eye.w + wing * wing_up + 0.0005);
				float t;
				float d = seg_dist(p, a, b, t);
				float ww = liner_w * mix(0.9, 0.15, t);
				m = max(m, 1.0 - smoothstep(ww - 0.0002, ww + 0.0002, d));
			}
			c = mix(c, liner_col.rgb, liner * m);
		}
	}
	if (blush > 0.0 && front) {
		vec2 f = (p - cheek_face.xy) / (vec2(0.017, 0.011) * blush_size);
		f = vec2(f.x * 0.94 + f.y * 0.34, f.y * 0.94 - f.x * 0.34);   // (tilted up toward her temple)
		float m = exp(-dot(f, f) * 1.6);
		c = mix(c, c * blush_col.rgb * 1.6, blush * m * 0.6);
	}
	if (lip > 0.0 && UV.x > lip_box.x && UV.x < lip_box.z && UV.y > lip_box.y && UV.y < lip_box.w) {
		vec3 t = texture(texture_albedo, UV).rgb;
		float r = t.g / max(t.r, 0.001);
		float m = 1.0 - smoothstep(lip_ratio.x, lip_ratio.y, r);
		vec2 e = min(UV - lip_box.xy, lip_box.zw - UV);
		m *= smoothstep(0.0, 0.01, min(e.x, e.y));
		float l = dot(t, vec3(0.2126, 0.7152, 0.0722));
		c = mix(c, lip_col.rgb * clamp(0.55 + l * 4.0, 0.6, 1.4), lip * m);
	}
	ALBEDO = c;
	ROUGHNESS = roughness;
	NORMAL_MAP = texture(texture_normal, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
}
"""

## Every setting (amounts 0 to 1; colours hue, saturation, brightness; sizes in metres). Set by
## the owner on the headset, 2026-12-09 and 10.
var look := {
	"mk_found": 0.35, "mk_found_h": 0.06, "mk_found_s": 0.36, "mk_found_v": 0.8,
	"mk_lid": 0.5, "mk_lid_h": 0.07, "mk_lid_s": 0.5, "mk_lid_v": 0.42, "mk_lid_size": 0.011,
	"mk_under": 0.25, "mk_under_h": 0.07, "mk_under_s": 0.4, "mk_under_v": 0.45, "mk_under_size": 0.005,
	"mk_blush": 0.55, "mk_blush_h": 0.98, "mk_blush_s": 0.4, "mk_blush_v": 0.9, "mk_blush_size": 1.6,
	"mk_liner": 0.8, "mk_liner_w": 0.0015, "mk_wing": 0.005, "mk_wing_up": 0.35, "mk_liner_low": 0.1,
	"mk_liner_h": 0.05, "mk_liner_s": 0.3, "mk_liner_v": 0.06,
	"mk_mascara": 0.35, "mk_mascara_v": 0.04,
	"mk_lip": 0.4, "mk_lip_h": 0.96, "mk_lip_s": 0.6, "mk_lip_v": 0.6,
}
## The Tune page's entries: [key, label, low, high, step].
const TUNE := [
	["mk_found", "Foundation", 0.0, 1.0, 0.05],
	["mk_found_h", "Foundation: hue", 0.0, 0.2, 0.005],
	["mk_found_s", "Foundation: saturation", 0.0, 1.0, 0.01],
	["mk_found_v", "Foundation: brightness", 0.3, 1.0, 0.01],
	["mk_lid", "Eye shadow over the eye", 0.0, 1.0, 0.05],
	["mk_lid_size", "Eye shadow over: height (m)", 0.003, 0.022, 0.0005],
	["mk_lid_h", "Eye shadow over: hue", 0.0, 1.0, 0.01],
	["mk_lid_s", "Eye shadow over: saturation", 0.0, 1.0, 0.01],
	["mk_lid_v", "Eye shadow over: brightness", 0.0, 1.0, 0.01],
	["mk_under", "Eye shadow under the eye", 0.0, 1.0, 0.05],
	["mk_under_size", "Eye shadow under: height (m)", 0.001, 0.012, 0.0005],
	["mk_under_h", "Eye shadow under: hue", 0.0, 1.0, 0.01],
	["mk_under_s", "Eye shadow under: saturation", 0.0, 1.0, 0.01],
	["mk_under_v", "Eye shadow under: brightness", 0.0, 1.0, 0.01],
	["mk_blush", "Blush", 0.0, 1.0, 0.05],
	["mk_blush_size", "Blush: size", 0.5, 2.0, 0.05],
	["mk_blush_h", "Blush: hue", 0.0, 1.0, 0.01],
	["mk_blush_s", "Blush: saturation", 0.0, 1.0, 0.01],
	["mk_blush_v", "Blush: brightness", 0.3, 1.0, 0.01],
	["mk_liner", "Eyeliner", 0.0, 1.0, 0.05],
	["mk_liner_w", "Eyeliner: thickness (m)", 0.0004, 0.004, 0.0001],
	["mk_wing", "Eyeliner: wing length (m)", 0.0, 0.015, 0.0005],
	["mk_wing_up", "Eyeliner: wing lift", 0.0, 1.0, 0.05],
	["mk_liner_low", "Eyeliner: lower lid", 0.0, 1.0, 0.05],
	["mk_liner_h", "Eyeliner: hue", 0.0, 1.0, 0.01],
	["mk_liner_s", "Eyeliner: saturation", 0.0, 1.0, 0.01],
	["mk_liner_v", "Eyeliner: brightness", 0.0, 1.0, 0.01],
	["mk_mascara", "Mascara", 0.0, 1.0, 0.05],
	["mk_mascara_v", "Mascara: brightness", 0.0, 1.0, 0.01],
	["mk_lip", "Lipstick", 0.0, 1.0, 0.05],
	["mk_lip_h", "Lipstick: hue", 0.0, 1.0, 0.01],
	["mk_lip_s", "Lipstick: saturation", 0.0, 1.0, 0.01],
	["mk_lip_v", "Lipstick: brightness", 0.0, 1.0, 0.01],
]
## Her lashes' cutout threshold without mascara, and with it all the way up.
const LASH_CUT := Vector2(0.4, 0.12)

var main: Node
var _mat: ShaderMaterial
var _lash: BaseMaterial3D


## Makes up her model (after secret_guest._dress, before her face's shapes are read): her head
## gets the makeup shader and her lashes the mascara.
func setup(model: Node3D) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var src := mi.mesh.surface_get_material(0)
		var n := src.resource_name if src != null else ""
		if n == "Std_Skin_Head":
			_head(mi)
		elif n == "Std_Eyelash":
			_lash = mi.get_surface_override_material(0) as BaseMaterial3D
	_update()


## Its rows on the Tune page (after her outfit's).
func add_rows() -> void:
	if main != null and main.get("tune") != null:
		for t: Array in TUNE:
			main.tune.add("Guest makeup", t[1], self, t[0], t[2], t[3], t[4])


## Her head: its mesh again with each vertex's rest position in CUSTOM0, and the shader.
func _head(mi: MeshInstance3D) -> void:
	var am := mi.mesh as ArrayMesh
	var arr := am.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var cu := PackedFloat32Array()
	cu.resize(v.size() * 4)
	for i in v.size():
		cu[i * 4] = v[i].x
		cu[i * 4 + 1] = v[i].y
		cu[i * 4 + 2] = v[i].z
	arr[Mesh.ARRAY_CUSTOM0] = cu
	var out := ArrayMesh.new()
	out.blend_shape_mode = am.blend_shape_mode
	for i in am.get_blend_shape_count():
		out.add_blend_shape(am.get_blend_shape_name(i))
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, am.surface_get_blend_shape_arrays(0), {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	out.surface_set_material(0, am.surface_get_material(0))
	out.surface_set_name(0, am.surface_get_name(0))
	mi.mesh = out
	var old := mi.get_surface_override_material(0) as BaseMaterial3D
	if old == null:
		old = am.surface_get_material(0) as BaseMaterial3D
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("texture_albedo", old.albedo_texture)
	_mat.set_shader_parameter("texture_normal", old.normal_texture)
	_mat.set_shader_parameter("normal_scale", old.normal_scale)
	_mat.set_shader_parameter("roughness", old.roughness)
	_mat.set_shader_parameter("eye", Vector4(EYE_X, EYE_HW, EYE_Y, EYE_TILT))
	_mat.set_shader_parameter("lids", Vector2(EYE_UP, EYE_DOWN))
	_mat.set_shader_parameter("cheek_face", Vector4(CHEEK.x, CHEEK.y, FACE.x, FACE.y))
	_mat.set_shader_parameter("lip_box", LIP_BOX)
	_mat.set_shader_parameter("lip_ratio", LIP_RATIO)
	mi.set_surface_override_material(0, _mat)


func _get(property: StringName) -> Variant:
	if look.has(String(property)):
		return look[String(property)]
	return null


func _set(property: StringName, value: Variant) -> bool:
	if not look.has(String(property)):
		return false
	look[String(property)] = float(value)
	_update()
	return true


func _col(k: String) -> Color:
	return Color.from_hsv(look[k + "_h"], look[k + "_s"], look[k + "_v"])


## Every setting into the shader's uniforms and the lashes' material (no feature changes, so
## nothing recompiles).
func _update() -> void:
	if _mat != null:
		var m := _mat
		m.set_shader_parameter("foundation", look.mk_found)
		m.set_shader_parameter("foundation_col", _col("mk_found"))
		m.set_shader_parameter("lid", look.mk_lid)
		m.set_shader_parameter("lid_h", look.mk_lid_size)
		m.set_shader_parameter("lid_col", _col("mk_lid"))
		m.set_shader_parameter("under", look.mk_under)
		m.set_shader_parameter("under_h", look.mk_under_size)
		m.set_shader_parameter("under_col", _col("mk_under"))
		m.set_shader_parameter("blush", look.mk_blush)
		m.set_shader_parameter("blush_size", look.mk_blush_size)
		m.set_shader_parameter("blush_col", _col("mk_blush"))
		m.set_shader_parameter("liner", look.mk_liner)
		m.set_shader_parameter("liner_w", look.mk_liner_w)
		m.set_shader_parameter("wing", look.mk_wing)
		m.set_shader_parameter("wing_up", look.mk_wing_up)
		m.set_shader_parameter("liner_low", look.mk_liner_low)
		m.set_shader_parameter("liner_col", _col("mk_liner"))
		m.set_shader_parameter("lip", look.mk_lip)
		m.set_shader_parameter("lip_col", _col("mk_lip"))
	if _lash != null:
		var a: float = look.mk_mascara
		_lash.alpha_scissor_threshold = lerpf(LASH_CUT.x, LASH_CUT.y, a)
		var v: float = look.mk_mascara_v
		_lash.albedo_color = Color.WHITE.lerp(Color(v, v, v), a)
