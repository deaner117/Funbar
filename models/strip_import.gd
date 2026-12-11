@tool
extends EditorScenePostImport
## Run by Godot when it imports the hot tub guests' and the secret room guest's models (their
## .import files name it as import_script/path). It drops the parts the game never shows, so they
## aren't in the APK: the clothes and tongue the guests leave off (matched by material name, as
## the guests' own scripts do) and, for the bather, the 14 copies of her besides the one kept.
## Their textures, which Godot still extracts next to each model, are left out of the export by
## the exclude filter in export_presets.cfg. Editor only (also excluded from the export).
##
## The secret room guest (secret_guest.gd) keeps every part, bone and blend shape, so she can be
## animated beyond her clip. Only her clip's tracks that never change go: every blend shape
## track (each holds its shape still, at 0.06 or less) and every bone track with one key at the
## bone's rest. Left in, they would pin those shapes and bones every frame, so code couldn't
## move her face or those bones; 76 bone tracks are left.

## Model file -> material names of meshes to drop.
const DROP := {
	"realistic_female.glb": ["Female_T_Shirt", "Denim_shorts", "High_Heels", "Std_Tongue"],
	"sayuri_dans_2k.glb": ["Cloth", "Lace", "Sandals"],
}
## Model file -> the one armature kept (hot_tub_bather.gd's KEEP); the others are dropped.
const KEEP_ARMATURE := {
	"realistic_character_model_14_anims.glb": "Armature_133",
}
## Models whose clips lose their tracks that never change (see above).
const IDLE_TRACKS := ["character_model_1k.glb"]


func _post_import(scene: Node) -> Object:
	var file := get_source_file().get_file()
	var dropped := 0
	if DROP.has(file):
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			var mat := mi.mesh.surface_get_material(0) if mi.mesh else null
			var mname := mat.resource_name if mat else ""
			for k: String in DROP[file]:
				if mname.contains(k):
					mi.get_parent().remove_child(mi)
					mi.free()
					dropped += 1
					break
	if KEEP_ARMATURE.has(file):
		for s: Skeleton3D in scene.find_children("*", "Skeleton3D", true, false):
			var armature := s.get_parent().get_parent()
			if armature.name != KEEP_ARMATURE[file]:
				armature.get_parent().remove_child(armature)
				armature.free()
				dropped += 1
	if file in IDLE_TRACKS:
		print("strip_import: %s, %d idle animation tracks dropped" % [file, _drop_idle_tracks(scene)])
	print("strip_import: %s, %d parts dropped" % [file, dropped])
	return scene


## Removes, from each of the scene's animations, every blend shape track whose value never
## changes and every position or rotation track that holds its bone at its rest all through
## (one key). Returns how many went.
static func _drop_idle_tracks(scene: Node) -> int:
	var n := 0
	for ap: AnimationPlayer in scene.find_children("*", "AnimationPlayer", true, false):
		var root := ap.get_node(ap.root_node)
		for an: StringName in ap.get_animation_list():
			var anim := ap.get_animation(an)
			for t in range(anim.get_track_count() - 1, -1, -1):
				var ty := anim.track_get_type(t)
				var keys := anim.track_get_key_count(t)
				var idle := false
				if ty == Animation.TYPE_BLEND_SHAPE:
					idle = true
					for k in range(1, keys):
						if absf(float(anim.track_get_key_value(t, k)) - float(anim.track_get_key_value(t, 0))) > 0.0001:
							idle = false
							break
				elif keys == 1 and (ty == Animation.TYPE_POSITION_3D or ty == Animation.TYPE_ROTATION_3D):
					var path := anim.track_get_path(t)
					var sk := root.get_node_or_null(NodePath(str(path.get_concatenated_names()))) as Skeleton3D
					var b := sk.find_bone(str(path.get_concatenated_subnames())) if sk else -1
					if b >= 0:
						var rest := sk.get_bone_rest(b)
						var v: Variant = anim.track_get_key_value(t, 0)
						if ty == Animation.TYPE_POSITION_3D:
							idle = (v as Vector3).distance_to(rest.origin) < 0.0005
						else:
							idle = absf((v as Quaternion).dot(rest.basis.get_rotation_quaternion())) > 0.99999
				if idle:
					anim.remove_track(t)
					n += 1
	return n
