extends "res://modules/gameplay_manager/calibration/calibration_rounds.gd"
## Controller Aim Test: fine-tunes the saved curves for hitting targets.
##
## Starts from what is saved (the Controller Sensitivity baseline, or an
## earlier Aim Test result) and plays rounds of the aim test's own targets
## (wide flicks, mid flicks, fine adjustments) plus turns to targets out of
## view. After each round, curve_calculations.gd reads every first push from
## Henry's curve recording (how far it got, and how much distance it covered at
## each stick travel), estimates the speed the player expects at each travel
## (their habit) and how much they adapt to the curve they're given, and moves
## the curve toward that habit: most of the way at first, less each round. The
## result is the average of the second half of the rounds. A part of the
## stick that keeps bouncing the player back and forth over targets slows
## down, and later runs keep it under the speed it bounced at; the curve keeps
## no jumps or flat shelves (Curves.guard_shape). Repeated runs
## continue from the saved curve and settle where earlier runs already had
## plenty of evidence, while travels with little evidence so far keep moving.
##
## The max turn speed (left/right full tilt) is Controller Sensitivity's: it is
## set for moving around and snapping to areas, not for stopping on small
## targets, so this test keeps it and only lets the turn boost reshape to meet
## it. If earlier runs lowered it (before this rule), the next run puts it back
## to the speed on record from Controller Sensitivity, unless it was set by
## hand.
##
## If the curve changed, a short check plays the starting and the refined
## curves in turn (A B B A) and scores them like Jeremiah's comparison.
## "Practice only" still plays the classic aim test through the regular
## gameplay manager, like the scenarios under Play.

const SensitivityExport = preload("res://modules/gameplay_manager/calibration/sensitivity_export.gd")

enum Step { WARMUP, REFINE, CHECK }

const T := Curves.TURN
const V := Stage.Direction.VERTICAL
const H := Stage.Direction.HORIZONTAL
const AIM_ROUND := [
	[Curves.WIDE, H], [Curves.FINE], [Curves.MID], [T], [Curves.WIDE, V], [Curves.FINE], [Curves.MID, V],
	[Curves.WIDE], [Curves.FINE, V], [Curves.MID], [T], [Curves.WIDE, H], [Curves.MID], [Curves.FINE],
]
const WARMUP_ROUND := [[Curves.WIDE], [Curves.FINE], [Curves.MID], [T], [Curves.FINE, V], [Curves.MID, V]]
const CHECK_ROUND := [[Curves.WIDE], [Curves.FINE], [Curves.MID], [T], [Curves.WIDE, V], [Curves.FINE, V], [Curves.MID], [T]]
## Starting and refined curves take turns: A B B A
const CHECK_ORDER := ["saved", "refined", "refined", "saved"]
## The refined curve has to differ by more than this for a check to be worth it
const CHECK_MIN_CHANGE := 0.03
const SEED := 5410000

var _step: Step = Step.WARMUP
var _start_rates: Vector2
var _start_curves: Array = []
## Current curves being refined: rates (full tilt per axis) and curves
var _rates: Vector2
var _curves: Array = []
## Per round: factors per axis and region, and the evidence behind them
var _refinements: Array[Dictionary] = []
var _quiet_rounds := 0
var _check: Dictionary = {}
var _recommendation: Dictionary = {}
var _style: String = "balanced"
## The left/right full-tilt speed this run keeps (Controller Sensitivity's max
## turn speed), and the full tilt saved before the run, if that differed
var _turn_speed: float = 0.0
## First pushes so far this run, per axis (see _refine)
var _pool := [[], []]
## First-push evidence per FIT_CENTERS travel, per axis: from earlier Aim
## Test runs on the saved curve, and from this run
var _earlier_evidence := [[], []]
var _run_evidence := [[], []]
## How much of the curve's mismatch shows in this player's first pushes, per
## axis (see Curves.fit_habit): what earlier runs measured, and now
var _s_prior := [Curves.S_PRIOR, Curves.S_PRIOR]
var _s_weight := [Curves.S_PRIOR_WEIGHT, Curves.S_PRIOR_WEIGHT]
var _adapt := [Curves.S_PRIOR, Curves.S_PRIOR]
## Homing in near targets this run, per axis: distance per FIT_CENTERS travel,
## the part that bounced over the target, and how many bounces
var _near := [PackedFloat64Array(), PackedFloat64Array()]
var _bounced := [PackedFloat64Array(), PackedFloat64Array()]
var _bounces := [0.0, 0.0]
## Per axis, the log speed each FIT_CENTERS travel is kept under because it
## bounced there (from earlier runs, plus this one); Curves.NO_CEILING if none
var _ceilings := [[], []]
## Travels slowed for bouncing this run, per axis
var _bounce_slowed := [[], []]
var _turn_was: float = 0.0

