extends "res://modules/gameplay_manager/calibration/calibration_rounds.gd"
## Controller Sensitivity: finds the baseline the Controller Aim Test then
## refines. Controller-only, with explicit apply; the aim-test scenario
## supplies its targets, and ordinary Play is unchanged.
##
## Grew out of Jeremiah's quick turn-speed comparison (same rounds, scoring
## and setup screen) and Henry's curve recording, which follows every frame.
##
## Steps (see docs/sensitivity-calibration.md):
## 1. Warm-up at a reference speed, not scored.
## 2. Speeds and curve: rounds of snaps straight left/right and straight
##    up/down, plus small targets near the crosshair. After each round, each
##    axis's full-tilt speed moves toward balance (down if snaps overshot, up
##    if the stick sat pinned at full tilt), and so does the center of its
##    curve (slower if small moves carried past, faster if they fell short or
##    needed a hard push). The moves shrink round by round, so all four home
##    in; each result is the average of its second half. Each axis's curve is a
##    step between Jeremiah's Linear and Precision (Benchmark.shape_curve),
##    measured from Henry's recording.
## 3. Turns: targets out of view, around the arena. The max turn speed (full
##    tilt left/right, reached through a turn boost above 85% stick) homes in
##    the same way, settling where turns overshoot as often as the player's
##    turning style allows.
##
## Applying saves both speeds and the general curves (left/right with the
## turn boost), replacing any curve the Aim Test made, and points to the Aim
## Test.

const AIM_TEST_PATH := "res://modules/gameplay_manager/calibration/aim_curve_calibration.tscn"
const SensitivityExport = preload("res://modules/gameplay_manager/calibration/sensitivity_export.gd")

enum Step { WARMUP, SPEED, TURN }
const STEP_TITLES := ["Warm-up", "Step 1 of 2 · Speeds and curve", "Step 2 of 2 · Turns"]

const H := Stage.Direction.HORIZONTAL
const V := Stage.Direction.VERTICAL
## One speed round: snaps straight left/right and straight up/down, in turn,
## and small moves near the crosshair for the fine-aim speeds
const SPEED_ROUND := [
	[Curves.MID, H], [Curves.FINE, H], [Curves.MID, V], [Curves.WIDE, H], [Curves.FINE, V], [Curves.WIDE, V],
	[Curves.MID, H], [Curves.FINE, V], [Curves.WIDE, V], [Curves.WIDE, H], [Curves.FINE, H], [Curves.MID, V],
]
const TURNS_PER_ROUND := 6
## Turn targets in this step are areas to snap to, larger than aim targets
const TURN_AREA_RADIUS := 1.2
const WARMUP_ROUND := [
	[Curves.MID, H], [Curves.MID, V], [Curves.WIDE, H], [Curves.WIDE, V],
	[Curves.TURN, Stage.Direction.ANY, TURN_AREA_RADIUS], [Curves.TURN, Stage.Direction.ANY, TURN_AREA_RADIUS],
]
## Where the searches start (°/s), whatever was saved before
const START_SPEED := Vector2(180.0, 135.0)
const SPEED_LIMITS := Vector2(50.0, 720.0)

## Rounds don't need a fixed target sequence to compare, but the same sequence
## every run keeps runs alike
const SEED := 5310000

var _step: Step = Step.WARMUP
var _baseline: float
var _baseline_rates: Vector2
var _trial_curve: String
var _trial_vertical_curve: String
## Adaptive searches: left/right speed, up/down speed, max turn speed, and
## the center of each axis's curve (Curves.center_ratio)
var _search_x: Dictionary = {}
var _search_y: Dictionary = {}
var _search_fine_x: Dictionary = {}
var _search_fine_y: Dictionary = {}
var _search_turn: Dictionary = {}
## What the last round did to each search, for the next round's cue
var _last_change: String = ""
var _recommendation: Dictionary = {}
var _history: Array[Dictionary] = []
var _style: String = "balanced"
var _style_picker: OptionButton
var _style_hint: Label
var _manual_speed: SpinBox
var _session_seed: int = SEED

