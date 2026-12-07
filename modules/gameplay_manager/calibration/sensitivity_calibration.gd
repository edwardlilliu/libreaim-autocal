extends Node3D
## Short, controller-only comparison of turn speeds with explicit apply.
## The existing aim-test scenario supplies its targets; ordinary Play is unchanged.

const Benchmark = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")
const SensitivityExport = preload("res://modules/gameplay_manager/calibration/sensitivity_export.gd")
const Crosshair = preload("res://modules/shared/crosshair.gd")
const AIM_SCENE = preload("res://assets/default_data/custom_resources/calibrations/aim_test/scenario.tscn")
const ACCENT := Color("a8e6cf")
const CUE_HOLD := 1.0
const CUE_FADE := 0.4

enum Phase { SETUP, RUNNING, PAUSED, RESULTS, INTERRUPTED }
var _phase: Phase = Phase.SETUP
var _previous_scenario: Dictionary
var _baseline: float
var _baseline_rates: Vector2
var _trial_curve: String
var _device: int = -1
var _device_name: String = ""
var _device_guid: String = ""
var _speeds: Array[float] = []
var _index: int = 0
var _search_results: Array[Dictionary] = []
var _curve_trial_samples: Array[Dictionary] = []
var _recommendation: Dictionary = {}
var _round_active: bool = false
var _elapsed: float = 0.0
var _shots: int = 0
var _hits: int = 0
## Hits on the small critical area / the larger general area this round
var _critical_hits: int = 0
var _general_hits: int = 0
var _last_hit_time: float = 0.0
var _times: Array[float] = []
var _scenario: Node3D
var _player: PlayerManager
var _spawner: CalibrationTargetSpawner
var _canvas: CanvasLayer
var _screen: Control
var _panel: PanelContainer
var _body: VBoxContainer
var _hud: Control
var _hud_panel: PanelContainer
var _hud_text: Label
var _round_cue: Label
var _device_picker: OptionButton
var _start_button: Button
var _manual_speed: SpinBox
var _status: Label
var _session_seed: int

func _ready() -> void:
	_previous_scenario = Global.current_scenario.duplicate(true)
	_baseline = _saved_speed()
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	Input.joy_connection_changed.connect(_on_controller_changed)
	_build_ui()
	_show_setup()

func _exit_tree() -> void:
	Global.current_scenario = _previous_scenario
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _saved_speed() -> float:
	return SaveManager.get_controller_sensitivity()

func _build_ui() -> void:
	_canvas = CanvasLayer.new()
	add_child(_canvas)
	_screen = Control.new()
	_canvas.add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("111c29")
	_screen.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size.x = 1000
	_panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(_panel)
	var margins := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 32)
	_panel.add_child(margins)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 18)
	margins.add_child(_body)
	_hud = Control.new()
	_canvas.add_child(_hud)
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_panel = PanelContainer.new()
	_hud_panel.position = Vector2(28, 24)
	_hud_panel.add_theme_stylebox_override("panel", _panel_style())
	_hud.add_child(_hud_panel)
	_hud_text = Label.new()
	_hud_text.add_theme_font_size_override("font_size", 24)
	_hud_panel.add_child(_hud_text)
	var crosshair := Control.new()
	crosshair.name = "Crosshair"
	crosshair.set_script(Crosshair)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(crosshair)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_round_cue = Label.new()
	_round_cue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_round_cue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_cue.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_round_cue.add_theme_font_size_override("font_size", 22)
	_round_cue.add_theme_stylebox_override("normal", _panel_style())
	_round_cue.add_theme_color_override("font_color", ACCENT)
	_hud.add_child(_round_cue)
	_round_cue.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_round_cue.offset_left = -172
	_round_cue.offset_right = 172
	_round_cue.offset_top = 58
	_round_cue.offset_bottom = 110
	_round_cue.hide()
	_hud.hide()

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("1b2a3a")
	style.set_corner_radius_all(16)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style

func _clear_screen(title: String, description: String) -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_hud.hide()
	_screen.show()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_label(title, 40)
	_label(description, 22)

