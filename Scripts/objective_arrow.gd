
# OBJECTIVE ARROW
extends AnimatedSprite2D

const ARROW_DISTANCE := 15.0

@onready var player: Player = get_parent() as Player


func _ready() -> void:
	visible = false


func _process(_delta: float) -> void:
	update_objective_arrow()


func update_objective_arrow() -> void:
	var target := get_nearest_quest_target()

	if target == null:
		visible = false
		return

	visible = true

	if animation != "up":
		play("up")

	var dir := (target.global_position - player.global_position).normalized()

	position = dir * ARROW_DISTANCE

	# Arrow sprite points UP
	rotation = dir.angle() + deg_to_rad(90)


func get_nearest_quest_target() -> Node2D:
	var quest: Quest = QuestManager.tracked_quest

	if quest == null:
		return null

	var objective: Objective = quest.get_active_objective()

	if objective == null:
		return null

	var group_name := ""

	match objective.type:

		ObjectiveType.Type.COLLECTION:
			group_name = "Items"

		ObjectiveType.Type.TALK:
			group_name = "NPC"

		ObjectiveType.Type.OBSERVE:
			group_name = "QuestObjects"

		ObjectiveType.Type.BATTLE:
			group_name = "Enemy"

		ObjectiveType.Type.AREA:
			group_name = "QuestAreas"

		ObjectiveType.Type.NAVIGATE:
			group_name = "QuestAreas"
			
		ObjectiveType.Type.INTERACT:
			group_name = "QuestAreas"

		_:
			return null

	var closest: Node2D = null
	var closest_distance := INF

	for node in get_tree().get_nodes_in_group(group_name):

		if not node is Node2D:
			continue

		# COLLECTION
		if objective.type == ObjectiveType.Type.COLLECTION:

			if not "data" in node:
				continue

			if node.data == null:
				continue

			if not "item_id" in node.data:
				continue

			if node.data.item_id != objective.target_id:
				continue

		# TALK
		elif objective.type == ObjectiveType.Type.TALK:

			if not "data" in node:
				continue

			if node.data == null:
				continue

			if not "npc_id" in node.data:
				continue

			if node.data.npc_id != objective.target_id:
				continue

		# OBSERVE / BATTLE / AREA / NAVIGATE / INTERACT
		else:

			if not "target_id" in node:
				continue

			if node.target_id != objective.target_id:
				continue

		var distance := player.global_position.distance_to(
			node.global_position
		)

		if distance < closest_distance:
			closest_distance = distance
			closest = node

	return closest