func _ready() -> void:
	_baseline = _saved_speed()
	_style = SaveManager.get_controller_turn_style()
	super()

func _saved_speed() -> float:
	return SaveManager.get_controller_sensitivity()

# --- Setup ----------------------------------------------------------------------------

func _show_setup(message: String = "") -> void:
	_clear_round()
	_phase = Phase.SETUP
	_baseline = _saved_speed()
	_clear_screen("Controller sensitivity", "Finds your baseline curve: how fast to aim left/right and up/down at full tilt and near the center of the stick, and how fast to turn at full tilt, for moving around and snapping to things. Each speed homes in round by round. About 7 minutes. Afterwards, the Controller Aim Test fine-tunes the curve for hitting targets.")
	var rates := SaveManager.get_controller_rates()
	_label("Your saved settings     %.1f°/s left/right (%s)    •    %.1f°/s up/down (%s)" % [
		rates.x, Benchmark.curve_name(SaveManager.get_controller_curve()), rates.y, Benchmark.curve_name(SaveManager.get_controller_vertical_curve())], 24, ACCENT)
	_label("°/s means degrees per second. " + Benchmark.turn_around_hint(rates.x), 22)
	_label("Shoot with RT/R2. Targets that aren't hit in %d seconds move on. Pause any time with Esc / Back." % int(Curves.TARGET_TIMEOUT), 22)
	_add_device_picker()
	var style_row := _buttons()
	var style_label := Label.new()
	style_label.text = "How you turn"
	style_label.add_theme_font_size_override("font_size", 22)
	style_row.add_child(style_label)
	_style_picker = OptionButton.new()
	_style_picker.custom_minimum_size = Vector2(300, 48)
	_style_picker.add_theme_font_size_override("font_size", 22)
	for style: String in Curves.STYLES:
		_style_picker.add_item(Curves.STYLE_NAMES[style])
		if style == _style:
			_style_picker.select(_style_picker.item_count - 1)
	_style_picker.item_selected.connect(_on_style_selected)
	style_row.add_child(_style_picker)
	_style_hint = _label("", 20, MUTED)
	_on_style_selected(_style_picker.selected)
	var actions := _buttons()
	_start_button = _button(actions, "Start calibration", _begin_session, true)
	_button(actions, "Fine-tune manually", _open_live_range.bind({}, "Back to setup"))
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
	_status = _label(message, 20, ACCENT)
	if "Aim Test" in message:
		_button(_buttons(), "Continue to Controller Aim Test", _go_to_aim_test, true).grab_focus()
	_refresh_controllers()
	if not _start_button.disabled and not "Aim Test" in message:
		_start_button.grab_focus()

func _on_style_selected(index: int) -> void:
	_style = Curves.STYLES.keys()[clampi(index, 0, Curves.STYLES.size() - 1)]
	_style_hint.text = {
		"precise": "Precise: steady and deliberate. Turns rarely carry past where you meant to stop (about 1 in 10).",
		"balanced": "Balanced: quick turns that carry past now and then (about 1 in 5).",
		"fast": "Fast: movement shooters and high-level play. Turn as fast as you can still stop, carrying past about 1 in 3 times.",
	}[_style]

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

func _go_to_aim_test() -> void:
	_clear_round()
	get_tree().change_scene_to_file(AIM_TEST_PATH)

func _begin_session() -> void:
	if not _pick_device():
		return
	SaveManager.save_controller_turn_style(_style)
	_start_calibration()

