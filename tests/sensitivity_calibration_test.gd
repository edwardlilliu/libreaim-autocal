extends SceneTree
## Run against a disposable user-data directory; never a player's normal saves.
const Benchmark = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")
var Flow: Script

var failures: int = 0
var checks: int = 0

func _initialize() -> void:
	if "--verify-reload" in OS.get_cmdline_user_args():
		verify_reload.call_deferred()
	else:
		run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + message)

func settle() -> void:
	await process_frame
	await process_frame
	await process_frame

func measurement(speed: float, seconds: float, shots: int = 9, hits: int = 9) -> Dictionary:
	var times: Array[float] = []
	return Benchmark.result(speed, seconds, shots, hits, times)

func set_axis(device: int, axis: JoyAxis, strength: float) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = device
	motion.axis = axis
	motion.axis_value = strength
	Input.parse_input_event(motion)
	Input.flush_buffered_events()

## Send a real Godot axis event. Measure the player's yaw at a fixed delta,
## then release the virtual stick before the next frame.
func quarter_second_turn(player, device: int, strength: float = 1.0, axis: JoyAxis = JOY_AXIS_LEFT_X) -> float:
	set_axis(device, axis, strength)
	var initial: float = player.rotation.y
	player._process(0.25)
	var degrees := rad_to_deg(angle_difference(initial, player.rotation.y))
	set_axis(device, axis, 0.0)
	return -degrees

