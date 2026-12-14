extends SceneTree
## Run against a disposable user-data directory; never a player's normal saves.
const Benchmark = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")
const SensitivityExport = preload("res://modules/gameplay_manager/calibration/sensitivity_export.gd")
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

func measurement(speed: float, seconds: float, shots: int = 3, hits: int = 3) -> Dictionary:
	var times: Array[float] = []
	return Benchmark.result(speed, seconds, shots, hits, times)

func read_export(message: String) -> Dictionary:
	var path := message.get_slice(" to ", 1)
	var json_path := path.path_join("sensitivity.json")
	check(FileAccess.file_exists(json_path), "the export receipt points to a saved report")
	if not FileAccess.file_exists(json_path):
		return {}
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	check(FileAccess.file_exists(path.path_join("LibreAim-Right-Stick.xml")), "the DS4Windows fallback is still available")
	var curves := read_padforge(path)
	var horizontal: String = report.settings.response_curve
	var vertical: String = report.settings.get("vertical_response_curve", horizontal)
	check_curve(curves.get("RightThumbAxisX", ""), horizontal, report.settings.get("curve_points", ""))
	check_curve(curves.get("RightThumbAxisY", ""), vertical, report.settings.get("vertical_curve_points", ""))
	return report

func check_curve(points: String, mode: String, custom: String) -> void:
	match mode:
		"linear":
			check(points == "0,0;1,1", "Linear passes input through")
		"precision":
			check("0.5,0.25" in points, "Precision gives quarter output at half travel")
		_:
			check(not points.is_empty() and points == custom, "PadForge preserves the calibrated axis")

func read_padforge(folder: String) -> Dictionary:
	var archive := ZIPReader.new()
	var err := archive.open(folder.path_join("LibreAim-Right-Stick.pfprofile"))
	check(err == OK, "the native PadForge profile is a readable ZIP")
	if err != OK:
		return {}
	check(archive.get_files() == PackedStringArray(["profile.xml"]), "only the portable profile is bundled")
	var data := archive.read_file("profile.xml")
	archive.close()
	var xml := XMLParser.new()
	if xml.open_buffer(data) != OK:
		check(false, "profile.xml is readable")
		return {}
	var curves := {}
	var mappings := {}
	var target := ""
	var elements: Array[String] = []
	err = xml.read()
	while err == OK:
		if xml.get_node_type() == XMLParser.NODE_ELEMENT:
			var tag := xml.get_node_name()
			elements.append(tag)
			match tag:
				"MappingSet":
					check(xml.get_named_attribute_value_safe("Authoritative") == "true", "PadForge won't add duplicate mappings")
					for pair in xml.get_named_attribute_value_safe("WorkshopCurves").split("|"):
						curves[pair.get_slice("=", 0)] = pair.get_slice("=", 1)
				"Row":
					target = xml.get_named_attribute_value_safe("Target")
				"Source":
					mappings[target] = xml.get_named_attribute_value_safe("Descriptor")
		err = xml.read()
	check(err == ERR_FILE_EOF and elements.slice(0, 4) == ["ProfileData", "Name", "ProfileSlotMappingSets", "MappingSet"], "PadForge ProfileData contains the mapping set")
	check(curves.size() == 2 and mappings.size() == 21, "all gamepad controls are mapped with only two response curves")
	check(mappings.get("RightThumbAxisX") == "Gamepad RightStickX" and mappings.get("RightThumbAxisY") == "Gamepad RightStickY", "right stick still aims")
	check(mappings.get("LeftThumbAxisX") == "Gamepad LeftStickX" and mappings.get("LeftThumbAxisY") == "Gamepad LeftStickY" and mappings.get("RightTrigger") == "Gamepad RightTrigger", "movement and fire pass through")
	return curves

func verify_padforge_bundle() -> void:
	var report := SensitivityExport.report(Vector2(150, 90), "linear", "preview")
	report.settings.merge({
		"response_curve": "custom", "curve_points": "0,0;0.5,0.3;1,1",
		"vertical_response_curve": "custom", "vertical_curve_points": "0,0;0.5,0.7;1,1",
	}, true)
	var folder := "user://profile-tests"
	var receipt := SensitivityExport.write_bundle(report, folder)
	check(receipt.error == OK, "separate horizontal and vertical curves can be exported")
	if receipt.error != OK:
		return
	var curves := read_padforge(receipt.path)
	check(curves.get("RightThumbAxisX") == report.settings.curve_points and curves.get("RightThumbAxisY") == report.settings.vertical_curve_points, "the native profile preserves distinct axis points")
	var before := DirAccess.get_directories_at(folder)
	report.settings.curve_points = "0,0;1,1|LeftTrigger=0,0;1,1"
	check(SensitivityExport.write_bundle(report, folder).error != OK, "invalid curve data fails the export")
	check(DirAccess.get_directories_at(folder) == before, "a failed native export leaves no partial bundle and preserves previous results")