func _start_calibration() -> void:
	_baseline_rates = SaveManager.get_controller_rates()
	_baseline = _baseline_rates.x
	_trial_curve = SaveManager.get_controller_curve()
	_trial_vertical_curve = SaveManager.get_controller_vertical_curve()
	_history = SaveManager.get_calibration_history(_device_guid)
	_search_results.clear()
	_curve_trial_samples.clear()
	_recommendation = {}
	_search_x = Curves.new_search(START_SPEED.x, SPEED_LIMITS.x, SPEED_LIMITS.y, Curves.SPEED_ROUNDS, Curves.SPEED_GAIN)
	_search_y = Curves.new_search(START_SPEED.y, SPEED_LIMITS.x, SPEED_LIMITS.y, Curves.SPEED_ROUNDS, Curves.SPEED_GAIN)
	for axis in 2:
		var shape := Curves.new_search(Curves.center_ratio(Curves.START_EXPONENT), Curves.center_ratio(Curves.EXPONENT_LIMITS.y),
			Curves.center_ratio(Curves.EXPONENT_LIMITS.x), Curves.SPEED_ROUNDS, Curves.FINE_GAIN)
		if axis == 0:
			_search_fine_x = shape
		else:
			_search_fine_y = shape
	_search_turn = {}
	_last_change = ""
	_queue.clear()
	_index = 0
	_step = Step.WARMUP
	var start_curve := Benchmark.shape_curve(Curves.START_EXPONENT)
	_queue.append(_new_round(Step.WARMUP, START_SPEED, start_curve, start_curve, WARMUP_ROUND, SEED + 1, "Warm-up"))
	_brief()

# --- Plan -------------------------------------------------------------------------------

## The curve shape (exponent) the searches point to now, per axis
func _exponents(results: bool = false) -> Vector2:
	if results:
		return Vector2(Curves.exponent_of_ratio(Curves.search_result(_search_fine_x)), Curves.exponent_of_ratio(Curves.search_result(_search_fine_y)))
	return Vector2(Curves.exponent_of_ratio(_search_fine_x.speed), Curves.exponent_of_ratio(_search_fine_y.speed))

## Quarter-stick speed per round of a speed search and its curve search
func _quarter_speeds(search: Dictionary, shape: Dictionary) -> Array:
	var speeds := []
	for i in mini(search.speeds.size(), shape.speeds.size()):
		speeds.append(Curves.fine_speed(float(search.speeds[i]), Curves.exponent_of_ratio(float(shape.speeds[i]))))
	return speeds

func _speed_round() -> Dictionary:
	var rates := Vector2(_search_x.speed, _search_y.speed)
	var shape := _exponents()
	var cue := "Left/right %d°/s, center %d°/s  ·  Up/down %d°/s, center %d°/s" % [
		roundi(rates.x), roundi(Curves.fine_speed(rates.x, shape.x)), roundi(rates.y), roundi(Curves.fine_speed(rates.y, shape.y))]
	if not _last_change.is_empty():
		cue += "\n" + _last_change
	return _new_round(Step.SPEED, rates, Benchmark.shape_curve(shape.x), Benchmark.shape_curve(shape.y), SPEED_ROUND, SEED + 100 + _index, cue)

func _turn_round() -> Dictionary:
	var shape := _exponents(true)
	var general := Curves.general_curve(Curves.search_result(_search_x), _search_turn.speed, shape.x)
	var targets := []
	for t in TURNS_PER_ROUND:
		targets.append([Curves.TURN, Stage.Direction.ANY, TURN_AREA_RADIUS])
	var cue := "Turns  ·  full tilt %d°/s" % roundi(general.rate)
	if not _last_change.is_empty():
		cue += "\n" + _last_change
	return _new_round(Step.TURN, Vector2(general.rate, Curves.search_result(_search_y)), general.curve, Benchmark.shape_curve(shape.y),
		targets, SEED + 200 + _index, cue)

func _brief() -> void:
	_clear_round()
	_phase = Phase.BRIEFING
	var texts := {
		Step.WARMUP: "A few snaps left/right and up/down, and two turns to targets behind you: follow the arrow. Not scored.",
		Step.SPEED: "Snap to each target and hit it: some straight left or right, some straight up or down, some small moves near the crosshair. After each round, each axis's full-tilt speed and its speed near the center of the stick move toward what suits you, a little less each time, until they settle. Together they shape your curve, which updates as you go. Each round's speeds show as it starts.",
		Step.TURN: "Targets appear out of view, around you. Follow the arrow, turn to the target and stop on it; the targets are big, since this is about turning, not precise aim. Full tilt left/right gets faster or slower each round until your turns carry past about as often as your turning style allows.",
	}
	_clear_screen(STEP_TITLES[_step], texts[_step])
	var actions := _buttons()
	_button(actions, "Continue", _continue, true).grab_focus()
	_button(actions, "Cancel calibration", _cancel)

