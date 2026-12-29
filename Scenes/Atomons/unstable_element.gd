extends StaticBody2D

var already_observed := false

func interact() -> void:
	if already_observed:
		print("[UnstableAtomon] Already observed.")
		return

	print("[UnstableAtomon] Player is observing the unstable Atomon.")

	QuestManager.notify(
		ObjectiveType.Type.OBSERVE,
		"unstable_atomon"
	)

	already_observed = true

	print("[UnstableAtomon] Observation objective notified.")
