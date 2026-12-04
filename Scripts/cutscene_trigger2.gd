extends Area2D

@export_file("*.dtl") var cutscene_timeline: String
@export var trigger_once: bool = true
@export var cutscene_id: String = ""

@export_category("Cutscene")
@export var npc: NPCBase
@export var crafting_table: StaticBody2D
@export var cutscene_camera: Camera2D
@export var camera_pan_duration := 1.0

@export_category("Cutscene Targets")
@export var player_target: Marker2D
@export var player_target2: Marker2D

@export_category("HUD")
@export var hud: CanvasLayer

var triggered := false
var dialogic_layout


func _ready():
	body_entered.connect(_on_body_entered)
	Dialogic.signal_event.connect(_on_dialogic_signal)
	Dialogic.timeline_ended.connect(_on_cutscene_finished)


func _on_body_entered(body):
	print("CRAFTING TRIGGER ENTERED BY: ", body.name)
	print("Player groups: ", body.get_groups())

	if not body.is_in_group("Player"):
		return

	if trigger_once and SaveManager.is_cutscene_completed(cutscene_id):
		print("Cutscene already completed: ", cutscene_id)
		return

	if triggered and trigger_once:
		return

	triggered = true

	if cutscene_timeline == "":
		push_warning("CraftingTrigger has no timeline assigned.")
		return

	if global.player != null:
		global.player.can_move = false

	if hud != null:
		hud.visible = false

	if cutscene_camera != null:
		await pan_to_cutscene_camera()

	dialogic_layout = Dialogic.start(cutscene_timeline)

	if dialogic_layout == null:
		push_error("CraftingTrigger: Dialogic.start returned null.")
		return

	if npc != null:
		var bubble_marker = npc.get_node_or_null("BubbleMarker")
		if bubble_marker != null:
			dialogic_layout.register_character(
				npc.data.dialogic_character,
				bubble_marker
			)

	if global.player and global.player.has_method("register_dialogic"):
		global.player.register_dialogic(dialogic_layout)

	await get_tree().process_frame


func pan_to_cutscene_camera():
	var player_camera: Camera2D = global.player.get_node("Camera2D")

	if npc == null:
		push_warning("CraftingTrigger has no NPC assigned.")
		return

	var target_position := npc.global_position

	cutscene_camera.global_position = player_camera.global_position
	cutscene_camera.zoom = player_camera.zoom

	cutscene_camera.enabled = true
	player_camera.enabled = false

	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(
		cutscene_camera,
		"global_position",
		target_position,
		camera_pan_duration
	)

	await tween.finished


func _on_dialogic_signal(arg: String) -> void:
	print("=== DIALOGIC SIGNAL ===")
	print("Received signal: ", arg)

	if arg.begins_with("emote:"):
		var parts := arg.split(":")
		if parts.size() >= 3:
			var emote_name := parts[2]
			if npc == null:
				return
			npc.play_emote(emote_name)
		return

	match arg:
		"player_move_to_target":
			if global.player != null and player_target != null:
				await global.player.move_to_cutscene_target(player_target)
		"player_move_to_target2":
			if global.player != null and player_target2 != null:
				await global.player.move_to_cutscene_target(player_target2)
		"player_face_crafting_table":
			if global.player != null and player_target != null:
				var dir = sign(player_target.global_position.x - global.player.global_position.x)
				if global.player.has_method("face_direction"):
					global.player.face_direction(dir)
				elif dir < 0:
					global.player.face_left()
				else:
					global.player.face_right()
		"pan_camera_to_table":
			await pan_camera_to_table()


func pan_camera_to_table():
	if crafting_table == null:
		push_warning("CraftingTrigger: no crafting_table assigned.")
		return

	if cutscene_camera == null or not cutscene_camera.enabled:
		push_warning("CraftingTrigger: cutscene_camera is not active.")
		return

	# 1) Pan from Elysa -> crafting table
	var tween_in := create_tween()
	tween_in.set_trans(Tween.TRANS_SINE)
	tween_in.set_ease(Tween.EASE_IN_OUT)
	tween_in.tween_property(
		cutscene_camera,
		"global_position",
		crafting_table.global_position,
		camera_pan_duration
	)
	await tween_in.finished

	# 2) Hold on the table
	await get_tree().create_timer(2.0).timeout

	# 3) Pan back to Elysa
	var tween_out := create_tween()
	tween_out.set_trans(Tween.TRANS_SINE)
	tween_out.set_ease(Tween.EASE_IN_OUT)
	tween_out.tween_property(
		cutscene_camera,
		"global_position",
		npc.global_position,
		camera_pan_duration
	)
	await tween_out.finished


func _on_cutscene_finished():
	if not triggered:
		return

	if global.player != null:
		var player_camera: Camera2D = global.player.get_node("Camera2D")

		if cutscene_camera != null:
			cutscene_camera.enabled = false

		player_camera.enabled = true

	if hud != null:
		hud.visible = true

	if global.player != null:
		global.player.can_move = true
		global.player.is_cutscene_moving = false
		global.player.velocity = Vector2.ZERO

	if trigger_once and not cutscene_id.is_empty():
		SaveManager.complete_cutscene(cutscene_id)
		await SaveManager.auto_save("Completed cutscene: " + cutscene_id)

	print("Crafting cutscene finished.")
