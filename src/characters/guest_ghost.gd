extends Node3D
## A see-through copy of the secret room guest in a saved key frame's pose: a reference to pose
## the next key frame against (guest_poser.gd's "Ghost" choice makes and drops it). Her model
## again with only her skin (head, body, arms, legs), drawn unshaded, faint inside and bright at
## its outline, 6 mm inside its skin and hidden where her own body is in front of it (it writes
## no depth), so what shows is where she and the key frame differ. Posed once when shown or changed: 4 draw calls
## while on, nothing while off.

const KEEP := ["Std_Skin_Head", "Std_Skin_Body", "Std_Skin_Arm", "Std_Skin_Leg"]
const SHADER := """shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never;
uniform vec4 tint : source_color = vec4(0.35, 0.85, 1.0, 1.0);
void vertex() {
	VERTEX -= NORMAL * 0.006;   // (inside her skin where they match: no flicker, only differences show)
}
void fragment() {
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = tint.rgb;
	ALPHA = 0.1 + 0.6 * rim * rim;
}
"""
## Drawn after her outfit, lace and hair (their see-through parts are 0 to 2).
const PRIORITY := 10

var _sk: Skeleton3D


## Made from her model's scene (scene_path), on layer, standing as her model does (xf).
func setup(scene_path: String, xf: Transform3D, layer: int) -> void:
	transform = xf
	var ps := load(scene_path) as PackedScene
	if ps == null:
		return
	var model := ps.instantiate() as Node3D
	add_child(model)
	for ap: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHADER
	mat.shader = sh
	mat.render_priority = PRIORITY
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var m: Material = mi.mesh.surface_get_material(0) if mi.mesh != null else null
		if m == null or not KEEP.has(m.resource_name):
			mi.queue_free()
			continue
		mi.material_override = mat
		mi.layers = layer
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sk = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Poses it as key frame key has her (a line of guest_keyframes.jsonl): every bone's local
## rotation, position and scale; bones it doesn't name at rest.
func show_key(key: Dictionary) -> void:
	if _sk == null:
		return
	_sk.reset_bone_poses()
	var pose: Dictionary = key.get("pose", {})
	for b in _sk.get_bone_count():
		var k: Dictionary = pose.get(_sk.get_bone_name(b), {})
		if k.has("r"):
			var r: Array = k.r
			_sk.set_bone_pose_rotation(b, Quaternion(r[0], r[1], r[2], r[3]).normalized())
		if k.has("p"):
			var p: Array = k.p
			_sk.set_bone_pose_position(b, Vector3(p[0], p[1], p[2]))
		if k.has("s"):
			var s: Array = k.s
			_sk.set_bone_pose_scale(b, Vector3(s[0], s[1], s[2]))
