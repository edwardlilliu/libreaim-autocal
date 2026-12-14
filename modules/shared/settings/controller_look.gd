extends VBoxContainer
## Shared look controls for the range, main menu and pause menu.
## Left/right and up/down each have a speed and a stick response curve.
signal changed(rates: Vector2, curve: String, vertical_curve: String)

const Sensitivity = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")

# The sliders display tenths, but a calibrated speed can be more precise.
var _loaded_rates: Vector2
var _loaded_positions: Vector2

@onready var yaw_slider: HSlider = %ControllerSpeed
@onready var pitch_slider: HSlider = %VerticalSpeed
@onready var curve_button: Button = %Curve
@onready var vertical_curve_button: Button = %VerticalCurve

var _curves: Array[String] = [Sensitivity.LINEAR, Sensitivity.LINEAR]
## The custom (generated) curve of each axis this control has been given. It
## stays selectable while cycling through the presets.
var _custom: Array[String] = ["", ""]

func _ready() -> void:
	for slider in [yaw_slider, pitch_slider]:
		slider.min_value = Sensitivity.MIN_SPEED
		slider.max_value = Sensitivity.MAX_SPEED
		slider.value_changed.connect(_on_speed_changed)
	curve_button.pressed.connect(cycle_curve.bind(1, 0))
	vertical_curve_button.pressed.connect(cycle_curve.bind(1, 1))
	_custom = [SaveManager.get_controller_custom_curve("x"), SaveManager.get_controller_custom_curve("y")]
	set_values(SaveManager.get_controller_rates(), SaveManager.get_controller_curve(), SaveManager.get_controller_vertical_curve())

func rates() -> Vector2:
	var positions := Vector2(yaw_slider.value, pitch_slider.value)
	return Vector2(
		_loaded_rates.x if positions.x == _loaded_positions.x else positions.x,
		_loaded_rates.y if positions.y == _loaded_positions.y else positions.y)

## Left/right: "linear", "precision" or a custom point list
func curve() -> String:
	return _curves[0]

## Up/down: "linear", "precision" or a custom point list
func vertical_curve() -> String:
	return _curves[1]

## Linear, Precision, and the axis's custom curve when there is one
func curve_options(axis: int = 0) -> Array[String]:
	var options: Array[String] = [Sensitivity.LINEAR, Sensitivity.PRECISION]
	if not _custom[axis].is_empty():
		options.append(_custom[axis])
	return options

## Selects the next (step 1) or previous (step -1) curve of an axis
## (0 left/right, 1 up/down)
func cycle_curve(step: int = 1, axis: int = 0) -> void:
	var options := curve_options(axis)
	set_curve(options[posmod(options.find(_curves[axis]) + step, options.size())], axis)

func set_curve(shape: String, axis: int = 0) -> void:
	shape = Sensitivity.resolve_curve(shape)
	if shape == _curves[axis]:
		return
	_set_curve_no_signal(shape, axis)
	_refresh_labels()
	changed.emit(rates(), curve(), vertical_curve())

## [param vertical_shape] empty: up/down uses [param shape] too
func set_values(speeds: Vector2, shape: String, vertical_shape: String = "") -> void:
	yaw_slider.set_value_no_signal(speeds.x)
	pitch_slider.set_value_no_signal(speeds.y)
	_set_curve_no_signal(Sensitivity.resolve_curve(shape), 0)
	_set_curve_no_signal(Sensitivity.resolve_curve(shape if vertical_shape.is_empty() else vertical_shape), 1)
	_refresh_labels()
	_loaded_rates = speeds
	_loaded_positions = Vector2(yaw_slider.value, pitch_slider.value)

func _set_curve_no_signal(shape: String, axis: int) -> void:
	_curves[axis] = shape
	if Sensitivity.ResponseCurve.is_points(shape):
		_custom[axis] = shape

func _on_speed_changed(_value: float) -> void:
	_refresh_labels()
	changed.emit(rates(), curve(), vertical_curve())

func _refresh_labels() -> void:
	%YawValue.text = "%.1f°/s" % yaw_slider.value
	%TurnAround.text = Sensitivity.turn_around_hint(yaw_slider.value)
	%PitchValue.text = "%.1f°/s" % pitch_slider.value
	curve_button.text = Sensitivity.curve_name(_curves[0])
	vertical_curve_button.text = Sensitivity.curve_name(_curves[1])