func _continue() -> void:
	if _phase == Phase.BRIEFING and not _queue.is_empty():
		_start_round()

func _hud_lines() -> String:
	match int(_round.step):
		Step.SPEED:
			var shape := _exponents()
			return "%s   •   Round %d\nLeft/right %d°/s, quarter stick %d°/s (next step ~%d%%)\nUp/down %d°/s, quarter stick %d°/s (next step ~%d%%)" % [
				STEP_TITLES[_step], _search_x.signals.size() + 1, roundi(_round.rates.x), roundi(Curves.fine_speed(_round.rates.x, shape.x)),
				roundi(100.0 * maxf(Curves.search_step_size(_search_x), Curves.search_step_size(_search_fine_x))),
				roundi(_round.rates.y), roundi(Curves.fine_speed(_round.rates.y, shape.y)),
				roundi(100.0 * maxf(Curves.search_step_size(_search_y), Curves.search_step_size(_search_fine_y)))]
		Step.TURN:
			return "%s   •   Round %d\nFull tilt %d°/s (next step ~%d%%)" % [STEP_TITLES[_step], _search_turn.signals.size() + 1,
				roundi(_round.rates.x), roundi(100.0 * Curves.search_step_size(_search_turn))]
	return STEP_TITLES[_step]

## The left/right speed this round is played at, as the HUD shows it
func _speed_label() -> String:
	return "Left/right %d°/s" % roundi(_round.rates.x)

# --- After each round -------------------------------------------------------------------

func _round_finished(trial: Dictionary) -> void:
	if trial.step != Step.WARMUP:
		_search_results.append(trial.result)
	match _step:
		Step.WARMUP:
			_step = Step.SPEED
			_queue.append(_speed_round())
			_brief()
		Step.SPEED:
			_update_speeds(trial)
			if not (_search_x.done and _search_y.done and _search_fine_x.done and _search_fine_y.done):
				_queue.append(_speed_round())
				_start_round()
				return
			if _hit_share(_trials(Step.SPEED)) < 0.5:
				_recommendation = {}
				_show_results()
				return
			_step = Step.TURN
			var aim := Curves.search_result(_search_x)
			_search_turn = Curves.new_search(minf(aim * 2.0, SPEED_LIMITS.y), aim, SPEED_LIMITS.y, Curves.TURN_ROUNDS, Curves.TURN_GAIN)
			_last_change = ""
			_queue.append(_turn_round())
			_brief()
		Step.TURN:
			var counts := Curves.turn_counts(trial.targets)
			var before: float = _search_turn.speed
			_search_turn = Curves.search_step(_search_turn, Curves.turn_signal(counts, _style))
			trial["turns"] = counts
			_last_change = "Last round: %d of %d turns carried past → %s" % [counts.over, counts.turns, _move_text(before, _search_turn.speed)]
			if not _search_turn.done:
				_queue.append(_turn_round())
				_start_round()
				return
			_finish_calibration()

func _update_speeds(trial: Dictionary) -> void:
	var changes := []
	for axis in 2:
		var name: String = "Left/right" if axis == 0 else "Up/down"
		var search: Dictionary = _search_x if axis == 0 else _search_y
		var counts := Curves.snap_counts(trial.targets, axis)
		trial["snaps_x" if axis == 0 else "snaps_y"] = counts
		var parts := []
		if not search.done:
			var before: float = search.speed
			search = Curves.search_step(search, Curves.snap_signal(counts))
			parts.append("%s (%s)" % [_move_text(before, search.speed), _snap_text(counts)])
		var fine_search: Dictionary = _search_fine_x if axis == 0 else _search_fine_y
		var fine := Curves.fine_counts(trial.targets, axis)
		trial["fine_x" if axis == 0 else "fine_y"] = fine
		if not fine_search.done:
			var before: float = fine_search.speed
			fine_search = Curves.search_step(fine_search, Curves.fine_signal(fine))
			parts.append("center %s (%s)" % [_move_text(before, fine_search.speed), _fine_text(fine)])
		if not parts.is_empty():
			changes.append("%s %s" % [name, ", ".join(parts)])
		if axis == 0:
			_search_x = search
			_search_fine_x = fine_search
		else:
			_search_y = search
			_search_fine_y = fine_search
	_last_change = "Last round: " + "\n".join(changes) if not changes.is_empty() else ""

