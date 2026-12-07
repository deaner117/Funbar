@tool
extends EditorPlugin
## Adds the CamDetect Android plugin (bin/CamDetect.aar, built by build_detect.ps1) and its
## MediaPipe and LiteRT dependencies to Android exports, but only for presets with the custom
## feature "detect_test" (the "Quest 3 Detect Test" preset) or "real_drinks" (the mansion's own
## "Quest 3" preset, for real_drinks.gd).

var _export: AndroidExport


func _enter_tree() -> void:
	_export = AndroidExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null


class AndroidExport extends EditorExportPlugin:
	const FEATURES := ["detect_test", "real_drinks"]
	const AAR := "cam_detect/bin/CamDetect.aar"   # relative to res://addons
	const DEPS := ["com.google.mediapipe:tasks-vision:0.10.14", "com.google.ai.edge.litert:litert:1.4.2"]

	var _begun_with_feature := false

	func _get_name() -> String:
		return "CamDetect"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		_begun_with_feature = false
		for f: String in FEATURES:
			_begun_with_feature = _begun_with_feature or f in features

	func _wanted() -> bool:
		# Called dynamically so a Godot without get_export_preset() still parses this file.
		if has_method("get_export_preset"):
			var preset: Object = call("get_export_preset")
			if preset != null and preset.has_method("get_custom_features"):
				var custom := str(preset.call("get_custom_features"))
				for f: String in FEATURES:
					if custom.find(f) != -1:
						return true
				return false
		return _begun_with_feature

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		if not _wanted():
			return PackedStringArray()
		if not FileAccess.file_exists("res://addons/" + AAR):
			push_error("CamDetect: res://addons/%s is missing; run .\\build_detect.ps1 -PluginOnly" % AAR)
			return PackedStringArray()
		return PackedStringArray([AAR])

	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		if not _wanted():
			return PackedStringArray()
		return PackedStringArray(DEPS)