func set_axis(device: int, axis: JoyAxis, strength: float) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = device
	motion.axis = axis
	motion.axis_value = strength
	Input.parse_input_event(motion)
	Input.flush_buffered_events()

## Send a real Godot axis event. Measure the player's yaw at a fixed delta,
## then release the virtual stick before the next frame.
func quarter_second_turn(player, device: int, strength: float = 1.0, axis: JoyAxis = JOY_AXIS_RIGHT_X) -> float:
	set_axis(device, axis, strength)
	var initial: float = player.rotation.y
	player._process(0.25)
	var degrees := rad_to_deg(angle_difference(initial, player.rotation.y))
	set_axis(device, axis, 0.0)
	return -degrees

func run() -> void:
	verify_padforge_bundle()
	Flow = load("res://modules/gameplay_manager/calibration/sensitivity_calibration.gd")
	var original := measurement(100, 6)
	var faster := measurement(120, 5)
	check(Benchmark.improves(faster, original), "faster accurate candidate wins")
	check(not Benchmark.improves(measurement(120, 5.8), original), "small gain keeps baseline")
	check(not Benchmark.improves(measurement(120, 3, 2, 2), original), "incomplete round rejected")
	check(not Benchmark.improves(measurement(120, 0), original), "zero-time round rejected")
	check(not Benchmark.improves(measurement(120, 10.1), original), "timeout rejected")
	check(not Benchmark.improves(measurement(120, 5, 0), original), "missing shot data rejected")
	var results: Array[Dictionary] = [measurement(80, 7), faster, original]
	check(Benchmark.choose(results, 100).speed == 120, "choose independent of trial order")
	check(Benchmark.choose(results, 90).is_empty(), "missing baseline rejects recommendation")
	check(Benchmark.candidates(1) == [1.0, 144.0, 216.0], "very low baseline includes usable alternatives")
	check(Benchmark.candidates(720).size() == 2, "upper boundary candidates deduplicated")
	var precise := measurement(80, 6)
	var less_precise := measurement(100, 6, 5)
	check(Benchmark.improves(precise, less_precise), "fewer misses at the same pace can recommend a lower sensitivity")
	check(Benchmark.improves(measurement(120, 4, 4), original), "a large time gain can offset one extra miss")
	check(not Benchmark.improves(measurement(120, 5, 4), original), "a marginal time gain cannot offset one extra miss")
	check(not Benchmark.improves(measurement(120, 2, 5), original), "large accuracy loss cannot win by rushing")
	var competing: Array[Dictionary] = [less_precise, measurement(120, 5, 4), precise]
	check(Benchmark.choose(competing, 100).speed == 80, "ranks eligible candidates by accuracy-adjusted time")
	var saves = root.get_node("SaveManager")
	for key in ["controller_vertical_sensitivity", "controller_response_curve", "controller_vertical_response_curve", "sensitivity_profile"]:
		saves.settings.get_file().set_value("controls", key, null)
	saves.settings.set_data("controls", "controller_sensitivity", 100.0)
	check(saves.get_controller_rates() == Vector2(100, 100) and saves.get_controller_curve() == "linear", "legacy scalar saves retain their original feel")
	var global = root.get_node("Global")
	global.current_scenario = global.scenarios["random"]
	var flow = load("res://tests/simulated_sensitivity_calibration.gd").new()
	root.add_child(flow)
	current_scene = flow
	await settle()
	check(flow._phase == Flow.Phase.SETUP, "setup screen opens")
	check("in 1 second." in Benchmark.turn_around_hint(180.0) and "in 0.5 seconds." in Benchmark.turn_around_hint(360.0), "full-stick example converts both turn speeds to a half-turn time")
	check(not flow._manual_speed.is_visible_in_tree(), "manual entry stays out of the way when comparing speeds")
	var manual_toggle: Button = flow._body.find_children("*", "Button", true, false).filter(func(b): return b.text == "Set speed manually").front()
	manual_toggle.pressed.emit()
	check(flow._manual_speed.is_visible_in_tree(), "manual speed entry is still accessible")
	check(flow._start_button.disabled == Input.get_connected_joypads().is_empty(), "start gated on physical controller")
	flow._manual_speed.get_line_edit().text = "110.0"
	flow._save_manual()
	check(is_equal_approx(float(saves.settings.get_data("controls", "controller_sensitivity")), 110.0), "manual text entry applies and saves")
	saves.settings.set_data("controls", "controller_sensitivity", 100.0)
	flow._show_setup()
	flow._device = 12
	flow._device_guid = "test-controller"
	flow._start_calibration()
	check(flow._phase == Flow.Phase.BRIEFING and flow._step == Flow.Step.WARMUP, "the calibration opens with a warm-up briefing")
	var rounds := 0
	var checked_aim := 0
	while flow._phase in [Flow.Phase.RUNNING, Flow.Phase.BRIEFING] and rounds < 80:
		if flow._phase == Flow.Phase.BRIEFING:
			flow._continue()
		await settle()
		check(is_instance_valid(flow._player), "round creates player")
		check(flow._player.controller_only, "benchmark accepts only selected controller")
		var rates: Vector2 = flow._round.rates
		var thorough: bool = rounds == 0 or (flow._round.step == Flow.Step.SPEED and checked_aim < 2)
		if thorough:
			check(flow._player.preview_rates == rates and saves.get_controller_rates().x == 100.0, "trial speed applied temporarily")
			if flow._round.curve == "linear":
				check(is_equal_approx(quarter_second_turn(flow._player, 12), rates.x / 4.0), "trial speed changes measured camera yaw")
			check(is_zero_approx(quarter_second_turn(flow._player, 13)), "second controller cannot aim during the trial")
			var mouse := InputEventMouseMotion.new()
			mouse.screen_relative = Vector2(80, 0)
			var old_rotation: Vector3 = flow._player.rotation
			flow._player._input(mouse)
			check(flow._player.rotation.is_equal_approx(old_rotation), "mouse cannot contaminate benchmark")
		if rounds == 0:
			check(is_zero_approx(quarter_second_turn(flow._player, 12, 1.0, JOY_AXIS_LEFT_X)), "left stick cannot aim during calibration")
			flow._pause_round()
			var elapsed: float = flow._elapsed
			flow._process(5.0)
			check(flow._elapsed == elapsed and flow._phase == Flow.Phase.PAUSED, "paused time excluded")
			flow._resume_round()
			check(flow._phase == Flow.Phase.RUNNING, "resume restores round")
		if flow._round.step == Flow.Step.SPEED and checked_aim < 2:
			checked_aim += 1
			check(flow._round_cue.visible and ("%d°/s" % roundi(rates.x)) in flow._round_cue.text, "each round announces its speed near the crosshair")
			check(flow._covered_areas().size() == 2, "targets avoid the visible speed cue")
			flow._elapsed = flow.CUE_HOLD + flow.CUE_FADE * 0.5
			flow._update_hud()
			check(is_equal_approx(flow._round_cue.modulate.a, 0.5), "round cue fades with active round time")
			flow._elapsed = flow.CUE_HOLD + flow.CUE_FADE
			flow._update_hud()
			check(not flow._round_cue.visible and flow._covered_areas().size() == 1, "cue clears without delaying the round")
			check(flow._speed_label() in flow._hud_text.text and ("%d°/s" % roundi(rates.x)) in flow._hud_text.text, "HUD identifies this round's speed")
		var total: int = flow._round.targets.size()
		var round_index: int = flow._index
		for hit in range(total):
			if flow._index != round_index or not is_instance_valid(flow._spawner) or flow._spawner._current_target == null:
				break
			flow._elapsed = 0.8 * (hit + 1.0)
			flow._player.shooted.emit()
			flow._spawner._current_target._on_target_shape_manager_hitted(1.0)
			await settle()
		check(saves.settings.get_data("controls", "controller_sensitivity") == 100.0, "trial never changes saved setting")
		rounds += 1
	check(flow._phase == Flow.Phase.RESULTS, "reaches results (%d rounds)" % rounds)
	check(flow._search_results.size() == rounds - 1, "every scored round is recorded (the warm-up isn't)")
	check(not flow._recommendation.is_empty(), "the calibration makes a suggestion")
	# Export is not on any screen for now; its logic stays and still works
	flow._export_results()
	var receipt: Label = flow._body.find_children("*", "Label", true, false).filter(func(l): return l.text.begins_with("Exported ")).front()
	var exported := read_export(receipt.text)
	check(exported.settings_source == "calibration_suggestion" and exported.settings.yaw_deg_per_s == flow._recommendation.rates.x and saves.get_controller_sensitivity() == 100.0, "exporting a suggestion keeps the running baseline unchanged")
	check(exported.calibration.search.size() == flow._search_results.size() and exported.calibration.rounds_with_samples.size() == rounds and not exported.calibration.rounds_with_samples[0].samples.is_empty(), "the completed calibration exports measured rounds and per-frame stick evidence")
	for row: Dictionary in exported.calibration.search:
		check(not row.valid or is_equal_approx(row.seconds / row.accuracy, Benchmark.adjusted_seconds(row)), "serialized round scores agree with the game")
	check(not flow._body.find_children("*", "Button", true, false).any(func(b): return "Export" in b.text), "results have no export button (it is moving elsewhere)")
	var apply_button: Button = flow._body.find_children("*", "Button", true, false).filter(func(b): return b.text == "Apply baseline").front()
	apply_button.pressed.emit()
	var suggested: Dictionary = flow._recommendation
	check(saves.get_controller_rates() == suggested.rates and saves.get_controller_curve() == suggested.curve and saves.get_controller_vertical_curve() == suggested.vertical_curve, "apply persists the suggestion on both axes")
	check("Applied %d°/s left/right" % roundi(suggested.aim_speed) in flow._status.text and "Fine-Tune Sensitivity" in flow._status.text, "confirmation shows the new speeds even without hardware, and points to Fine-Tune Sensitivity")
	var profile: Dictionary = saves.settings.get_data("controls", "sensitivity_profile")
	var applied := read_export(flow._export_saved_profile(profile))
	check(applied.settings_source == "saved" and applied.calibration.search == exported.calibration.search and not applied.calibration.has("rounds_with_samples"), "a saved calibration exports its scores without claiming it has frame samples")
	check(profile.method == "sensitivity_baseline" and profile.validated == false and profile.search.size() == flow._search_results.size() and profile.searches.x.size() > 1, "profile identifies the calibration's evidence")
	saves.save_controller_look(Vector2(120, 120), "linear", profile)
	var original_path: String = saves.settings._path
	saves.settings._path = "user://missing-save-directory/settings.cfg"
	check(saves.save_controller_sensitivity(42.0) != OK, "reports a failed controller settings write")
	check(saves.get_controller_sensitivity() == 120.0 and saves.settings.get_data("controls", "sensitivity_profile") == profile,
		"failed save restores the active controller speed and evidence")
	saves.settings._path = original_path
	saves.settings.load_data()
	check(saves.settings.get_data("controls", "controller_sensitivity") == 120.0, "applied setting survives reload from disk")
	var before: float = saves.settings.get_data("controls", "controller_sensitivity")
	flow._start_calibration()
	flow._continue()
	await settle()
	flow._on_controller_changed(9, false)
	check(flow._phase == Flow.Phase.RUNNING, "unrelated controller disconnect does not stop trial")
	flow._on_controller_changed(12, false)
	check(flow._phase == Flow.Phase.INTERRUPTED and not is_instance_valid(flow._scenario), "disconnect discards active round")
	check(saves.settings.get_data("controls", "controller_sensitivity") == before, "disconnect preserves saved setting")
	flow._cancel()
	check(flow._phase == Flow.Phase.SETUP, "cancel returns to setup")
	flow._start_calibration()
	var skips := 0
	while flow._phase != Flow.Phase.RESULTS and skips < 400:
		if flow._phase == Flow.Phase.BRIEFING:
			flow._continue()
		await process_frame
		var index: int = flow._index
		flow._process(6.1)
		skips += 1
		if skips == 1:
			check(flow._engagements.size() == 1 and not flow._engagements[0].hit, "a target left for its time limit moves on")
	check(flow._phase == Flow.Phase.RESULTS and flow._recommendation.is_empty(), "zero hits reaches results without a suggestion")
	check("Not enough to go on" in flow._body.get_child(0).text and "Your saved settings are unchanged" in flow._body.get_child(1).text, "unfinished rounds explain why the game cannot suggest anything")
	for entry in flow._search_results:
		check(entry.hits == 0 and not entry.valid, "a round that timed out is recorded and excluded")
	flow._apply_recommendation()
	check(saves.get_controller_sensitivity() == before, "timeouts preserve the saved value")
	flow._clear_round()
	flow.queue_free()
	await settle()
	# The check moved to the Controller Aim Test (starting curve against the
	# fine-tuned one); its results read as Jeremiah's comparison did
	var aim_flow = load("res://tests/simulated_aim_calibration.gd").new()
	root.add_child(aim_flow)
	await settle()
	aim_flow._start_rates = Vector2(before, before)
	aim_flow._start_curves = ["linear", "linear"]
	aim_flow._rates = Vector2(before * 0.9, before)
	aim_flow._curves = ["0,0;0.5,0.4;1,1", "linear"]
	aim_flow._recommendation = {"rates": aim_flow._rates, "curve": aim_flow._curves[0], "vertical_curve": "linear"}
	var saved_check := measurement(before, 5.5, 4)
	var refined_check := measurement(before * 0.9, 6.0, 3)
	for entry in [saved_check, refined_check]:
		entry["critical_hits"] = 2
		entry["general_hits"] = 1
		entry["skipped"] = 0
	aim_flow._check = {"saved": saved_check, "refined": refined_check,
		"refined_better": Benchmark.improves(refined_check, saved_check), "saved_better": Benchmark.improves(saved_check, refined_check)}
	aim_flow._show_results()
	check("0.50 s later with no misses, compared with 1 miss" in aim_flow._check_sentence(), "results explain why a slower clean round won")
	check("Fewer misses gave the fine-tuned curve the better score." in aim_flow._check_sentence(), "slower winners explain the tradeoff in plain language")
	var table: GridContainer = aim_flow._body.find_children("*", "GridContainer", true, false).back()
	var first_row := table.columns # cells after the header row (the table also has Critical/General columns)
	check(table.get_child(first_row + 1).text == "5.50 s" and table.get_child(first_row + 2).text == "1" and table.get_child(first_row + 3).text == "7.33 s", "results distinguish elapsed time, misses and penalized time")
	aim_flow.queue_free()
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
	current_scene._on_auto_calibrate_pressed()
	selection._select_calibration("sensitivity")
	await settle()
	# Export to PadForge is its own menu entry, and runs as soon as it's picked
	var export_saved: Button = selection.find_child("padforge_export", true, false)
	check(export_saved != null and export_saved.is_visible_in_tree(), "saved profile export is available without starting a new session")
	export_saved.pressed.emit()
	var menu_report := read_export(selection.get_node("%ExportStatus").text)
	check(menu_report.settings_source == "saved" and menu_report.settings.yaw_deg_per_s == saves.get_controller_rates().x, "the menu exports saved settings")
	check(not selection.get_node("%Calibrate").visible, "the export needs no Calibrate step")
	current_scene._on_settings_pressed()
	current_scene._on_auto_calibrate_pressed()
	check(not selection.get_node("%ExportStatus").visible, "returning from Settings clears the previous export receipt")
	selection._on_calibration_button_pressed("deadzone")
	check(selection.get_node("%Calibrate").visible and not selection.get_node("%ExportStatus").visible, "other calibration modes keep their own actions")
	selection._select_calibration("sensitivity")
	selection._start_calibration()
	await settle()
	check(current_scene.scene_file_path.ends_with("sensitivity_calibration.tscn"), "sensitivity opens the calibration")
	check(not global.calibrations.has("compare_speeds"), "the speed comparison is now part of the one calibration")
	var calibration = current_scene
	calibration._body.find_children("*", "Button", true, false).filter(func(b): return b.text == "Fine-tune manually").front().pressed.emit()
	await settle()
	check(is_instance_valid(calibration._live_range) and calibration._live_range.embedded, "Fine-tune manually opens the live range inside the calibration")
	calibration._live_range.get_node("%Discard").pressed.emit()
	await settle()
	check(not is_instance_valid(calibration._live_range) and calibration._phase == calibration.Phase.SETUP, "with nothing changed, its Back returns to the calibration's setup")
	# The live range on its own (as before), for the rest of its checks
	change_scene_to_file("res://modules/gameplay_manager/calibration/look_tuning.tscn")
	await settle()
	check(current_scene.scene_file_path.ends_with("look_tuning.tscn"), "the live range opens on its own too")
	await verify_live_tuning(saves, global)
	print("SENSITIVITY TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

func pad_button(device: int, button: JoyButton) -> void:
	for down in [true, false]:
		set_button(device, button, down)

func set_button(device: int, button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func press_escape() -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func click_button(button: Button) -> void:
	var center := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	root.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = center
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)

func verify_live_tuning(saves, global) -> void:
	var live = current_scene
	var look = live.look
	# Godot's default menu arrows listen to stick 0. Aiming with that same
	# device must never nudge the focused slider.
	live.player.controller_device = 0
	live.get_node("%Discard").grab_focus()
	pad_button(0, JOY_BUTTON_DPAD_UP)
	pad_button(0, JOY_BUTTON_DPAD_DOWN)
	check(look.yaw_slider.has_focus(), "D-pad up from the action buttons reaches the last tuning row and down wraps to the first")
	look.yaw_slider.grab_focus()
	var old_rates: Vector2 = saves.get_controller_rates()
	look.yaw_slider.value = 180
	look.pitch_slider.value = 90
	check("in 1 second." in look.get_node("%TurnAround").text, "live turn-around example uses horizontal speed independently of vertical speed")
	look.yaw_slider.value = 360
	check("in 0.5 seconds." in look.get_node("%TurnAround").text, "moving the slider updates the example immediately")
	look.yaw_slider.value = 180
	var linear_turn := quarter_second_turn(live.player, 0, 0.6)
	check(is_equal_approx(linear_turn, 22.5), "half effective stick travel gives half horizontal speed on Linear")
	check(look.yaw_slider.value == 180, "right stick aims without changing focused slider")
	# The UI arrows bind to the left stick; in the live range it must do nothing
	check(is_zero_approx(quarter_second_turn(live.player, 0, 0.6, JOY_AXIS_LEFT_X)) and look.yaw_slider.value == 180, "left stick neither aims nor edits the focused slider")
	pad_button(0, JOY_BUTTON_DPAD_DOWN)
	pad_button(0, JOY_BUTTON_DPAD_RIGHT)
	check(look.rates() == Vector2(180, 105), "D-pad adjusts only the selected axis")
	pad_button(0, JOY_BUTTON_DPAD_LEFT)
	pad_button(0, JOY_BUTTON_DPAD_DOWN)
	pad_button(0, JOY_BUTTON_DPAD_RIGHT)
	check(look.curve() == "precision", "D-pad selects Precision while previewing")
	var precision_turn := quarter_second_turn(live.player, 0, 0.6)
	check(is_equal_approx(precision_turn, 11.25), "Precision quarters speed at half effective tilt")
	var same_player = live.player
	set_button(0, JOY_BUTTON_X, true)
	check(live.player == same_player and live.player.preview_rates == old_rates and live.player.preview_curve == "linear", "holding X restores both saved axes and curve on the same player")
	check(is_equal_approx(quarter_second_turn(live.player, 0, 0.6), old_rates.x / 8.0), "saved settings actually change the measured camera turn while held")
	pad_button(0, JOY_BUTTON_A)
	check(not live.get_node("%Confirmation").visible and saves.get_controller_rates() == old_rates, "holding a reference cannot accidentally save")
	set_button(1, JOY_BUTTON_X, false)
	check(live.player.preview_curve == "linear", "another pad cannot end the comparison")
	set_button(0, JOY_BUTTON_X, false)
	check(live.player.preview_rates == Vector2(180, 90) and is_equal_approx(quarter_second_turn(live.player, 0, 0.6), precision_turn), "release restores the draft camera response")
	set_button(0, JOY_BUTTON_X, true)
	live._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(live.player.preview_curve == "precision", "losing focus releases the comparison")
	set_button(0, JOY_BUTTON_X, false)
	set_axis(0, JOY_AXIS_RIGHT_X, 0.6)
	live._process(0.0)
	check("50%" in live.get_node("%Reading").text and "25%" in live.get_node("%Reading").text, "live graph readout matches actual camera response")
	set_axis(0, JOY_AXIS_RIGHT_X, 0.0)
	var shots := [0]
	live.player.shooted.connect(func(): shots[0] += 1)
	pad_button(0, JOY_BUTTON_RIGHT_SHOULDER)
	check(shots[0] == 0, "right bumper does not fire in the tuning range")
	set_axis(0, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	set_axis(0, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	check(shots[0] == 1, "RT fires one shot in the tuning range")
	var full_turn := quarter_second_turn(live.player, 0)
	check(is_equal_approx(full_turn, 45.0), "both curves retain the same full-stick turn speed")
	var camera: Camera3D = live.player.get_node("Head/Camera3D")
	var before := camera.rotation.x
	set_axis(0, JOY_AXIS_RIGHT_Y, -1.0)
	live.player._process(0.25)
	set_axis(0, JOY_AXIS_RIGHT_Y, 0.0)
	check(is_equal_approx(rad_to_deg(camera.rotation.x - before), 22.5), "vertical preview uses its own speed")
	check(saves.get_controller_rates() == old_rates and saves.get_controller_curve() == "linear", "preview edits stay local")
	pad_button(0, JOY_BUTTON_B)
	check(live.get_node("%Confirmation").visible and live.get_node("%KeepTuning").has_focus(), "Back opens discard with Keep tuning selected")
	var yaw_before: float = live.player.rotation.y
	set_axis(0, JOY_AXIS_RIGHT_X, 1)
	set_axis(0, JOY_AXIS_TRIGGER_RIGHT, 1)
	await settle()
	check(is_equal_approx(live.player.rotation.y, yaw_before) and shots[0] == 1, "the confirmation blocks aiming and shooting")
	set_axis(0, JOY_AXIS_RIGHT_X, 0)
	set_axis(0, JOY_AXIS_TRIGGER_RIGHT, 0)
	pad_button(0, JOY_BUTTON_A)
	check(not live.get_node("%Confirmation").visible and look.curve_button.has_focus(), "keeping edits restores the selected control")
	check(look.rates() == Vector2(180, 90) and look.curve() == "precision", "keeping edits restores the preview")
	press_escape()
	check(live.get_node("%Confirmation").visible, "Escape also protects unsaved settings")
	press_escape()
	check(not live.get_node("%Confirmation").visible, "Escape in confirmation returns to tuning")
	click_button(live.get_node("%Discard"))
	await settle()
	check(live.get_node("%Confirmation").visible, "clicking Discard opens the same prompt")
	click_button(live.get_node("%KeepTuning"))
	check(not live.get_node("%Confirmation").visible, "the mouse can keep edits too")
	pad_button(0, JOY_BUTTON_B)
	pad_button(0, JOY_BUTTON_DPAD_RIGHT)
	check(live.get_node("%Finish").has_focus(), "D-pad can select Discard changes")
	pad_button(0, JOY_BUTTON_A)
	await settle()
	check(current_scene.scene_file_path == global.MAIN_MENU_PATH and saves.get_controller_rates() == old_rates, "discard returns to menu without saving")
	change_scene_to_file("res://modules/gameplay_manager/calibration/look_tuning.tscn")
	await settle()
	live = current_scene
	live.player.controller_device = 0
	live.look.yaw_slider.value = 120
	live.look.pitch_slider.value = 60
	live.look.set_curve("precision")
	var settings_path: String = saves.settings._path
	saves.settings._path = "user://missing-profile-folder/settings.cfg"
	pad_button(0, JOY_BUTTON_A)
	saves.settings._path = settings_path
	check(not live.get_node("%Confirmation").visible and "Could not save" in live.get_node("%Device").text, "a failed write keeps the editor open and reports the error")
	check(saves.get_controller_rates() == old_rates and live.look.rates() == Vector2(120, 60), "failed saves preserve both saved and preview values")
	pad_button(0, JOY_BUTTON_A)
	check(live.get_node("%ConfirmationTitle").text == "Sensitivity saved", "saving shows a receipt after the write")
	check(live.get_node("%SummaryYaw").text == "120.0°/s" and live.get_node("%SummaryPitch").text == "60.0°/s" and live.get_node("%SummaryCurve").text == "Precision left/right • Linear up/down", "receipt lists settings saved for Play")
	check(live.get_node("%Finish").has_focus() and not live.get_node("%KeepTuning").visible, "receipt has one focused Done action")
	var receipt: String = live.get_node("%ConfirmationMessage").text
	pad_button(0, JOY_BUTTON_Y)
	check(live.get_node("%ConfirmationMessage").text == receipt and live.find_children("*", "Button", true, false).all(func(b): return not "Export" in b.text), "the live range has no export (it is moving elsewhere)")
	# The export code stays in the project, unused by any screen for now
	var export_receipt := SensitivityExport.export_and_reveal(SensitivityExport.report(saves.get_controller_rates(), saves.get_controller_curve(), "saved", {}, [], saves.get_controller_vertical_curve()))
	var manual := read_export(export_receipt)
	check(manual.settings.axis_exponent == 2 and manual.settings.vertical_axis_exponent == 1 and manual.settings.aim_stick == "right" and manual.schema_version == 3 and manual.settings.pitch_deg_per_s == 60 and manual.settings.half_turn_seconds == 1.5 and not manual.has("comparison"), "saved tuning exports both axes, the aiming stick and each axis's true exponent without trial results")
	var custom_record := SensitivityExport.report(Vector2(120, 60), "0,0;0.333,0.15;0.667,0.5;1,1", "saved", {"method": "auto_calibration", "search": []}, [], "precision")
	check(custom_record.settings.axis_exponent == null and custom_record.settings.curve_points == "0.000,0.000;0.333,0.150;0.667,0.500;1.000,1.000" and custom_record.settings.vertical_curve_points.begins_with("0.000,0.000;0.250,0.062") and custom_record.calibration.method == "auto_calibration", "custom curves export their exact points per axis, with the calibration's data")
	check("Approximates the LibreAim curves" in SensitivityExport.padforge_xml(custom_record.settings), "the DS4Windows file approximates custom curves and says so")
	var xml_path := export_receipt.get_slice(" to ", 1).path_join("LibreAim-Right-Stick.xml")
	var xml := XMLParser.new()
	check(xml.open(xml_path) == OK and "<RSOutputCurveMode>quadratic</RSOutputCurveMode>" in FileAccess.get_file_as_string(xml_path), "Precision emits a parseable DS4Windows right-stick curve profile")
	check(SensitivityExport.write_bundle(manual, xml_path).error != OK, "a blocked export destination reports failure")
	pad_button(0, JOY_BUTTON_A)
	await settle()
	check(current_scene.scene_file_path == global.MAIN_MENU_PATH, "save is available immediately with zero hits")
	check(saves.get_controller_rates() == Vector2(120, 60) and saves.get_controller_curve() == "precision", "save commits both axes and curve together")
	check(saves.settings.get_data("controls", "sensitivity_profile", {}).is_empty(), "tuning retires scores for the old settings")
	change_scene_to_file("res://modules/gameplay_manager/calibration/look_tuning.tscn")
	await settle()
	live = current_scene
	live.player.controller_device = 0
	live.look.yaw_slider.value = 135
	live.look.set_curve("linear", 1)
	live.look.set_curve("precision", 1)
	check(live.player.preview_vertical_curve == "precision" and saves.get_controller_vertical_curve() == "linear", "the up/down curve previews on its own without saving")
	var camera_y: Camera3D = live.player.get_node("Head/Camera3D")
	var pitch_before := camera_y.rotation.x
	set_axis(0, JOY_AXIS_RIGHT_Y, -0.6)
	live.player._process(0.25)
	set_axis(0, JOY_AXIS_RIGHT_Y, 0.0)
	check(is_equal_approx(rad_to_deg(camera_y.rotation.x - pitch_before), 60.0 * 0.25 * 0.25), "up/down uses its own curve (Precision quarters half tilt)")
	live.look.set_curve("linear", 1)
	live.look.yaw_slider.value = 120
	press_escape()
	await settle()
	check(current_scene.scene_file_path == global.MAIN_MENU_PATH, "restoring all settings makes Back exit without a prompt")
	var diag := Vector2(0.3, 0.4)
	check(Benchmark.response(diag, "precision").is_equal_approx(Vector2(0.09, 0.16)), "Precision squares each axis on its own, as PadForge does")
	check(Benchmark.response(Vector2(-0.5, 0.0), "precision").is_equal_approx(Vector2(-0.25, 0.0)) and Benchmark.response(diag, "linear") == diag, "per-axis curve keeps each axis's sign; Linear passes through")
	check(Benchmark.scale_rates(Vector2(120, 60), 180) == Vector2(180, 90), "optional comparison preserves vertical-to-horizontal ratio")
	print("90 deg/s pitch at full stick: 22.50 degrees in 0.25s; 180 deg/s yaw at half travel: %.2f Linear, %.2f Precision" % [linear_turn, precision_turn])

## A second engine process starts directly from the saved recommendation.
func verify_reload() -> void:
	var saves = root.get_node("SaveManager")
	var global = root.get_node("Global")
	check(saves.get_controller_rates() == Vector2(120, 60) and saves.get_controller_curve() == "precision",
		"chosen axes and stick curve survive a full restart")
	global.current_scenario = global.scenarios["random"]
	change_scene_to_file(global.GAMEPLAY_MANAGER_PATH)
	await settle()
	var player = current_scene._scenario.get_player()
	var applied_turn := quarter_second_turn(player, 12)
	check(is_equal_approx(quarter_second_turn(player, 12, 0.6), 7.5), "Play uses the saved curve after restart")
	check(is_zero_approx(quarter_second_turn(player, 12, 1.0, JOY_AXIS_LEFT_X)), "left stick cannot aim in Play")
	set_axis(12, JOY_AXIS_RIGHT_Y, -1.0)
	check(player._get_movement_input().is_zero_approx(), "aiming leaves movement centered")
	set_axis(12, JOY_AXIS_RIGHT_Y, 0.0)
	set_axis(12, JOY_AXIS_LEFT_Y, -1.0)
	check(player._get_movement_input().is_equal_approx(Vector2.UP), "left stick moves forward")
	set_axis(12, JOY_AXIS_RIGHT_X, 1.0)
	check(player._get_controller_look().is_equal_approx(Vector2.RIGHT) and player._get_movement_input().is_equal_approx(Vector2.UP), "the right stick can aim independently while the left stick moves")
	set_axis(12, JOY_AXIS_RIGHT_X, 0.0)
	set_axis(12, JOY_AXIS_LEFT_Y, 0.0)
	set_axis(12, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	set_axis(12, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	check(not current_scene._timer.is_stopped(), "RT fires the first shot and starts normal Play")
	check(is_equal_approx(applied_turn, 30.0), "reloaded 120 degrees/s recommendation turns 30 degrees in Play")
	print("Applied recommendation in Play: %.2f degrees in 0.25 s" % applied_turn)
	var controls = current_scene.find_child("ControllerSpeed", true, false)
	check(controls is HSlider, "pause settings expose the saved controller speed")
	if controls is HSlider:
		check(is_equal_approx(controls.value, 120.0), "Controls displays the applied benchmark winner")
		controls.value = 60.0
		var manual_turn := quarter_second_turn(player, 12)
		check(is_equal_approx(manual_turn, 15.0), "editing Controls changes the existing player's turn rate")
		print("Manual setting in Play: %.2f degrees in 0.25 s" % manual_turn)
		saves.settings.load_data()
		check(saves.settings.get_data("controls", "controller_sensitivity") == 60.0, "manual Controls value survives reload")
		check(saves.settings.get_data("controls", "sensitivity_profile", {}).is_empty(), "manual change clears superseded recommendation metadata")
		var calibrated := Vector2(119.9375, 62.0625)
		saves.save_controller_look(calibrated, "linear")
		var look = controls.get_parent()
		check(look.rates() == calibrated, "the sliders preserve calibration precision beyond the displayed tenths")
		controls.value = 150.0
		check(saves.get_controller_rates() == Vector2(150.0, calibrated.y), "editing horizontal speed leaves the saved vertical speed exact")
		look.pitch_slider.value = 80.0
		check(saves.get_controller_rates() == Vector2(150.0, 80.0), "both sliders still save deliberate edits")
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
	unload_current_scene()
	await settle()
	print("SENSITIVITY RELOAD TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)