func _label(text: String, size: int = 22, color: Color = Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 900
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	_body.add_child(label)
	return label

func _buttons() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_body.add_child(row)
	return row

func _button(row: HBoxContainer, text: String, action: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 52)
	button.add_theme_font_size_override("font_size", 22)
	if primary:
		button.add_theme_color_override("font_color", ACCENT)
	button.pressed.connect(action)
	row.add_child(button)
	return button

func _show_setup(message: String = "") -> void:
	_clear_round()
	_phase = Phase.SETUP
	_baseline = _saved_speed()
	_clear_screen("Which turn speed helps you aim?", "Each round changes how fast the camera turns when you move the left stick. Try to hit %d targets quickly, with as few misses as you can." % Benchmark.TARGET_COUNT)
	var rates := SaveManager.get_controller_rates()
	_label("Your saved speed     %.1f°/s left/right    •    %.1f°/s up/down" % [rates.x, rates.y], 24, ACCENT)
	_label("°/s means degrees per second. " + Benchmark.turn_around_hint(rates.x), 22)
	_label("Shoot with RT/R2. Try your saved speed and up to two others. The next round starts after %d hits or %d seconds." % [Benchmark.TARGET_COUNT, int(Benchmark.ROUND_TIMEOUT)], 22)
	var row := _buttons()
	_device_picker = OptionButton.new()
	_device_picker.custom_minimum_size = Vector2(460, 48)
	_device_picker.add_theme_font_size_override("font_size", 22)
	row.add_child(_device_picker)
	var actions := _buttons()
	_start_button = _button(actions, "Start comparison", _begin_session, true)
	_button(actions, "Back to menu", _back)
	var manual_hint := _label("Set the left/right speed yourself. Up/down speed scales with it.", 20)
	var manual_row := _buttons()
	_manual_speed = SpinBox.new()
	_manual_speed.min_value = Benchmark.MIN_SPEED
	_manual_speed.max_value = Benchmark.MAX_SPEED
	_manual_speed.step = 0.1
	_manual_speed.value = _baseline
	_manual_speed.suffix = "°/s"
	_manual_speed.custom_minimum_size = Vector2(240, 48)
	manual_row.add_child(_manual_speed)
	_button(manual_row, "Save manual speed", _save_manual)
	_button(manual_row, "Use default (180°/s)", _reset_speed)
	manual_hint.hide()
	manual_row.hide()
	var manual_toggle := _button(actions, "Set speed manually", func():
		manual_row.visible = not manual_row.visible
		manual_hint.visible = manual_row.visible)
	manual_toggle.toggle_mode = true
	var saved: Variant = SaveManager.settings.get_data("controls", "sensitivity_profile", {})
	if saved is Dictionary and saved.get("method") == "quick_comparison" and saved.has("original_vertical_speed"):
		_button(_buttons(), "Export saved comparison", _export_saved_comparison.bind(saved))
	_status = _label(message, 20, ACCENT)
	_refresh_controllers()
	if not _start_button.disabled:
		_start_button.grab_focus()

func _refresh_controllers() -> void:
	if _phase != Phase.SETUP or not is_instance_valid(_device_picker):
		return
	var selected := _device_picker.get_selected_id()
	_device_picker.clear()
	var devices := Input.get_connected_joypads()
	for id in devices:
		_device_picker.add_item(Input.get_joy_name(id), id)
		if id == selected:
			_device_picker.select(_device_picker.item_count - 1)
	_start_button.disabled = devices.is_empty()
	if devices.is_empty():
		_device_picker.add_item("Connect a controller to start", -1)
	_status.visible = not _status.text.is_empty()

func _save_manual() -> void:
	_manual_speed.apply()
	_save_setup_speed(_manual_speed.value)

func _reset_speed() -> void:
	_save_setup_speed(Benchmark.DEFAULT_SPEED)

func _save_setup_speed(speed: float) -> void:
	var err := SaveManager.save_controller_sensitivity(speed)
	if err != OK:
		_status.text = "Could not save controller speed (%s)." % error_string(err)
		_status.show()
		return
	_show_setup("Saved %.1f°/s for Play." % speed)

func _begin_session() -> void:
	if Input.get_connected_joypads().is_empty():
		_refresh_controllers()
		return
	_device = _device_picker.get_selected_id()
	if not Input.get_connected_joypads().has(_device):
		return
	_device_name = Input.get_joy_name(_device)
	_device_guid = Input.get_joy_guid(_device)
	_start_comparison()

func _start_comparison() -> void:
	_baseline_rates = SaveManager.get_controller_rates()
	_baseline = _baseline_rates.x
	_trial_curve = SaveManager.get_controller_curve()
	_session_seed = randi_range(1, 100000000)
	_search_results.clear()
	_curve_trial_samples.clear()
	_recommendation = {}
	_speeds = Benchmark.candidates(_baseline)
	_speeds.shuffle()
	_index = 0
	_start_round()

func _start_round() -> void:
	if not _selected_controller_connected():
		_interrupt("Controller disconnected. Reconnect it and restart calibration so the comparison stays consistent.")
		return
	_clear_round()
	Global.current_scenario = Global.calibrations["aim_test"].duplicate(true)
	var speed := _speeds[_index]
	var cue := "Your saved speed"
	if not is_equal_approx(speed, _baseline):
		cue = "↑ Faster than saved" if speed > _baseline else "↓ Slower than saved"
	_round_cue.text = "%s   ·   %.1f°/s" % [cue, speed]
	_round_cue.modulate.a = 1.0
	_round_cue.show()
	_scenario = AIM_SCENE.instantiate()
	# This flow supplies its own instructions, timer, and results.
	var old_hud := _scenario.get_node("CalibrationHUD")
	_scenario.remove_child(old_hud)
	old_hud.free()
	_spawner = _scenario.get_node("CalibrationTargetSpawner")
	_spawner.sequence_seed = _session_seed
	for i in range(_spawner.stages.size()):
		_spawner.stages[i] = _spawner.stages[i].duplicate()
		_spawner.stages[i].hits_required = Benchmark.HITS_PER_STAGE
		_spawner.stages[i].target_radius = maxf(_spawner.stages[i].target_radius,
			_spawner.stages[i].target_distance * Benchmark.TARGET_RADIUS_RATIO)
	_spawner.finished.connect(_on_finished)
	_spawner.ui_areas_provider = _covered_areas
	_scenario.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_scenario)
	_scenario.initialize()
	_player = _scenario.get_player()
	_player.controller_only = true
	_player.controller_device = _device
	_player.preview_rates = _baseline_rates
	_player.preview_curve = _trial_curve
	_player.controller_sensitivity_override = _speeds[_index]
	_player.start_curve_recording()
	_player.shooted.connect(_on_shot)
	_scenario.target_hitted.connect(_on_hit)
	_scenario.target_zone_hitted.connect(_on_zone_hit)
	_elapsed = 0
	_last_hit_time = 0
	_shots = 0
	_hits = 0
	_critical_hits = 0
	_general_hits = 0
	_times.clear()
	_phase = Phase.RUNNING
	_round_active = true
	_screen.hide()
	_hud.show()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_update_hud()

