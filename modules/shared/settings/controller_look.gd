extends VBoxContainer
## Shared look controls for the range, main menu and pause menu.
signal changed(rates: Vector2, curve: String)

# The sliders display tenths, but a calibrated speed can be more precise.
var _loaded_rates: Vector2
var _loaded_positions: Vector2

@onready var yaw_slider: HSlider = %ControllerSpeed
@onready var pitch_slider: HSlider = %VerticalSpeed
@onready var curve_button: Button = %Curve

func _ready() -> void:
	for slider in [yaw_slider, pitch_slider]:
		slider.min_value = SaveManager.Sensitivity.MIN_SPEED
		slider.max_value = SaveManager.Sensitivity.MAX_SPEED
		slider.value_changed.connect(_on_speed_changed)
	curve_button.toggled.connect(_on_curve_toggled)
	set_values(SaveManager.get_controller_rates(), SaveManager.get_controller_curve())

func rates() -> Vector2:
	var positions := Vector2(yaw_slider.value, pitch_slider.value)
	return Vector2(
		_loaded_rates.x if positions.x == _loaded_positions.x else positions.x,
		_loaded_rates.y if positions.y == _loaded_positions.y else positions.y)

func curve() -> String:
	return SaveManager.Sensitivity.PRECISION if curve_button.button_pressed else SaveManager.Sensitivity.LINEAR

func set_values(speeds: Vector2, shape: String) -> void:
	yaw_slider.set_value_no_signal(speeds.x)
	pitch_slider.set_value_no_signal(speeds.y)
	curve_button.set_pressed_no_signal(shape == SaveManager.Sensitivity.PRECISION)
	_refresh_labels()
	_loaded_rates = speeds
	_loaded_positions = Vector2(yaw_slider.value, pitch_slider.value)

func _on_curve_toggled(_pressed: bool) -> void:
	_refresh_labels()
	changed.emit(rates(), curve())

func _on_speed_changed(_value: float) -> void:
	_refresh_labels()
	changed.emit(rates(), curve())

func _refresh_labels() -> void:
	%YawValue.text = "%.1f°/s" % yaw_slider.value
	%TurnAround.text = SaveManager.Sensitivity.turn_around_hint(yaw_slider.value)
	%PitchValue.text = "%.1f°/s" % pitch_slider.value
	curve_button.text = "Precision" if curve_button.button_pressed else "Linear"
