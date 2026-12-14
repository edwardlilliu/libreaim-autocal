extends Node3D
## Unscored range. Edits preview on this player until a successful save.
## The calibrations open it inside their own scene ("Fine-tune"), often with
## their suggestion as a draft; otherwise it starts from the saved settings.
## The bar at the bottom always offers Apply and Cancel.
signal closed(saved: bool) ## Embedded only: the player applied or cancelled

const DPAD_SPEED_STEP := 15.0
const Sensitivity = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")

## Set by the sensitivity calibration before opening this scene:
## {"rates": Vector2, "curve": String, "vertical_curve": String,
## "profile": Dictionary}. Used once.
static var draft: Dictionary = {}

@onready var look = %ControllerLook
@onready var plot = %ResponsePlot
@onready var practice_range: Scenario = $Range
var player: PlayerManager
var _previous_scenario: Dictionary
var _starting_rates: Vector2
var _starting_curve: String
var _starting_vertical_curve: String
var _return_focus: Control
var _comparing_saved := false
## Calibration evidence saved along with the draft, if it came from one
var _draft_profile: Dictionary = {}
var _draft_rates := Vector2.ZERO
var _draft_curves: Array[String] = []
## Set before adding to the tree when a calibration opens the range inside
## its own scene: leaving emits [signal closed] instead of going to the menu
var embedded := false
## What Cancel returns to when nothing changed ("Back to results", ...)
var back_text := "Back"
var _saved := false

func _ready() -> void:
	_previous_scenario = Global.current_scenario
	Global.current_scenario = Global.scenarios["random"].duplicate(true)
	Global.current_scenario["movement_enabled"] = false
	practice_range.initialize()
	player = practice_range.get_player()
	player.controller_only = true
	_starting_rates = look.rates()
	_starting_curve = look.curve()
	_starting_vertical_curve = look.vertical_curve()
	if not draft.is_empty():
		_draft_rates = draft.get("rates", _starting_rates)
		_draft_curves = [Sensitivity.resolve_curve(draft.get("curve", _starting_curve)),
			Sensitivity.resolve_curve(draft.get("vertical_curve", draft.get("curve", _starting_vertical_curve)))]
		_draft_profile = draft.get("profile", {})
		look.set_values(_draft_rates, _draft_curves[0], _draft_curves[1])
		draft = {}
	look.changed.connect(_preview)
	_preview(look.rates(), look.curve(), look.vertical_curve())
	%Save.pressed.connect(_save)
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

func _preview(rates: Vector2, curve: String, vertical_curve: String = "") -> void:
	if vertical_curve.is_empty():
		vertical_curve = curve
	var changed := _has_edits()
	_update_device_label()
	_comparing_saved = _comparing_saved and changed
	player.preview_rates = SaveManager.get_controller_rates() if _comparing_saved else rates
	player.preview_curve = _starting_curve if _comparing_saved else curve
	player.preview_vertical_curve = _starting_vertical_curve if _comparing_saved else vertical_curve
	%Hint.text = "Move the right stick. At 50%% travel: %d%% of full speed left/right, %d%% up/down. Green: left/right • Blue: up/down" % [
		roundi(100.0 * Sensitivity.ResponseCurve.evaluate(player.preview_curve, 0.5)),
		roundi(100.0 * Sensitivity.ResponseCurve.evaluate(player.preview_vertical_curve, 0.5))]
	%CompareBar.visible = not %Confirmation.visible
	# The saved curves stay visible underneath while previewing others
	plot.reference = _starting_curve if player.preview_curve != _starting_curve else ""
	plot.vertical_reference = _starting_vertical_curve if player.preview_vertical_curve != _starting_vertical_curve else ""
	plot.queue_redraw()
	var active := player.preview_rates
	%ActiveLook.text = "%s   ·   %.1f°/s left/right (%s)   ·   %.1f°/s up/down (%s)" % [
		"Saved" if _comparing_saved else ("Suggested" if _is_untouched_draft() else "Preview"),
		active.x, Sensitivity.curve_name(player.preview_curve), active.y, Sensitivity.curve_name(player.preview_vertical_curve)]
	if _comparing_saved:
		%CompareHelp.text = "Release X / □ to return to your preview"
	elif changed:
		%CompareHelp.text = "Hold X / □ to feel your saved settings"
	else:
		%CompareHelp.text = "These are your saved settings. Change one, then hold X / □ to compare."
	%Save.disabled = _comparing_saved or not changed
	%Save.text = "Apply (A / ×)"
	# An untouched suggestion isn't the player's edit: leaving needs no prompt
	%Discard.text = "Cancel (B / ○)" if changed and not _is_untouched_draft() else "%s (B / ○)" % back_text

