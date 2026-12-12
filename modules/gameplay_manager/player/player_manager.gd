class_name PlayerManager
extends CharacterBody3D
## First person character controller

const DeadzoneBenchmark = preload("res://modules/gameplay_manager/calibration/deadzone_benchmark.gd")

signal shooted ## When player shoots
signal missed ## When player mises a shot

const SHOOT_COOLDOWN: float = 0.1
const LOOK_ACTIONS: Array[String] = ["look_left", "look_right", "look_up", "look_down"]
const MOVE_ACTIONS: Array[String] = ["move_left", "move_right", "move_forward", "move_back"]
const MAX_CAMERA_ANGLE: int = 89 ## Max vertical angle of the camera

@export var bullet_hole_scene: PackedScene

@onready var _camera: Camera3D = $Head/Camera3D
@onready var _raycast: RayCast3D = $Head/Camera3D/RayCast3D

var _current_shoot_cooldown: float
var _gravity_force: float = 20.0
var _jump_force: float = 8
var _current_jumps := 2
var _max_jumps := 2
var _mouse_sensitivity: float = 0.01
var _speed: int = 5
var _shoot_machinegun: bool = false
var _held_shoot_axes: Dictionary[Vector2i, bool] = {}
var _movement_enabled: bool = true
## Calibration uses one controller and a temporary speed, in degrees/second.
var controller_only: bool = false
var controller_device: int = -1
var _saved_rates := Vector2.ONE * 180.0
var _saved_curve := "linear"
var _saved_vertical_curve := "linear"
var preview_rates := Vector2.ZERO
## Temporary left/right and up/down curves (empty: the saved ones). An empty
## [member preview_vertical_curve] with a preview_curve set uses preview_curve
## for both axes.
var preview_curve := ""
var preview_vertical_curve := ""
var controller_sensitivity_override: float = -1.0
## Temporary deadzone profile for controller_only mode. When empty, the saved
## profile for that controller is used, as in normal Play.
var controller_deadzone_profile: Dictionary = {}
## curve calculation
var curve_recording_enabled: bool = false
var curve_samples: Array[Dictionary] = []
var _curve_recording_start_usec: int = 0
## Seconds of play since recording started (pauses excluded)
var _curve_recording_clock: float = 0.0

func _ready() -> void:
	_camera.fov = SaveManager.settings.get_data("video", "fov")
	_mouse_sensitivity = _get_mouse_sensitivity()
	_saved_rates = SaveManager.get_controller_rates()
	_saved_curve = SaveManager.get_controller_curve()
	_saved_vertical_curve = SaveManager.get_controller_vertical_curve()
	SaveManager.settings.data_updated.connect(_on_settings_data_updated)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)

func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if not connected:
		for key: Vector2i in _held_shoot_axes.keys():
			if key.x == device:
				_held_shoot_axes.erase(key)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_DISABLED:
		_held_shoot_axes.clear()

func _input(event: InputEvent) -> void:
	if controller_only and (not (event is InputEventJoypadButton or event is InputEventJoypadMotion) or event.device != controller_device):
		return
	if event is InputEventMouseMotion:
		rotate_y(-event.screen_relative.x * _mouse_sensitivity)
		_rotate_camera(-event.screen_relative.y * _mouse_sensitivity)
	if not _shoot_machinegun and _single_shot_pressed(event):
		_shoot(1)
	if event.is_action_pressed("jump") and _movement_enabled:
		_jump()

func _single_shot_pressed(event: InputEvent) -> bool:
	if not event is InputEventJoypadMotion:
		return event.is_action_pressed("shoot")
	if not event.is_action("shoot"):
		return false
	# A trigger sends many motion events per squeeze. Rearm below the press
	# threshold so a gradual pull or jitter counts as a single attempt.
	var key := Vector2i(event.device, event.axis)
	var threshold := InputMap.action_get_deadzone("shoot")
	if absf(event.axis_value) <= threshold * 0.6:
		_held_shoot_axes.erase(key)
	elif event.is_action_pressed("shoot", false, true) and not _held_shoot_axes.has(key):
		_held_shoot_axes[key] = true
		return true
	return false