func _fine_text(counts: Dictionary) -> String:
	if int(counts.get("count", 0)) == 0:
		return "nothing to go on"
	var parts := []
	for key in ["past", "short", "hard"]:
		if int(counts.get(key, 0)) > 0:
			parts.append("%d %s" % [counts[key], {"past": "past", "short": "short", "hard": "hard push"}[key] + ("es" if key == "hard" and int(counts[key]) > 1 else "")])
	return ("%s of %d small" % [", ".join(parts), counts.count]) if not parts.is_empty() else "%d small, all landed" % counts.count

func _move_text(before: float, after: float) -> String:
	if absf(after / before - 1.0) < 0.005:
		return "held"
	return "%s %d%%" % ["↑" if after > before else "↓", roundi(absf(after / before - 1.0) * 100.0)]

func _snap_text(counts: Dictionary) -> String:
	var parts := []
	if counts.get("over", 0) > 0:
		parts.append("%d overshot" % counts.over)
	if counts.get("pinned", 0) > 0:
		parts.append("%d held at full tilt" % counts.pinned)
	if parts.is_empty():
		return "all clean" if counts.get("clean", 0) > 0 else "nothing to go on"
	return ", ".join(parts)

func _trials(step: Step) -> Array:
	return _curve_trial_samples.filter(func(trial: Dictionary) -> bool: return trial.step == step)

func _finish_calibration() -> void:
	var aim := Curves.search_result(_search_x)
	var vertical := snappedf(Curves.search_result(_search_y), 1.0)
	var turn := Curves.search_result(_search_turn)
	var shape := _exponents(true)
	var general := Curves.general_curve(aim, turn, shape.x)
	var vertical_setup := Curves.axis_curve(vertical, shape.y)
	_recommendation = {
		"rates": Vector2(general.rate, vertical_setup.rate),
		"curve": general.curve, "vertical_curve": vertical_setup.curve, "exponents": shape,
		"aim_speed": snappedf(aim, 1.0), "vertical_speed": vertical, "turn_speed": general.rate, "style": _style,
		"fine_speeds": Vector2(Curves.fine_speed(aim, shape.x), Curves.fine_speed(vertical, shape.y)),
	}
	var run := {"plan": Curves.PLAN, "created_at": Time.get_datetime_string_from_system(true),
		"aim_speed": _recommendation.aim_speed, "vertical_speed": vertical, "turn_speed": general.rate, "style": _style,
		"exponent_x": shape.x, "exponent_y": shape.y}
	var err := SaveManager.add_calibration_run(_device_guid, run)
	if err != OK:
		push_warning("Could not keep this calibration run (%s)." % error_string(err))
	_show_results()

# --- Results ----------------------------------------------------------------------------

