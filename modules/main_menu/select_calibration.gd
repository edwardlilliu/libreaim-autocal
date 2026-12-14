extends Control
## calibration selection in main menu

const SensitivityExport = preload("res://modules/gameplay_manager/calibration/sensitivity_export.gd")

func _ready() -> void:
	_add_calibration_buttons()
	_select_calibration("sensitivity")
	visibility_changed.connect(%ExportStatus.hide)

func _on_calibrate_pressed() -> void:
	_start_calibration()

## A list entry: calibrations are picked, then started with Calibrate; actions
## (Export to PadForge, Extra Help) have nothing to set up, so they run at once
func _on_calibration_button_pressed(id: String) -> void:
	_select_calibration(id)
	if _is_action(id):
		_start_calibration()

func _is_action(id: String) -> bool:
	return bool(Global.calibrations[id].get("action", false))

## Exports the saved settings, and shows where they went
func _export_padforge() -> void:
	var record := SensitivityExport.report(
		SaveManager.get_controller_rates(), SaveManager.get_controller_curve(),
		"saved", {}, [], SaveManager.get_controller_vertical_curve())
	%ExportStatus.text = SensitivityExport.export_and_reveal(record)
	%ExportStatus.show()

## Adds the calibration mode button list
func _add_calibration_buttons() -> void:
	var calibration_list := $Calibrations/Calibrations/ScrollContainer/Calibrations
	for calibration in _get_sorted_calibration_ids():
		var button := Button.new()
		button.text = Global.calibrations[calibration].get("title", "No title")
		button.icon = Global.get_scenario_thumbnail(Global.calibrations[calibration].path)
		button.set_expand_icon(true)
		button.name = calibration
		button.set_text_alignment(HORIZONTAL_ALIGNMENT_LEFT)
		button.pressed.connect(_on_calibration_button_pressed.bind(calibration))
		calibration_list.add_child(button)

## Calibration ids sorted by the optional "order" key in their info.cfg
## (lower first, missing = 0), then by title
func _get_sorted_calibration_ids() -> Array:
	var ids: Array = Global.calibrations.keys()
	ids.sort_custom(func(a, b) -> bool:
		var order_a: int = Global.calibrations[a].get("order", 0)
		var order_b: int = Global.calibrations[b].get("order", 0)
		if order_a != order_b:
			return order_a < order_b
		return str(Global.calibrations[a].get("title", a)) < str(Global.calibrations[b].get("title", b)))
	return ids

## Select what calibration mode to run
func _select_calibration(id: String) -> void:
	Global.current_calibration = Global.calibrations[id]
	# Actions run when picked, so there's no Calibrate step for them
	%Calibrate.visible = not _is_action(id)
	%ExportStatus.hide()
	
	_set_current_calibration_title(id)
	_set_current_calibration_thumbnail(id)
	_set_current_calibration_description(id)

## Sets the calibration mode title
func _set_current_calibration_title(type: String) -> void:
	var title: Label = $CurrentCalibration/VBoxContainer/Title
	title.text = Global.calibrations[type].get("title", "No title")

## Shows the calibration's thumbnail, like the Play section's
func _set_current_calibration_thumbnail(id: String) -> void:
	var thumbnail: TextureRect = $CurrentCalibration/VBoxContainer/Panel/Thumbnail
	thumbnail.texture = Global.get_scenario_thumbnail(Global.calibrations[id].path)

## Sets the calibration mode description
func _set_current_calibration_description(type: String) -> void:
	var description: Label = $CurrentCalibration/VBoxContainer/Description
	description.text = str(Global.calibrations[type].get("description", "No description"))

## Loads the calibration mode
func _start_calibration() -> void:
	# One sensitivity calibration: it measures and suggests, and opens the live
	# range for fine-tuning (by hand or from its suggestion)
	if Global.current_calibration.get("id", "") == "sensitivity":
		get_tree().change_scene_to_file("res://modules/gameplay_manager/calibration/sensitivity_calibration.tscn")
		return
	# The aim test fine-tunes the saved curve (it can still be played as plain
	# practice from its own setup screen)
	if Global.current_calibration.get("id", "") == "aim_test":
		get_tree().change_scene_to_file("res://modules/gameplay_manager/calibration/aim_curve_calibration.tscn")
		return
	if Global.current_calibration.get("id", "") == "deadzone":
		get_tree().change_scene_to_file("res://modules/gameplay_manager/calibration/deadzone_calibration.tscn")
		return
	if Global.current_calibration.get("id", "") == "padforge_export":
		_export_padforge()
		return
	if Global.current_calibration.get("id", "") == "extra_help":
		get_tree().change_scene_to_file("res://modules/gameplay_manager/calibration/extra_help.tscn")
		return
		
	# Calibrations that come with a scenario.tscn play exactly like the
	# scenarios under Play, through the regular gameplay manager
	var scenario_path: String = Global.current_calibration.get("path", "") + "scenario.tscn"
	if ResourceLoader.exists(scenario_path):
		Global.current_scenario = Global.current_calibration
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		get_tree().change_scene_to_file(Global.GAMEPLAY_MANAGER_PATH)
		return
