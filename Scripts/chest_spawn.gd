
extends Node2D

const CHEST_SCENE = preload("res://Scenes/Objects/Structures/Exteriors/chest_body.tscn")
const RESPAWN_COOLDOWN: float = 300.0

var markers: Array = []
var occupied: Dictionary = {}
var chest_counter: int = 0

# One permanent ID for this chest spawner.
var respawn_id: String = ""


func _ready() -> void:

	# Generate a consistent ID using the scene path.
	var current_scene := get_tree().current_scene

	if current_scene != null:
		respawn_id = "chest_spawner_" + current_scene.scene_file_path

	await get_tree().process_frame

	markers = get_tree().get_nodes_in_group("ChestSpawn")

	if markers.is_empty():
		push_warning("ChestSpawner: No nodes found in group 'ChestSpawn'.")
		return

	for marker in markers:
		if marker is Marker2D:
			occupied[marker] = false

	# Check whether the chest is still waiting to respawn.
	var remaining := RespawnManager.get_remaining_time(respawn_id)

	if remaining > 0.0:
		print("[ChestSpawner] Remaining cooldown: ", remaining)

		await get_tree().create_timer(remaining).timeout

	if not is_inside_tree():
		return

	# Clear the previous opened state after the cooldown.
	if RespawnManager.can_spawn(respawn_id):
		SaveManager.clear_chest_opened(respawn_id)
		spawn_chest()


func spawn_chest() -> void:

	var free_markers: Array = []

	for marker in markers:
		if occupied.has(marker) and not occupied[marker]:
			free_markers.append(marker)

	if free_markers.is_empty():
		return

	var chosen: Marker2D = free_markers.pick_random()
	occupied[chosen] = true

	chest_counter += 1

	var chest = CHEST_SCENE.instantiate()

	# IMPORTANT: Always use the same ID.
	chest.chest_id = respawn_id

	chest.global_position = chosen.global_position

	chest.chest_opened.connect(
		_on_chest_opened.bind(chosen)
	)

	add_child(chest)

	print("[ChestSpawner] Chest spawned: ", respawn_id)


func _on_chest_opened(_chest_node: Node, marker: Marker2D) -> void:

	occupied[marker] = false

	# Register the cooldown.
	RespawnManager.register_respawn(
		respawn_id,
		RESPAWN_COOLDOWN
	)

	print(
		"[ChestSpawner] Chest opened. Waiting ",
		RESPAWN_COOLDOWN,
		" seconds."
	)

	# WAIT before respawning.
	await get_tree().create_timer(RESPAWN_COOLDOWN).timeout

	if not is_inside_tree():
		return

	# Check and clear the cooldown.
	if RespawnManager.can_spawn(respawn_id):

		SaveManager.clear_chest_opened(respawn_id)

		# Save the updated opened-chest state.
		await SaveManager.auto_save(
			"Chest respawned: " + respawn_id
		)

		if not is_inside_tree():
			return

		spawn_chest()
