extends Node
## Manages the save files

const Sensitivity = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")
var settings: SaveFile
var highscores: SaveFile

func _ready() -> void:
	settings = SaveFile.new()
	settings.initialize("user://data/settings.cfg", "res://assets/default_data/data/settings.cfg")
	highscores = SaveFile.new()
	highscores.initialize("user://data/highscores.cfg")

func get_controller_sensitivity() -> float:
	return Sensitivity.resolve_speed(settings.get_data("controls", "controller_sensitivity", Sensitivity.DEFAULT_SPEED))

func get_controller_rates() -> Vector2:
	var horizontal := get_controller_sensitivity()
	var vertical: Variant = settings.get_data("controls", "controller_vertical_sensitivity", horizontal)
	if not (vertical is int or vertical is float) or not is_finite(float(vertical)) or float(vertical) <= 0:
		vertical = horizontal
	return Vector2(horizontal, Sensitivity.resolve_speed(vertical))

## Left/right stick response: "linear", "precision" or a custom point list
## (see response_curve.gd)
func get_controller_curve() -> String:
	return Sensitivity.resolve_curve(settings.get_data("controls", "controller_response_curve", Sensitivity.LINEAR))

## Up/down stick response. Settings saved before the axes had their own curves
## use the left/right curve for both.
func get_controller_vertical_curve() -> String:
	var curve: Variant = settings.get_data("controls", "controller_vertical_response_curve", "")
	if not curve is String or (curve as String).is_empty():
		return get_controller_curve()
	return Sensitivity.resolve_curve(curve)

## The last custom (generated) curve saved for an axis ("x" left/right, "y"
## up/down), kept after switching to a preset so it stays selectable. Empty if
## there has never been one.
func get_controller_custom_curve(axis: String = "x") -> String:
	var key := "controller_custom_curve" if axis == "x" else "controller_vertical_custom_curve"
	var curve := Sensitivity.resolve_curve(settings.get_data("controls", key, ""))
	return curve if Sensitivity.ResponseCurve.is_points(curve) else ""

## The optional comparison changes the overall speed while preserving axis preferences.
func save_controller_sensitivity(speed: float, profile: Dictionary = {}) -> Error:
	return save_controller_look(Sensitivity.scale_rates(get_controller_rates(), speed), get_controller_curve(), profile, get_controller_vertical_curve())

## [param vertical_curve] empty: up/down uses [param curve] too
func save_controller_look(rates: Vector2, curve: String, profile: Dictionary = {}, vertical_curve: String = "") -> Error:
	rates = Vector2(Sensitivity.resolve_speed(rates.x), Sensitivity.resolve_speed(rates.y))
	curve = Sensitivity.resolve_curve(curve)
	vertical_curve = curve if vertical_curve.is_empty() else Sensitivity.resolve_curve(vertical_curve)
	if profile.is_empty() and rates == get_controller_rates() and curve == get_controller_curve() \
			and vertical_curve == get_controller_vertical_curve():
		return OK
	var config := settings.get_file()
	var changes := {
		"controller_sensitivity": rates.x,
		"controller_vertical_sensitivity": rates.y,
		"controller_response_curve": curve,
		"controller_vertical_response_curve": vertical_curve,
		"sensitivity_profile": null if profile.is_empty() else profile,
	}
	if Sensitivity.ResponseCurve.is_points(curve):
		changes["controller_custom_curve"] = curve
	if Sensitivity.ResponseCurve.is_points(vertical_curve):
		changes["controller_vertical_custom_curve"] = vertical_curve
	var previous := {}
	for key: String in changes:
		previous[key] = config.get_value("controls", key) if config.has_section_key("controls", key) else null
		config.set_value("controls", key, changes[key])
	var err := settings.save_data()
	if err != OK:
		for key: String in previous:
			config.set_value("controls", key, previous[key])
		return err
	for key: String in changes:
		settings.data_updated.emit("controls", key, changes[key])
	return OK