func _ready() -> void:
	_style = SaveManager.get_controller_turn_style()
	super()

# --- Setup ----------------------------------------------------------------------------

func _show_setup(message: String = "") -> void:
	_clear_round()
	_phase = Phase.SETUP
	_clear_screen("Controller Aim Test", "Fine-tunes your saved curve for hitting targets: wide flicks, mid flicks, fine adjustments, and turns to targets behind you. After each round, it works out from how far each first push got the speed you expect at every part of the stick, and moves your curve toward it: most of the way at first, less each round. Usually 3–8 rounds of 14 targets. Each run continues from your saved curve. Your max turn speed stays where Controller Sensitivity set it.")
	var rates := SaveManager.get_controller_rates()
	_label("Your saved settings     %.1f°/s left/right (%s)    •    %.1f°/s up/down (%s)" % [
		rates.x, Benchmark.curve_name(SaveManager.get_controller_curve()), rates.y, Benchmark.curve_name(SaveManager.get_controller_vertical_curve())], 24, ACCENT)
	var profile: Variant = SaveManager.settings.get_data("controls", "sensitivity_profile", {})
	if not profile is Dictionary or not (profile as Dictionary).get("method", "") in ["sensitivity_baseline", "aim_test_refinement"]:
		_label("Tip: run Controller Sensitivity first for a baseline to start from.", 20, MUTED)
	_label("Turning style: %s (set in Controller Sensitivity). Shoot with RT/R2. Pause any time with Esc / Back." % Curves.STYLE_NAMES[_style], 20)
	_add_device_picker()
	var actions := _buttons()
	_start_button = _button(actions, "Start aim test", _begin_session, true)
	_button(actions, "Practice only (no changes)", _practice)
	_button(actions, "Fine-tune manually", _open_live_range.bind({}, "Back to setup"))
	_button(actions, "Back to menu", _back)
	_status = _label(message, 20, ACCENT)
	_refresh_controllers()
	if not _start_button.disabled:
		_start_button.grab_focus()

## The classic aim test, played like the scenarios under Play
func _practice() -> void:
	_clear_round()
	Global.current_scenario = Global.calibrations["aim_test"]
	_previous_scenario = Global.current_scenario
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	get_tree().change_scene_to_file(Global.GAMEPLAY_MANAGER_PATH)

func _begin_session() -> void:
	if not _pick_device():
		return
	_start_test()

func _start_test() -> void:
	_start_rates = SaveManager.get_controller_rates()
	_start_curves = [SaveManager.get_controller_curve(), SaveManager.get_controller_vertical_curve()]
	_rates = _start_rates
	_curves = _start_curves.duplicate()
	_turn_speed = _held_turn_speed()
	_turn_was = 0.0
	if absf(_turn_speed / _start_rates.x - 1.0) > 0.01:
		# Put the max turn speed back before the first round
		var ones: Array[float] = [1.0, 1.0, 1.0, 1.0]
		var restored := Curves.refine_axis(_start_rates.x, _start_curves[0], ones, 0, _turn_speed)
		_turn_was = _start_rates.x
		_rates.x = restored.rate
		_curves[0] = restored.curve
		_turn_speed = restored.rate
	_refinements.clear()
	_pool = [[], []]
	_earlier_evidence = _evidence_on_saved_curve()
	_s_prior = [Curves.S_PRIOR, Curves.S_PRIOR]
	_s_weight = [Curves.S_PRIOR_WEIGHT, Curves.S_PRIOR_WEIGHT]
	var saved_s: Variant = _saved_profile_value("fit_s")
	if saved_s is Array and (saved_s as Array).size() == 2:
		for axis in 2:
			_s_prior[axis] = clampf(float(saved_s[axis]), Curves.S_LIMITS.x, Curves.S_LIMITS.y)
			_s_weight[axis] = Curves.S_PRIOR_WEIGHT * 4.0
	_adapt = _s_prior.duplicate()
	_bounces = [0.0, 0.0]
	_ceilings = [[], []]
	_bounce_slowed = [[], []]
	var saved_ceilings: Variant = _saved_profile_value("bounce_ceilings")
	for axis in 2:
		_near[axis] = Curves._fit_zeros()
		_bounced[axis] = Curves._fit_zeros()
		for i in Curves.FIT_CENTERS.size():
			var value := Curves.NO_CEILING
			if saved_ceilings is Array and (saved_ceilings as Array).size() == 2 and saved_ceilings[axis] is Array \
					and (saved_ceilings[axis] as Array).size() == Curves.FIT_CENTERS.size():
				value = float(saved_ceilings[axis][i])
			_ceilings[axis].append(value)
	_run_evidence = [[], []]
	for axis in 2:
		for c in Curves.FIT_CENTERS:
			_run_evidence[axis].append(0.0)
	_quiet_rounds = 0
	_check = {}
	_recommendation = {}
	_search_results.clear()
	_curve_trial_samples.clear()
	_queue.clear()
	_index = 0
	_step = Step.WARMUP
	_queue.append(_new_round(Step.WARMUP, _rates, _curves[0], _curves[1], WARMUP_ROUND, SEED + 1, "Warm-up"))
	_brief()

