extends Node


func _ready() -> void:
	get_tree().scene_changed.connect(_on_scene_changed)


func _on_scene_changed() -> void:

	var scene := get_tree().current_scene

	if scene == null:
		return

	var scene_path := scene.scene_file_path

	if scene_path.is_empty():
		return

	var scene_id := scene_path.get_file().get_basename()

	print("[SceneManager] Scene entered: ", scene_id)

	await QuestManager.notify_navigation(scene_id)