## How the sensitivity calibration weighs quick turning: "precise",
## "balanced" or "fast"
func get_controller_turn_style() -> String:
	var style: Variant = settings.get_data("controls", "controller_turn_style", "balanced")
	return style if style in ["precise", "balanced", "fast"] else "balanced"

func save_controller_turn_style(style: String) -> void:
	if style in ["precise", "balanced", "fast"] and style != get_controller_turn_style():
		settings.set_data("controls", "controller_turn_style", style)

## Measurements from earlier sensitivity calibrations of one controller,
## oldest first. Later runs are combined with them so results settle instead
## of jumping around from one run to the next.
func get_calibration_history(controller_guid: String) -> Array[Dictionary]:
	var runs: Array[Dictionary] = []
	var history: Variant = settings.get_data("controls", "controller_calibration_history", {})
	if history is Dictionary and history.get(controller_guid) is Array:
		for run: Variant in history[controller_guid]:
			if run is Dictionary:
				runs.append(run)
	return runs

## Keeps the last [param keep] runs per controller
func add_calibration_run(controller_guid: String, run: Dictionary, keep: int = 5) -> Error:
	var history: Variant = settings.get_data("controls", "controller_calibration_history", {})
	history = (history as Dictionary).duplicate(true) if history is Dictionary else {}
	var runs: Array = get_calibration_history(controller_guid)
	runs.append(run)
	history[controller_guid] = runs.slice(maxi(runs.size() - keep, 0))
	var config := settings.get_file()
	var previous: Variant = config.get_value("controls", "controller_calibration_history") \
		if config.has_section_key("controls", "controller_calibration_history") else null
	config.set_value("controls", "controller_calibration_history", history)
	var err := settings.save_data()
	if err != OK:
		config.set_value("controls", "controller_calibration_history", previous)
	return err

## Forgets earlier calibration runs of one controller
func clear_calibration_history(controller_guid: String) -> Error:
	var history: Variant = settings.get_data("controls", "controller_calibration_history", {})
	if not history is Dictionary or not history.has(controller_guid):
		return OK
	history = (history as Dictionary).duplicate(true)
	history.erase(controller_guid)
	settings.get_file().set_value("controls", "controller_calibration_history", history)
	return settings.save_data()

class SaveFile:
	signal data_updated(category: String, id: String, value: Variant)
	
	var _path: String
	var _default_data_path: String
	var _file := ConfigFile.new()

	func initialize(new_path: String, new_default_data_path: String = "") -> void:
		if not DirAccess.dir_exists_absolute(new_path.get_base_dir()):
			DirAccess.make_dir_recursive_absolute(new_path.get_base_dir())
		_path = new_path
		_default_data_path = new_default_data_path
		if !FileAccess.file_exists(_path):
			if _default_data_path != "":
				_file.load(_default_data_path)
			save_data()
		else:
			load_data()

	func save_data() -> Error:
		return _file.save(_path)

	func load_data() -> void:
		_file.load(_path)

	func get_file() -> ConfigFile:
		return _file

	func set_data(category: String, id: String, value: Variant) -> void:
		_file.set_value(category, id, value)
		save_data()
		data_updated.emit(category, id, value)

	func get_data(category: String, id: String, default: Variant = null) -> Variant:
		if _file.has_section_key(category, id):
			return _file.get_value(category, id, default)
		elif default == null:
			return get_default_data(category, id)
		else:
			return default

	func get_default_data(category: String, id: String) -> Variant:
		var default_file := ConfigFile.new()
		default_file.load(_default_data_path)
		if default_file.has_section_key(category, id):
			return default_file.get_value(category, id)
		return null

	## Resets file to default value
	func set_default_data(category: String, id: String) -> void:
		var default_data: Variant = get_default_data(category, id)
		if default_data != null:
			_file.set_value(category, id, default_data)
			save_data()
