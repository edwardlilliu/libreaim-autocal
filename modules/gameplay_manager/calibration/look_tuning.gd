extends Node3D
## Unscored range. Edits preview on this player until a successful save.
const DPAD_SPEED_STEP := 15.0
const SensitivityExport = preload("res://modules/gameplay_manager/calibration/sensitivity_export.gd")

@onready var look = %ControllerLook
@onready var plot = %ResponsePlot
@onready var practice_range: Scenario = $Range
var player: PlayerManager
var _previous_scenario: Dictionary
var _starting_rates: Vector2
var _starting_curve: String
var _return_focus: Control
var _comparing_saved := false

func _ready() -> void:
	_previous_scenario = Global.current_scenario
	Global.current_scenario = Global.scenarios["random"].duplicate(true)
	Global.current_scenario["movement_enabled"] = false
	practice_range.initialize()
	player = practice_range.get_player()
	player.controller_only = true
	_starting_rates = look.rates()
	_starting_curve = look.curve()
	look.changed.connect(_preview)
	_preview(look.rates(), look.curve())
	%Save.pressed.connect(_save)
	%ExportLook.pressed.connect(_export_look)
	%ExportSaved.pressed.connect(_export_look)
	%Discard.pressed.connect(_request_exit)
	%KeepTuning.pressed.connect(_resume_tuning)
	%Finish.pressed.connect(_back)
	Input.joy_connection_changed.connect(_on_device_changed)
	_select_device()
	look.yaw_slider.grab_focus()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _exit_tree() -> void:
	Global.current_scenario = _previous_scenario

func _select_device() -> void:
	_compare_saved(false)
	var devices := Input.get_connected_joypads()
	player.controller_device = devices[0] if not devices.is_empty() else -1
	_update_device_label()

func _update_device_label() -> void:
	if player.controller_device < 0:
		%Device.text = "Connect a controller to try your settings."
	else:
		%Device.text = Input.get_joy_name(player.controller_device)

func _on_device_changed(_device: int, _connected: bool) -> void:
	if not Input.get_connected_joypads().has(player.controller_device):
		_select_device()

func _preview(rates: Vector2, curve: String) -> void:
	var changed := _has_edits()
	_update_device_label()
	_comparing_saved = _comparing_saved and changed
	player.preview_rates = SaveManager.get_controller_rates() if _comparing_saved else rates
	player.preview_curve = _starting_curve if _comparing_saved else curve
	%Hint.text = "Move the right stick. At 50%% travel, you get %d%% of full turn speed." % (50 if player.preview_curve == SaveManager.Sensitivity.LINEAR else 25)
	%CompareBar.visible = changed and not %Confirmation.visible
	var active := player.preview_rates
	%ActiveLook.text = "%s   ·   %.1f°/s left/right   ·   %.1f°/s up/down   ·   %s" % [
		"Saved" if _comparing_saved else "Preview", active.x, active.y, player.preview_curve.capitalize()]
	%CompareHelp.text = "Release X / □ to return to your preview" if _comparing_saved else "Hold X / □ to feel your saved settings"
	%Save.disabled = _comparing_saved
	%ExportLook.disabled = _comparing_saved
	%ExportLook.text = "Export preview (Y)" if changed else "Export saved (Y)"
	%Save.text = "Save (A / ×)" if changed else "Done (A / ×)"
	%Discard.text = "Discard… (B / ○)" if changed else "Back (B / ○)"

func _compare_saved(held: bool) -> void:
	if held != _comparing_saved:
		_comparing_saved = held
		_preview(look.rates(), look.curve())

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _comparing_saved:
		_compare_saved(false)

func _process(_delta: float) -> void:
	if %Confirmation.visible:
		return
	var stick := Vector2.ZERO
	if player.controller_device >= 0:
		stick = player._get_controller_look()
	var output := SaveManager.Sensitivity.response(stick, player.preview_curve)
	plot.update_sample(player.preview_curve, stick.length())
	%Reading.text = "Stick travel %.0f%%   →   Turn speed %.0f%%" % [stick.length() * 100.0, output.length() * 100.0]