## A value from the saved profile if it is an Aim Test result for this
## controller, from this measurement plan, not changed by hand since; else null
func _saved_profile_value(key: String) -> Variant:
	var profile: Variant = SaveManager.settings.get_data("controls", "sensitivity_profile", {})
	if not profile is Dictionary or (profile as Dictionary).get("method", "") != "aim_test_refinement" or bool((profile as Dictionary).get("fine_tuned", false)) \
			or (profile as Dictionary).get("plan", "") != Curves.PLAN:
		return null
	var guid: String = str((profile as Dictionary).get("controller_guid", ""))
	if not guid.is_empty() and not _device_guid.is_empty() and guid != _device_guid:
		return null
	return (profile as Dictionary).get(key)

## The first-push evidence earlier Aim Test runs gathered at each travel, if
## the saved curve is theirs (same controller, not changed by hand since);
## zeros otherwise
func _evidence_on_saved_curve() -> Array:
	var evidence := [[], []]
	for axis in 2:
		for c in Curves.FIT_CENTERS:
			evidence[axis].append(0.0)
	var profile: Variant = SaveManager.settings.get_data("controls", "sensitivity_profile", {})
	if not profile is Dictionary or (profile as Dictionary).get("method", "") != "aim_test_refinement" or bool((profile as Dictionary).get("fine_tuned", false)) \
			or (profile as Dictionary).get("plan", "") != Curves.PLAN:
		return evidence
	var guid: String = str((profile as Dictionary).get("controller_guid", ""))
	if not guid.is_empty() and not _device_guid.is_empty() and guid != _device_guid:
		return evidence
	var saved: Variant = (profile as Dictionary).get("fit_evidence", [])
	if saved is Array and (saved as Array).size() == 2:
		for axis in 2:
			var values: Variant = saved[axis]
			if values is Array and (values as Array).size() == Curves.FIT_CENTERS.size():
				for i in Curves.FIT_CENTERS.size():
					evidence[axis][i] = float(values[i])
	return evidence

## The max turn speed to keep: what Controller Sensitivity measured for this
## controller (or what was saved by hand after it), else what is saved now
func _held_turn_speed() -> float:
	var saved := SaveManager.get_controller_rates().x
	var profile: Variant = SaveManager.settings.get_data("controls", "sensitivity_profile", {})
	if not profile is Dictionary or bool((profile as Dictionary).get("fine_tuned", false)):
		return saved
	var base: Variant = (profile as Dictionary).get("baseline", {}) if (profile as Dictionary).get("method", "") == "aim_test_refinement" else profile
	if not base is Dictionary or (base as Dictionary).get("method", "") != "sensitivity_baseline":
		return saved
	var guid: String = str((base as Dictionary).get("controller_guid", ""))
	if not guid.is_empty() and not _device_guid.is_empty() and guid != _device_guid:
		return saved
	if bool((base as Dictionary).get("fine_tuned", false)):
		return float((base as Dictionary).get("saved_speed", saved))
	return float((base as Dictionary).get("turn_speed", saved))

## First-push evidence per travel so far, earlier runs' and this one's
func _total_evidence() -> Array:
	var total := [[], []]
	for axis in 2:
		for i in Curves.FIT_CENTERS.size():
			total[axis].append(snappedf(float(_earlier_evidence[axis][i]) + float(_run_evidence[axis][i]), 0.01))
	return total

## Log speed at each FIT_CENTERS travel for one axis's setup
func _log_speeds(rate: float, curve: String) -> Array[float]:
	var logs: Array[float] = []
	for c in Curves.FIT_CENTERS:
		logs.append(log(maxf(rate * ResponseCurve.evaluate(curve, c), 0.01)))
	return logs

func _refine_round() -> Dictionary:
	var cue := "Round %d" % (_refinements.size() + 1)
	if not _refinements.is_empty():
		cue += "\n" + _change_text(_refinements[-1])
	return _new_round(Step.REFINE, _rates, _curves[0], _curves[1], AIM_ROUND, SEED + 100 + _refinements.size(), cue)

func _brief() -> void:
	_clear_round()
	_phase = Phase.BRIEFING
	var texts := {
		Step.WARMUP: "Six targets at your saved settings to get going, including one behind you: follow the arrow. Not scored.",
		Step.REFINE: "Hit each target as quickly and cleanly as you can. Your curve changes a little after each round; the next round's cue says what changed. It stops once a round barely changes anything.",
		Step.CHECK: "Your starting curve and the refined one take turns, round by round. They aren't labelled, so just aim naturally.",
	}
	_clear_screen(["Warm-up", "Fine-tuning", "Check"][_step], texts[_step])
	var actions := _buttons()
	_button(actions, "Continue", _continue, true).grab_focus()
	_button(actions, "Cancel aim test", _cancel)

