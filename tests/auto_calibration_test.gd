extends SceneTree
## Controller calibrations: per-axis custom curves, the curve calculations
## that read the player's curve recording, and both calibrations played end
## to end by a simulated player (Controller Sensitivity, then the Controller
## Aim Test).
## Run through tests/run-auto-calibration-tests.ps1 (isolated saves, fixed
## 60 fps so simulated time is exact).
##
## With "-- --repeat N" it instead plays Controller Sensitivity N times with
## the same simulated player (different random noise each time) and prints how
## far apart the results are. "-- --aim-runs N" plays the Aim Test N times in
## a row, applying each result, to show it settling.

const Benchmark = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")
const ResponseCurve = preload("res://modules/gameplay_manager/calibration/response_curve.gd")
const Curves = preload("res://modules/gameplay_manager/calibration/curve_calculations.gd")
const DT := 1.0 / 60.0
const DEVICE := 12
## The project's look deadzone (the simulated player pushes past it)
const LOOK_DEADZONE := 0.2

var Flow: Script
var AimFlow: Script
## The shared round code, with the turn arrow (loaded once the game's autoloads exist)
var Rounds: Script
## Steps whose briefing was shown in the last play()
var briefings: Array = []
## Preview pictures on each briefing in the last play(), by step
var previews: Dictionary = {}
## The turn arrow per target in the last play(), by target
var arrows: Dictionary = {}
var failures: int = 0
var checks: int = 0

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + message)

func settle(frames: int = 3) -> void:
	for i in frames:
		await process_frame

