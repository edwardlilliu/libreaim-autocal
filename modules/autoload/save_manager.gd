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

func get_controller_curve() -> String:
	var curve: Variant = settings.get_data("controls", "controller_response_curve", Sensitivity.LINEAR)
	return Sensitivity.PRECISION if curve is String and curve == Sensitivity.PRECISION else Sensitivity.LINEAR

## The optional comparison changes the overall speed while preserving axis preferences.
func save_controller_sensitivity(speed: float, profile: Dictionary = {}) -> Error:
	return save_controller_look(Sensitivity.scale_rates(get_controller_rates(), speed), get_controller_curve(), profile)

func save_controller_look(rates: Vector2, curve: String, profile: Dictionary = {}) -> Error:
	rates = Vector2(Sensitivity.resolve_speed(rates.x), Sensitivity.resolve_speed(rates.y))
	curve = Sensitivity.PRECISION if curve == Sensitivity.PRECISION else Sensitivity.LINEAR
	if profile.is_empty() and rates == get_controller_rates() and curve == get_controller_curve():
		return OK
	var config := settings.get_file()
	var changes := {
		"controller_sensitivity": rates.x,
		"controller_vertical_sensitivity": rates.y,
		"controller_response_curve": curve,
		"sensitivity_profile": null if profile.is_empty() else profile,
	}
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