func _covered_areas() -> Array[Rect2]:
	var areas: Array[Rect2] = [_hud_panel.get_global_rect().grow(16)]
	if _round_cue.visible:
		areas.append(_round_cue.get_global_rect().grow(16))
	return areas

func _process(delta: float) -> void:
	if _phase != Phase.RUNNING or not _round_active:
		return
	_elapsed = minf(_elapsed + delta, Benchmark.ROUND_TIMEOUT)
	_update_hud()
	if _elapsed >= Benchmark.ROUND_TIMEOUT:
		_on_finished()

func _update_hud() -> void:
<<<<<<< HEAD
	var total := 3 if _practice else Benchmark.TARGET_COUNT
	var stage := maxi(0, _spawner._stage_index) + 1 if is_instance_valid(_spawner) else 1
	_hud_text.text = "%s • Stage %d / 3\nTargets %d / %d   |   %.1f s\nCritical %d   •   General %d\nEsc / Back: pause" % ["Practice" if _practice else "Measured round", stage, _hits, total, _elapsed, _critical_hits, _general_hits]
=======
	var speed := _speeds[_index]
	_round_cue.modulate.a = 1.0 - clampf((_elapsed - CUE_HOLD) / CUE_FADE, 0.0, 1.0)
	_round_cue.visible = _elapsed < CUE_HOLD + CUE_FADE
	var remaining := ceili(Benchmark.ROUND_TIMEOUT - _elapsed)
	_hud_text.text = "Round %d of %d   •   %s\nLeft/right %.1f°/s\n%d/%d targets hit   •   %d s left\nEsc / Back to pause" % [
		_index + 1, _speeds.size(), _speed_label(speed), speed, _hits, Benchmark.TARGET_COUNT, remaining]
>>>>>>> e6740488625af7005bd57fb6c9544d305bce306f

func _speed_label(speed: float) -> String:
	if is_equal_approx(speed, _baseline):
		return "Your saved speed"
	return "Faster turn" if speed > _baseline else "Slower turn"

