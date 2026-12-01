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

## Commit the active speed and its evidence together. A manual change retires
## evidence for the previous speed. Notify live controls only after a successful save.
func save_controller_sensitivity(speed: float, profile: Dictionary = {}) -> Error:
	var config := settings.get_file()
	var previous_speed: Variant = null
	var previous_profile: Variant = null
	if config.has_section_key("controls", "controller_sensitivity"):
		previous_speed = config.get_value("controls", "controller_sensitivity")
	if config.has_section_key("controls", "sensitivity_profile"):
		previous_profile = config.get_value("controls", "sensitivity_profile")
	speed = Sensitivity.resolve_speed(speed)
	if profile.is_empty() and (previous_speed is float or previous_speed is int) and float(previous_speed) == speed:
		return OK
	config.set_value("controls", "controller_sensitivity", speed)
	config.set_value("controls", "sensitivity_profile", null if profile.is_empty() else profile)
	var err := settings.save_data()
	if err != OK:
		config.set_value("controls", "controller_sensitivity", previous_speed)
		config.set_value("controls", "sensitivity_profile", previous_profile)
		return err
	settings.data_updated.emit("controls", "controller_sensitivity", speed)
	settings.data_updated.emit("controls", "sensitivity_profile", profile)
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
