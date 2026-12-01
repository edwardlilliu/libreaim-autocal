extends Node3D
## Unscored range. Changes preview on this player until Save is pressed.
const DPAD_SPEED_STEP := 15.0

@onready var look = %ControllerLook
@onready var plot = %ResponsePlot
@onready var practice_range: Scenario = $Range
var player: PlayerManager
var _previous_scenario: Dictionary

func _ready() -> void:
	_previous_scenario = Global.current_scenario
	Global.current_scenario = Global.scenarios["random"].duplicate(true)
	Global.current_scenario["movement_enabled"] = false
	practice_range.initialize()
	player = practice_range.get_player()
	player.controller_only = true
	look.changed.connect(_preview)
	_preview(look.rates(), look.curve())
	%Save.pressed.connect(_save)
	%Discard.pressed.connect(_back)
	Input.joy_connection_changed.connect(_on_device_changed)
	_select_device()
	look.yaw_slider.grab_focus()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _exit_tree() -> void:
	Global.current_scenario = _previous_scenario

func _select_device() -> void:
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
	player.preview_rates = rates
	player.preview_curve = curve
	%Hint.text = "Half tilt gives half speed." if curve == SaveManager.Sensitivity.LINEAR else "Half tilt gives quarter speed. Full tilt still gives full speed."

func _process(_delta: float) -> void:
	var stick := Vector2.ZERO
	if player.controller_device >= 0:
		stick = player._get_controller_look()
	var output := SaveManager.Sensitivity.response(stick, player.preview_curve)
	plot.update_sample(player.preview_curve, stick.length())
	%Reading.text = "Stick %.0f%%   →   Turn speed %.0f%%" % [stick.length() * 100.0, output.length() * 100.0]

func _input(event: InputEvent) -> void:
	if not is_instance_valid(player):
		return
	if event is InputEventJoypadMotion:
		# The project's UI arrows also bind to the left stick. Aiming must
		# never edit a slider or move keyboard focus in the live range.
		if event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()
		return
	if not event is InputEventJoypadButton or not event.pressed:
		return
	if event.device != player.controller_device:
		if not Input.get_connected_joypads().has(event.device):
			return
		player.controller_device = event.device
		_update_device_label()
	var rows := [look.yaw_slider, look.pitch_slider, look.curve_button]
	var viewport := get_viewport()
	var selected := rows.find(viewport.gui_get_focus_owner())
	match event.button_index:
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN:
			var step := 1 if event.button_index == JOY_BUTTON_DPAD_DOWN else -1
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
		JOY_BUTTON_B, JOY_BUTTON_BACK:
			_back()
		_:
			return
	viewport.set_input_as_handled()

func _save() -> void:
	var err := SaveManager.save_controller_look(look.rates(), look.curve())
	if err == OK:
		_back()
	else:
		%Device.text = "Could not save (%s). Your adjustments are still here." % error_string(err)

func _back() -> void:
	get_tree().change_scene_to_file(Global.MAIN_MENU_PATH)