func run() -> void:
	Flow = load("res://modules/gameplay_manager/calibration/sensitivity_calibration.gd")
	AimFlow = load("res://modules/gameplay_manager/calibration/aim_curve_calibration.gd")
	Rounds = load("res://modules/gameplay_manager/calibration/calibration_rounds.gd")
	var args := OS.get_cmdline_user_args()
	var repeat := args.find("--repeat")
	if repeat >= 0:
		await repeatability(int(args[repeat + 1]) if args.size() > repeat + 1 else 5)
		quit(0)
		return
	var aim_runs := args.find("--aim-runs")
	if aim_runs >= 0:
		await aim_settling(int(args[aim_runs + 1]) if args.size() > aim_runs + 1 else 4)
		quit(0)
		return
	curve_tests()
	recording_tests()
	search_tests()
	curve_shape_tests()
	await arrow_tests()
	await sensitivity_flow_tests()
	await aim_flow_tests()
	await habit_convergence_test()
	await bounce_flow_test()
	await full_tilt_flow_test()
	print("AUTO CALIBRATION TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

# --- Curves -------------------------------------------------------------------------

func curve_tests() -> void:
	# Reference values from an independent port of PadForge's CurveLut
	var references := {
		"0,0;0.333,0.200;0.667,0.600;1,1": [0.053788, 0.136189, 0.387464, 0.699616, 0.879842],
		"0,0;0.3,0.1;0.7,0.9;1,1": [0.016769, 0.061123, 0.5, 0.938877, 0.983231],
	}
	for curve: String in references:
		var xs := [0.1, 0.25, 0.5, 0.75, 0.9]
		var same := true
		for i in xs.size():
			same = same and absf(ResponseCurve.evaluate(curve, xs[i]) - references[curve][i]) < 1e-5
		check(same, "curve %s evaluates exactly like PadForge" % curve)
	check(ResponseCurve.is_points("0,0;0.5,0.2;1,1") and not ResponseCurve.is_points("linear") and not ResponseCurve.is_points("0.5") \
		and not ResponseCurve.is_points("a,b;c,d") and not ResponseCurve.is_points(42), "only point lists count as custom curves")
	check(ResponseCurve.parse("0.5,0.2") == PackedVector2Array([Vector2.ZERO, Vector2.ONE]), "a single point is not a curve (PadForge falls back to linear)")
	check(ResponseCurve.parse("0.5,0.2;0.8,1.7") == PackedVector2Array([Vector2.ZERO, Vector2(0.5, 0.2), Vector2(0.8, 1.0), Vector2.ONE]), "missing ends are added and values clamped")
	check(ResponseCurve.normalize("1,1;0,0") == "linear", "a straight point list is Linear")
	check(ResponseCurve.normalize("0,0;0.5,0.25;1,1") == "0.000,0.000;0.500,0.250;1.000,1.000", "point lists use PadForge's three-decimal form")
	check(ResponseCurve.to_points_string("linear") == "0.000,0.000;1.000,1.000" and ResponseCurve.to_points_string("precision").begins_with("0.000,0.000;0.250,0.062"), "presets convert to point lists")
	var custom := "0.000,0.000;0.333,0.200;0.667,0.600;1.000,1.000"
	check(Benchmark.response(Vector2(1, 0), custom).is_equal_approx(Vector2(1, 0)) and Benchmark.response(Vector2(0, -1), custom).is_equal_approx(Vector2(0, -1)), "a custom curve keeps full tilt at full speed on each axis")
	var r := Benchmark.response(Vector2(-0.5, 0.25), custom)
	check(is_equal_approx(r.x, -ResponseCurve.evaluate(custom, 0.5)) and is_equal_approx(r.y, ResponseCurve.evaluate(custom, 0.25)), "a custom curve shapes each axis on its own and keeps its sign")
	var split := Benchmark.response(Vector2(0.5, -0.5), "linear", "precision")
	check(is_equal_approx(split.x, 0.5) and is_equal_approx(split.y, -0.25), "left/right and up/down can have different curves")
	check(Benchmark.response(Vector2(0.5, 0.5), "precision").is_equal_approx(Vector2(0.25, 0.25)), "with no up/down curve, both axes use the one curve")
	check(Benchmark.resolve_curve("precision") == "precision" and Benchmark.resolve_curve(custom) == custom and Benchmark.resolve_curve("0,0;0.333,0.2;0.667,0.6;1,1") == custom \
		and Benchmark.resolve_curve("bogus") == "linear" and Benchmark.resolve_curve(null) == "linear", "saved curves resolve to a canonical form")
	check(Benchmark.curve_name(custom) == "Custom" and Benchmark.curve_name("precision") == "Precision" and Benchmark.curve_name("linear") == "Linear", "curve names")
	var saves = root.get_node("SaveManager")
	check(saves.get_controller_vertical_curve() == saves.get_controller_curve(), "settings without an up/down curve use the left/right one")
	check(saves.save_controller_look(Vector2(150, 90), "0,0;0.333,0.2;0.667,0.6;1,1") == OK and saves.get_controller_curve() == custom and saves.get_controller_vertical_curve() == custom, "one curve saves for both axes")
	saves.save_controller_look(Vector2(150, 90), "precision", {}, "0,0;0.5,0.4;1,1")
	check(saves.get_controller_curve() == "precision" and saves.get_controller_vertical_curve() == "0.000,0.000;0.500,0.400;1.000,1.000", "each axis saves its own curve")
	check(saves.get_controller_custom_curve("x") == custom and saves.get_controller_custom_curve("y") == "0.000,0.000;0.500,0.400;1.000,1.000", "each axis keeps its generated curve available after switching to a preset")
	saves.settings.get_file().set_value("controls", "controller_response_curve", "0;0")
	check(saves.get_controller_curve() == "linear", "an unreadable saved curve falls back to Linear")
	saves.save_controller_look(Vector2(180, 180), "linear")
	check(saves.get_controller_turn_style() == "balanced", "turning style defaults to Balanced")
	saves.save_controller_turn_style("fast")
	saves.save_controller_turn_style("sideways")
	check(saves.get_controller_turn_style() == "fast", "turning style saves, and only known styles")
	saves.save_controller_turn_style("balanced")

# --- Henry's recording, per target ----------------------------------------------------

## A target 20° to the right, 10 m away, and recorded frames turning toward it:
## [yaw degrees (negative = right), look_x] per frame
func turn_samples(frames: Array) -> Array:
	var samples := []
	var yaw := 0.0
	for f: Array in frames:
		samples.append({"delta": DT, "yaw_before": deg_to_rad(yaw), "pitch_before": 0.0,
			"yaw_after": deg_to_rad(f[0]), "pitch_after": 0.0, "look_x": f[1], "look_y": 0.0})
		yaw = f[0]
	return samples

func right_target() -> Vector3:
	return Vector3(sin(deg_to_rad(20.0)), 0.0, -cos(deg_to_rad(20.0))) * 10.0

func info_for(samples: Array, target: Vector3) -> Dictionary:
	return {"kind": Curves.MID, "start": 0, "end": samples.size(), "origin": Vector3.ZERO, "target": target,
		"radius": 0.5, "hit": true, "shots": [samples.size()], "zone_hit": "general"}

func axis_of(frames: Array) -> Dictionary:
	var samples := turn_samples(frames)
	return Curves.analyze_target(samples, info_for(samples, right_target())).axes[0]

func recording_tests() -> void:
	check(Curves.view_error(0.0, 0.0, Vector3.ZERO, right_target()).is_equal_approx(Vector2(20, 0)), "a target to the right needs a turn right")
	check(Curves.view_error(0.0, 0.0, Vector3.ZERO, Vector3(0, 10, -10)).is_equal_approx(Vector2(0, 45)), "a target above needs a look up")
	check(is_equal_approx(Curves.view_error(deg_to_rad(170.0), 0.0, Vector3.ZERO, Vector3(0, 0, 10)).x, -10.0), "errors wrap around behind the player")
	var radius := rad_to_deg(asin(0.05))
	# A clean snap: 1° per frame onto the target with the stick at 0.6
	var frames := []
	for i in 20:
		frames.append([-(i + 1.0), 0.6])
	for i in 5:
		frames.append([-20.0, 0.0])
	var clean := axis_of(frames)
	check(clean.snap == "clean" and clean.moves[Curves.region(0.6, 0)] == 1 and clean.overshoots.reduce(func(a, b): return a + b, 0) == 0, "a snap that lands is clean")
	check(is_equal_approx(clean.distance, 20.0) and is_equal_approx(clean.radius, radius), "a snap's distance and the target's size come from where it was")
	check(clean.landed[Curves.region(0.6, 0)] == 1 and clean.fine.count == 0, "an approach that comes to rest on the target landed (and a 20° move isn't a small one)")
	# Overshoot: carries on to 6° past the target
	frames = []
	for i in 26:
		frames.append([-(i + 1.0), 0.9])
	frames.append([-26.0, 0.0])
	var over := axis_of(frames)
	check(over.snap == "over" and over.overshoots[Curves.region(0.9, 0)] == 1 and over.first_push_overshoot, "a snap that carries past the target overshoots (blamed on the tilt at the time)")
	check(over.past[Curves.region(0.9, 0)] == 1 and over.primaries.size() == 1 and absf(exp(over.primaries[0].y) - 26.0 / 20.0) < 0.02, "an approach that carries past counts as carried past, and its first push reached 130% of the way")
	# Pinned: full tilt for half a second, slowly
	frames = []
	for i in 30:
		frames.append([-(i + 1.0) * 0.66, 1.0])
	frames.append([-20.0, 0.0])
	var pinned := axis_of(frames)
	check(pinned.snap == "pinned" and pinned.pinned_seconds >= 0.49, "a snap with the stick held at full tilt is held back by the speed")
	# Stopping short, then a second push
	frames = []
	for i in 10:
		frames.append([-(i + 1.0), 0.5])
	frames.append([-10.0, 0.0])
	for i in 10:
		frames.append([-10.0 - (i + 1.0), 0.3])
	var short := axis_of(frames)
	check(short.undershoots[Curves.region(0.5, 0)] == 1 and short.snap == "clean", "a push that stops well short counts as stopping short")
	check(short.landed[Curves.region(0.5, 0)] == 1 and short.short[Curves.region(0.5, 0)] == 0, "a one-frame flicker in the push isn't a second push: the approach carries on and lands")
	frames = []
	for i in 10:
		frames.append([-(i + 1.0), 0.5])
	for i in 8:
		frames.append([-10.0, 0.0])
	for i in 10:
		frames.append([-10.0 - (i + 1.0), 0.3])
	var stopped := axis_of(frames)
	check(stopped.short[Curves.region(0.5, 0)] == 1 and stopped.primaries.size() == 1 and absf(exp(stopped.primaries[0].y) - 0.5) < 0.02, "letting go well short and pushing again counts as falling short; the first push got half way")
	var shares: PackedFloat64Array = clean.primaries[0].w
	var at_06 := 0.0
	for k in shares.size():
		if absf(Curves.FIT_CENTERS[k] - 0.6) < 0.06:
			at_06 += shares[k]
	check(absf(at_06 - 1.0) < 0.01, "a first push's distance is credited to the stick travels it was covered at")
	# Falling short without letting go: the push eases off to 0.2 halfway, then
	# picks up again to finish the move
	frames = []
	var at := 0.0
	for push in [0.6, 0.6, 0.6, 0.6, 0.5, 0.4, 0.3, 0.2, 0.2, 0.2, 0.3, 0.45, 0.6, 0.6, 0.6, 0.6]:
		at += push * 1.8
		frames.append([-minf(at, 20.0), push])
	frames.append([-20.0, 0.0])
	var repushed := axis_of(frames)
	check(repushed.short[Curves.region(0.6, 0)] == 1, "easing off short and pushing on again, without letting go, counts as falling short")
	# Easing off into the target with one smooth push isn't a second push
	frames = []
	at = 0.0
	for push in [0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.5, 0.4, 0.3, 0.2, 0.15, 0.1]:
		at += push * 2.6
		frames.append([-minf(at, 20.0), push])
	frames.append([-20.0, 0.0])
	check(axis_of(frames).landed[Curves.region(0.6, 0)] == 1, "slowing smoothly onto the target lands")
	# Bouncing: homing in from 2 radii, over the target to 1.5 radii past, back
	# over to 1.5 radii short of it, and over again
	frames = []
	var r := radius
	for p in [[20.0 - 2.0 * r, 0.6], [20.0 - 2.0 * r, 0.0]]:
		frames.append([-p[0], p[1]])
	for i in 7:
		frames.append([-(20.0 - 2.0 * r + (i + 1) * r * 0.5), 0.3])
	for i in 6:
		frames.append([-(20.0 + 1.5 * r - (i + 1) * r * 0.5), -0.3])
	for i in 6:
		frames.append([-(20.0 - 1.5 * r + (i + 1) * r * 0.5), 0.3])
	frames.append([-(20.0 + 1.5 * r), 0.0])
	var bobbing := axis_of(frames)
	check(bobbing.bounces.reduce(func(a, b): return a + b, 0) >= 2 and Curves._fit_zeros().size() == bobbing.bounce_w.size(), "going back and forth over a target counts each crossing as a bounce (%s)" % str(bobbing.bounces))
	# Passing over and correcting straight back, with no pause
	frames = []
	for i in 25:
		frames.append([-(i + 1.0), 0.8])
	for i in 5:
		frames.append([-25.0 + (i + 1.0), -0.4])
	var crossed := axis_of(frames)
	check(crossed.past[Curves.region(0.8, 0)] == 1, "passing over the target and turning straight back counts as carried past, no pause needed")
	check(Curves.approach_outcome(20.0, 0.0, 1.5) == "landed" and Curves.approach_outcome(5.0, 0.0, 1.5) == "short" and Curves.approach_outcome(5.0, 1.2, 0.0) == "past",
		"coming to rest a little short of a long move still lands; carrying beyond the far edge is past")
	# Small moves: 8° to a target, with a hard push or a gentle one
	for push in [0.7, 0.3]:
		frames = []
		for i in 8:
			frames.append([-(i + 1.0), push])
		frames.append([-8.0, 0.0])
		var near := Vector3(sin(deg_to_rad(8.0)), 0.0, -cos(deg_to_rad(8.0))) * 10.0
		var small_samples := turn_samples(frames)
		var small: Dictionary = Curves.analyze_target(small_samples, info_for(small_samples, near)).axes[0]
		check(small.fine.count == 1 and small.fine.hard == (1 if push >= Curves.HARD_PUSH else 0), "a small move %s a hard push" % ("that needed" if push >= Curves.HARD_PUSH else "without"))
	# A small overshoot inside the target, then a quick correction back
	frames = []
	for i in 22:
		frames.append([-(i + 1.0), 0.4])
	frames.append([-22.0, 0.0])
	frames.append([-21.5, -0.1])
	frames.append([-21.0, -0.1])
	var corrected := axis_of(frames)
	check(corrected.corrections[Curves.region(0.4, 0)] == 0, "a tiny nudge back is a wobble, not a correction")
	frames = []
	for i in 22:
		frames.append([-(i + 1.0), 0.4])
	frames.append([-22.0, 0.0])
	frames.append([-21.0, -0.3])
	frames.append([-20.0, -0.3])
	corrected = axis_of(frames)
	check(corrected.corrections[Curves.region(0.4, 0)] == 1, "turning straight back after a push counts as a correction for that push")
	# Up/down: stick up (negative y) toward a target above
	var above := Vector3(0, sin(deg_to_rad(15.0)), -cos(deg_to_rad(15.0))) * 10.0
	var samples := []
	for i in 15:
		samples.append({"delta": DT, "yaw_before": 0.0, "pitch_before": deg_to_rad(float(i)), "yaw_after": 0.0, "pitch_after": deg_to_rad(i + 1.0), "look_x": 0.0, "look_y": -0.5})
	var y: Dictionary = Curves.analyze_target(samples, info_for(samples, above)).axes[1]
	check(y.snap == "clean" and y.moves[Curves.region(0.5, 1)] == 1, "up/down reads stick up as toward a target above")
	var target := Curves.analyze_target(samples, {"kind": Curves.FINE, "start": 0, "end": samples.size(), "origin": Vector3.ZERO, "target": above, "radius": 0.5, "hit": false, "shots": [3]})
	check(target.seconds == Curves.TARGET_TIMEOUT and target.misses == 2, "a skipped target counts as the time limit and a miss, plus its missed shots")
	check(Curves.region(0.2, 0) == 0 and Curves.region(0.5, 0) == 1 and Curves.region(0.7, 0) == 2 and Curves.region(0.9, 0) == 3 and Curves.region(0.9, 1) == 2, "stick regions: left/right has a turn boost region, up/down doesn't")
	var high := Curves.axis_radius(Vector3.ZERO, Vector3(0, 10, -10), 0.5)
	check(high.x > high.y * 1.3, "a target high up is wider in yaw degrees")

# --- Searches ----------------------------------------------------------------------

func search_tests() -> void:
	check(Curves.snap_balance({"pinned_seconds": 0.5, "carry_radii": 0.0}) == 1.0 and Curves.snap_balance({"pinned_seconds": 0.0, "carry_radii": 2.0}) == -1.0 \
		and is_equal_approx(Curves.snap_balance({"pinned_seconds": 0.125, "carry_radii": 0.25}), 0.25), "time at full tilt pushes the speed up, carrying past pushes it down, and clean snaps still lean")
	var flat := {"kind": Curves.MID, "axes": [{"snap": "clean", "pinned_seconds": 0.1, "carry_radii": 0.0}, {"snap": "", "pinned_seconds": 0.0, "carry_radii": 0.0}]}
	var carried := {"kind": Curves.MID, "axes": [{"snap": "over", "pinned_seconds": 0.0, "carry_radii": 1.4}, {"snap": "", "pinned_seconds": 0.0, "carry_radii": 0.0}]}
	var counts := Curves.snap_counts([flat, carried], 0)
	check(counts.clean == 1 and counts.over == 1 and is_equal_approx(Curves.snap_signal(counts), (0.4 - 1.0) / 2.0) and Curves.snap_counts([flat], 1).balance == 0.0, "a round's signal is the average lean of its snaps on that axis")
	check(Curves.turn_signal({"over": 1, "turns": 5}, "balanced") == 0.0 and Curves.turn_signal({"over": 0, "turns": 5}, "balanced") > 0.0 \
		and Curves.turn_signal({"over": 0, "turns": 5}, "precise") < Curves.turn_signal({"over": 0, "turns": 5}, "fast"), "turns settle where they overshoot as often as the style allows")
	check(Curves.turn_signal({"over": 2, "turns": 6}, "fast") > 0.0 and Curves.turn_signal({"over": 2, "turns": 6}, "precise") < 0.0, "the same turns speed up a Fast player and slow down a Precise one")
	# A noisy "person" whose snaps balance at 230°/s: the search homes in
	var rng := RandomNumberGenerator.new()
	var results := []
	for run in 6:
		rng.seed = 40 + run
		var search := Curves.new_search(180.0, 50.0, 720.0, Curves.SPEED_ROUNDS, Curves.SPEED_GAIN)
		var moves := []
		while not search.done:
			var balance := 0.0
			for snap in 4:
				balance += clampf(-log(float(search.speed) / 230.0) * 3.0 + rng.randfn(0.0, 0.8), -1.0, 1.0) / 4.0
			var before: float = search.speed
			search = Curves.search_step(search, Curves.snap_signal({"balance": balance}))
			moves.append(absf(log(float(search.speed) / before)))
		results.append(Curves.search_result(search))
		if run == 0:
			check(search.signals.size() >= Curves.SPEED_ROUNDS.x and search.signals.size() <= Curves.SPEED_ROUNDS.y, "a search runs between its minimum and maximum rounds (%d)" % search.signals.size())
			check(Curves.search_gain(search) < Curves.SPEED_GAIN * 0.5 and Curves.search_reversals(search) >= 1, "its steps shrink as it turns back and forth")
	results.sort()
	check(results[0] > 230.0 * 0.85 and results[-1] < 230.0 * 1.15, "searches with different noise land close together: %s" % str(results.map(func(v): return roundi(v))))
	# The curve's center: a model "person" whose small moves carry past more
	# often the faster the center is, and need hard pushes the slower it is.
	# Each search settles near where carrying past is half as common as
	# falling short or pushing hard, from the same start, for curves from
	# Linear to past Precision.
	check(Curves.fine_signal({"past": 0, "short": 0, "hard": 0, "count": 0}) == 0.0 and Curves.fine_signal({"past": 2, "short": 1, "hard": 0, "count": 6}) < 0.0 \
		and Curves.fine_signal({"past": 1, "short": 1, "hard": 2, "count": 6}) > 0.0, "small moves that carry past slow the center; short ones and hard pushes speed it up")
	for preferred in [1.0, 1.5, 2.0, 2.2]:
		var balance := model_shape_balance(preferred)
		var shapes := []
		for run in 8:
			rng.seed = 900 + run
			var search := Curves.new_search(Curves.center_ratio(Curves.START_EXPONENT), Curves.center_ratio(Curves.EXPONENT_LIMITS.y),
				Curves.center_ratio(Curves.EXPONENT_LIMITS.x), Curves.SPEED_ROUNDS, Curves.FINE_GAIN)
			while not search.done:
				search = Curves.search_step(search, Curves.fine_signal(model_small_moves(float(search.speed), Curves.center_ratio(preferred), rng, 6)))
			shapes.append(Curves.exponent_of_ratio(Curves.search_result(search)))
		shapes.sort()
		check(shapes[0] >= balance - 0.16 and shapes[-1] <= balance + 0.16, "the curve search settles near its balance (%.2f) for a person used to curve %.1f: %s" % [balance, preferred, str(shapes)])
	var fixed := {"speeds": [100.0, 400.0, 200.0, 200.0]}
	check(is_equal_approx(Curves.search_result(fixed), 200.0), "a search's result is the average of its second half")

## Small-move outcomes this round for a model person at a center ratio
func model_small_moves(ratio: float, preferred: float, rng: RandomNumberGenerator, count: int) -> Dictionary:
	var m := log(ratio / preferred)
	var p_past := 0.55 / (1.0 + exp(-(m - 0.05) / 0.2))
	var p_hard := 0.6 / (1.0 + exp(-(-m - 0.25) / 0.2))
	var counts := {"past": 0, "short": 0, "hard": 0, "count": count}
	for i in count:
		var u := rng.randf()
		if u < p_past:
			counts.past += 1
		elif u < p_past + 0.08:
			counts.short += 1
		elif u < p_past + 0.08 + p_hard:
			counts.hard += 1
	return counts

## Where that model person's small moves balance, as a curve exponent
func model_shape_balance(preferred_exponent: float) -> float:
	var low := log(Curves.center_ratio(Curves.EXPONENT_LIMITS.y))
	var high := log(Curves.center_ratio(Curves.EXPONENT_LIMITS.x))
	for i in 50:
		var middle := (low + high) / 2.0
		var m := middle - log(Curves.center_ratio(preferred_exponent))
		var lean := 0.08 + 0.6 / (1.0 + exp(-(-m - 0.25) / 0.2)) - Curves.PAST_WEIGHT * 0.55 / (1.0 + exp(-(m - 0.05) / 0.2))
		if lean > 0.0:
			low = middle
		else:
			high = middle
	return 1.0 + low / log(Curves.FINE_TRAVEL)

# --- Curve shapes -------------------------------------------------------------------

func curve_shape_tests() -> void:
	# Jeremiah's Linear and Precision are the ends of the measured shapes
	check(Benchmark.shape_curve(1.0) == Benchmark.LINEAR and Benchmark.shape_curve(2.0) == Benchmark.PRECISION, "measured shapes that land on Linear or Precision are saved as them")
	var between := Benchmark.shape_curve(1.5)
	check(ResponseCurve.is_points(between) and absf(ResponseCurve.evaluate(between, 0.25) - 0.125) < 0.01 \
		and Benchmark.response(Vector2(0.5, 0.0), Benchmark.shape_curve(2.0)).is_equal_approx(Vector2(0.25, 0.0)), "a shape between them is travel ^ exponent; Precision stays input x |input|")
	check(is_equal_approx(Curves.exponent_of_ratio(Curves.center_ratio(1.65)), 1.65) and is_equal_approx(Curves.exponent_for(Curves.fine_speed(300.0, 1.8), 300.0), 1.8), "curve shapes round-trip through the center speed")
	var shaped := Curves.general_curve(200.0, 480.0, 1.5)
	check(absf(480.0 * ResponseCurve.evaluate(shaped.curve, 0.5) - 200.0 * pow(0.5, 1.5)) < 2.0 and absf(480.0 * ResponseCurve.evaluate(shaped.curve, 0.25) - 25.0) < 1.5, "below the boost the general curve follows the measured shape")
	check(Curves.general_curve(200.0, 150.0, 2.0).curve == Benchmark.PRECISION and Curves.axis_curve(150.0, 1.0).curve == Benchmark.LINEAR, "without a boost an axis is just its shape")
	# The Aim Test holds the max turn speed: aiming regions change, the boost
	# only reshapes to meet the same full tilt, whatever its own evidence said
	var kept := Curves.refine_axis(480.0, shaped.curve, [1.0, 1.08, 1.0, 0.8] as Array[float], 0, 480.0)
	check(kept.rate == 480.0 and kept.factors[3] == 1.0 and 480.0 * ResponseCurve.evaluate(kept.curve, 0.45) > 480.0 * ResponseCurve.evaluate(shaped.curve, 0.45) * 1.02,
		"holding the max turn speed: a faster mid region still speeds up, full tilt stays at the turn speed")
	var restored := Curves.refine_axis(300.0, Curves.general_curve(200.0, 300.0, 1.5).curve, [1.0, 1.0, 1.0, 1.0] as Array[float], 0, 480.0)
	check(restored.rate == 480.0 and absf(480.0 * ResponseCurve.evaluate(restored.curve, 0.5) - 300.0 * ResponseCurve.evaluate(Curves.general_curve(200.0, 300.0, 1.5).curve, 0.5)) < 2.0,
		"raising the held turn speed only raises the boost")
	var general := Curves.general_curve(200.0, 480.0)
	check(general.rate == 480.0 and ResponseCurve.is_points(general.curve), "the general curve reaches the max turn speed at full tilt")
	check(absf(480.0 * ResponseCurve.evaluate(general.curve, 0.5) - 100.0) < 2.0 and absf(480.0 * ResponseCurve.evaluate(general.curve, 0.8) - 160.0) < 2.5, "below the boost it is Linear at the aim speed")
	var smooth := true
	var previous_slope := 0.0
	for i in range(70, 100):
		var slope := (ResponseCurve.evaluate(general.curve, (i + 1) / 100.0) - ResponseCurve.evaluate(general.curve, i / 100.0)) * 100.0
		smooth = smooth and slope >= previous_slope * 0.6
		previous_slope = slope
	check(smooth, "the curve speeds up smoothly into the boost (no flat spot before it)")
	check(Curves.general_curve(200.0, 150.0).curve == "linear" and Curves.general_curve(200.0, 150.0).rate == 200.0, "no faster turn speed, no boost: plain Linear")
	# Refining
	var same := Curves.refine_axis(480.0, general.curve, [1.0, 1.0, 1.0, 1.0] as Array[float], 0)
	check(absf(same.rate - 480.0) <= 1.0 and Curves.axis_difference(480.0, general.curve, same.rate, same.curve) < 0.02, "no evidence, no change")
	var slower_fine := Curves.refine_axis(480.0, general.curve, [0.9, 1.0, 1.0, 1.0] as Array[float], 0)
	var fine_before := 480.0 * ResponseCurve.evaluate(general.curve, 0.1)
	var fine_after: float = slower_fine.rate * ResponseCurve.evaluate(slower_fine.curve, 0.1)
	check(absf(fine_after / fine_before - 0.9) < 0.03, "slowing the fine-aim region slows small pushes by that much (%.3f)" % (fine_after / fine_before))
	var top_change: float = slower_fine.rate / 480.0
	check(top_change > 0.97 and top_change < 1.0, "and full tilt only by what the fine region contributed (%.3f)" % top_change)
	var faster_boost := Curves.refine_axis(480.0, general.curve, [1.0, 1.0, 1.0, 1.1] as Array[float], 0)
	check(faster_boost.rate > 500.0 and absf(faster_boost.rate * ResponseCurve.evaluate(faster_boost.curve, 0.5) - 100.0) < 2.0, "speeding up the boost raises full tilt and leaves aiming alone")
	var vertical := Curves.refine_axis(150.0, "linear", [1.0, 1.0, 0.9] as Array[float], 1)
	check(vertical.rate < 150.0 and absf(vertical.rate * ResponseCurve.evaluate(vertical.curve, 0.2) - 30.0) < 1.0, "up/down refines its own curve and full tilt")
	# Fitting the habit. A "person" with a known habit and adaptation: each
	# first push's log reach is s x (log speed it used - log habit).
	var habit_logs: Array[float] = []
	var now_logs: Array[float] = []
	for c in Curves.FIT_CENTERS:
		habit_logs.append(log(280.0 * pow(c, 1.2)))
		now_logs.append(log(280.0 * pow(c, 1.6)))
	var pool := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for round_index in 3:
		# The curve was further off in earlier rounds (moved 40% then 20%)
		var then_logs: Array[float] = []
		for k in now_logs.size():
			then_logs.append(now_logs[k] + [-0.4, -0.2, 0.0][round_index] * (habit_logs[k] - now_logs[k]))
		for j in 14:
			var w := PackedFloat64Array()
			w.resize(Curves.FIT_CENTERS.size())
			w.fill(0.0)
			var at := rng.randi_range(0, Curves.BOOST_POINT - 2)
			w[at] = 0.6
			w[at + 1] = 0.4
			var y := 0.0
			for k in w.size():
				y += 0.4 * w[k] * (then_logs[k] - habit_logs[k])
			# (first pushes stop a little short on purpose)
			pool.append({"y": y + log(Curves.REACH_EXPECTED) + rng.randfn(0.0, 0.01), "w": w, "logs": then_logs, "weight": 1.0})
	var fit := Curves.fit_habit(pool, now_logs, Curves.S_PRIOR, Curves.S_PRIOR_WEIGHT, true)
	var within := true
	var misses := []
	for k in range(1, Curves.BOOST_POINT - 1):
		var wanted := habit_logs[k] - now_logs[k]
		var miss := absf(float(fit.move[k]) - wanted)
		misses.append(snappedf(miss, 0.01))
		within = within and miss <= 0.2 * absf(wanted) + 0.04
	check(absf(fit.s - 0.4) < 0.08, "the fit finds how much of the mismatch shows through the player's adapting (%.2f, true 0.4)" % fit.s)
	check(within, "and how far the curve is from the habit at each travel (off by %s in log speed)" % str(misses))
	# Reshaping moves the speed at each travel by its own amount
	# (a smooth change, as the fit makes)
	var move_mid: Array[float] = []
	for c in Curves.FIT_CENTERS:
		move_mid.append(-0.15 * exp(-pow((c - 0.45) / 0.12, 2.0)))
	var reshaped := Curves.reshape_axis(150.0, "linear", move_mid, 1.0, 1)
	check(absf(reshaped.rate * ResponseCurve.evaluate(reshaped.curve, 0.45) / (150.0 * 0.45) - exp(0.15)) < 0.03 \
		and absf(reshaped.rate * ResponseCurve.evaluate(reshaped.curve, 0.15) / (150.0 * 0.15) - 1.0) < 0.03 and absf(reshaped.rate - 150.0) <= 1.0,
		"speeding up the middle of the stick leaves the center and full tilt alone (unlike scaling slopes, which lifts everything above)")
	# Shelves and jumps (like a curve that leaps off the center, then goes flat)
	# get smoothed out
	var jumpy := "0,0;0.05,0.12;0.1,0.22;0.15,0.26;0.3,0.28;0.45,0.3;0.5,0.36;0.55,0.45;0.65,0.48;0.75,0.5;1,1"
	var none: Array[float] = []
	none.resize(Curves.FIT_CENTERS.size())
	none.fill(0.0)
	var guarded := Curves.reshape_axis(150.0, jumpy, none, 1.0, 1)
	var steepest := 0.0
	var flattest := INF
	for i in range(2, 20):
		var here: float = guarded.rate * ResponseCurve.evaluate(guarded.curve, i * 0.05)
		var below: float = guarded.rate * ResponseCurve.evaluate(guarded.curve, (i - 1) * 0.05)
		var e := log(here / below) / log(float(i) / (i - 1))
		steepest = maxf(steepest, e)
		flattest = minf(flattest, e)
	check(flattest > Curves.SHAPE_EXPONENTS.x - 0.15 and steepest < Curves.SHAPE_EXPONENTS.y + 0.3,
		"a curve with a jump off the center and flat shelves is evened out (steepness %.2f–%.2f)" % [flattest, steepest])
	# Bouncing back and forth over targets
	var near := Curves._fit_zeros()
	var bounced := Curves._fit_zeros()
	near[1] = 6.0
	bounced[1] = 3.0
	near[5] = 6.0
	bounced[5] = 0.5
	var slowing := Curves.bounce_slowing(near, bounced, 3.5)
	check(slowing[1] > 0.0 and slowing[5] == 0.0 and Curves.bounce_slowing(near, bounced, 1.0)[1] == 0.0,
		"a stick travel that keeps bouncing over targets slows down; one that rarely does, or a one-off, doesn't")
	var ceilings := []
	for c in Curves.FIT_CENTERS:
		ceilings.append(Curves.NO_CEILING)
	ceilings[4] = log(55.0)
	var capped := Curves.reshape_axis(150.0, "linear", none, 1.0, 1, -1.0, ceilings)
	var capped_flattest := INF
	for i in range(2, 20):
		var here: float = capped.rate * ResponseCurve.evaluate(capped.curve, i * 0.05)
		var below: float = capped.rate * ResponseCurve.evaluate(capped.curve, (i - 1) * 0.05)
		capped_flattest = minf(capped_flattest, log(here / below) / log(float(i) / (i - 1)))
	check(capped.rate * ResponseCurve.evaluate(capped.curve, 0.45) <= 56.0 and capped_flattest > Curves.SHAPE_EXPONENTS.x - 0.05,
		"later runs keep it under the speed it bounced at, without leaving a flat step (flattest stretch %.2f)" % capped_flattest)
	# A center quicker off the mark than the rest of the stick is evened out
	var concave := Curves.reshape_axis(150.0, "0,0;0.1,0.3;0.2,0.45;0.3,0.55;0.5,0.7;0.75,0.85;1,1", none, 1.0, 1)
	var center_flattest := INF
	for i in range(2, 6):
		var here: float = concave.rate * ResponseCurve.evaluate(concave.curve, i * 0.05)
		var below: float = concave.rate * ResponseCurve.evaluate(concave.curve, (i - 1) * 0.05)
		center_flattest = minf(center_flattest, log(here / below) / log(float(i) / (i - 1)))
	check(center_flattest > Curves.CENTER_EXPONENT - 0.15, "the center of the stick is never quicker off the mark than the rest (flattest %.2f)" % center_flattest)
	# What a first push says
	check(absf(Curves.push_signal({"y": log(0.98)}, 2.0) - log(0.98 / Curves.REACH_EXPECTED)) < 0.001 and Curves.push_signal({"y": log(0.98)}, 2.0) > -0.05,
		"a first push that gets 98% of the way is close to on target, not an overshoot counted double")
	check(absf(Curves.push_signal({"y": log(1.1)}, 2.0) - (-log(Curves.REACH_EXPECTED) + 2.0 * log(1.1))) < 0.001 and Curves.push_signal({"y": log(0.8)}, 2.0) < 0.0,
		"only the part past the target counts double; falling well short says too slow")
	check(Curves.push_signal({"y": log(0.99), "pinned": 0.5}, 2.0) < -0.1, "a first push held at full tilt says too slow, however close it landed")
	var held_fit := Curves.reshape_axis(480.0, shaped.curve, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -0.2, -0.2, 0.5, 0.5] as Array[float], 1.0, 0, 480.0)
	check(held_fit.rate == 480.0 and held_fit.factors[3] == 1.0 and held_fit.rate * ResponseCurve.evaluate(held_fit.curve, 0.8) > 480.0 * ResponseCurve.evaluate(shaped.curve, 0.8) * 1.1,
		"with the max turn speed held, the top of the aiming range still moves, and the boost's own mismatch is ignored")
	var evidence := {"moves": 10, "overshoots": 5, "undershoots": 0, "corrections": 1, "creeps": 0, "pinned": 0, "past": 5, "short": 1, "landed": 4,
		"reaches": 10, "reach_logs": 0.0, "reach_w": 6.0, "reach_wy": 6.0 * log(1.12)}
	check(Curves.describe_region(0, evidence, 0.9) == "Fine aim: of 10 approaches 5 carried past, 1 fell short, 4 landed, first pushes carried 12% past, 1 quick turn back (10 moves) → 10% slower",
		"region lines say what was seen and what changed: %s" % Curves.describe_region(0, evidence, 0.9))
	check(Curves.precision_shift({"share": 0.1, "hits": 10}) > 0.0 and Curves.precision_shift({"share": 0.1, "hits": 2}) == 0.0, "few critical hits on fine-aim targets count as fine aim being a bit fast")

