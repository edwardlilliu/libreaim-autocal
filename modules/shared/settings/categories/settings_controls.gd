extends Control
## Controls settings

const games_sensitivities: Dictionary = {
	"Counter Strike 2": 0.0003840578,
	"Apex Legends": 0.0003840578,
	"Team Fortress 2": 0.0003840578,
	"Valorant": 0.0012220027,
}

@onready var game: OptionButton = $Game
@onready var sensitivity: Control = $Sensitivity
@onready var look = $ControllerLook

func _ready() -> void:
	for sens in games_sensitivities:
		game.add_item(sens)
	sensitivity.value = SaveManager.settings.get_data("controls", "sensitivity")
	var selected = SaveManager.settings.get_data("controls", "sensitivity_game")
	for i in range(game.item_count):
		if selected == game.get_item_text(i):
			game.select(i)
	sensitivity.change_value.connect(_on_sensitivity_change_value)
	game.item_selected.connect(_on_game_item_selected)
	_update_sensitivity_label()
	look.changed.connect(_on_controller_look_changed)
	SaveManager.settings.data_updated.connect(_on_setting_updated)

func _on_controller_look_changed(rates: Vector2, curve: String, vertical_curve: String) -> void:
	var err := SaveManager.save_controller_look(rates, curve, {}, vertical_curve)
	$ControllerError.visible = err != OK
	if err != OK:
		look.set_values(SaveManager.get_controller_rates(), SaveManager.get_controller_curve(), SaveManager.get_controller_vertical_curve())
		$ControllerError.text = "Could not save controller settings (%s)." % error_string(err)

func _on_setting_updated(category: String, id: String, _value: Variant) -> void:
	if category == "controls" and id in ["controller_sensitivity", "controller_vertical_sensitivity", "controller_response_curve", "controller_vertical_response_curve"]:
		look.set_values(SaveManager.get_controller_rates(), SaveManager.get_controller_curve(), SaveManager.get_controller_vertical_curve())

func _on_sensitivity_change_value(value: float) -> void:
	SaveManager.settings.set_data("controls", "sensitivity_game", game.get_item_text(game.get_item_index(game.get_selected_id())))
	SaveManager.settings.set_data("controls", "sensitivity_game_value", games_sensitivities.get(game.get_item_text(game.get_selected_id())) )
	SaveManager.settings.set_data("controls", "sensitivity", float(value))
	_update_sensitivity_label()

func _on_game_item_selected(index: int) -> void:
	SaveManager.settings.set_data("controls", "sensitivity_game", game.get_item_text(index))
	SaveManager.settings.set_data("controls", "sensitivity_game_value", games_sensitivities.get(game.get_item_text(index)))
	_update_sensitivity_label()

func _update_sensitivity_label() -> void:
	var this_sensitivity: float = SaveManager.settings.get_data("controls", "sensitivity") \
		* SaveManager.settings.get_data("controls", "sensitivity_game_value")
	$SensitivityLabel.text = "Mouse rotation (rad/pixel): " + str(this_sensitivity)
