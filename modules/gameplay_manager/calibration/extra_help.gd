extends Control
## Extra help, laid out like the calibration screens: how to bring an exported
## profile into PadForge

const GUIDES_URL := "https://padforge.org/docs/guides/"

func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	%Back.grab_focus()

## Esc / B goes back, like the other screens
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_button_pressed()

func _on_guides_pressed() -> void:
	OS.shell_open(GUIDES_URL)

func _on_button_pressed() -> void:
	get_tree().change_scene_to_file("res://modules/main_menu/main_menu.tscn")