# --- Playing the calibrations ---------------------------------------------------------

func set_axis(axis: JoyAxis, value: float) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = DEVICE
	motion.axis = axis
	motion.axis_value = value
	Input.parse_input_event(motion)
	Input.flush_buffered_events()

## A simulated player who aims like a person with a stick: rate control with a
## reaction time and a visual delay that they partly anticipate, aiming each
## axis by feel for the speed and curve in use, with thumb tremor,
## signal-dependent noise, a smallest deliberate push, and firing only once
## the crosshair is steady on the target. Same parameters = same "person";
## the seed changes the noise.
class HumanBot:
	const Curves = preload("res://modules/gameplay_manager/calibration/curve_calculations.gd")
	const ResponseCurve = preload("res://modules/gameplay_manager/calibration/response_curve.gd")
	var rng := RandomNumberGenerator.new()
	var gain := 7.0
	var delay_frames := 6
	## Share of its own delay the player allows for when slowing down (varies
	## from target to target)
	var anticipation := 0.75
	var anticipation_now := 0.75
	## Targets farther than this get a full-tilt flick until close
	var flick_degrees := 30.0
	## The speeds this "person" is used to, per axis: full * travel ^ exponent
	## (their habits), and how far they adapt to the curve actually in use
	var preferred := [Vector2(280.0, 1.35), Vector2(200.0, 1.2)]
	## A habit of any shape: full-tilt speed x a PadForge curve (empty = the
	## power habit above)
	var habit_curves := ["", ""]
	var habit_full := Vector2.ZERO
	var adaptation := 0.6
	## Aims like a person: a planned first push (smooth, min-jerk shaped, from
	## the speeds it believes the stick gives), then a look after a feedback
	## delay and another planned push if needed. Off: continuous control.
	var ballistic := false
	## Each push aims for this share of the distance (people stop a little
	## short on purpose) with this much noise in how far it goes
	var aim_share := 0.96
	var plan_noise := 0.08
	var feedback_delay := 0.16
	var plan_start := -1.0
	var plan_duration := 0.0
	var plan_distance := Vector2.ZERO
	var plan_gain := Vector2.ONE
	## Careful like a person: small moves stop well short on purpose, big
	## flicks nearly reach (off: every push aims for aim_share)
	var cautious := false
	var next_plan_at := 0.0
	var reaction := 0.18
	var tremor := 0.035
	var thumb_min := 0.05
	var motor := 0.12
	var fire := 0.6
	var history: Array[Vector2] = []
	var tremor_state := Vector2.ZERO
	var clock := 0.0
	var react_at := 0.0
	var cooldown := 0.0
	var firing := false
	var target_id := 0

	func _init(seed_value: int) -> void:
		rng.seed = seed_value

	## The speed this player is used to at a stick travel (their habit)
	func habit_speed(axis: int, travel: float) -> float:
		if not str(habit_curves[axis]).is_empty():
			return habit_full[axis] * ResponseCurve.evaluate(habit_curves[axis], travel)
		return preferred[axis].x * pow(travel, preferred[axis].y)

	## The speed the player expects at a stick travel: partly the curve in use,
	## partly habit
	func believed(rate: float, curve: String, axis: int, travel: float) -> float:
		var actual := maxf(rate * ResponseCurve.evaluate(curve, travel), 0.001)
		var habit := maxf(preferred[axis].x * pow(travel, preferred[axis].y), 0.001)
		if not str(habit_curves[axis]).is_empty():
			habit = maxf(habit_full[axis] * ResponseCurve.evaluate(habit_curves[axis], travel), 0.001)
		return pow(actual, adaptation) * pow(habit, 1.0 - adaptation)

	## The travel the player picks for a wanted speed
	func travel_for(rate: float, curve: String, axis: int, wanted: float) -> float:
		if believed(rate, curve, axis, 1.0) <= wanted:
			return 1.0
		var low := 0.0
		var high := 1.0
		for i in 18:
			var middle := (low + high) / 2.0
			if believed(rate, curve, axis, middle) < wanted:
				low = middle
			else:
				high = middle
		return (low + high) / 2.0

	## Ballistic aiming: the stick for this frame of the current planned push,
	## planning the next one once the last has ended and the feedback delay
	## has passed
	func ballistic_look(error: Vector2, radius: Vector2, rates: Vector2, curves: Array) -> Vector2:
		var look := Vector2.ZERO
		if plan_start >= 0.0 and clock >= plan_start + plan_duration:
			# The push just ended: look again after the feedback delay
			next_plan_at = plan_start + plan_duration + feedback_delay + rng.randfn(0.0, 0.02)
			plan_start = -1.0
		if plan_start >= 0.0:
			var phase := (clock - plan_start) / plan_duration
			for axis in 2:
				# Min-jerk speed profile for this axis's share of the move
				var wanted := absf(plan_distance[axis]) / plan_duration * 30.0 * phase * phase * (1.0 - phase) * (1.0 - phase)
				if wanted < 0.5:
					continue
				var travel := travel_for(rates[axis], curves[axis], axis, wanted)
				# Full tilt is against the stick's edge, not a guess
				travel = 1.0 if travel >= 0.95 else travel * plan_gain[axis]
				look[axis] = signf(plan_distance[axis]) * clampf(maxf(travel, thumb_min), 0.0, 1.0)
			return look
		if clock < next_plan_at:
			return look
		if absf(error.x) < radius.x * 0.4 and absf(error.y) < radius.y * 0.4:
			return look
		# Plan the next push: both axes together, a duration that grows with
		# distance (Fitts), stretched if the stick can't go fast enough
		plan_distance = Vector2.ZERO
		var share := aim_share
		if cautious:
			var radii := maxf(absf(error.x) / maxf(radius.x, 0.01), absf(error.y) / maxf(radius.y, 0.01))
			share = 0.97 - 0.42 * exp(-maxf(radii - 1.5, 0.0) / 4.0)
		for axis in 2:
			if absf(error[axis]) >= radius[axis] * 0.4:
				plan_distance[axis] = error[axis] * share
		var spread := maxf(absf(plan_distance.x) / maxf(radius.x, 0.01), absf(plan_distance.y) / maxf(radius.y, 0.01))
		plan_duration = clampf(0.1 + 0.075 * log(1.0 + spread) / log(2.0), 0.12, 0.6)
		for axis in 2:
			var fastest := believed(rates[axis], curves[axis], axis, 1.0)
			plan_duration = maxf(plan_duration, 1.875 * absf(plan_distance[axis]) / maxf(fastest, 1.0))
		plan_gain = Vector2(1.0 + rng.randfn(0.0, plan_noise), 1.0 + rng.randfn(0.0, plan_noise))
		plan_start = clock
		next_plan_at = INF
		return look

	## Drives the stick and trigger for one frame
	func step(test, flow) -> void:
		if firing:
			test.set_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
			firing = false
		var target = flow._spawner.get_current_target() if is_instance_valid(flow._spawner) else null
		if target == null or flow._engagement.is_empty():
			test.set_axis(JOY_AXIS_RIGHT_X, 0.0)
			test.set_axis(JOY_AXIS_RIGHT_Y, 0.0)
			target_id = 0
			return
		if target.get_instance_id() != target_id:
			target_id = target.get_instance_id()
			history.clear()
			clock = 0.0
			react_at = reaction + rng.randfn(0.0, 0.03)
			anticipation_now = clampf(anticipation + rng.randfn(0.0, 0.15), 0.3, 1.0)
			cooldown = 0.0
			plan_start = -1.0
			next_plan_at = react_at
		clock += 1.0 / 60.0
		cooldown -= 1.0 / 60.0
		var player = flow._player
		var camera: Camera3D = player.get_node("Head/Camera3D")
		var error := Curves.view_error(player.rotation.y, camera.rotation.x, camera.global_position, target.global_position)
		var radius := Curves.axis_radius(camera.global_position, target.global_position, flow._engagement.radius)
		history.append(error)
		var seen: Vector2 = history[maxi(0, history.size() - 1 - delay_frames)]
		var before: Vector2 = history[maxi(0, history.size() - 2 - delay_frames)]
		# Where the aim probably is by now, from how it was moving
		var expected := seen + (seen - before) * delay_frames * anticipation_now
		var rates: Vector2 = flow._round.rates
		var curves := [flow._round.curve, flow._round.vertical_curve]
		var look := Vector2.ZERO
		if ballistic:
			look = ballistic_look(error, radius, rates, curves)
			tremor_state = tremor_state * 0.8 + Vector2(rng.randfn(0.0, tremor * 2.2), rng.randfn(0.0, tremor * 2.2)) * 0.2
			if look != Vector2.ZERO:
				look = (look + tremor_state).clampf(-1.0, 1.0).limit_length(1.0)
		elif clock >= react_at:
			for axis in 2:
				var wanted: float = gain * expected[axis]
				var travel := 1.0 if absf(expected[axis]) > flick_degrees else travel_for(rates[axis], curves[axis], axis, absf(wanted))
				if absf(expected[axis]) < radius[axis] * 0.3:
					travel = 0.0
				elif travel < thumb_min:
					travel = thumb_min
				travel *= 1.0 + rng.randfn(0.0, motor)
				look[axis] = signf(wanted) * clampf(travel, 0.0, 1.0)
			tremor_state = tremor_state * 0.8 + Vector2(rng.randfn(0.0, tremor * 2.2), rng.randfn(0.0, tremor * 2.2)) * 0.2
			look = (look + tremor_state).clampf(-1.0, 1.0).limit_length(1.0)
		# Push past the look deadzone so the game sees `look` (up is negative y)
		var raw := Vector2.ZERO
		if look.length() > 0.0005:
			raw = look.normalized() * (LOOK_DEADZONE + (1.0 - LOOK_DEADZONE) * look.length())
		test.set_axis(JOY_AXIS_RIGHT_X, raw.x)
		test.set_axis(JOY_AXIS_RIGHT_Y, -raw.y)
		var steady := (seen - before).length() * 60.0 < radius.y * 5.0
		if clock >= react_at and seen.length() < radius.y * fire and steady and cooldown <= 0.0:
			test.set_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
			firing = true
			cooldown = 0.12

