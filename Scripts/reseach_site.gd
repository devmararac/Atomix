
extends Node2D

const TARGET_ID := "research_site"

@onready var detection_area: Area2D = $Area2D

func _ready() -> void:
	detection_area.body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("Player"):
		return

	print("[ResearchSite] Player entered research site.")

	QuestManager.notify(
		ObjectiveType.Type.AREA,
		TARGET_ID
	)
