
extends Node2D

@export_category("Maze Camera")
@export_range(1.0, 20.0, 0.1) var maze_zoom: float = 2.0

@onready var player: Node2D = $OBJECTS/Player
@onready var cave_overlay: ColorRect = $Shader


func _ready() -> void:
	# Wait for the active camera to become available.
	await get_tree().process_frame

	var camera := get_viewport().get_camera_2d()

	if camera != null:
		camera.zoom = Vector2(maze_zoom, maze_zoom)
		print("[Maze] Camera zoom applied: ", maze_zoom)
	else:
		push_warning("[Maze] No active Camera2D found!")


func _process(_delta: float) -> void:
	if player == null or cave_overlay == null:
		return

	var material: ShaderMaterial = cave_overlay.material as ShaderMaterial

	if material == null:
		return

	# Get the player's position on the screen.
	var screen_position: Vector2 = player.get_global_transform_with_canvas().origin

	# Get the viewport dimensions.
	var viewport_size: Vector2 = get_viewport_rect().size

	# Convert position to normalized UV coordinates.
	var player_uv: Vector2 = screen_position / viewport_size

	# Update the player's light position in the shader.
	material.set_shader_parameter(
		"player_light_position",
		player_uv
	)