func _continue() -> void:
	if _phase == Phase.BRIEFING and not _queue.is_empty():
		_start_round()

func _hud_lines() -> String:
	match int(_round.step):
		Step.REFINE:
			return "Controller Aim Test   •   Round %d\nLeft/right %d°/s   •   Up/down %d°/s at full tilt" % [_refinements.size() + 1, roundi(_round.rates.x), roundi(_round.rates.y)]
		Step.CHECK:
			return "Check   •   %s" % _round.cue
	return "Warm-up"

# --- After each round -------------------------------------------------------------------

func _round_finished(trial: Dictionary) -> void:
	if trial.step != Step.WARMUP:
		_search_results.append(trial.result)
	match _step:
		Step.WARMUP:
			_step = Step.REFINE
			_queue.append(_refine_round())
			_brief()
		Step.REFINE:
			_refine(trial)
			var last: Dictionary = _refinements[-1]
			_quiet_rounds = _quiet_rounds + 1 if last.largest_change < Curves.REFINE_SETTLED else 0
			var rounds := _refinements.size()
			if rounds < Curves.REFINE_ROUNDS.y and (rounds < Curves.REFINE_ROUNDS.x or _quiet_rounds < 2):
				_queue.append(_refine_round())
				_start_round()
				return
			if _hit_share(_trials(Step.REFINE)) < 0.5:
				_show_results()
				return
			# The result: the average of the second half of the rounds' curves,
			# which evens out any one round's noise (as Controller
			# Sensitivity's searches do)
			for axis in 2:
				var setups := []
				for i in range(rounds / 2, rounds):
					setups.append([_refinements[i].after_rates[axis], _refinements[i].after_curves[axis]])
				var averaged := Curves.average_setups(setups)
				# (still under any speed it bounced at)
				var none: Array[float] = []
				none.resize(Curves.FIT_CENTERS.size())
				none.fill(0.0)
				var capped := Curves.reshape_axis(averaged.rate, averaged.curve, none, 1.0, axis, _turn_speed, _ceilings[axis])
				_rates[axis] = capped.rate
				_curves[axis] = capped.curve
			_recommendation = {"rates": _rates, "curve": _curves[0], "vertical_curve": _curves[1]}
			if _total_change() < CHECK_MIN_CHANGE:
				_show_results()
				return
			_step = Step.CHECK
			for i in CHECK_ORDER.size():
				var setup: String = CHECK_ORDER[i]
				var check_seed := SEED + 300 + (0 if i < 2 else 1)
				var cue := "Setup %s" % ("A" if setup == CHECK_ORDER[0] else "B")
				if setup == "saved":
					_queue.append(_new_round(Step.CHECK, _start_rates, _start_curves[0], _start_curves[1], CHECK_ROUND, check_seed, cue, setup))
				else:
					_queue.append(_new_round(Step.CHECK, _rates, _curves[0], _curves[1], CHECK_ROUND, check_seed, cue, setup))
			_brief()
		Step.CHECK:
			if not _queue.is_empty():
				_start_round()
				return
			_check = _check_summary()
			_show_results()