func _on_shot() -> void:
	if _round_active and _phase == Phase.RUNNING:
		_shots += 1

func _on_hit() -> void:
	if _round_active and _phase == Phase.RUNNING:
		_hits += 1
		_times.append(_elapsed - _last_hit_time)
		_last_hit_time = _elapsed

func _on_zone_hit(zone: StringName) -> void:
	if _round_active and _phase == Phase.RUNNING:
		if zone == &"critical":
			_critical_hits += 1
		elif zone == &"general":
			_general_hits += 1

func _on_finished() -> void:
	if not _round_active:
		return
	_round_active = false
	_finish_round.call_deferred()

func _finish_round() -> void:
	if _phase != Phase.RUNNING:
		return

<<<<<<< HEAD
	var curve_samples: Array[Dictionary] = []

	if not _practice and is_instance_valid(_player):
		curve_samples = _player.stop_curve_recording()

		_curve_trial_samples.append({
			"speed": float(_queue[_index].speed),
			"validation": _validation,
			"samples": curve_samples
		})

	var result := Benchmark.result(float(_queue[_index].speed), _elapsed, _shots, _hits, _times, _device_name, _device_guid)
	# Kept with each round (and in the saved profile) so later tuning can look
	# at hit quality, not only time and accuracy
	result["critical_hits"] = _critical_hits
	result["general_hits"] = _general_hits
=======
	var speed := _speeds[_index]
	_curve_trial_samples.append({"speed": speed, "samples": _player.stop_curve_recording()})
	_search_results.append(Benchmark.result(speed, _elapsed, _shots, _hits, _times, _device_name, _device_guid))
>>>>>>> e6740488625af7005bd57fb6c9544d305bce306f
	_clear_round()
	_index += 1
	if _index < _speeds.size():
		_start_round()
		return
	_recommendation = Benchmark.choose(_search_results, _baseline)
	if not _recommendation.is_empty() and is_equal_approx(_recommendation.speed, _baseline):
		_recommendation = {}
	_show_results()

func _show_results(save_error: String = "") -> void:
	_phase = Phase.RESULTS
<<<<<<< HEAD
	_clear_screen("A faster setting to try" if _validated else "No clear improvement found", "These short trials are a starting point, not a guarantee of your ideal sensitivity.")
	_label("Current: %.1f°/s%s" % [_baseline, "   →   Recommended: %.1f°/s" % float(_recommendation.speed) if _validated else "   •   Keep your current setting"], 28, ACCENT)
	var results := _validation_results if _validation else _search_results
	_label("VALIDATION RESULTS" if _validation else "BENCHMARK RESULTS", 18, ACCENT)
	_results_table(results)
	_label("A recommendation needs at least 5% faster completion with accuracy no more than 2 percentage points lower, including on fresh validation targets.", 20)
=======
	var title := "Keep your saved speed · %.1f°/s" % _baseline
	if not _recommendation.is_empty():
		title = "Try %.1f°/s in Play" % float(_recommendation.speed)
	_clear_screen(title, _result_explanation())
	var table := GridContainer.new()
	table.columns = 4
	table.add_theme_constant_override("h_separation", 32)
	table.add_theme_constant_override("v_separation", 10)
	_body.add_child(table)
	_result_row(table, ["Turn speed", "Round time", "Misses", "Time + miss penalty"], ACCENT)
	for entry in _search_results:
		var setting := "%s  ·  %.1f°/s" % [_speed_label(entry.speed), entry.speed]
		var misses := int(entry.shots) - int(entry.hits)
		var time := "%.2f s" % entry.seconds if entry.valid else "Timed out (%d/%d hits)" % [entry.hits, Benchmark.TARGET_COUNT]
		var score := "%.2f s" % Benchmark.adjusted_seconds(entry) if entry.valid else "—"
		_result_row(table, [setting, time, str(misses), score])
	if not save_error.is_empty():
		_label(save_error, 20, ACCENT)
>>>>>>> e6740488625af7005bd57fb6c9544d305bce306f
	var actions := _buttons()
	if not _recommendation.is_empty():
		_button(actions, "Apply recommendation", _apply_recommendation, true).grab_focus()
	else:
		_button(actions, "Keep current", _back, true).grab_focus()
	if not _recommendation.is_empty():
		_button(actions, "Keep current", _back)
	_button(actions, "Adjust or retry", _show_setup)
	_button(actions, "Export results", _export_results)

