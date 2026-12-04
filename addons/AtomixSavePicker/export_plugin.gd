@tool
extends EditorPlugin

var export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	export_plugin = AndroidExportPlugin.new()
	add_export_plugin(export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(export_plugin)
	export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid


	func _get_name() -> String:
		return "AtomixSavePicker"


	func _get_android_libraries(
		platform: EditorExportPlatform,
		debug: bool
	) -> PackedStringArray:

		if debug:
			return PackedStringArray([
				"AtomixSavePicker/bin/AtomixSavePicker.debug.aar"
			])

		return PackedStringArray([
			"AtomixSavePicker/bin/AtomixSavePicker.release.aar"
		])