func _process(delta: float) -> void:
	if _shoot_machinegun == true:
		_current_shoot_cooldown += delta
		if _current_shoot_cooldown > SHOOT_COOLDOWN:
			if Input.is_action_pressed("shoot"):
				_shoot(SHOOT_COOLDOWN)
				_current_shoot_cooldown = 0
	
	_handle_joypad_rotation(delta)

func _physics_process(delta: float) -> void:
	if !_movement_enabled:
		return
	
	if !is_on_floor():
		velocity.y -= _gravity_force * delta
	else:
		_current_jumps = _max_jumps
	
	var input := _get_movement_input()
	
	var movement_velocity := Vector3(input.x, 0, input.y) * _speed
	movement_velocity = transform.basis * movement_velocity
	
	velocity.x = lerp(velocity.x, movement_velocity.x, delta * 10)
	velocity.z = lerp(velocity.z, movement_velocity.z, delta * 10)
	
	move_and_slide()

func initialize(player_settings: Dictionary) -> void:
	_movement_enabled = player_settings.get("movement_enabled", _movement_enabled)
	_speed = player_settings.get("speed", _speed)
	_jump_force = player_settings.get("jump_force", _jump_force)
	_gravity_force = player_settings.get("gravity_force", _gravity_force)
	_speed = player_settings.get("speed", _speed)
	_max_jumps = player_settings.get("max_jumps", _max_jumps)
	_shoot_machinegun = player_settings.get("shoot_machinegun", _shoot_machinegun)

func _on_settings_data_updated(category: String, id: String, value: Variant) -> void:
	if category == "video" and id == "fov":
		_camera.fov = value
	if category == "controls" and id in ["sensitivity", "sensitivity_game", "sensitivity_game_value"]:
		_mouse_sensitivity = _get_mouse_sensitivity()

	if category == "controls" and id in ["controller_sensitivity", "controller_vertical_sensitivity", "controller_response_curve", "controller_vertical_response_curve"]:
		_saved_rates = SaveManager.get_controller_rates()
		_saved_curve = SaveManager.get_controller_curve()
		_saved_vertical_curve = SaveManager.get_controller_vertical_curve()

func _get_mouse_sensitivity() -> float:
	var user_sensitivity: float = SaveManager.settings.get_data("controls", "sensitivity")
	var conversion_sensitivity: float = SaveManager.settings.get_data("controls", "sensitivity_game_value")
	return user_sensitivity * conversion_sensitivity

func _handle_joypad_rotation(delta: float) -> void:
	var curve := _saved_curve if preview_curve.is_empty() else preview_curve
	var vertical_curve := _saved_vertical_curve if preview_curve.is_empty() else preview_vertical_curve
	var look := _get_controller_look()
	var joypad_dir := SaveManager.Sensitivity.response(look, curve, vertical_curve)
	var rates := preview_rates if preview_rates != Vector2.ZERO else _saved_rates
	if controller_sensitivity_override > 0:
		rates = SaveManager.Sensitivity.scale_rates(rates, controller_sensitivity_override)

	var yaw_before := rotation.y
	var pitch_before := _camera.rotation.x

	if joypad_dir.length() > 0:
		rotate_y(-joypad_dir.x * deg_to_rad(rates.x) * delta)
		_rotate_camera(-joypad_dir.y * deg_to_rad(rates.y) * delta)

	if curve_recording_enabled and controller_only:
		var raw_input := _read_controller_stick(controller_device)
		_curve_recording_clock += delta

		curve_samples.append({
			"time": float(Time.get_ticks_usec() - _curve_recording_start_usec) / 1000000.0,
			"play_time": _curve_recording_clock,
			"delta": delta,
			"raw_x": raw_input.x,
			"raw_y": raw_input.y,
			"look_x": look.x,
			"look_y": look.y,
			"processed_x": joypad_dir.x,
			"processed_y": joypad_dir.y,
			"yaw_before": yaw_before,
			"yaw_after": rotation.y,
			"pitch_before": pitch_before,
			"pitch_after": _camera.rotation.x,
			"sensitivity": rates.x,
			"vertical_sensitivity": rates.y,
			"response_curve": curve,
			"vertical_response_curve": vertical_curve if not vertical_curve.is_empty() else curve
		})