## Reshapes both axes' curves from one round's targets
func _refine(trial: Dictionary) -> void:
	var round_index := _refinements.size()
	var critical := Curves.critical_share(trial.targets)
	var entry := {"evidence": [], "factors": [], "before_rates": _rates, "before_curves": _curves.duplicate(), "largest_change": 0.0}
	var rates := _rates
	for axis in 2:
		var evidence := Curves.region_evidence(trial.targets, axis)
		# This round's first pushes join the run's pool, with the curve they
		# were made on
		var logs_now := _log_speeds(_rates[axis], _curves[axis])
		for target: Dictionary in trial.targets:
			for p: Dictionary in target.axes[axis].get("primaries", []):
				_pool[axis].append({"y": p.y, "w": p.w, "pinned": p.get("pinned", 0.0), "round": round_index, "logs": logs_now})
		var pool := []
		for p: Dictionary in _pool[axis]:
			pool.append({"y": p.y, "w": p.w, "pinned": p.pinned, "logs": p.logs, "weight": pow(Curves.POOL_DECAY, round_index - int(p.round))})
		var fit := Curves.fit_habit(pool, logs_now, _s_prior[axis], _s_weight[axis], axis == 0)
		_adapt[axis] = fit.s
		# Move toward the estimated habit: most of the way at first, less each
		# round, and less where earlier runs already had plenty of evidence
		var m: Array[float] = []
		for i in Curves.FIT_CENTERS.size():
			var earlier: float = minf(float(_earlier_evidence[axis][i]) / Curves.EVIDENCE_PER_ROUND, Curves.REFINE_ROUNDS.y * 2)
			m.append(-float(fit.move[i]) * Curves.FIT_STEP / (1.0 + Curves.FIT_DAMPING * (round_index + earlier)))
		# Few critical hits on fine-aim targets: fine aim a little slower
		var precision := Curves.precision_shift(critical)
		for i in m.size():
			if Curves.FIT_CENTERS[i] < 0.3:
				m[i] += precision
		# Bouncing back and forth over targets: wherever the homing in keeps
		# carrying over the target, that part of the stick slows down (the fit
		# can't speed it up), and later runs keep it under the speed it bounced
		# at
		# (recent rounds count most, so the slowing stops once the bouncing
		# does)
		for i in m.size():
			_near[axis][i] *= Curves.BOUNCE_DECAY
			_bounced[axis][i] *= Curves.BOUNCE_DECAY
		_bounces[axis] *= Curves.BOUNCE_DECAY
		for target: Dictionary in trial.targets:
			var a: Dictionary = target.axes[axis]
			for i in m.size():
				_near[axis][i] += float(a.get("near_w", Curves._fit_zeros())[i])
				_bounced[axis][i] += float(a.get("bounce_w", Curves._fit_zeros())[i])
			_bounces[axis] += float((a.get("bounces", []) as Array).reduce(func(x, y): return x + y, 0))
		var slowing := Curves.bounce_slowing(_near[axis], _bounced[axis], _bounces[axis])
		for i in m.size():
			if slowing[i] > 0.0:
				m[i] = maxf(m[i], 0.0) + slowing[i]
				_ceilings[axis][i] = minf(float(_ceilings[axis][i]), logs_now[i] + log(Curves.BOUNCE_CEILING))
				if not _bounce_slowed[axis].has(i):
					_bounce_slowed[axis].append(i)
		for target: Dictionary in trial.targets:
			for p: Dictionary in target.axes[axis].get("primaries", []):
				for i in m.size():
					_run_evidence[axis][i] += float(p.w[i])
		var refined := Curves.reshape_axis(_rates[axis], _curves[axis], m, 1.0, axis, _turn_speed, _ceilings[axis])
		var factors: Array[float] = refined.factors
		entry.largest_change = maxf(entry.largest_change, Curves.axis_difference(_rates[axis], _curves[axis], refined.rate, refined.curve))
		entry.evidence.append(evidence)
		entry.factors.append(factors)
		rates[axis] = refined.rate
		_curves[axis] = refined.curve
	_rates = rates
	entry["after_rates"] = _rates
	entry["after_curves"] = _curves.duplicate()
	_refinements.append(entry)

## The biggest region changes of one round, for the cue
func _change_text(entry: Dictionary) -> String:
	var parts := []
	for axis in 2:
		var factors: Array = entry.factors[axis]
		for k in factors.size():
			var change := float(factors[k]) - 1.0
			if absf(change) >= 0.02:
				parts.append([absf(change), "%s %s %s%d%%" % ["L/R" if axis == 0 else "U/D", Curves.REGION_NAMES[k].to_lower(), "+" if change > 0 else "−", roundi(absf(change) * 100.0)]])
	if parts.is_empty():
		return "Curve held: nothing needed changing"
	parts.sort_custom(func(a, b): return a[0] > b[0])
	return "Adjusted: " + ", ".join(parts.slice(0, 3).map(func(p): return p[1]))

func _total_change() -> float:
	return maxf(Curves.axis_difference(_start_rates.x, _start_curves[0], _rates.x, _curves[0]),
		Curves.axis_difference(_start_rates.y, _start_curves[1], _rates.y, _curves[1]))

func _trials(step: Step) -> Array:
	return _curve_trial_samples.filter(func(trial: Dictionary) -> bool: return trial.step == step)

## Both check rounds of each setup added up, scored like the quick comparison
func _check_summary() -> Dictionary:
	var totals := {}
	for setup in ["saved", "refined"]:
		var seconds := 0.0
		var shots := 0
		var hits := 0
		var targets := 0
		var critical := 0
		var general := 0
		var times: Array[float] = []
		for entry in _search_results:
			if entry.step == Step.CHECK and entry.setup == setup:
				seconds += float(entry.seconds)
				shots += int(entry.shots)
				hits += int(entry.hits)
				targets += CHECK_ROUND.size()
				critical += int(entry.critical_hits)
				general += int(entry.general_hits)
				times.append_array(entry.target_seconds)
		var rates: Vector2 = _start_rates if setup == "saved" else _rates
		var total := Benchmark.result(rates.x, seconds, shots, hits, times, _device_name, _device_guid, targets, targets * Curves.TARGET_TIMEOUT)
		total["critical_hits"] = critical
		total["general_hits"] = general
		total["skipped"] = targets - hits
		totals[setup] = total
	totals["refined_better"] = Benchmark.improves(totals.refined, totals.saved)
	totals["saved_better"] = Benchmark.improves(totals.saved, totals.refined)
	return totals