## Plays a calibration with the simulated player until its results. Returns
## frames played.
func play(flow, bot: HumanBot, max_frames: int = 150000, interruptions: bool = false) -> int:
	var frames := 0
	briefings = []
	previews = {}
	arrows = {}
	var paused_once := not interruptions
	var skipped_once := not interruptions
	while flow._phase != flow.Phase.RESULTS and frames < max_frames:
		if flow._phase == flow.Phase.BRIEFING:
			briefings.append(flow._step)
			previews[flow._step] = flow._body.find_children("*", "TextureRect", true, false).filter(func(t): return t.texture != null).size()
			flow._continue()
			await settle(1)
			continue
		if flow._phase != flow.Phase.RUNNING:
			push_error("FAIL: calibration stopped in phase %d" % flow._phase)
			break
		await process_frame
		frames += 1
		if flow._phase != flow.Phase.RUNNING:
			continue
		watch_arrow(flow)
		if not paused_once and flow._index >= 2 and flow._elapsed > 0.5:
			paused_once = true
			flow._pause_round()
			var elapsed: float = flow._elapsed
			var target_elapsed: float = flow._target_elapsed
			flow._process(5.0)
			check(flow._phase == flow.Phase.PAUSED and flow._elapsed == elapsed and flow._target_elapsed == target_elapsed, "paused time doesn't count")
			flow._resume_round()
			check(flow._phase == flow.Phase.RUNNING, "resume continues the round")
			continue
		if not skipped_once and flow._index >= 3 and not flow._engagement.is_empty():
			skipped_once = true
			set_axis(JOY_AXIS_RIGHT_X, 0.0)
			set_axis(JOY_AXIS_RIGHT_Y, 0.0)
			var before: int = flow._engagements.size()
			flow._process(Curves.TARGET_TIMEOUT + 0.1)
			check(flow._engagements.size() == before + 1 and not flow._engagements[-1].hit, "a target left too long is skipped and recorded without a hit")
			continue
		bot.step(self, flow)
	set_axis(JOY_AXIS_RIGHT_X, 0.0)
	set_axis(JOY_AXIS_RIGHT_Y, 0.0)
	set_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	return frames