<<<<<<< HEAD
## One row per measured round, with critical and general hits as separate scores
func _results_table(results: Array[Dictionary]) -> void:
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	var headers := ["", "SPEED", "TIME", "ACCURACY", "SHOTS", "CRITICAL", "GENERAL"]
	for header in headers:
		_cell(grid, header, 16, ACCENT)
	var critical_total := 0
	var general_total := 0
	for entry in results:
		var critical := int(entry.get("critical_hits", 0))
		var general := int(entry.get("general_hits", 0))
		critical_total += critical
		general_total += general
		_cell(grid, "Current" if is_equal_approx(float(entry.speed), _baseline) else "Trial")
		_cell(grid, "%.1f°/s" % float(entry.speed))
		_cell(grid, "%.2f s" % float(entry.seconds))
		_cell(grid, "%.1f%%" % (float(entry.accuracy) * 100.0))
		_cell(grid, str(int(entry.shots)))
		_cell(grid, str(critical), 22, Color("ffb546"))
		_cell(grid, str(general))
	var total := critical_total + general_total
	if total > 0:
		_label("All rounds: %d critical hits (%d%%)   •   %d general hits" % [critical_total, roundi(100.0 * critical_total / total), general_total], 20)

func _cell(grid: GridContainer, text: String, size: int = 22, color: Color = Color.WHITE) -> void:
	var cell := Label.new()
	cell.text = text
	cell.add_theme_font_size_override("font_size", size)
	cell.add_theme_color_override("font_color", color)
	grid.add_child(cell)