# --- Results ----------------------------------------------------------------------------

func _show_results(save_error: String = "") -> void:
	_clear_round()
	_phase = Phase.RESULTS
	if _recommendation.is_empty():
		_clear_screen("Not enough to go on", "Only %d%% of the targets were hit before their %d seconds ran out, so the curve wasn't changed. Your saved settings are unchanged." % [
			roundi(100.0 * _hit_share(_trials(Step.REFINE))), int(Curves.TARGET_TIMEOUT)])
		var retry := _buttons()
		_button(retry, "Keep current", _back, true).grab_focus()
		_button(retry, "Run again", _show_setup)
		return
	var settled := _quiet_rounds >= 2
	var changed := _total_change() >= 0.01
	_clear_screen("Your curve is dialed in" if not changed else "Fine-tuned curve",
		"%d rounds, %d targets. %s" % [_refinements.size(), _targets_played(),
		"It settled: the last rounds barely changed anything." if settled else "It stopped at %d rounds before fully settling; running it again continues from here." % Curves.REFINE_ROUNDS.y])
	if not save_error.is_empty():
		_notice(save_error, WARNING_COLOR)
	_stat_cards([_check_card(changed),
		{"label": "Left / right", "value": "%d°/s" % roundi(_rates.x), "color": ACCENT, "note": "max turn speed, kept"},
		{"label": "Up / down", "value": "%d°/s" % roundi(_rates.y), "color": VERTICAL_COLOR, "note": _full_tilt_note(_start_rates.y, _rates.y)},
	])
	if _turn_was > 0.0:
		_notice("Max turn speed is back to %d°/s, as Controller Sensitivity set it (earlier Aim Test runs had moved it to %d°/s)." % [roundi(_turn_speed), roundi(_turn_was)])
	for axis in 2:
		if not _bounce_slowed[axis].is_empty():
			var travels: Array = _bounce_slowed[axis].duplicate()
			travels.sort()
			var low := roundi(Curves.FIT_CENTERS[travels[0]] * 100.0)
			var high := roundi(Curves.FIT_CENTERS[travels[-1]] * 100.0)
			_notice("Bouncing over targets: %s around %s stick kept carrying you back and forth over targets, so it was slowed, and later runs keep it under the speed it bounced at." % [
				"left/right" if axis == 0 else "up/down", ("%d%%" % low) if low == high else ("%d–%d%%" % [low, high])], WARNING_COLOR)
	_change_grid()
	_curve_plots(_rates, _curves, _start_rates, _start_curves)
	var actions := _buttons()
	if not changed:
		_button(actions, "Done", _back, true).grab_focus()
		_button(actions, "Fine-tune", _fine_tune)
	else:
		var saved_better: bool = _check.get("saved_better", false)
		var apply := _button(actions, "Apply fine-tuned curve", _apply_recommendation, not saved_better)
		_button(actions, "Fine-tune", _fine_tune)
		var keep := _button(actions, "Keep current", _back, saved_better)
		(keep if saved_better else apply).grab_focus()
	_button(actions, "Run again", _show_setup)
	_begin_details(actions)
	for axis in 2:
		_label("Left/right" if axis == 0 else "Up/down", 24, ACCENT if axis == 0 else VERTICAL_COLOR)
		for line in _region_lines(axis):
			_label(line, 20)
	_label("Rounds", 24, ACCENT)
	var table := _table(5, 380.0)
	_result_row(table, ["Round", "Time", "Misses", "Critical / General", "Biggest changes"], ACCENT)
	var number := 0
	for trial in _trials(Step.REFINE):
		var r: Dictionary = trial.result
		var entry: Dictionary = _refinements[number]
		number += 1
		_result_row(table, [str(number), "%.2f s" % r.seconds, str(int(r.shots) - int(r.hits)), "%d / %d" % [r.critical_hits, r.general_hits],
			_change_text(entry).trim_prefix("Adjusted: ")])
	if not _check.is_empty():
		_label("Check", 24, ACCENT)
		_label(_check_sentence(), 20)
		var check_table := _table(6)
		_result_row(check_table, ["Setup", "Time", "Misses", "Time + miss penalty", "Critical", "General"], ACCENT)
		for setup in ["saved", "refined"]:
			var entry: Dictionary = _check[setup]
			var misses := int(entry.shots) - int(entry.hits)
			var time := "%.2f s" % entry.seconds if entry.valid else "%.2f s (%d skipped)" % [entry.seconds, int(entry.skipped)]
			var score := "%.2f s" % Benchmark.adjusted_seconds(entry) if entry.valid else "—"
			_result_row(check_table, ["Starting curve" if setup == "saved" else "Fine-tuned", time, str(misses), score, str(entry.critical_hits), str(entry.general_hits)])
	_end_details()