## What the turn arrow did for the current target: whether the target ever
## left the view, whether the arrow showed and how big, and whether it showed
## with the target on screen
func watch_arrow(flow) -> void:
	var target = flow._spawner.get_current_target() if is_instance_valid(flow._spawner) else null
	if target == null or flow._engagement.is_empty():
		return
	var camera: Camera3D = flow._camera()
	var id: int = target.get_instance_id()
	var in_view := camera.is_position_in_frustum(target.global_position)
	if not arrows.has(id):
		arrows[id] = {"kind": flow._engagement.kind, "left_view": false, "showed": false, "largest": 0.0, "full": flow._turn_arrow.size.y * Rounds.TurnArrow.SIZE,
			"shown_on_screen": false, "seen": [false, false]}
	var entry: Dictionary = arrows[id]
	entry.left_view = entry.left_view or not in_view
	# The arrow was drawn for the view a frame or two ago
	var on_screen_since: bool = in_view and entry.seen[0] and entry.seen[1]
	entry.seen = [entry.seen[1], in_view]
	if flow._turn_arrow.radius() >= 1.0:
		entry.showed = true
		entry.largest = maxf(entry.largest, flow._turn_arrow.radius())
		entry.shown_on_screen = entry.shown_on_screen or on_screen_since

## The turn arrow: how big it is along a turn, which way it points, and where
## the screen's edge is
func arrow_tests() -> void:
	var share := func(angle: float) -> float: return Rounds.arrow_share(angle, 140.0, 66.0)
	check(is_equal_approx(share.call(140.0), 1.0) and is_equal_approx(share.call(170.0), 1.0), "the turn arrow is full size where it appears, and while you turn away")
	check(share.call(66.0) == 0.0, "the turn arrow has shrunk away as the target reaches the edge of the screen")
	var sizes := [130.0, 110.0, 90.0, 75.0, 67.0].map(func(a): return share.call(a))
	var shrinking := true
	for i in range(1, sizes.size()):
		shrinking = shrinking and sizes[i] < sizes[i - 1]
	check(shrinking, "the turn arrow shrinks steadily as the target gets closer: %s" % str(sizes.map(func(v): return snappedf(v, 0.01))))
	var player := Node3D.new()
	root.add_child(player)
	var camera := Camera3D.new()
	camera.fov = 103.0
	player.add_child(camera)
	var way := func(target: Vector3) -> Dictionary: return Rounds.arrow_guide(camera, target)
	var right: Dictionary = way.call(Vector3(10, 0, 0))
	check(right.direction.x > 0.99 and is_equal_approx(right.angle, 90.0), "a target to the right: the arrow points right (%s, %.0f°)" % [right.direction, right.angle])
	var left: Dictionary = way.call(Vector3(-10, 0, 3))
	check(left.direction.x < -0.99 and left.angle > 100.0, "a target behind to the left: the arrow points left")
	var behind_up: Dictionary = way.call(Vector3(2, 5, 10))
	check(behind_up.direction.x > 0.85 and behind_up.direction.y < -0.1, "a target behind, to the right and above: turn right and a little up, not straight up over the top (%s)" % behind_up.direction)
	var below: Dictionary = way.call(Vector3(0, -10, -2))
	check(below.direction.y > 0.99, "a target below: the arrow points down")
	# The screen's edge: just outside it is out of view, just inside is on screen
	var edges_match := true
	for heading in [0.0, 90.0, 35.0, -140.0]:
		var aim := deg_to_rad(heading)
		var probe := Vector3(sin(aim), cos(aim), -1.0).normalized() * 10.0
		var edge: float = way.call(probe).edge
		for side in [-1.0, 1.0]:
			var tilt := deg_to_rad(edge + side * 1.0)
			var at := (Vector3(sin(aim), cos(aim), 0.0) * sin(tilt) + Vector3(0, 0, -cos(tilt))) * 10.0
			edges_match = edges_match and camera.is_position_in_frustum(at) == (side < 0.0)
	check(edges_match, "the arrow's idea of the screen's edge matches what's on screen")
	player.rotation.y = deg_to_rad(40.0)
	camera.rotation.x = deg_to_rad(-15.0)
	var ahead := Vector3(-4, 1.5, -8)
	var in_view: Dictionary = way.call(ahead)
	var on_screen: Vector2 = (camera.unproject_position(ahead) - camera.get_viewport().get_visible_rect().size / 2.0).normalized()
	check(in_view.direction.dot(on_screen) > 0.995, "a target in front: the arrow points where it is on screen (%s vs %s)" % [in_view.direction, on_screen])
	player.queue_free()
	await settle(1)