func run() -> void:
	Flow = load("res://modules/gameplay_manager/calibration/sensitivity_calibration.gd")
	var original := measurement(100, 20)
	var faster := measurement(120, 17)
	check(Benchmark.improves(faster, original), "faster accurate candidate wins")
	check(not Benchmark.improves(measurement(120, 17, 12), original), "accuracy loss rejects candidate")
	check(not Benchmark.improves(measurement(120, 19.5), original), "small gain keeps baseline")
	check(not Benchmark.improves(measurement(120, 10, 8, 8), original), "incomplete round rejected")
	check(not Benchmark.improves(measurement(120, 0), original), "zero-time round rejected")
	check(not Benchmark.improves(measurement(120, 76), original), "timeout rejected")
	check(not Benchmark.improves(measurement(120, 17, 0), original), "missing shot data rejected")
	var results: Array[Dictionary] = [measurement(80, 24), faster, original]
	check(Benchmark.choose(results, 100).speed == 120, "choose independent of trial order")
	check(Benchmark.choose(results, 90).is_empty(), "missing baseline rejects recommendation")
	check(Benchmark.candidates(1) == [1.0, 144.0, 216.0], "very low baseline includes usable alternatives")
	check(Benchmark.candidates(720).size() == 2, "upper boundary candidates deduplicated")
	check(not Benchmark.improves(measurement(120, 21), original), "failed holdout does not validate")
	var precise := measurement(80, 20, 9)
	var less_precise := measurement(100, 20, 12)
	check(Benchmark.improves(precise, less_precise), "fewer misses at the same pace can recommend a lower sensitivity")
	check(Benchmark.improves(measurement(120, 16, 10), original), "a large time gain can offset one extra miss")
	check(not Benchmark.improves(measurement(120, 19, 10), original), "a marginal time gain cannot offset one extra miss")
	check(not Benchmark.improves(measurement(120, 10, 12), original), "large accuracy loss cannot win by rushing")
	var competing: Array[Dictionary] = [less_precise, measurement(120, 18, 11), precise]
	check(Benchmark.choose(competing, 100).speed == 80, "ranks eligible candidates by accuracy-adjusted time")
	var saves = root.get_node("SaveManager")
	saves.settings.set_data("controls", "controller_sensitivity", 100.0)
	var global = root.get_node("Global")
	global.current_scenario = global.scenarios["random"]
	var flow = load("res://tests/simulated_sensitivity_calibration.gd").new()
	root.add_child(flow)
	current_scene = flow
	await settle()
	check(flow._phase == Flow.Phase.SETUP, "setup screen opens")
	check(flow._start_button.disabled == Input.get_connected_joypads().is_empty(), "start gated on physical controller")
	flow._manual_speed.get_line_edit().text = "110.0"
	flow._save_manual()
	check(is_equal_approx(float(saves.settings.get_data("controls", "controller_sensitivity")), 110.0), "manual text entry applies and saves")
	saves.settings.set_data("controls", "controller_sensitivity", 100.0)
	flow._show_setup()
	flow._device = 12
	flow._baseline = 100.0
	flow._session_seed = 12345
	flow._queue.assign([{"speed": 100.0, "seed": 12345}, {"speed": 80.0, "seed": 12345}, {"speed": 120.0, "seed": 12345}])
	flow._show_ready()
	var rounds := 0
	while flow._phase != Flow.Phase.RESULTS and rounds < 12:
		flow._start_round()
		await settle()
		check(is_instance_valid(flow._player), "round creates player")
		check(flow._player.controller_only, "benchmark accepts only selected controller")
		check(is_equal_approx(flow._player.controller_sensitivity_override, float(flow._queue[flow._index].speed)), "trial speed applied temporarily")
		check(is_equal_approx(quarter_second_turn(flow._player, 12), float(flow._queue[flow._index].speed) / 4.0), "trial speed changes measured camera yaw")
		check(is_zero_approx(quarter_second_turn(flow._player, 13)), "second controller cannot aim during the trial")
		var mouse := InputEventMouseMotion.new()
		mouse.screen_relative = Vector2(80, 0)
		var old_rotation: Vector3 = flow._player.rotation
		flow._player._input(mouse)
		check(flow._player.rotation.is_equal_approx(old_rotation), "mouse cannot contaminate benchmark")
		if rounds == 0:
			check(is_zero_approx(quarter_second_turn(flow._player, 12, 1.0, JOY_AXIS_RIGHT_X)), "right stick cannot aim during calibration")
			flow._pause_round()
			var elapsed: float = flow._elapsed
			flow._process(5.0)
			check(flow._elapsed == elapsed and flow._phase == Flow.Phase.PAUSED, "paused time excluded")
			flow._resume_round()
			check(flow._phase == Flow.Phase.RUNNING, "resume restores round")
		var total := 3 if flow._practice else Benchmark.TARGET_COUNT
		var speed: float = flow._queue[flow._index].speed
		var duration := 17.0 if is_equal_approx(speed, 120.0) else (24.0 if is_equal_approx(speed, 80.0) else 20.0)
		if flow._validation:
			duration = 16.0 if is_equal_approx(speed, 120.0) else 20.0
		for hit in range(total):
			flow._elapsed = duration * (hit + 1.0) / total
			flow._player.shooted.emit()
			flow._spawner._current_target._on_target_shape_manager_hitted(1.0)
			await settle()
		check(saves.settings.get_data("controls", "controller_sensitivity") == 100.0, "trial never changes saved setting")
		rounds += 1
	check(rounds == 10, "3 search and 2 holdout rounds, each with practice")
	check(flow._search_results.size() == 3 and flow._validation_results.size() == 2, "search and holdout measurements separate")
	check(flow._validated and flow._recommendation.speed == 120, "full flow validates winning candidate")
	var apply_button: Button = flow._body.find_children("*", "Button", true, false)[0]
	check(apply_button.text == "Apply recommendation", "results show the Apply action")
	apply_button.pressed.emit()
	check(saves.settings.get_data("controls", "controller_sensitivity") == 120.0, "apply persists winner")
	check("100.0°/s → 120.0°/s" in flow._status.text, "confirmation shows old and new speeds even without hardware")
	var profile: Dictionary = saves.settings.get_data("controls", "sensitivity_profile")
	check(profile.validated and profile.validation.size() == 2, "profile retains validation evidence")
	var original_path: String = saves.settings._path
	saves.settings._path = "user://missing-save-directory/settings.cfg"
	check(saves.save_controller_sensitivity(42.0) != OK, "reports a failed controller settings write")
	check(saves.get_controller_sensitivity() == 120.0 and saves.settings.get_data("controls", "sensitivity_profile") == profile,
		"failed save restores the active controller speed and evidence")
	saves.settings._path = original_path
	saves.settings.load_data()
	check(saves.settings.get_data("controls", "controller_sensitivity") == 120.0, "applied setting survives reload from disk")
	flow._baseline = 100.0
	flow._validation_results.assign([measurement(100, 20), measurement(120, 22)])
	flow._evaluate_validation()
	check(not flow._validated and flow._phase == Flow.Phase.RESULTS, "failed holdout shows no recommendation")
	var before: float = saves.settings.get_data("controls", "controller_sensitivity")
	flow._queue.assign([{"speed": 140.0, "seed": 12}])
	flow._index = 0
	flow._practice = true
	flow._start_round()
	await settle()
	flow._on_controller_changed(9, false)
	check(flow._phase == Flow.Phase.RUNNING, "unrelated controller disconnect does not stop trial")
	flow._on_controller_changed(12, false)
	check(flow._phase == Flow.Phase.INTERRUPTED and not is_instance_valid(flow._scenario), "disconnect discards active round")
	check(saves.settings.get_data("controls", "controller_sensitivity") == before, "disconnect preserves saved setting")
	flow._cancel()
	check(flow._phase == Flow.Phase.SETUP, "cancel returns to setup")
	flow._start_round()
	await settle()
	flow._process(76.0)
	check(flow._phase == Flow.Phase.INTERRUPTED, "timeout interrupts instead of recommending")
	flow._validated = false
	flow._recommendation = faster
	flow._apply_recommendation()
	check(saves.settings.get_data("controls", "controller_sensitivity") == before, "unvalidated recommendation cannot be applied")
	flow._clear_round()
	flow.queue_free()
	await settle()
	check(global.current_scenario.id == "random", "previous scenario restored on exit")
	# Existing Play and live mouse sensitivity must continue to work.
	change_scene_to_file(global.GAMEPLAY_MANAGER_PATH)
	await settle()
	var player = current_scene._scenario.get_player()
	saves.settings.set_data("controls", "sensitivity", 2.0)
	check(is_equal_approx(player._mouse_sensitivity, player._get_mouse_sensitivity()), "mouse sensitivity changes immediately")
	check(is_equal_approx(player.get_controller_sensitivity(), 120.0), "normal gameplay reads independent controller speed")
	Input.joy_connection_changed.emit(0, true)
	await settle()
	check(current_scene.get_node("GameplayUI/GameplayUI/ControllerMessage").text == "Controller connected", "controller event handler accepts two arguments")
	change_scene_to_file(global.MAIN_MENU_PATH)
	await settle()
	var selection = current_scene.get_node("RightControl/SelectCalibration")
	selection._select_calibration("sensitivity")
	selection._start_calibration()
	await settle()
	check(current_scene.scene_file_path.ends_with("sensitivity_calibration.tscn"), "menu routes sensitivity to new flow")
	print("SENSITIVITY TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

## A second engine process starts directly from the saved recommendation.
func verify_reload() -> void:
	var saves = root.get_node("SaveManager")
	var global = root.get_node("Global")
	var profile: Dictionary = saves.settings.get_data("controls", "sensitivity_profile", {})
	check(profile.get("validated", false) and profile.get("recommended_speed") == 120.0,
		"approved recommendation is present after a full restart")
	global.current_scenario = global.scenarios["random"]
	change_scene_to_file(global.GAMEPLAY_MANAGER_PATH)
	await settle()
	var player = current_scene._scenario.get_player()
	var applied_turn := quarter_second_turn(player, 12)
	check(is_zero_approx(quarter_second_turn(player, 12, 1.0, JOY_AXIS_RIGHT_X)), "right stick cannot aim in Play")
	set_axis(12, JOY_AXIS_LEFT_Y, -1.0)
	check(player._get_movement_input().is_zero_approx(), "aiming leaves movement centered")
	set_axis(12, JOY_AXIS_LEFT_Y, 0.0)
	set_axis(12, JOY_AXIS_RIGHT_Y, -1.0)
	check(player._get_movement_input().is_equal_approx(Vector2.UP), "right stick moves forward")
	set_axis(12, JOY_AXIS_RIGHT_Y, 0.0)
	set_axis(12, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	set_axis(12, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	check(not current_scene._timer.is_stopped(), "RT fires the first shot and starts normal Play")
	check(is_equal_approx(applied_turn, 30.0), "reloaded 120 degrees/s recommendation turns 30 degrees in Play")
	print("Applied recommendation in Play: %.2f degrees in 0.25 s" % applied_turn)
	var controls = current_scene.find_child("ControllerSpeed", true, false)
	check(controls is SpinBox, "pause settings expose the saved controller speed")
	if controls is SpinBox:
		check(is_equal_approx(controls.value, 120.0), "Controls displays the applied benchmark winner")
		controls.value = 60.0
		var manual_turn := quarter_second_turn(player, 12)
		check(is_equal_approx(manual_turn, 15.0), "editing Controls changes the existing player's turn rate")
		print("Manual setting in Play: %.2f degrees in 0.25 s" % manual_turn)
		saves.settings.load_data()
		check(saves.settings.get_data("controls", "controller_sensitivity") == 60.0, "manual Controls value survives reload")
		check(saves.settings.get_data("controls", "sensitivity_profile", {}).is_empty(), "manual change clears superseded recommendation metadata")
	global.current_scenario = global.scenarios["tracking"]
	change_scene_to_file(global.GAMEPLAY_MANAGER_PATH)
	await settle()
	player = current_scene._scenario.get_player()
	var shots: Array[int] = [0]
	player.shooted.connect(func(): shots[0] += 1)
	set_axis(12, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	player._process(0.11)
	player._process(0.11)
	check(shots[0] == 2, "holding RT sustains fire in Tracking")
	set_axis(12, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	player._process(0.11)
	check(shots[0] == 2, "releasing RT stops sustained fire")
	print("SENSITIVITY RELOAD TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)