## The first card: what the check found (or why there wasn't one)
func _check_card(changed: bool) -> Dictionary:
	if not changed:
		return {"label": "Result", "value": "No change", "note": "your curve already fits how you aim"}
	if _check.is_empty():
		return {"label": "Result", "value": "Small tweak", "note": "too small a change to need a check"}
	var saved: Dictionary = _check.saved
	var refined: Dictionary = _check.refined
	var misses := "%d %s vs %d before" % [int(refined.shots) - int(refined.hits), "miss" if int(refined.shots) - int(refined.hits) == 1 else "misses", int(saved.shots) - int(saved.hits)]
	if not saved.valid or not refined.valid:
		return {"label": "Check", "value": "Inconclusive", "note": "some check targets were skipped"}
	var seconds := float(refined.seconds) - float(saved.seconds)
	var pace := "%.2f s %s" % [absf(seconds), "faster" if seconds < 0.0 else "slower"] if absf(seconds) >= 0.01 else "Same time"
	if _check.refined_better:
		return {"label": "Check: fine-tuned is better", "value": pace, "note": misses, "color": FASTER_COLOR}
	if _check.saved_better:
		return {"label": "Check: starting curve did better", "value": pace, "note": misses, "color": WARNING_COLOR}
	return {"label": "Check: too close to call", "value": pace, "note": misses}

func _full_tilt_note(before: float, after: float) -> String:
	if absf(after / before - 1.0) < 0.01:
		return "full tilt, unchanged"
	return "full tilt, was %d°/s" % roundi(before)

## Each axis's change per part of the stick, in a small grid: faster in green,
## slower in amber, and where bouncing slowed it
func _change_grid() -> void:
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	_container().add_child(grid)
	var cell_style := _card_style(CARD_COLOR)
	for text in ["What changed", "Fine aim", "Mid", "Flicks", "Turn boost"]:
		var first: bool = text == "What changed"
		var label := _card_label(text, 22 if first else 17, ACCENT if first else MUTED)
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.custom_minimum_size.x = 150 if first else 170
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if first else HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(label)
	for axis in 2:
		grid.add_child(_card_label("Left / right" if axis == 0 else "Up / down", 20, ACCENT if axis == 0 else VERTICAL_COLOR))
		var factors := _region_factors(axis)
		var bounced := _bounced_regions(axis)
		for k in 4:
			var panel := PanelContainer.new()
			panel.add_theme_stylebox_override("panel", cell_style)
			var text := ""
			var color := Color.WHITE
			var note := ""
			if k >= factors.size():
				text = "—"
				color = MUTED
			elif axis == 0 and k == 3:
				text = "kept"
				color = MUTED
			else:
				var change := factors[k] - 1.0
				if absf(change) < 0.01:
					text = "same"
					color = MUTED
				else:
					text = "%s%d%%" % ["+" if change > 0.0 else "−", roundi(absf(change) * 100.0)]
					color = FASTER_COLOR if change > 0.0 else SLOWER_COLOR
				if bounced.has(k):
					note = "bounced"
			var box := VBoxContainer.new()
			box.add_theme_constant_override("separation", 0)
			box.alignment = BoxContainer.ALIGNMENT_CENTER
			panel.add_child(box)
			var label := _card_label(text, 22, color)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(label)
			if not note.is_empty():
				var small := _card_label(note, 15, WARNING_COLOR)
				small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				box.add_child(small)
			grid.add_child(panel)
	_label("Speed change per part of the stick. Left/right: fine aim to 30%, mid to 60%, flicks to 85%. Up/down: thirds.", 17, MUTED)

## The overall change per region of an axis over the run
func _region_factors(axis: int) -> Array[float]:
	var factors: Array[float] = []
	for k in Curves.region_count(axis):
		var factor := 1.0
		for entry in _refinements:
			factor *= float(entry.factors[axis][k])
		factors.append(factor)
	return factors

## Regions of an axis that had travels slowed for bouncing
func _bounced_regions(axis: int) -> Array[int]:
	var regions: Array[int] = []
	for i: int in _bounce_slowed[axis]:
		var k := Curves.region(Curves.FIT_CENTERS[i], axis)
		if not regions.has(k):
			regions.append(k)
	return regions