func _apply_recommendation() -> void:
	if _phase != Phase.RESULTS or not _validated or _recommendation.is_empty():
		return
	SaveManager.settings.set_data("controls", "controller_sensitivity", float(_recommendation.speed))
	SaveManager.settings.set_data("controls", "sensitivity_profile", {
=======
func _result_row(table: GridContainer, values: Array, color: Color = Color.WHITE) -> void:
	for value: String in values:
		var cell := Label.new()
		cell.text = value
		cell.add_theme_font_size_override("font_size", 22)
		cell.add_theme_color_override("font_color", color)
		table.add_child(cell)

func _result_explanation() -> String:
	var saved_round: Dictionary = {}
	var alternative: Dictionary = {}
	for entry in _search_results:
		if is_equal_approx(entry.speed, _baseline):
			saved_round = entry
		elif entry.valid and (alternative.is_empty() or Benchmark.adjusted_seconds(entry) < Benchmark.adjusted_seconds(alternative)):
			alternative = entry
	if not saved_round.get("valid", false):
		return "Time ran out at your saved speed after %d of %d targets. A finished round gives the other speeds a time to beat." % [saved_round.get("hits", 0), Benchmark.TARGET_COUNT]
	if alternative.is_empty():
		return "You hit all %d targets in %.2f s at your saved speed. The other rounds ran out of time." % [saved_round.hits, saved_round.seconds]
	var trial := alternative if _recommendation.is_empty() else _recommendation
	var difference_hundredths := roundi(float(trial.seconds) * 100) - roundi(float(saved_round.seconds) * 100)
	var pace := "took the same time"
	if difference_hundredths != 0:
		pace = "finished %.2f s %s" % [absf(difference_hundredths / 100.0), "sooner" if difference_hundredths < 0 else "later"]
	var sentence := "At %.1f°/s you %s with %s, compared with %s at your saved speed." % [
		trial.speed, pace, _miss_text(trial), _miss_text(saved_round)]
	if _recommendation.is_empty():
		if int(trial.shots) > int(saved_round.shots) + Benchmark.MAX_EXTRA_SHOTS:
			return sentence + " That's more than one extra miss, so keep your saved speed."
		return sentence + " A new speed needs to beat your saved score by at least %d%% after the miss penalty." % roundi(Benchmark.MIN_IMPROVEMENT * 100)
	if difference_hundredths > 0:
		return sentence + " Fewer misses gave you the better score."
	return sentence

func _miss_text(entry: Dictionary) -> String:
	var misses := int(entry.shots) - int(entry.hits)
	if misses == 0:
		return "no misses"
	return "%d %s" % [misses, "miss" if misses == 1 else "misses"]

func _comparison_profile() -> Dictionary:
	var speed := float(_recommendation.get("speed", _baseline))
	return {
>>>>>>> e6740488625af7005bd57fb6c9544d305bce306f
		"version": Benchmark.VERSION, "created_at": Time.get_datetime_string_from_system(true),
		"controller_name": _device_name, "controller_guid": _device_guid,
		"aim_stick": "left",
		"original_speed": _baseline, "recommended_speed": speed,
		"original_vertical_speed": _baseline_rates.y,
		"recommended_vertical_speed": Benchmark.scale_rates(_baseline_rates, speed).y,
		"response_curve": _trial_curve,
		"search": _search_results.duplicate(true), "validation": [],
		"seed": _session_seed, "validated": false, "method": "quick_comparison",
	}

func _export_results() -> void:
	var profile := _comparison_profile()
	var rates := Vector2(profile.recommended_speed, profile.recommended_vertical_speed)
	var source := "comparison_baseline" if _recommendation.is_empty() else "comparison_recommendation"
	var record := SensitivityExport.report(rates, _trial_curve, source, profile, _curve_trial_samples)
	_show_results(SensitivityExport.export_and_reveal(record))

func _export_saved_comparison(profile: Dictionary) -> void:
	var traces: Array = []
	if profile.seed == _session_seed and profile.search == _search_results:
		traces = _curve_trial_samples
	var record := SensitivityExport.report(SaveManager.get_controller_rates(), SaveManager.get_controller_curve(), "saved", profile, traces)
	_show_setup(SensitivityExport.export_and_reveal(record))

func _apply_recommendation() -> void:
	if _phase != Phase.RESULTS or _recommendation.is_empty():
		return
	var profile := _comparison_profile()
	var speed := float(profile.recommended_speed)
	var err := SaveManager.save_controller_look(Vector2(speed, profile.recommended_vertical_speed), _trial_curve, profile)
	if err != OK:
		_show_results("Could not save the recommendation (%s). You can retry Apply." % error_string(err))
		return
	_show_setup("Applied %.1f°/s → %.1f°/s. Play and Settings → Controls now use this speed." % [_baseline, speed])

func _unhandled_input(event: InputEvent) -> void:
	var pause_pressed := event.is_action_pressed("esc") or (event is InputEventKey and event.is_action_pressed("ui_cancel"))
	if _phase == Phase.RUNNING and pause_pressed:
		_pause_round()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _phase == Phase.RUNNING:
		_pause_round()

func _pause_round() -> void:
	if not _round_active or not is_instance_valid(_scenario):
		return
	_phase = Phase.PAUSED
	_scenario.process_mode = Node.PROCESS_MODE_DISABLED
	_clear_screen("Calibration paused", "Paused time does not count. Resume when you are ready to aim.")
	var actions := _buttons()
	_button(actions, "Resume", _resume_round, true).grab_focus()
	_button(actions, "Cancel calibration", _cancel)

func _resume_round() -> void:
	if not _selected_controller_connected():
		_interrupt("Reconnect the controller and restart calibration. Your saved setting is unchanged.")
		return
	_phase = Phase.RUNNING
	_scenario.process_mode = Node.PROCESS_MODE_PAUSABLE
	_screen.hide()
	_hud.show()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _selected_controller_connected() -> bool:
	return Input.get_connected_joypads().has(_device)

func _on_controller_changed(device: int, connected: bool) -> void:
	if _phase == Phase.SETUP:
		_refresh_controllers()
	elif device == _device and not connected and _phase in [Phase.RUNNING, Phase.PAUSED]:
		_interrupt("Controller disconnected. Reconnect it and restart calibration; no trial settings were saved.")

func _interrupt(message: String) -> void:
	_phase = Phase.INTERRUPTED
	_clear_round()
	_clear_screen("Calibration stopped", message)
	var actions := _buttons()
	_button(actions, "Return to setup", _show_setup, true).grab_focus()
	_button(actions, "Back to menu", _back)

func _clear_round() -> void:
	_round_active = false
	_round_cue.hide()

	if is_instance_valid(_player) and _player.curve_recording_enabled:
		_player.stop_curve_recording()

	if is_instance_valid(_scenario):
		_scenario.process_mode = Node.PROCESS_MODE_DISABLED
		remove_child(_scenario)
		_scenario.queue_free()

	_scenario = null
	_player = null
	_spawner = null

func _cancel() -> void:
	_show_setup("Calibration cancelled. Your saved sensitivity is unchanged.")

func _back() -> void:
	_clear_round()
	get_tree().change_scene_to_file(Global.MAIN_MENU_PATH)
