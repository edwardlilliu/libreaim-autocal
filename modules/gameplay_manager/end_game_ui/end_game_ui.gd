extends Node
## Canvas shown when game ends

func _ready() -> void:
	%Scenario.text = Global.get_current_scenario_value("title")
	%ScenarioIcon.texture = \
		Global.get_scenario_thumbnail(Global.get_current_scenario_value("path"))

func set_score(score: int, high_score: int, accuracy: int) -> void:
	%Replay.grab_focus()
	if score > high_score:
		%NewHighScore.visible = true
		%CurrentHighScore.visible = false
	else:
		%NewHighScore.visible = false
		%CurrentHighScore.visible = true
		%CurrentHighScore.get_node("Label").text = "CURRENT HIGH SCORE: " + str(high_score)
		
	%Score.get_node("Value").text = str(score)
	%Accuracy.get_node("Value").text = str(accuracy) + "%"
	%ProgressChart.initialize()

## Shows the critical and general hits as two separate scores. Rounds whose
## targets have no separate areas (e.g. the tracking pillar) leave them hidden.
func set_hit_zones(critical_hits: int, general_hits: int) -> void:
	var total := critical_hits + general_hits
	%CriticalHits.visible = total > 0
	%GeneralHits.visible = total > 0
	if total == 0:
		return
	%CriticalHits.get_node("Value").text = "%d  (%d%%)" % [critical_hits, roundi(100.0 * critical_hits / total)]
	%GeneralHits.get_node("Value").text = "%d  (%d%%)" % [general_hits, roundi(100.0 * general_hits / total)]

func _on_main_menu_pressed() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(Global.MAIN_MENU_PATH)

func _on_replay_pressed() -> void:
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	get_tree().change_scene_to_file(Global.GAMEPLAY_MANAGER_PATH)