## The turn arrow over a whole calibration: every turn gets it at full size,
## targets that stay in view never do, and it's gone once a target is on screen
func check_arrows(name: String) -> void:
	var turns := arrows.values().filter(func(e): return e.kind == Curves.TURN)
	var stayed := arrows.values().filter(func(e): return not e.left_view)
	check(not turns.is_empty() and turns.all(func(e): return e.showed and e.largest >= 0.95 * e.full),
		"%s: every turn target gets the arrow at full size (%d turns, radius %s of %.0f px)" % [name, turns.size(), str(turns.map(func(e): return roundi(e.largest))), turns[0].full if not turns.is_empty() else 0.0])
	check(not stayed.is_empty() and stayed.all(func(e): return not e.showed), "%s: targets that stay in view never get the arrow (%d of them)" % [name, stayed.size()])
	check(arrows.values().all(func(e): return not e.shown_on_screen), "%s: the arrow is gone once the target is on screen" % name)

func new_flow(path: String = "res://tests/simulated_sensitivity_calibration.gd"):
	var flow = load(path).new()
	root.add_child(flow)
	if current_scene != null:
		current_scene.queue_free()
	current_scene = flow
	return flow

func texts_of(flow) -> Array:
	return flow._body.find_children("*", "Label", true, false).map(func(l): return l.text)

func buttons_of(flow) -> Array:
	return flow._body.find_children("*", "Button", true, false).map(func(b): return b.text)

## Labels a player sees without opening the details
func visible_texts_of(flow) -> Array:
	return flow._body.find_children("*", "Label", true, false).filter(func(l): return l.is_visible_in_tree()).map(func(l): return l.text)

## The results page at a glance, then with its details open: the per-round
## breakdowns stay behind "Show all details"
func check_details(flow, page: String, glance: Array, details: Array) -> void:
	var glanced := visible_texts_of(flow)
	var shown := func(texts: Array, wanted: String) -> bool: return texts.any(func(t): return t.begins_with(wanted) or wanted in t)
	check(glance.all(func(w): return shown.call(glanced, w)), "%s results show the key numbers at a glance" % page)
	check(not details.any(func(w): return shown.call(glanced, w)) and not glanced.has("Rounds"), "%s results keep the round-by-round breakdown out of the way" % page)
	var toggles: Array = flow._body.find_children("*", "Button", true, false).filter(func(b): return b.text == "Show all details")
	check(toggles.size() == 1, "%s results have a Show all details button" % page)
	if toggles.is_empty():
		return
	toggles[0].pressed.emit()
	var opened := visible_texts_of(flow)
	check(details.all(func(w): return shown.call(opened, w)) and opened.has("Rounds") and toggles[0].text == "Hide details", "%s results show every detail once opened" % page)
	toggles[0].pressed.emit()
	check(toggles[0].text == "Show all details" and not visible_texts_of(flow).has("Rounds"), "%s results hide the details again" % page)

## Plays Controller Sensitivity with the simulated player
func play_sensitivity(seed_value: int, style: String = "balanced", interruptions: bool = false):
	var flow = new_flow()
	await settle()
	flow._device = DEVICE
	flow._device_guid = "test-controller"
	flow._style = style
	flow._start_calibration()
	var frames: int = await play(flow, HumanBot.new(seed_value), 150000, interruptions)
	return [flow, frames]

func sensitivity_flow_tests() -> void:
	var saves = root.get_node("SaveManager")
	var global = root.get_node("Global")
	saves.save_controller_look(Vector2(300, 90), "0,0;0.5,0.2;1,1", {}, "precision")
	global.current_scenario = global.scenarios["random"]
	change_scene_to_file(global.MAIN_MENU_PATH)
	await settle()
	var selection = current_scene.get_node("RightControl/SelectCalibration")
	check(not global.calibrations.has("compare_speeds") and global.calibrations.has("sensitivity") and global.calibrations.has("aim_test"), "the menu has Controller Sensitivity and Fine-Tune Sensitivity")
	check(global.calibrations.aim_test.title == "Fine-Tune Sensitivity", "the Controller Aim Test is now called Fine-Tune Sensitivity in the menu")
	# Each calibration shows a thumbnail like the Play section's (400 × 200)
	var thumbnail: TextureRect = selection.get_node("CurrentCalibration/VBoxContainer/Panel/Thumbnail")
	var sized := true
	for id in ["deadzone", "sensitivity", "aim_test", "padforge_export", "extra_help"]:
		selection._select_calibration(id)
		var texture := thumbnail.texture
		sized = sized and texture != null and texture.get_size() == Vector2(400, 200) and texture.resource_path != "res://assets/images/missing.svg"
	check(sized, "the calibration menu shows each entry's thumbnail, sized like the Play section's")
	# Export to PadForge and Extra Help are entries of their own that run as soon as they're picked
	var entries: Array = selection.get_node("Calibrations/Calibrations/ScrollContainer/Calibrations").get_children().map(func(b): return str(b.name))
	check(entries == ["deadzone", "sensitivity", "aim_test", "padforge_export", "extra_help"], "Export to PadForge has its own entry, just above Extra Help: %s" % str(entries))
	selection._select_calibration("sensitivity")
	check(selection.get_node("%Calibrate").visible, "calibrations start with Calibrate")
	selection.find_child("extra_help", true, false).pressed.emit()
	await settle()
	check(current_scene.scene_file_path.ends_with("extra_help.tscn"), "Extra Help opens as soon as it's picked")
	var help = current_scene
	check(help.get_node("%Back").has_focus() and help.get_node("Background").color == Color("111c29")
		and help.find_children("*", "TextureRect", true, false).any(func(t): return t.texture != null),
		"the help page is laid out like the calibration screens, with its screenshot, and Back focused")
	help.get_node("%Back").pressed.emit()
	await settle()
	check(current_scene.scene_file_path == global.MAIN_MENU_PATH, "Back on the help page returns to the menu")
	selection = current_scene.get_node("RightControl/SelectCalibration")
	selection._select_calibration("sensitivity")
	selection._start_calibration()
	await settle()
	check(current_scene.scene_file_path.ends_with("sensitivity_calibration.tscn"), "Controller Sensitivity opens its calibration")
	var buttons: Array = buttons_of(current_scene)
	check(buttons.has("Start calibration") and buttons.has("Fine-tune manually") and buttons.has("Set speed manually") and not buttons.any(func(t): return "Export" in t),
		"setup offers the calibration, manual fine-tuning and Jeremiah's manual speed, and no export")
	check(current_scene._style_picker.item_count == 3, "setup asks how you turn")
	var saved_line: Label = current_scene._body.find_children("*", "Label", true, false).filter(func(l): return l.text.begins_with("Saved:")).front()
	check(saved_line.autowrap_mode == TextServer.AUTOWRAP_OFF and saved_line.get_minimum_size().x <= 904.0 and "Custom / Precision curves" in saved_line.text,
		"the saved settings fit on one line (%.0f px): %s" % [saved_line.get_minimum_size().x, saved_line.text])
	change_scene_to_file(global.MAIN_MENU_PATH)
	await settle()
	selection = current_scene.get_node("RightControl/SelectCalibration")
	selection._select_calibration("aim_test")
	selection._start_calibration()
	await settle()
	check(current_scene.scene_file_path.ends_with("aim_curve_calibration.tscn") and buttons_of(current_scene).has("Practice only (no changes)"), "Fine-Tune Sensitivity opens its fine-tuning, with plain practice still available")
	check(texts_of(current_scene)[0] == "Fine-Tune Sensitivity" and buttons_of(current_scene).has("Start fine-tuning"), "its setup uses the new name")

	var started := Time.get_ticks_msec()
	var played: Array = await play_sensitivity(7, "balanced", true)
	var flow = played[0]
	var frames: int = played[1]
	check(flow._phase == flow.Phase.RESULTS and not flow._recommendation.is_empty(), "the simulated player reaches a baseline (%d frames)" % frames)
	var s: Dictionary = flow._recommendation
	print("Sensitivity: %d frames (%.0f s of play, %.1f s to run). Aim %s, up/down %s, turns %s. Left/right search %s; up/down %s; turn %s" % [
		frames, frames * DT, (Time.get_ticks_msec() - started) / 1000.0, s.aim_speed, s.vertical_speed, s.turn_speed,
		flow._search_x.speeds.map(func(v): return roundi(v)), flow._search_y.speeds.map(func(v): return roundi(v)), flow._search_turn.speeds.map(func(v): return roundi(v))])
	print("Curve: shape %s, quarter stick %s. Shape search left/right %s; up/down %s. Small moves per round (past/short/hard/all) %s" % [s.exponents, s.fine_speeds,
		flow._search_fine_x.speeds.map(func(v): return Curves.exponent_of_ratio(v)), flow._search_fine_y.speeds.map(func(v): return Curves.exponent_of_ratio(v)),
		flow._curve_trial_samples.filter(func(t): return t.has("fine_x")).map(func(t): return "%d/%d/%d/%d|%d/%d/%d/%d" % [t.fine_x.past, t.fine_x.short, t.fine_x.hard, t.fine_x.count, t.fine_y.past, t.fine_y.short, t.fine_y.hard, t.fine_y.count])])
	check(briefings == [flow.Step.WARMUP, flow.Step.SPEED, flow.Step.TURN], "each step starts with a briefing: %s" % str(briefings))
	check(previews.get(flow.Step.WARMUP, 0) == 3 and previews.get(flow.Step.TURN, 0) == 0 and previews.get(flow.Step.SPEED, 0) == 0,
		"the warm-up, which has the first targets out of view, shows what the turn arrow looks like; the other briefings have no pictures: %s" % str(previews))
	check(Rounds._picture("res://assets/images/calibration/no_such_picture.png") == null, "a missing picture is left out rather than shown as an empty frame")
	check_arrows("Controller Sensitivity")
	check(flow._turn_arrow.color == flow.get_node("/root/SaveManager").settings.get_data("video_world", "target_color"), "the turn arrow is the targets' colour")
	check(flow._search_x.speeds[0] == 180.0 and flow._search_y.speeds[0] == 135.0, "the speed searches start from fixed speeds, whatever was saved")
	check(flow._search_fine_x.speeds[0] == Curves.center_ratio(Curves.START_EXPONENT) and flow._search_fine_y.speeds[0] == Curves.center_ratio(Curves.START_EXPONENT), "the curve searches start from the same gentle curve, whatever was saved")
	for search in [flow._search_x, flow._search_y]:
		var early := absf(log(float(search.speeds[1]) / float(search.speeds[0])))
		var late := 0.0
		for i in range(search.speeds.size() - 3, search.speeds.size()):
			late = maxf(late, absf(log(float(search.speeds[i]) / float(search.speeds[i - 1]))))
		check(late < 0.06 and (late <= early or early < 0.06), "each speed homes in: early move %.0f%%, last moves at most %.0f%%" % [early * 100.0, late * 100.0])
	var recorded := true
	var speed_rounds := 0
	var rates_used := {}
	for trial in flow._curve_trial_samples:
		recorded = recorded and not trial.samples.is_empty() and trial.samples[0].has("look_x") and trial.engagements.size() == trial.targets.size()
		if trial.step == flow.Step.SPEED:
			speed_rounds += 1
			rates_used[trial.rates] = true
			check(trial.curve != "" and trial.vertical_curve != "" and (speed_rounds > 1 or trial.curve == Benchmark.shape_curve(Curves.START_EXPONENT)), "speed rounds play the curve the searches point to")
		if trial.step == flow.Step.TURN:
			check(trial.targets.all(func(t): return t.kind == Curves.TURN), "turn rounds are all turns")
	check(recorded, "every round has Henry's curve recording with its targets")
	check(speed_rounds >= Curves.SPEED_ROUNDS.x and rates_used.size() >= 3, "speed rounds change speed as the searches move (%d rounds)" % speed_rounds)
	check(s.turn_speed >= s.aim_speed and s.rates.x == s.turn_speed and s.vertical_curve == Benchmark.shape_curve(s.exponents.y), "the baseline: aim speed, a turn boost up to the max turn speed, up/down with its own curve")
	check(absf(s.rates.x * ResponseCurve.evaluate(s.curve, 0.5) - s.aim_speed * pow(0.5, s.exponents.x)) < 3.0, "aiming below the boost follows the measured shape at the found speed")
	check(s.exponents.x > 1.05 and s.exponents.y > 1.05 and s.curve != "linear", "the baseline is a curve, not a straight line (shape %s)" % s.exponents)
	check(texts_of(flow).any(func(t): return "homed in" in t) and texts_of(flow).any(func(t): return t.begins_with("Left/right:")), "results show how each search homed in and describe the curve")
	var actions := buttons_of(flow)
	check(actions.slice(0, 4) == ["Apply baseline", "Fine-tune", "Keep current", "Run again"], "results offer Apply, Fine-tune, Keep and Run again")
	check_details(flow, "Sensitivity", ["Your baseline", "LEFT / RIGHT", "UP / DOWN", "MAX TURN", "%d°/s" % roundi(s.aim_speed), "%d°/s" % roundi(s.turn_speed)], ["How it was found", "Left/right:", "Turning style"])
	flow._apply_recommendation()
	check(saves.get_controller_rates() == s.rates and saves.get_controller_curve() == s.curve and saves.get_controller_vertical_curve() == s.vertical_curve, "Apply saves the baseline, replacing the earlier custom curves")
	check(saves.settings.get_data("controls", "sensitivity_profile").method == "sensitivity_baseline", "Apply records the baseline's measurements")
	check(buttons_of(flow).has("Continue to Fine-Tune Sensitivity") and "Fine-Tune Sensitivity" in flow._status.text, "after applying, the next step is Fine-Tune Sensitivity")
	check(not saves.get_calibration_history("test-controller").is_empty(), "the run is kept for comparing with the next one")

	# Fine-tune opens inside the calibration and Cancel comes back to the results
	saves.save_controller_look(Vector2(180, 120), "linear")
	flow._show_results()
	flow._fine_tune()
	await settle()
	var live = flow._live_range
	check(is_instance_valid(live) and live.embedded and not flow._canvas.visible, "Fine-tune opens the live range inside the calibration")
	check(live.look.rates() == s.rates and live.get_node("%Save").visible and live.get_node("%Discard").visible and live.get_node("%CompareBar").visible, "the live range shows the baseline with Apply and Cancel always on screen")
	check(live.get_node("%Discard").text.begins_with("Back to results") and not live.get_node("%Save").disabled, "an untouched suggestion can be applied, and Cancel says where it goes")
	live.get_node("%Discard").pressed.emit()
	await settle()
	check(not is_instance_valid(flow._live_range) and flow._phase == flow.Phase.RESULTS and flow._canvas.visible, "Back to results returns to the results")
	flow._fine_tune()
	await settle()
	live = flow._live_range
	live.look.yaw_slider.value = 400.0
	check(live.get_node("%Discard").text.begins_with("Cancel") and not live.get_node("%Save").disabled, "an edit makes Cancel ask before discarding")
	live.get_node("%Save").pressed.emit()
	await settle()
	check(saves.get_controller_rates().x == 400.0 and flow._phase == flow.Phase.SETUP and "Saved from fine-tuning" in flow._status.text, "Apply saves and returns to the calibration")
	check(saves.settings.get_data("controls", "sensitivity_profile").get("fine_tuned") == true, "fine-tuning keeps the baseline's measurements, marked as adjusted")
	flow._phase = flow.Phase.RESULTS
	flow._apply_recommendation()