## Right-stick aim, through its physical stick's saved calibration
func _get_controller_look() -> Vector2:
	if controller_only:
		var raw := _read_controller_stick(controller_device)
		var profile := controller_deadzone_profile
		if profile.is_empty():
			# Calibration trials (e.g. sensitivity) aim like normal Play, so a
			# drifting stick doesn't spoil them
			var saved: Variant = _get_saved_deadzone_profile()
			if saved is Dictionary and not saved.is_empty() and _get_controller_devices().has(controller_device) \
					and DeadzoneBenchmark.is_compatible(saved, _get_controller_guid(controller_device)):
				profile = saved
		if profile.is_empty():
			return _apply_default_look_deadzone(raw)
		return DeadzoneBenchmark.apply(raw, profile.get("right_stick"))
	# Preserve existing input mappings when there is no applicable calibration.
	if not _uses_default_look_bindings():
		return Input.get_vector("look_left", "look_right", "look_up", "look_down")
	var calibrated: Variant = _get_calibrated_stick("right", LOOK_ACTIONS)
	if calibrated == null:
		return Input.get_vector("look_left", "look_right", "look_up", "look_down")
	return calibrated

## Left-stick movement, through its physical stick's saved calibration.
## Keys keep working alongside the stick.
func _get_movement_input() -> Vector2:
	var fallback := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if controller_only or not _uses_default_stick_bindings(MOVE_ACTIONS, JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, true):
		return fallback
	var calibrated: Variant = _get_calibrated_stick("left", MOVE_ACTIONS)
	if calibrated == null:
		return fallback
	return (_get_key_vector(MOVE_ACTIONS) + calibrated).limit_length(1.0)

## Strongest direction of one stick across connected controllers, each through
## its own curve. Null when no connected controller has a saved calibration.
func _get_calibrated_stick(stick: String, actions: Array[String]) -> Variant:
	var saved: Variant = _get_saved_deadzone_profile()
	var devices := _get_controller_devices()
	var has_matching_controller := false
	for device in devices:
		if DeadzoneBenchmark.is_compatible(saved, _get_controller_guid(device)):
			has_matching_controller = true
			break
	if not has_matching_controller:
		return null
	var strongest := Vector2.ZERO
	for device in devices:
		var raw := _read_controller_stick(device) if stick == "right" else _read_controller_left_stick(device)
		var direction := DeadzoneBenchmark.apply(raw, saved.get(stick + "_stick")) \
			if DeadzoneBenchmark.is_compatible(saved, _get_controller_guid(device)) \
			else _apply_action_deadzone(raw, actions)
		# Keep controllers independent instead of mixing axes from different pads.
		if direction.length_squared() > strongest.length_squared():
			strongest = direction
	return strongest

func _get_saved_deadzone_profile() -> Variant:
	return SaveManager.settings.get_data("controls", "controller_deadzone_profile", {})

func _get_controller_devices() -> Array[int]:
	return Input.get_connected_joypads()

func _get_controller_guid(device: int) -> String:
	return Input.get_joy_guid(device)

func _read_controller_stick(device: int) -> Vector2:
	return DeadzoneBenchmark.read_stick(device)

func _read_controller_left_stick(device: int) -> Vector2:
	return DeadzoneBenchmark.read_left_stick(device)

func _uses_default_look_bindings() -> bool:
	return _uses_default_stick_bindings(LOOK_ACTIONS, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, false)

## True if each action (left, right, up, down) is bound to its usual stick
## axis on any controller. With [param allow_keys], keys and mouse buttons may
## be bound too.
func _uses_default_stick_bindings(actions: Array[String], axis_x: JoyAxis, axis_y: JoyAxis, allow_keys: bool) -> bool:
	for i in actions.size():
		var stick_events := 0
		for event in InputMap.action_get_events(actions[i]):
			if event is InputEventJoypadMotion:
				var axis := axis_x if i < 2 else axis_y
				var direction := -1.0 if i % 2 == 0 else 1.0
				if event.device != -1 or event.axis != axis or event.axis_value != direction:
					return false
				stick_events += 1
			elif not allow_keys or not (event is InputEventKey or event is InputEventMouseButton):
				return false
		if stick_events != 1:
			return false
	return true

