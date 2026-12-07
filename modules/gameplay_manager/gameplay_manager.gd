extends Node3D
## Manager of the game world during gameplay

## Timer length for scenarios without a time limit ("time = 0" in info.cfg).
## Those rounds end when the scenario emits finished, and the timer counts up.
const UNLIMITED_TIME: float = 86400.0

## Number of targets destroyed by the player
var _targets_destroyed: int = 0
## Number of shots hitted by the player
var _hitted_shots: int = 0
## Number of shots missed by the player
var _missed_shots: int = 0
## Hits on the small critical area / the larger general area of the targets
var _critical_hits: int = 0
var _general_hits: int = 0

var _score_per_hit: int = 1
var _accuracy_multiplier: bool = false
var _time_limited: bool = true

var _scenario: Scenario
@export var _timer: Timer
@export var _gameplay_ui: GameplayUI

func _ready() -> void:
	if Global.current_scenario:
		var time: float = Global.current_scenario.get("time", 30)
		_time_limited = time > 0
		_timer.wait_time = time if _time_limited else UNLIMITED_TIME
		_score_per_hit = Global.current_scenario.get("score_per_hit", _score_per_hit)
		_accuracy_multiplier = Global.current_scenario.get("accuracy_multiplier", _accuracy_multiplier)
	_load_scenario()
	_scenario.target_destroyed.connect(_on_target_destroyed)
	_scenario.target_hitted.connect(_on_target_hitted)
	_scenario.target_zone_hitted.connect(_on_target_zone_hitted)
	_scenario.finished.connect(_on_scenario_finished)
	_scenario.get_player().connect("missed", Callable(self, "_on_target_missed"))
	_gameplay_ui.initialize(_timer, _scenario.get_player())
	$WorldEnvironment.environment.background_color = SaveManager.settings.get_data("video_world", "ambient_color")

func _process(_delta: float) -> void:
	if not _time_limited:
		# No time limit: show the time spent so far
		var elapsed := 0.0 if _timer.is_stopped() else _timer.wait_time - _timer.time_left
		_gameplay_ui.update_timer_ui(elapsed)
	elif _timer.is_stopped():
		_gameplay_ui.update_timer_ui(_timer.wait_time)
	else:
		_gameplay_ui.update_timer_ui(_timer.time_left)

func _on_timer_timeout() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_timer.stop()
	var high_score := HighScoreManager.get_high_score(Global.current_scenario.id)
	HighScoreManager.save_high_score(Global.current_scenario.id, _get_score())
	_scenario.get_player().queue_free()
	$PauseUI.queue_free()
	$EndGameUI.set_score(_get_score(), high_score, _get_accuracy())
	$EndGameUI.set_hit_zones(_critical_hits, _general_hits)
	_gameplay_ui.visible = false
	$EndGameUI.visible = true

## The scenario ended the round itself (e.g. all calibration stages done)
func _on_scenario_finished() -> void:
	_on_timer_timeout()

func _on_target_destroyed() -> void:
	_play_destroyed_sound()
	_targets_destroyed += 1
	_gameplay_ui.target_destroyed(_get_score(), _get_accuracy())

func _on_target_missed() -> void:
	_missed_shots += 1
	_gameplay_ui.update_score(_get_score(), _get_accuracy())

func _on_target_hitted() -> void:
	_hitted_shots += 1
	_gameplay_ui.update_score(_get_score(), _get_accuracy())

func _on_target_zone_hitted(zone: StringName) -> void:
	if zone == &"critical":
		_critical_hits += 1
	elif zone == &"general":
		_general_hits += 1

func _play_destroyed_sound() -> void:
	var destroyed_sound: AudioStreamPlayer = $DestroySound
	destroyed_sound.pitch_scale = randf_range(0.95, 1.05)
	destroyed_sound.play()

func _get_score() -> int:
	if Global.current_scenario:
		var score = _hitted_shots * _score_per_hit
		if _accuracy_multiplier:
			score = score * (_get_accuracy() / 100)
		return score
	else:
		return _hitted_shots

func _get_accuracy() -> float:
	if _missed_shots == 0:
		return 100
	if _hitted_shots == 0:
		return 0
	return (float(_hitted_shots) / (float(_hitted_shots) + float(_missed_shots))) * 100

func _load_scenario() -> void:
	var scenario_resource = load(Global.current_scenario.path + "scenario.tscn")
	var new_scenario: Node = scenario_resource.instantiate()
	%LevelSpawner.add_child(new_scenario)
	new_scenario.initialize()
	_scenario = new_scenario