func _show_results(save_error: String = "") -> void:
	_clear_round()
	_phase = Phase.RESULTS
	if _recommendation.is_empty():
		_clear_screen("Not enough to go on", "Only %d%% of the targets were hit before their %d seconds ran out, so there isn't enough to set a baseline. Your saved settings are unchanged." % [
			roundi(100.0 * _hit_share(_trials(Step.SPEED))), int(Curves.TARGET_TIMEOUT)])
		var retry := _buttons()
		_button(retry, "Keep current", _back, true).grab_focus()
		_button(retry, "Run again", _show_setup)
		return
	var s := _recommendation
	var searches := [_search_x, _search_y, _search_fine_x, _search_fine_y, _search_turn]
	var all_settled := searches.all(func(search: Dictionary) -> bool: return search.signals.size() < int(search.max_rounds))
	_clear_screen("Your baseline", "From %d targets. %s" % [_targets_played(),
		"Every speed homed in and settled." if all_settled else "Every speed homed in; some stopped at their round limit."])
	if not save_error.is_empty():
		_notice(save_error, WARNING_COLOR)
	_stat_cards([
		{"label": "Left / right", "value": "%d°/s" % roundi(s.aim_speed), "color": ACCENT,
			"note": "%s · %d°/s at quarter stick" % [_shape_name(s.exponents.x), roundi(s.fine_speeds.x)]},
		{"label": "Up / down", "value": "%d°/s" % roundi(s.vertical_speed), "color": VERTICAL_COLOR,
			"note": "%s · %d°/s at quarter stick" % [_shape_name(s.exponents.y), roundi(s.fine_speeds.y)]},
		{"label": "Max turn", "value": "%d°/s" % roundi(s.turn_speed), "color": TURN_COLOR,
			"note": "half turn in %.2f s · %s" % [180.0 / s.turn_speed, Curves.STYLE_NAMES[_style]]},
	])
	var previous := _previous_run()
	if not previous.is_empty():
		_label("Last time on this controller: %d°/s left/right · %d°/s up/down · %d°/s max turn" % [
			roundi(previous.aim_speed), roundi(previous.vertical_speed), roundi(previous.turn_speed)], 18, MUTED)
	_curve_plots(s.rates, [s.curve, s.vertical_curve], _baseline_rates, [_trial_curve, _trial_vertical_curve])
	_label("Apply replaces any Aim Test curve. Next, the Controller Aim Test fine-tunes this for hitting targets.", 18, MUTED)
	var actions := _buttons()
	_button(actions, "Apply baseline", _apply_recommendation, true).grab_focus()
	_button(actions, "Fine-tune", _fine_tune)
	_button(actions, "Keep current", _back)
	_button(actions, "Run again", _show_setup)
	_begin_details(actions)
	_label("How it was found", 26, ACCENT)
	_label("Each speed started at the same place and homed in: full tilt where your snaps stopped overshooting without the stick sitting at full tilt, the center of the stick where your small moves carried past half as often as they fell short or needed a hard push.", 20)
	var charts := HBoxContainer.new()
	charts.add_theme_constant_override("separation", 20)
	_container().add_child(charts)
	for series in [[[_search_x.speeds, ACCENT, "Full tilt: left/right"], [_search_y.speeds, VERTICAL_COLOR, "up/down"]],
			[[_quarter_speeds(_search_x, _search_fine_x), ACCENT, "Quarter stick: left/right"], [_quarter_speeds(_search_y, _search_fine_y), VERTICAL_COLOR, "up/down"]],
			[[_search_turn.speeds, TURN_COLOR, "Max turn"]]]:
		var chart := Control.new()
		chart.set_script(SearchChart)
		chart.custom_minimum_size = Vector2(304 if series.size() > 1 else 256, 220)
		charts.add_child(chart)
		chart.set_searches(series)
	_label("How each speed homed in, round by round (°/s). The dashed lines are the results.", 18, MUTED)
	_label("Left/right: %d°/s at full tilt for aiming and snapping, %d°/s at quarter stick (%s), easing into a turn boost above %d%% stick up to %d°/s at full tilt: a half turn in %.2f s." % [
		roundi(s.aim_speed), roundi(s.fine_speeds.x), _shape_text(s.exponents.x), roundi(Curves.BOOST_START * 100), roundi(s.turn_speed), 180.0 / s.turn_speed], 20)
	_label("Up/down: %d°/s at full tilt, %d°/s at quarter stick (%s)." % [roundi(s.vertical_speed), roundi(s.fine_speeds.y), _shape_text(s.exponents.y)], 20)
	_label("Turning style %s: turns carried past about %s of the time at that speed." % [Curves.STYLE_NAMES[_style], {"precise": "1 in 10", "balanced": "1 in 5", "fast": "1 in 3"}[_style]], 20)
	_label("Rounds", 26, ACCENT)
	var table := _table(6, 280.0)
	_result_row(table, ["Round", "L/R · U/D", "Time", "Misses", "Critical / General", "What happened"], ACCENT)
	var number := 0
	for trial in _curve_trial_samples:
		if trial.step == Step.WARMUP:
			continue
		number += 1
		var r: Dictionary = trial.result
		var happened := ""
		if trial.step == Step.SPEED:
			happened = "L/R %s; center %s\nU/D %s; center %s" % [_snap_text(trial.get("snaps_x", {"over": 0, "pinned": 0, "clean": 0})), _fine_text(trial.get("fine_x", {})),
				_snap_text(trial.get("snaps_y", {"over": 0, "pinned": 0, "clean": 0})), _fine_text(trial.get("fine_y", {}))]
		else:
			var turns: Dictionary = trial.get("turns", {"over": 0, "turns": 0})
			happened = "%d of %d turns carried past" % [turns.over, turns.turns]
		_result_row(table, [str(number), "%d · %d°/s" % [roundi(trial.rates.x), roundi(trial.rates.y)],
			"%.2f s" % r.seconds, str(int(r.shots) - int(r.hits)), "%d / %d" % [r.critical_hits, r.general_hits], happened])
	_end_details()

