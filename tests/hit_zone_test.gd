extends SceneTree
## Critical / general hit areas. Aims the real player camera at chosen spots on
## each target and fires through the player's own input handler, then checks
## which area was reported and what the end screens show.
## Run against a disposable user-data directory; never a player's normal saves.

# Loaded at run time: these scripts use autoloads, which don't exist yet when
# a --script test is compiled
var SphereScript: Script
var TargetScript: Script
var ShapeManagerScript: Script

var failures: int = 0
var checks: int = 0
var zones: Array[StringName] = []
var hits: int = 0
var misses: int = 0
var destroyed: int = 0
var scenario_finished: bool = false

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + message)

func settle(frames: int = 3) -> void:
	for i in range(frames):
		await physics_frame
		await process_frame

func run() -> void:
	var global = root.get_node("Global")
	SphereScript = load("res://modules/gameplay_manager/target/shape/sphere/target_shape_sphere.gd")
	TargetScript = load("res://modules/gameplay_manager/target/target.gd")
	ShapeManagerScript = load("res://modules/gameplay_manager/target/shape/target_shape_manager.gd")
	check(ShapeManagerScript.is_sphere(Vector2(2, 1)), "default Play size is a round target")
	check(ShapeManagerScript.is_sphere(Vector2(1, 0.5)), "horizontal size is a round target")
	check(ShapeManagerScript.is_sphere(Vector2(0.5, 1)), "aim test size is a round target")
	check(not ShapeManagerScript.is_sphere(Vector2(1, 4)), "tracking pillar stays a capsule")

	for id in ["random", "horizontal", "moving"]:
		await play_round(global, global.scenarios[id], id)
	await tracking_round(global)
	await aim_test_round(global)
	await sensitivity_rounds(global)
	print("HIT ZONE TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

## Loads a scenario through the normal gameplay manager and listens to it
func load_round(global, scenario: Dictionary) -> Node:
	global.current_scenario = scenario
	change_scene_to_file(global.GAMEPLAY_MANAGER_PATH)
	await settle()
	var manager: Node = current_scene
	zones.clear()
	hits = 0
	misses = 0
	destroyed = 0
	manager._scenario.target_zone_hitted.connect(func(zone: StringName) -> void: zones.append(zone))
	manager._scenario.target_hitted.connect(func() -> void: hits += 1)
	manager._scenario.target_destroyed.connect(func() -> void: destroyed += 1)
	manager._scenario.get_player().missed.connect(func() -> void: misses += 1)
	return manager

func round_targets() -> Array:
	var found := []
	for node in current_scene.find_children("*", "CharacterBody3D", true, false):
		if node.get_script() == TargetScript and not node.is_queued_for_deletion():
			found.append(node)
	return found

## The target's two-sphere shape, or null for other shapes
func sphere_of(target: Node) -> Node:
	var shape: Node = target._target_shape_manager._this_shape
	return shape if shape.get_script() == SphereScript else null

## Turns the player so the crosshair points at [param point]
func aim_at(player: Node3D, point: Vector3) -> void:
	var camera: Camera3D = player.get_node("Head/Camera3D")
	var direction := (point - camera.global_position).normalized()
	player.global_rotation.y = atan2(-direction.x, -direction.z)
	camera.rotation.x = asin(clampf(direction.y, -1.0, 1.0))
	player.get_node("Head").rotation.x = 0.0
	# The camera may sit inside a rotated head; correct any leftover error
	var forward := -camera.global_transform.basis.z
	if forward.angle_to(direction) > 0.0005:
		camera.look_at(point)

func shoot(player: Node3D) -> void:
	if player.controller_only:
		# Calibration rounds only listen to the selected controller, which
		# fires with a full right-trigger pull (released again to rearm)
		for strength in [1.0, 0.0]:
			var trigger := InputEventJoypadMotion.new()
			trigger.device = player.controller_device
			trigger.axis = JOY_AXIS_TRIGGER_RIGHT
			trigger.axis_value = strength
			player._input(trigger)
		return
	var event := InputEventAction.new()
	event.action = &"shoot"
	event.pressed = true
	player._input(event)

## A unit vector at right angles to the line of sight
func side(camera_position: Vector3, center: Vector3, angle: float) -> Vector3:
	var view := (center - camera_position).normalized()
	var right := view.cross(Vector3.UP).normalized()
	var up := right.cross(view).normalized()
	return right * cos(angle) + up * sin(angle)

## Fires one shot at a spot described relative to the target and returns the
## zone that was reported ("" for a miss)
func shot_at(player: Node3D, target: Node, kind: String, angle: float) -> StringName:
	var sphere: Node3D = sphere_of(target)
	var camera: Camera3D = player.get_node("Head/Camera3D")
	var critical_center: Vector3 = sphere._critical_hitbox.global_position
	var center: Vector3 = sphere.global_position
	var point: Vector3
	match kind:
		"critical_center":
			point = critical_center
		"critical_inner":
			point = critical_center + side(camera.global_position, critical_center, angle) * sphere.critical_radius * 0.75
		"general_ring":
			point = center + side(camera.global_position, center, angle) * (sphere.critical_radius * 1.25 + sphere.general_radius * 0.15)
		"general_edge":
			point = center + side(camera.global_position, center, angle) * sphere.general_radius * 0.88
		"miss":
			point = center + side(camera.global_position, center, angle) * sphere.general_radius * 1.3
	var before := zones.size()
	var hits_before := hits
	aim_at(player, point)
	shoot(player)
	var zone: StringName = zones[before] if zones.size() > before else &""
	check(zones.size() - before <= 1, "one shot reports at most one area")
	check((hits - hits_before) == (zones.size() - before), "every reported area is also a counted hit")
	return zone

func play_round(global, scenario: Dictionary, id: String) -> void:
	var manager: Node = await load_round(global, scenario)
	var player: Node3D = manager._scenario.get_player()
	var targets := round_targets()
	check(not targets.is_empty(), id + ": targets spawn")
	for target in targets:
		var sphere: Node3D = sphere_of(target)
		check(sphere != null, id + ": round target uses the two-sphere shape")
		if sphere:
			check(sphere._critical_mesh.visible and sphere._mesh_instance.visible, id + ": both spheres are drawn")
			check(sphere.critical_radius < sphere.general_radius, id + ": critical sphere is the smaller one")
			var critical_position: Vector3 = sphere._critical_hitbox.global_position
			var critical_mesh_position: Vector3 = sphere._critical_mesh.global_position
			check(critical_position.is_equal_approx(sphere.global_position) and critical_mesh_position.is_equal_approx(sphere.global_position), id + ": both spheres share one center")
			check(sphere._critical_mesh.sorting_offset > sphere._mesh_instance.sorting_offset, id + ": critical sphere is drawn over the general one")
			check(sphere._general_hitbox.inner_hitbox == sphere._critical_hitbox, id + ": general area knows the critical area inside it")
	var expected := {&"critical": 0, &"general": 0}
	var plan := [
		["critical_center", &"critical"], ["general_ring", &"general"], ["critical_inner", &"critical"],
		["general_edge", &"general"], ["miss", &""], ["critical_inner", &"critical"],
		["general_ring", &"general"], ["general_edge", &"general"], ["critical_center", &"critical"],
	]
	var step := 0
	for move in [Vector3.ZERO, Vector3(3, 0, 0), Vector3(-4, 0, 1.5)]:
		# Shots from different positions and angles
		player.global_position += move
		await settle(2)
		for entry in plan:
			var targets_now := round_targets()
			if targets_now.is_empty():
				await settle()
				targets_now = round_targets()
			var target: Node = targets_now[step % targets_now.size()]
			var angle := step * 2.399 # golden angle: spots all around the target
			var zone := shot_at(player, target, entry[0], angle)
			check(zone == entry[1], "%s: %s shot (moved %s) reported '%s', expected '%s'" % [id, entry[0], move, zone, entry[1]])
			if entry[1] != &"":
				expected[entry[1]] += 1
			step += 1
			await settle(2)
	check(misses >= 3, id + ": shots outside the target count as misses")
	check(destroyed == expected[&"critical"] + expected[&"general"], id + ": every hit still destroys the target")
	check(manager._critical_hits == expected[&"critical"] and manager._general_hits == expected[&"general"], id + ": gameplay manager tallies both areas")
	manager._on_timer_timeout()
	await settle()
	var end_ui: Node = manager.get_node("EndGameUI")
	check(end_ui.get_node("%CriticalHits").visible and end_ui.get_node("%GeneralHits").visible, id + ": end screen shows both scores")
	var total: int = expected[&"critical"] + expected[&"general"]
	check(end_ui.get_node("%CriticalHits/Value").text == "%d  (%d%%)" % [expected[&"critical"], roundi(100.0 * expected[&"critical"] / total)], id + ": critical score text")
	check(end_ui.get_node("%GeneralHits/Value").text.begins_with(str(expected[&"general"]) + " "), id + ": general score text")

func tracking_round(global) -> void:
	var manager: Node = await load_round(global, global.scenarios["tracking"])
	for target in round_targets():
		check(sphere_of(target) == null, "tracking: pillar target keeps its capsule shape")
	manager._on_timer_timeout()
	await settle()
	var end_ui: Node = manager.get_node("EndGameUI")
	check(not end_ui.get_node("%CriticalHits").visible and not end_ui.get_node("%GeneralHits").visible, "tracking: no area scores when targets have no areas")

## Controller Aim Test: all three stages, targets anywhere on screen
func aim_test_round(global) -> void:
	var manager: Node = await load_round(global, global.calibrations["aim_test"])
	var player: Node3D = manager._scenario.get_player()
	var spawner = manager._scenario.get_node("CalibrationTargetSpawner")
	var expected := {&"critical": 0, &"general": 0}
	var shots := 0
	scenario_finished = false
	# (a member variable: lambdas capture locals by value)
	manager._scenario.finished.connect(func() -> void: scenario_finished = true)
	var waits := 0
	while not scenario_finished and shots < 120 and waits < 200:
		var targets := round_targets()
		if targets.is_empty():
			waits += 1
			await settle()
			continue
		var kind: String = ["critical_center", "general_ring", "critical_inner", "general_edge"][shots % 4]
		var want: StringName = &"critical" if kind.begins_with("critical") else &"general"
		var zone := shot_at(player, targets[0], kind, shots * 2.399)
		check(zone == want, "aim test stage %d: %s shot reported '%s'" % [spawner._stage_index + 1, kind, zone])
		if zone != &"":
			expected[zone] += 1
		shots += 1
		await settle(2)
	check(scenario_finished, "aim test: all three stages complete")
	await settle()
	check(manager._critical_hits == expected[&"critical"] and manager._general_hits == expected[&"general"], "aim test: both areas tallied")
	var end_ui: Node = manager.get_node("EndGameUI")
	check(end_ui.visible, "aim test: end screen opens")
	check(end_ui.get_node("%CriticalHits").visible and end_ui.get_node("%CriticalHits/Value").text.begins_with(str(expected[&"critical"]) + " "), "aim test: critical score on end screen")
	check(end_ui.get_node("%GeneralHits").visible and end_ui.get_node("%GeneralHits/Value").text.begins_with(str(expected[&"general"]) + " "), "aim test: general score on end screen")

## Sensitivity calibration: real trigger pulls at each round's targets
## (including turns behind the player), then the check table, the round
## results and the export keep both areas apart
func sensitivity_rounds(global) -> void:
	var saves = root.get_node("SaveManager")
	saves.settings.set_data("controls", "controller_sensitivity", 100.0)
	global.current_scenario = global.scenarios["random"]
	var Flow: Script = load("res://modules/gameplay_manager/calibration/sensitivity_calibration.gd")
	var flow = load("res://tests/simulated_sensitivity_calibration.gd").new()
	root.add_child(flow)
	current_scene.queue_free()
	current_scene = flow
	await settle()
	flow._device = 12
	flow._device_guid = "hit-zone-test"
	flow._start_calibration()
	var expected_rounds: Array[Dictionary] = []
	var rounds := 0
	while flow._phase in [Flow.Phase.RUNNING, Flow.Phase.BRIEFING] and rounds < 60:
		if flow._phase == Flow.Phase.BRIEFING:
			flow._continue()
		await settle()
		zones.clear()
		hits = 0
		flow._scenario.target_zone_hitted.connect(func(zone: StringName) -> void: zones.append(zone))
		flow._scenario.target_hitted.connect(func() -> void: hits += 1)
		var counts := {&"critical": 0, &"general": 0}
		var round_index: int = flow._index
		var total: int = flow._round.targets.size()
		var warmup: bool = flow._round.step == Flow.Step.WARMUP
		var shots := 0
		var waits := 0
		while flow._phase == Flow.Phase.RUNNING and flow._index == round_index and flow._round_active and shots < total + 4 and waits < 100:
			var targets := round_targets()
			if targets.is_empty():
				waits += 1
				await settle()
				continue
			# Each round gets its own mix, so the rounds can be told apart
			var critical_shot: bool = (shots + rounds) % 3 != 2
			var kind := "critical_inner" if critical_shot else "general_ring"
			var zone := shot_at(flow._player, targets[0], kind, shots * 2.399)
			check(zone == (&"critical" if critical_shot else &"general"), "calibration round %d: %s shot reported '%s'" % [rounds + 1, kind, zone])
			if zone != &"":
				counts[zone] += 1
			shots += 1
			await settle(2)
		check(shots == total, "calibration round %d: every trigger pull on a target was a hit (%d of %d)" % [rounds + 1, shots, total])
		if not warmup:
			expected_rounds.append({"critical": counts[&"critical"], "general": counts[&"general"]})
		rounds += 1
	check(flow._phase == Flow.Phase.RESULTS, "calibration: flow reaches results")
	check(flow._search_results.size() == expected_rounds.size() and rounds >= 8, "calibration: every scored round measured (%d)" % flow._search_results.size())
	for i in range(mini(flow._search_results.size(), expected_rounds.size())):
		var result: Dictionary = flow._search_results[i]
		check(result.has("critical_hits") and result.has("general_hits"), "calibration: round result keeps both hit counts")
		check(int(result.get("critical_hits", -1)) == expected_rounds[i].critical and int(result.get("general_hits", -1)) == expected_rounds[i].general, "calibration: round %d counts %d/%d, expected %d/%d" % [i + 1, int(result.get("critical_hits", -1)), int(result.get("general_hits", -1)), expected_rounds[i].critical, expected_rounds[i].general])
		check(int(result.get("critical_hits", 0)) + int(result.get("general_hits", 0)) == int(result.hits), "calibration: areas add up to the round's hits")
	# The rounds table keeps the two areas apart for every round
	var grid: GridContainer = flow._body.find_children("*", "GridContainer", true, false).back()
	var cells := []
	for cell in grid.get_children():
		cells.append(cell.text)
	check(cells.has("Critical / General"), "calibration: rounds table has a Critical / General column")
	var column: int = cells.find("Critical / General")
	for i in range(mini(expected_rounds.size(), cells.size() / grid.columns - 1)):
		check(cells[(i + 1) * grid.columns + column] == "%d / %d" % [expected_rounds[i].critical, expected_rounds[i].general], "calibration: round %d shows its critical and general hits" % (i + 1))
	# Export is off every screen for now; its logic is kept
	flow._export_results()
	var receipts: Array = flow._body.find_children("*", "Label", true, false).filter(func(l): return l.text.begins_with("Exported "))
	check(not receipts.is_empty(), "calibration: results export")
	if not receipts.is_empty():
		var folder: String = receipts[0].text.get_slice(" to ", 1).strip_edges()
		var exported = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("sensitivity.json")))
		check(exported is Dictionary and exported.calibration.search.size() == expected_rounds.size(), "calibration: export has every round")
		if exported is Dictionary:
			for i in range(mini(exported.calibration.search.size(), expected_rounds.size())):
				var row: Dictionary = exported.calibration.search[i]
				check(int(row.get("critical_hits", -1)) == expected_rounds[i].critical and int(row.get("general_hits", -1)) == expected_rounds[i].general, "calibration: exported round %d keeps both hit counts" % (i + 1))
	flow._clear_round()
	flow.queue_free()
	await settle()