func _input(event: InputEvent) -> void:
	if not is_instance_valid(player):
		return
	if %Confirmation.visible:
		_confirmation_input(event)
		return
	if event is InputEventJoypadMotion:
		# The project's UI arrows bind to the left stick, which does nothing
		# here (aiming is on the right stick). It must never edit a slider or
		# move keyboard focus in the live range.
		if event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_request_exit()
		return
	if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_X:
		if event.device == player.controller_device:
			_compare_saved(event.pressed)
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventJoypadButton or not event.pressed:
		return
	if event.device != player.controller_device:
		if _comparing_saved or not Input.get_connected_joypads().has(event.device):
			return
		player.controller_device = event.device
		_update_device_label()
	var rows := [look.yaw_slider, look.pitch_slider, look.curve_button]
	var viewport := get_viewport()
	var selected := rows.find(viewport.gui_get_focus_owner())
	match event.button_index:
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN:
			var step := 1 if event.button_index == JOY_BUTTON_DPAD_DOWN else -1
			if selected < 0 and step < 0:
				selected = 0 # Wrap up from the action buttons to the last row.
			rows[posmod(selected + step, rows.size())].grab_focus()
		JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			if selected < 0:
				selected = 0
				rows[0].grab_focus()
			if selected == 2:
				look.curve_button.button_pressed = not look.curve_button.button_pressed
			else:
				var slider: HSlider = rows[selected]
				slider.value += DPAD_SPEED_STEP if event.button_index == JOY_BUTTON_DPAD_RIGHT else -DPAD_SPEED_STEP
		JOY_BUTTON_A:
			_save()
		JOY_BUTTON_Y:
			_export_look()
		JOY_BUTTON_B, JOY_BUTTON_BACK:
			_request_exit()
		_:
			return
	viewport.set_input_as_handled()

func _has_edits() -> bool:
	return look.rates() != _starting_rates or look.curve() != _starting_curve

func _save() -> void:
	if _comparing_saved:
		return
	if not _has_edits():
		_back()
		return
	var err := SaveManager.save_controller_look(look.rates(), look.curve())
	if err == OK:
		_show_confirmation(true)
	else:
		%Device.text = "Could not save (%s). Your adjustments are still here." % error_string(err)

func _request_exit() -> void:
	if _has_edits():
		_show_confirmation(false)
	else:
		_back()

func _export_look() -> void:
	if _comparing_saved:
		return
	var saved: bool = %Confirmation.visible or not _has_edits()
	# A slider displays tenths. Preserve the original precision of a saved comparison.
	var rates: Vector2 = SaveManager.get_controller_rates() if saved else look.rates()
	var curve: String = SaveManager.get_controller_curve() if saved else look.curve()
	var report := SensitivityExport.report(rates, curve, "saved" if saved else "preview")
	var message := SensitivityExport.export_and_reveal(report)
	if %Confirmation.visible:
		%ConfirmationMessage.text = message
	else:
		%Device.text = message

func _show_confirmation(saved: bool) -> void:
	_compare_saved(false)
	%CompareBar.hide()
	_return_focus = get_viewport().gui_get_focus_owner()
	var rates: Vector2 = look.rates()
	%SummaryYaw.text = "%.1f°/s" % rates.x
	%SummaryPitch.text = "%.1f°/s" % rates.y
	%SummaryCurve.text = look.curve().capitalize()
	%ConfirmationTitle.text = "Sensitivity saved" if saved else "Discard your changes?"
	%ConfirmationMessage.text = "Play now uses these settings." if saved else "These edits are still in preview."
	%KeepTuning.visible = not saved
	%ExportSaved.visible = saved
	%Finish.text = "Done" if saved else "Discard changes"
	practice_range.process_mode = Node.PROCESS_MODE_DISABLED
	$HUD/Panel.hide()
	$HUD/Crosshair.hide()
	%Confirmation.show()
	if saved:
		%Finish.grab_focus()
	else:
		%KeepTuning.grab_focus()

func _resume_tuning() -> void:
	%Confirmation.hide()
	_preview(look.rates(), look.curve())
	practice_range.process_mode = Node.PROCESS_MODE_INHERIT
	$HUD/Panel.show()
	$HUD/Crosshair.show()
	if is_instance_valid(_return_focus):
		_return_focus.grab_focus()
	else:
		look.yaw_slider.grab_focus()

func _confirmation_input(event: InputEvent) -> void:
	var viewport := get_viewport()
	if event is InputEventJoypadMotion:
		viewport.set_input_as_handled()
		return
	var saved: bool = not %KeepTuning.visible
	if event is InputEventKey:
		if event.is_action_pressed("ui_cancel"):
			viewport.set_input_as_handled()
			if saved:
				_back()
			else:
				_resume_tuning()
		return
	if not event is InputEventJoypadButton:
		return
	viewport.set_input_as_handled()
	if not event.pressed or event.device != player.controller_device:
		return
	match event.button_index:
		JOY_BUTTON_A:
			if saved and %ExportSaved.has_focus():
				_export_look()
			elif saved or %Finish.has_focus():
				_back()
			else:
				_resume_tuning()
		JOY_BUTTON_B, JOY_BUTTON_BACK:
			if saved:
				_back()
			else:
				_resume_tuning()
		JOY_BUTTON_Y:
			if saved:
				_export_look()
		JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			if event.button_index == JOY_BUTTON_DPAD_LEFT:
				if saved:
					%ExportSaved.grab_focus()
				else:
					%KeepTuning.grab_focus()
			else:
				%Finish.grab_focus()

func _back() -> void:
	get_tree().change_scene_to_file(Global.MAIN_MENU_PATH)