## A curve shape in a few words, for the cards
func _shape_name(exponent: float) -> String:
	if absf(exponent - 1.0) < 0.05:
		return "Linear"
	if absf(exponent - 2.0) < 0.05:
		return "Precision"
	return "curve %.2f" % exponent

## Where a curve shape sits between Linear (1) and Precision (2)
func _shape_text(exponent: float) -> String:
	if absf(exponent - 1.0) < 0.05:
		return "Linear"
	if absf(exponent - 2.0) < 0.05:
		return "Precision"
	var where := "between Linear and Precision" if exponent > 1.0 and exponent < 2.0 else ("past Precision" if exponent > 2.0 else "a little faster than Linear near the center")
	return "curve %.2f, %s" % [exponent, where]

func _targets_played() -> int:
	var targets := 0
	for trial in _curve_trial_samples:
		if trial.step != Step.WARMUP:
			targets += trial.targets.size()
	return targets

## The run before this one on this controller (same plan), if any
func _previous_run() -> Dictionary:
	for i in range(_history.size() - 1, -1, -1):
		if _history[i].get("plan") == Curves.PLAN:
			return _history[i]
	return {}

## Everything measured, kept with the settings when they are applied
func _calibration_profile() -> Dictionary:
	var s := _recommendation
	return {
		"version": Benchmark.VERSION, "created_at": Time.get_datetime_string_from_system(true),
		"controller_name": _device_name, "controller_guid": _device_guid,
		"aim_stick": "right", "method": "sensitivity_baseline", "plan": Curves.PLAN,
		"original_speed": _baseline, "recommended_speed": s.rates.x,
		"original_vertical_speed": _baseline_rates.y, "recommended_vertical_speed": s.rates.y,
		"original_curve": _trial_curve, "original_vertical_curve": _trial_vertical_curve,
		"response_curve": s.curve, "vertical_response_curve": s.vertical_curve,
		"aim_speed": s.aim_speed, "vertical_speed": s.vertical_speed, "turn_speed": s.turn_speed, "turn_style": _style,
		"exponent_x": s.exponents.x, "exponent_y": s.exponents.y, "fine_speed": s.fine_speeds.x, "vertical_fine_speed": s.fine_speeds.y,
		"searches": {"x": _search_x.speeds, "y": _search_y.speeds, "center_x": _search_fine_x.speeds, "center_y": _search_fine_y.speeds, "turn": _search_turn.speeds},
		"search": _search_results.duplicate(true), "seed": _session_seed, "validated": false,
	}

## Kept for when exporting moves to its new place; not reachable from a menu
func _export_results() -> void:
	var record := SensitivityExport.report(_recommendation.rates, _recommendation.curve, "calibration_suggestion", _calibration_profile(), _curve_trial_samples, _recommendation.vertical_curve)
	_show_results(SensitivityExport.export_and_reveal(record))