## One line per region of an axis: the evidence over all rounds and the
## overall change
func _region_lines(axis: int) -> Array[String]:
	var lines: Array[String] = []
	var regions := Curves.region_count(axis)
	for k in regions:
		var evidence := {"moves": 0, "overshoots": 0, "undershoots": 0, "corrections": 0, "creeps": 0, "pinned": 0,
			"past": 0, "short": 0, "landed": 0, "reach_logs": 0.0, "reaches": 0, "reach_w": 0.0, "reach_wy": 0.0, "bounces": 0}
		var factor := 1.0
		for entry in _refinements:
			for key: String in evidence:
				evidence[key] += entry.evidence[axis][k][key]
			factor *= float(entry.factors[axis][k])
		if axis == 0 and k == 3:
			lines.append(Curves.describe_region(k, evidence, factor, "kept at your max turn speed, %d°/s" % roundi(_turn_speed)))
		else:
			lines.append(Curves.describe_region(k, evidence, factor))
	return lines

func _check_sentence() -> String:
	var saved: Dictionary = _check.saved
	var refined: Dictionary = _check.refined
	if not saved.valid or not refined.valid:
		return "Some check targets were skipped, so the check can't compare times fairly."
	var difference_hundredths := roundi(float(refined.seconds) * 100) - roundi(float(saved.seconds) * 100)
	var pace := "took the same time"
	if difference_hundredths != 0:
		pace = "finished %.2f s %s" % [absf(difference_hundredths / 100.0), "sooner" if difference_hundredths < 0 else "later"]
	var sentence := "With the fine-tuned curve you %s with %s, compared with %s at your starting curve." % [
		pace, _miss_text(int(refined.shots) - int(refined.hits)), _miss_text(int(saved.shots) - int(saved.hits))]
	if _check.refined_better:
		if difference_hundredths > 0:
			return sentence + " Fewer misses gave the fine-tuned curve the better score."
		return sentence + " That's a clear improvement."
	if _check.saved_better:
		return sentence + " Your starting curve did clearly better in the check, so keeping it is highlighted."
	return sentence + " Within %d%%, a check this short can't tell them apart; the change rests on the rounds above." % roundi(Benchmark.MIN_IMPROVEMENT * 100)

func _targets_played() -> int:
	var targets := 0
	for trial in _trials(Step.REFINE):
		targets += trial.targets.size()
	return targets

func _calibration_profile() -> Dictionary:
	var rounds := []
	for entry in _refinements:
		rounds.append({"factors": entry.factors, "largest_change": entry.largest_change})
	var previous: Variant = SaveManager.settings.get_data("controls", "sensitivity_profile", {})
	return {
		"version": Benchmark.VERSION, "created_at": Time.get_datetime_string_from_system(true),
		"controller_name": _device_name, "controller_guid": _device_guid,
		"aim_stick": "right", "method": "aim_test_refinement", "plan": Curves.PLAN,
		"original_speed": _start_rates.x, "recommended_speed": _rates.x,
		"original_vertical_speed": _start_rates.y, "recommended_vertical_speed": _rates.y,
		"original_curve": _start_curves[0], "original_vertical_curve": _start_curves[1],
		"response_curve": _curves[0], "vertical_response_curve": _curves[1], "turn_style": _style,
		"refinements": rounds, "settled": _quiet_rounds >= 2, "fit_evidence": _total_evidence(), "fit_s": _adapt.duplicate(),
		"bounce_ceilings": _ceilings.duplicate(true),
		"search": _search_results.duplicate(true), "check": _check.duplicate(true), "validated": not _check.is_empty(),
		# The baseline this curve grew from stays on record
		"baseline": previous.get("baseline", previous) if previous is Dictionary else {},
	}

## Kept for when exporting moves to its new place; not reachable from a menu
func _export_results() -> void:
	var record := SensitivityExport.report(_rates, _curves[0], "calibration_suggestion", _calibration_profile(), _curve_trial_samples, _curves[1])
	_show_results(SensitivityExport.export_and_reveal(record))

func _apply_recommendation() -> void:
	if _phase != Phase.RESULTS or _recommendation.is_empty():
		return
	var err := SaveManager.save_controller_look(_rates, _curves[0], _calibration_profile(), _curves[1])
	if err != OK:
		_show_results("Could not save the curve (%s). You can retry Apply." % error_string(err))
		return
	_show_setup("Applied the fine-tuned curve: %d°/s left/right (%s), %d°/s up/down (%s) at full tilt. Run the Aim Test again any time; it continues from here." % [
		roundi(_rates.x), Benchmark.curve_name(_curves[0]), roundi(_rates.y), Benchmark.curve_name(_curves[1])])

func _fine_tune() -> void:
	if _recommendation.is_empty():
		return
	_open_live_range({"rates": _rates, "curve": _curves[0], "vertical_curve": _curves[1], "profile": _calibration_profile()}, "Back to results")

func _live_range_closed(saved: bool, previous: Phase) -> void:
	if saved:
		_show_setup("Saved from fine-tuning. Play and Settings → Controls now use it.")
	elif previous == Phase.RESULTS:
		_show_results()
	else:
		_show_setup()

func _cancel() -> void:
	_show_setup("Aim test cancelled. Your saved settings are unchanged.")