func aim_flow_tests() -> void:
	var saves = root.get_node("SaveManager")
	var start_rates: Vector2 = saves.get_controller_rates()
	var start_curve: String = saves.get_controller_curve()
	var flow = new_flow("res://tests/simulated_aim_calibration.gd")
	await settle()
	flow._device = DEVICE
	flow._device_guid = "test-controller"
	flow._start_test()
	check(flow._rates == start_rates and flow._curves[0] == start_curve, "the Aim Test starts from the saved curve")
	var started := Time.get_ticks_msec()
	var first_bot := HumanBot.new(11)
	first_bot.ballistic = true
	var frames: int = await play(flow, first_bot, 150000, true)
	check(previews.get(flow.Step.WARMUP, 0) == 3 and previews.values().reduce(func(a, b): return a + b, 0) == 3, "the Aim Test's warm-up briefing shows the turn arrow; the others don't: %s" % str(previews))
	check_arrows("Aim Test")
	check(flow._phase == flow.Phase.RESULTS and not flow._recommendation.is_empty(), "the simulated player finishes the Aim Test (%d frames)" % frames)
	var changes: Array = flow._refinements.map(func(e): return snappedf(e.largest_change * 100.0, 0.1))
	print("Aim Test: %d frames (%.0f s of play, %.1f s to run), %d rounds, change per round %s%%, full tilt %s → %s, check %s" % [
		frames, frames * DT, (Time.get_ticks_msec() - started) / 1000.0, flow._refinements.size(), changes, start_rates, flow._rates,
		"skipped" if flow._check.is_empty() else "%.2f s vs %.2f s" % [flow._check.saved.seconds, flow._check.refined.seconds]])
	check(flow._refinements.size() >= Curves.REFINE_ROUNDS.x and flow._refinements.size() <= Curves.REFINE_ROUNDS.y, "it plays between %d and %d rounds" % [Curves.REFINE_ROUNDS.x, Curves.REFINE_ROUNDS.y])
	var round_curves := {}
	for trial in flow._curve_trial_samples:
		if trial.step == flow.Step.REFINE:
			round_curves[trial.curve + trial.vertical_curve + str(trial.rates)] = true
	check(round_curves.size() >= 2, "each round plays the curve as refined so far")
	check(flow._refinements[-1].largest_change <= maxf(flow._refinements[0].largest_change, Curves.REFINE_SETTLED), "changes shrink as it goes")
	check(flow._curve_trial_samples.any(func(t): return t.targets.any(func(x): return x.kind == Curves.TURN)), "rounds include turns to targets out of view")
	var texts := texts_of(flow)
	check(texts.any(func(t): return t.begins_with("Fine aim:")) and texts.any(func(t): return t.begins_with("Turn boost:") and "kept at your max turn speed" in t), "results explain each region's change, and that the turn boost kept the max turn speed")
	check_details(flow, "Aim Test", ["LEFT / RIGHT", "UP / DOWN", "What changed", "Fine aim", "%d°/s" % roundi(flow._rates.y)], ["Fine aim:", "Turn boost:"])
	check(flow._rates.x == flow._turn_speed and flow._refinements.all(func(e): return e.factors[0][3] == 1.0), "the Aim Test never changes the max turn speed (%s)" % flow._rates.x)
	if flow._total_change() >= flow.CHECK_MIN_CHANGE:
		check(not flow._check.is_empty() and flow._curve_trial_samples.filter(func(t): return t.step == flow.Step.CHECK).size() == 4, "a changed curve is checked against the starting one, two rounds each")
	flow._apply_recommendation()
	check(saves.get_controller_rates() == flow._rates and saves.get_controller_curve() == flow._curves[0] and saves.get_controller_vertical_curve() == flow._curves[1], "Apply saves both refined curves")
	var profile: Dictionary = saves.settings.get_data("controls", "sensitivity_profile")
	check(profile.method == "aim_test_refinement" and profile.baseline.get("method", "") == "sensitivity_baseline", "the refined curve keeps the baseline it grew from on record")
	# A second run continues from the refined curve
	var first_total: float = flow._total_change()
	flow._start_test()
	check(flow._curves[0] == saves.get_controller_curve(), "a second run starts from the applied curve")
	var second_bot := HumanBot.new(12)
	second_bot.ballistic = true
	await play(flow, second_bot)
	print("Aim Test, second run: change per round %s%%, total %.1f%% (first run %.1f%%)" % [
		flow._refinements.map(func(e): return snappedf(e.largest_change * 100.0, 0.1)), flow._total_change() * 100.0, first_total * 100.0])
	check(flow._phase == flow.Phase.RESULTS, "the second run finishes")
	# Earlier runs that lowered the max turn speed: the next run puts it back
	var lowered := {"method": "aim_test_refinement", "baseline": {"method": "sensitivity_baseline", "turn_speed": 600.0, "controller_guid": "test-controller"}}
	var lowered_curve: String = Curves.general_curve(200.0, 480.0, 1.5).curve
	saves.save_controller_look(Vector2(480, 150), lowered_curve, lowered, "linear")
	flow._start_test()
	check(flow._rates.x == 600.0 and flow._turn_was == 480.0 and flow._start_rates.x == 480.0, "a run puts back a max turn speed that earlier runs lowered, from the baseline on record")
	check(absf(flow._rates.x * ResponseCurve.evaluate(flow._curves[0], 0.5) - 480.0 * ResponseCurve.evaluate(lowered_curve, 0.5)) < 2.0, "and leaves aiming below the boost alone")
	lowered["fine_tuned"] = true
	saves.save_controller_look(Vector2(480, 150), lowered_curve, lowered, "linear")
	flow._start_test()
	check(flow._rates.x == 480.0 and flow._turn_was == 0.0, "a max turn speed set by hand stays as it is")
	lowered.erase("fine_tuned")
	lowered.baseline.controller_guid = "another-controller"
	saves.save_controller_look(Vector2(480, 150), lowered_curve, lowered, "linear")
	flow._start_test()
	check(flow._rates.x == 480.0, "another controller's baseline doesn't apply")