## Kept for when exporting moves to its new place; not reachable from a menu
func _export_saved_profile(profile: Dictionary) -> String:
	var record := SensitivityExport.report(SaveManager.get_controller_rates(), SaveManager.get_controller_curve(), "saved", profile, [], SaveManager.get_controller_vertical_curve())
	return SensitivityExport.export_and_reveal(record)

func _apply_recommendation() -> void:
	if _phase != Phase.RESULTS or _recommendation.is_empty():
		return
	var s := _recommendation
	var err := SaveManager.save_controller_look(s.rates, s.curve, _calibration_profile(), s.vertical_curve)
	if err != OK:
		_show_results("Could not save the baseline (%s). You can retry Apply." % error_string(err))
		return
	_show_setup("Applied %d°/s left/right (turns up to %d°/s) and %d°/s up/down. Next, the Controller Aim Test fine-tunes this curve for hitting targets." % [
		roundi(s.aim_speed), roundi(s.turn_speed), roundi(s.rates.y)])

## Opens the live range with the baseline as an unsaved draft
func _fine_tune() -> void:
	if _recommendation.is_empty():
		return
	_open_live_range({"rates": _recommendation.rates, "curve": _recommendation.curve,
		"vertical_curve": _recommendation.vertical_curve, "profile": _calibration_profile()}, "Back to results")

func _live_range_closed(saved: bool, previous: Phase) -> void:
	if saved:
		_show_setup("Saved from fine-tuning. Play and Settings → Controls now use it. Next, the Controller Aim Test fine-tunes the curve for hitting targets.")
	elif previous == Phase.RESULTS:
		_show_results()
	else:
		_show_setup()

func _cancel() -> void:
	_show_setup("Calibration cancelled. Your saved sensitivity is unchanged.")

## Speeds per round for each search, drawn as lines with their results
class SearchChart extends Control:
	var _series: Array = []

	func set_searches(series: Array) -> void:
		_series = series.filter(func(s): return not (s[0] as Array).is_empty())
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#172333"))
		var top := 0.0
		var bottom := INF
		var rounds := 1
		for s in _series:
			for v in s[0]:
				top = maxf(top, float(v))
				bottom = minf(bottom, float(v))
			rounds = maxi(rounds, (s[0] as Array).size())
		if top <= 0.0:
			return
		# Zoomed to the speeds tried, so homing in is easy to see
		var span := maxf(top - bottom, top * 0.1)
		bottom = maxf(bottom - span * 0.15, 0.0)
		top += span * 0.15
		var font := get_theme_default_font()
		draw_string(font, Vector2(4, 16), "%d" % roundi(top), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#5d7286"))
		draw_string(font, Vector2(4, size.y - 4), "%d" % roundi(bottom), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#5d7286"))
		for s in _series:
			var speeds: Array = s[0]
			var points := PackedVector2Array()
			for i in speeds.size():
				points.append(Vector2(48.0 + (size.x - 64.0) * i / maxf(rounds - 1, 1), size.y - 16.0 - (size.y - 32.0) * (float(speeds[i]) - bottom) / (top - bottom)))
			if points.size() > 1:
				draw_polyline(points, s[1], 2.5, true)
			for p in points:
				draw_circle(p, 3.5, s[1])
			var from := speeds.size() / 2
			var total := 0.0
			for i in range(from, speeds.size()):
				total += log(float(speeds[i]))
			var result := exp(total / (speeds.size() - from))
			var y := size.y - 16.0 - (size.y - 32.0) * (result - bottom) / (top - bottom)
			draw_dashed_line(Vector2(48, y), Vector2(size.x - 16, y), Color(s[1], 0.6), 1.5, 8.0)
			draw_string(font, Vector2(4, y + 5), "%d" % roundi(result), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, s[1])
			draw_string(font, Vector2(52, 18 + 18 * _series.find(s)), s[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, s[1])