func _compare_saved(held: bool) -> void:
	if held != _comparing_saved:
		_comparing_saved = held
		_preview(look.rates(), look.curve(), look.vertical_curve())

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _comparing_saved:
		_compare_saved(false)

func _process(_delta: float) -> void:
	if %Confirmation.visible:
		return
	var stick := Vector2.ZERO
	if player.controller_device >= 0:
		stick = player._get_controller_look()
	var output := Sensitivity.response(stick, player.preview_curve, player.preview_vertical_curve)
	plot.update_axes(player.preview_curve, player.preview_vertical_curve, stick)
	%Reading.text = "Left/right: stick %.0f%% → speed %.0f%%   •   Up/down: stick %.0f%% → speed %.0f%%" % [
		absf(stick.x) * 100.0, absf(output.x) * 100.0, absf(stick.y) * 100.0, absf(output.y) * 100.0]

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
	var rows := [look.yaw_slider, look.pitch_slider, look.curve_button, look.vertical_curve_button]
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
			if selected >= 2:
				look.cycle_curve(1 if event.button_index == JOY_BUTTON_DPAD_RIGHT else -1, selected - 2)
			else:
				var slider: HSlider = rows[selected]
				slider.value += DPAD_SPEED_STEP if event.button_index == JOY_BUTTON_DPAD_RIGHT else -DPAD_SPEED_STEP
		JOY_BUTTON_A:
			_save()
		JOY_BUTTON_B, JOY_BUTTON_BACK:
			_request_exit()
		_:
			return
	viewport.set_input_as_handled()

func _has_edits() -> bool:
	return look.rates() != _starting_rates or look.curve() != _starting_curve or look.vertical_curve() != _starting_vertical_curve

## Still exactly the calibration's suggestion
func _is_untouched_draft() -> bool:
	return not _draft_curves.is_empty() and look.rates() == _draft_rates \
		and look.curve() == _draft_curves[0] and look.vertical_curve() == _draft_curves[1]

func _save() -> void:
	if _comparing_saved:
		return
	if not _has_edits():
		return
	var profile := {}
	if not _draft_profile.is_empty():
		# Keep the calibration's evidence, noting whether it was adjusted here
		profile = _draft_profile.duplicate(true)
		profile["fine_tuned"] = not _is_untouched_draft()
		profile["saved_speed"] = look.rates().x
		profile["saved_vertical_speed"] = look.rates().y
		profile["saved_curve"] = look.curve()
		profile["saved_vertical_curve"] = look.vertical_curve()
	var err := SaveManager.save_controller_look(look.rates(), look.curve(), profile, look.vertical_curve())
	if err == OK:
		_saved = true
		if embedded:
			_back()
		else:
			_show_confirmation(true)
	else:
		%Device.text = "Could not save (%s). Your adjustments are still here." % error_string(err)

func _request_exit() -> void:
	if _has_edits() and not _is_untouched_draft():
		_show_confirmation(false)
	else:
		_back()

func _show_confirmation(saved: bool) -> void:
	_compare_saved(false)
	%CompareBar.hide()
	_return_focus = get_viewport().gui_get_focus_owner()
	var rates: Vector2 = look.rates()
	%SummaryYaw.text = "%.1f°/s" % rates.x
	%SummaryPitch.text = "%.1f°/s" % rates.y
	%SummaryCurve.text = "%s left/right • %s up/down" % [Sensitivity.curve_name(look.curve()), Sensitivity.curve_name(look.vertical_curve())]
	%ConfirmationTitle.text = "Sensitivity saved" if saved else "Discard your changes?"
	%ConfirmationMessage.text = "Play now uses these settings." if saved else "These edits are still in preview."
	%KeepTuning.visible = not saved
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
	_preview(look.rates(), look.curve(), look.vertical_curve())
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
			if saved or %Finish.has_focus():
				_back()
			else:
				_resume_tuning()
		JOY_BUTTON_B, JOY_BUTTON_BACK:
			if saved:
				_back()
			else:
				_resume_tuning()
		JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			if event.button_index == JOY_BUTTON_DPAD_LEFT and not saved:
				%KeepTuning.grab_focus()
			else:
				%Finish.grab_focus()

func _back() -> void:
	if embedded:
		closed.emit(_saved)
		return
	get_tree().change_scene_to_file(Global.MAIN_MENU_PATH)
