@tool
extends EditorScenePostImport
## Run by Godot when it imports the hot tub guests' models (their .import files name it as
## import_script/path). It drops the parts the game never shows, so they aren't in the APK:
## the clothes and tongue the guests leave off (matched by material name, as the guests' own
## scripts do) and, for the bather, the 14 copies of her besides the one kept. Their textures,
## which Godot still extracts next to each model, are left out of the export by the exclude
## filter in export_presets.cfg. Editor only (also excluded from the export).

## Model file -> material names of meshes to drop.
const DROP := {
	"realistic_female.glb": ["Female_T_Shirt", "Denim_shorts", "High_Heels", "Std_Tongue"],
	"sayuri_dans_2k.glb": ["Cloth", "Lace", "Sandals"],
}
## Model file -> the one armature kept (hot_tub_bather.gd's KEEP); the others are dropped.
const KEEP_ARMATURE := {
	"realistic_character_model_14_anims.glb": "Armature_133",
}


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
	print("strip_import: %s, %d parts dropped" % [file, dropped])
	return scene