## One Aim Test run from a Controller Sensitivity-style curve, for a player
## whose habit has a different shape (fast near the center, flat in the
## middle): the curve should end much closer to the habit
func habit_convergence_test() -> void:
	var saves = root.get_node("SaveManager")
	var start := Curves.general_curve(280.0, 420.0, 1.5)
	saves.save_controller_look(Vector2(start.rate, 150), start.curve, {}, "linear")
	var flow = new_flow("res://tests/simulated_aim_calibration.gd")
	await settle()
	flow._device = DEVICE
	flow._device_guid = "test-controller"
	flow._start_test()
	var bot := HumanBot.new(2000)
	bot.ballistic = true
	bot.habit_curves[0] = "0,0;0.15,0.131;0.33,0.269;0.5,0.369;0.66,0.44;0.85,0.5;0.92,0.62;1,1"
	bot.habit_full.x = 420.0
	await play(flow, bot)
	var before := 0.0
	var after := 0.0
	var worst := 0.0
	var points := [0.15, 0.33, 0.5, 0.66, 0.8]
	for travel in points:
		var habit := bot.habit_speed(0, travel)
		before += absf(log(start.rate * ResponseCurve.evaluate(start.curve, travel) / habit)) / points.size()
		var off := absf(log(flow._rates.x * ResponseCurve.evaluate(flow._curves[0], travel) / habit))
		after += off / points.size()
		worst = maxf(worst, off)
	print("Habit convergence: left/right %.0f%% off the habit on average before, %.0f%% after one run (worst %.0f%%), s %.2f" % [
		100.0 * (exp(before) - 1.0), 100.0 * (exp(after) - 1.0), 100.0 * (exp(worst) - 1.0), flow._adapt[0]])
	check(after < before * 0.4 and worst < 0.3, "one Aim Test run moves the curve most of the way to the player's habit")
	check(flow._rates.x == 420.0, "and keeps the max turn speed")

## An up/down curve that leaps off the center and then goes flat (as a
## player saw), for a player used to a gentle center: they bounce back and
## forth over targets. The Aim Test should slow the center, not speed it up,
## and the next run shouldn't speed it back up past where it bounced.
func bounce_flow_test() -> void:
	var saves = root.get_node("SaveManager")
	var jumpy := "0,0;0.05,0.12;0.1,0.22;0.15,0.26;0.3,0.28;0.45,0.3;0.5,0.36;0.55,0.45;0.65,0.48;0.75,0.5;1,1"
	var start := Curves.general_curve(280.0, 420.0, 1.5)
	saves.save_controller_look(Vector2(start.rate, 150), start.curve, {}, jumpy)
	var center_before := 150.0 * ResponseCurve.evaluate(jumpy, 0.1)
	var centers := []
	for run in 2:
		var flow = new_flow("res://tests/simulated_aim_calibration.gd")
		await settle()
		flow._device = DEVICE
		flow._device_guid = "test-controller"
		flow._start_test()
		var bot := HumanBot.new(3000 + run)
		bot.ballistic = true
		bot.habit_curves[1] = "0,0;0.1,0.03;0.2,0.09;0.3,0.16;0.4,0.25;0.5,0.35;0.6,0.46;0.7,0.59;0.8,0.72;0.9,0.85;1,1"
		bot.habit_full.y = 200.0
		await play(flow, bot)
		centers.append(flow._rates.y * ResponseCurve.evaluate(flow._curves[1], 0.1))
		if run == 0:
			check(not flow._bounce_slowed[1].is_empty() and visible_texts_of(flow).any(func(t): return t.begins_with("Bouncing over targets: up/down")),
				"bouncing back and forth over targets is noticed, and the results say so up front")
			check(visible_texts_of(flow).has("bounced") and texts_of(flow).any(func(t): return t.begins_with("Fine aim:") and "bounce" in t),
				"the change grid marks where it bounced, and the details explain it")
		flow._apply_recommendation()
	print("Bouncing: up/down at 10%% stick %.0f°/s → %.0f°/s after one run, %.0f°/s after two (habit %.0f°/s)" % [center_before, centers[0], centers[1], 200.0 * 0.03])
	check(centers[0] < center_before * 0.6, "a center that bounces is slowed, not sped up")
	check(centers[1] < center_before * 0.5, "and the next run doesn't take it back toward where it bounced")

## Up/down far too slow at the top (75°/s) for a player used to 200°/s: they
## hold the stick at full tilt waiting on it. The Aim Test should speed the top
## up, not read those holds as overshoots.
func full_tilt_flow_test() -> void:
	var saves = root.get_node("SaveManager")
	var start := Curves.general_curve(280.0, 420.0, 1.5)
	saves.save_controller_look(Vector2(start.rate, 75), start.curve, {}, "linear")
	var flow = new_flow("res://tests/simulated_aim_calibration.gd")
	await settle()
	flow._device = DEVICE
	flow._device_guid = "test-controller"
	flow._start_test()
	var bot := HumanBot.new(4000)
	bot.ballistic = true
	await play(flow, bot)
	print("Full tilt: up/down %.0f°/s → %.0f°/s after one run (the player is used to 200°/s)" % [75.0, flow._rates.y])
	check(flow._rates.y > 100.0, "holding up/down at full tilt speeds its top up")

# --- Repeatability -----------------------------------------------------------------------

## Plays Controller Sensitivity [param runs] times with the same simulated
## player and prints how far apart the results are
func repeatability(runs: int) -> void:
	var saves = root.get_node("SaveManager")
	var results := {"aim": [], "vertical": [], "turn": []}
	for i in runs:
		saves.save_controller_look(Vector2(180 + 60 * (i % 3), 120), "linear")
		var played: Array = await play_sensitivity(1000 + i)
		var flow = played[0]
		if flow._recommendation.is_empty():
			print("RUN %d gave no baseline" % i)
			continue
		var s: Dictionary = flow._recommendation
		results.aim.append(s.aim_speed)
		results.vertical.append(s.vertical_speed)
		results.turn.append(s.turn_speed)
		print("RUN %d frames=%d aim=%d vertical=%d turn=%d rounds=%d/%d searches x=%s y=%s turn=%s" % [i, played[1], s.aim_speed, s.vertical_speed, s.turn_speed,
			flow._search_x.signals.size(), flow._search_turn.signals.size(),
			flow._search_x.speeds.map(func(v): return roundi(v)), flow._search_y.speeds.map(func(v): return roundi(v)), flow._search_turn.speeds.map(func(v): return roundi(v))])
	for key in results:
		var values: Array = results[key]
		values.sort()
		if not values.is_empty():
			print("REPEATABILITY %s: %d–%d°/s (±%.0f%% around the middle)" % [key, values[0], values[-1], 50.0 * (values[-1] - values[0]) / ((values[-1] + values[0]) / 2.0)])

## Plays the Aim Test [param runs] times in a row from one baseline, applying
## each result, and prints how much each run changed
func aim_settling(runs: int) -> void:
	var saves = root.get_node("SaveManager")
	var args := OS.get_cmdline_user_args()
	var shaped := args.has("--habit-x")
	# Starts from a Controller Sensitivity-style baseline (or a given up/down
	# curve)
	var start := Curves.general_curve(280.0, 420.0, 1.5)
	var start_y: String = args[args.find("--start-y") + 1] if args.has("--start-y") else "linear"
	var start_y_rate: float = float(args[args.find("--start-y-rate") + 1]) if args.has("--start-y-rate") else 150.0
	saves.save_controller_look(Vector2(start.rate, start_y_rate), start.curve, {}, start_y)
	for i in runs:
		var flow = new_flow("res://tests/simulated_aim_calibration.gd")
		await settle()
		flow._device = DEVICE
		flow._device_guid = "test-controller"
		flow._start_test()
		var bot := HumanBot.new(2000 + i)
		bot.ballistic = args.has("--ballistic")
		bot.cautious = args.has("--cautious")
		if args.has("--adapt"):
			bot.adaptation = float(args[args.find("--adapt") + 1])
		if shaped:
			bot.habit_curves[0] = args[args.find("--habit-x") + 1]
			bot.habit_full.x = 420.0
		if args.has("--habit-y"):
			bot.habit_curves[1] = args[args.find("--habit-y") + 1]
			bot.habit_full.y = 200.0
		var frames: int = await play(flow, bot)
		print("BOUNCES %d x=%d y=%d slowed=%s" % [i, flow._bounces[0], flow._bounces[1], str(flow._bounce_slowed)])
		var errors := [[], []]
		for axis in 2:
			for travel in [0.15, 0.33, 0.5, 0.66, 0.8]:
				var have: float = flow._rates[axis] * ResponseCurve.evaluate(flow._curves[axis], travel)
				errors[axis].append(roundi(100.0 * (have / bot.habit_speed(axis, travel) - 1.0)))
		print("HABITERR %d x%s y%s (at 15/33/50/66/80%% stick, %% off the habit)" % [i, errors[0], errors[1]])
		var x: Array = []
		var y: Array = []
		for travel in ([0.15, 0.33, 0.5, 0.66, 0.85, 1.0] if shaped else [0.25, 0.5, 0.75, 1.0]):
			x.append(roundi(flow._rates.x * ResponseCurve.evaluate(flow._curves[0], travel)))
			y.append(roundi(flow._rates.y * ResponseCurve.evaluate(flow._curves[1], travel)))
		print("AIMRUN %d frames=%d rounds=%d changes=%s%% total=%.1f%% x(25/50/75/100%%)=%s y=%s" % [i, frames, flow._refinements.size(),
			flow._refinements.map(func(e): return snappedf(e.largest_change * 100.0, 0.1)), flow._total_change() * 100.0, x, y])
		if OS.get_cmdline_user_args().has("--detail"):
			for axis in 2:
				for line in flow._region_lines(axis):
					print("   %s %s" % ["x" if axis == 0 else "y", line])
		if not flow._recommendation.is_empty() and flow._total_change() >= 0.01:
			flow._apply_recommendation()