## Direction from the keys bound to (left, right, up, down) actions
func _get_key_vector(actions: Array[String]) -> Vector2:
	var pressed: Array[float] = []
	for action in actions:
		var down := false
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				down = down or (event.physical_keycode != KEY_NONE and Input.is_physical_key_pressed(event.physical_keycode)) \
					or (event.keycode != KEY_NONE and Input.is_key_pressed(event.keycode))
			elif event is InputEventMouseButton:
				down = down or Input.is_mouse_button_pressed(event.button_index)
		pressed.append(1.0 if down else 0.0)
	return Vector2(pressed[1] - pressed[0], pressed[3] - pressed[2]).limit_length(1.0)

func _apply_default_look_deadzone(raw: Vector2) -> Vector2:
	return _apply_action_deadzone(raw, LOOK_ACTIONS)

## The project's own radial deadzone for these actions
func _apply_action_deadzone(raw: Vector2, actions: Array[String]) -> Vector2:
	var deadzone := 0.0
	for action in actions:
		deadzone += InputMap.action_get_deadzone(action) / actions.size()
	if not raw.is_finite() or raw.length() <= deadzone:
		return Vector2.ZERO
	return raw.normalized() * clampf((raw.length() - deadzone) / maxf(1.0 - deadzone, 0.001), 0.0, 1.0)

## Controller turn speed is independent of the mouse's per-pixel sensitivity.
func get_controller_sensitivity() -> float:
	return SaveManager.get_controller_sensitivity()

func _rotate_camera(amount: float) -> void:
	_camera.rotate_x(amount)
	_camera.rotation.x = clamp(
		_camera.rotation.x,
		deg_to_rad(-MAX_CAMERA_ANGLE),
		deg_to_rad(MAX_CAMERA_ANGLE)
	)

func _jump() -> void:
	if _current_jumps > 0:
		_current_jumps -= 1
		velocity.y = _jump_force

func _shoot(damage: float) -> void:
	shooted.emit()
	_raycast.force_raycast_update()
	if _raycast.is_colliding():
		var target = _raycast.get_collider()
		if target != null:
			_create_bullet_hole(target)
			if target is Area3D:
				if target.is_in_group("Target"):
					_get_hitbox_shot(target).hit(damage)
					return
	missed.emit()

## The hitbox a shot counts for. If the hitbox the ray reached has a smaller
## one inside it (inner_hitbox, e.g. a critical area), look past the outer one
## along the same line: when the shot passes through the inner one too, it
## counts for the inner one.
func _get_hitbox_shot(hitbox: Area3D) -> Area3D:
	var inner = hitbox.get("inner_hitbox")
	if inner == null:
		return hitbox
	_raycast.add_exception(hitbox)
	_raycast.force_raycast_update()
	var passes_through_inner: bool = _raycast.get_collider() == inner
	_raycast.remove_exception(hitbox)
	return inner if passes_through_inner else hitbox

func _create_bullet_hole(target: Node3D) -> void:
	var bullet_hole_instance = bullet_hole_scene.instantiate()
	
	target.add_child(bullet_hole_instance)
	bullet_hole_instance.global_transform.origin = _raycast.get_collision_point() + _raycast.get_collision_normal() * 0.01
	
	if abs(_raycast.get_collision_normal().dot(Vector3.FORWARD)) != 1:
		bullet_hole_instance.look_at(
			bullet_hole_instance.global_position + _raycast.get_collision_normal(),
			Vector3.FORWARD
		)

## Starts collecting joystick response measurements.
func start_curve_recording() -> void:
	curve_samples.clear()
	_curve_recording_start_usec = Time.get_ticks_usec()
	_curve_recording_clock = 0.0
	curve_recording_enabled = true


## Stops collecting measurements and returns the recorded samples.
func stop_curve_recording() -> Array[Dictionary]:
	curve_recording_enabled = false
	return curve_samples.duplicate(true)		
