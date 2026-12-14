extends Node3D
## Shared by the controller calibrations (sensitivity_calibration.gd and
## aim_curve_calibration.gd): Jeremiah's round handling from the quick
## turn-speed comparison, grown to rounds of any length.
##
## A round plays the aim-test scenario (its targets are the reference, as in
## Play) with temporary speeds and curves on the selected controller only.
## The player's curve recording (Henry's start_curve_recording) follows every
## frame, and each target is noted as it appears, so curve_calculations.gd can
## read how it was aimed at. Rounds are scored with Benchmark.result.
##
## Subclasses plan rounds, react when one finishes (_round_finished) and draw
## their own setup and results screens.

const Benchmark = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")
const Curves = preload("res://modules/gameplay_manager/calibration/curve_calculations.gd")
## What the Controller Aim Test is called now that it fine-tunes the curve
const FINE_TUNE := "Fine-Tune Sensitivity"
const ResponseCurve = preload("res://modules/gameplay_manager/calibration/response_curve.gd")
const CurvePlot = preload("res://modules/gameplay_manager/calibration/look_curve_plot.gd")
const Stage = preload("res://modules/gameplay_manager/calibration/calibration_stage.gd")
const Crosshair = preload("res://modules/shared/crosshair.gd")
const AIM_SCENE = preload("res://assets/default_data/custom_resources/calibrations/aim_test/scenario.tscn")
const LOOK_TUNING_SCENE = preload("res://modules/gameplay_manager/calibration/look_tuning.tscn")
const ACCENT := Color("a8e6cf")
const VERTICAL_COLOR := Color("7fb7ff")
const MUTED := Color("8a9bab")
## Results: cards, and colours for speeds that went up or down
const CARD_COLOR := Color("223447")
const TURN_COLOR := Color("f2c879")
const FASTER_COLOR := Color("a8e6cf")
const SLOWER_COLOR := Color("f2c879")
const WARNING_COLOR := Color("f29e79")
const CUE_HOLD := 1.0
const CUE_FADE := 0.4
## Turn targets appear this many degrees to the left or right of the view
const TURN_ANGLE := Vector2(75, 165)
## Screenshots of the turn arrow for the briefings: appearing, shrinking, gone
const ARROW_PREVIEWS := [
	"res://assets/images/calibration/turn_arrow_1.png",
	"res://assets/images/calibration/turn_arrow_2.png",
	"res://assets/images/calibration/turn_arrow_3.png",
]

enum Phase { SETUP, BRIEFING, RUNNING, PAUSED, RESULTS, INTERRUPTED, TUNING }

var _phase: Phase = Phase.SETUP
var _previous_scenario: Dictionary
var _device: int = -1
var _device_name: String = ""
var _device_guid: String = ""
var _queue: Array[Dictionary] = []
## The round being played (an entry from _queue)
var _round: Dictionary = {}
## Rounds finished this run
var _index: int = 0
## Benchmark.result of each scored round
var _search_results: Array[Dictionary] = []
## Every round's curve recording, with its targets (see _finish_round)
var _curve_trial_samples: Array[Dictionary] = []
var _round_active: bool = false
var _elapsed: float = 0.0
var _shots: int = 0
var _hits: int = 0
var _skipped: int = 0
## Hits on the small critical area / the larger general area this round
var _critical_hits: int = 0
var _general_hits: int = 0
var _last_hit_time: float = 0.0
var _times: Array[float] = []
## The target being aimed at: when it appeared (sample index), where it is,
## and the sample index of each trigger pull
var _engagement: Dictionary = {}
var _engagements: Array[Dictionary] = []
var _target_elapsed: float = 0.0
var _scenario: Node3D
var _player: PlayerManager
var _spawner: CalibrationTargetSpawner
var _live_range: Node
var _canvas: CanvasLayer
var _screen: Control
var _panel: PanelContainer
var _body: VBoxContainer
var _scroll: ScrollContainer
## Where _label, _buttons, _table and the results pieces add to: _body, or a
## results page's hidden details
var _target: VBoxContainer
var _hud: Control
var _hud_panel: PanelContainer
var _hud_text: Label
var _round_cue: Label
var _turn_arrow: TurnArrow
## The target the arrow is guiding to, and how far away it was when the arrow
## appeared (degrees): the arrow shrinks from there to nothing
var _arrow_target: Node3D
var _arrow_from := 0.0
## The current target has been seen (or appeared in view): no arrow for it
var _arrow_done := false
var _device_picker: OptionButton
var _start_button: Button
var _status: Label

func _ready() -> void:
	_previous_scenario = Global.current_scenario.duplicate(true)
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	Input.joy_connection_changed.connect(_on_controller_changed)
	_build_ui()
	_show_setup()

func _exit_tree() -> void:
	Global.current_scenario = _previous_scenario
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

# --- To override -------------------------------------------------------------------

func _show_setup(_message: String = "") -> void:
	pass

## Called after each round with its entry in _curve_trial_samples
func _round_finished(_trial: Dictionary) -> void:
	_next()

## Text for the HUD while a round runs
func _hud_lines() -> String:
	return ""

## Plays the next queued round, if any
func _next() -> void:
	if not _queue.is_empty():
		_start_round()

# --- UI ----------------------------------------------------------------------------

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
	# Results can be taller than the window
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_screen.add_child(scroll)
	_scroll = scroll
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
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
	_hud_text.add_theme_font_size_override("font_size", 22)
	_hud_panel.add_child(_hud_text)
	var crosshair := Control.new()
	crosshair.name = "Crosshair"
	crosshair.set_script(Crosshair)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(crosshair)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_round_cue = _cue_label(22)
	_round_cue.offset_left = -300
	_round_cue.offset_right = 300
	_round_cue.offset_top = 58
	_round_cue.offset_bottom = 132
	# Points the way to a target that is out of view (turns)
	_turn_arrow = TurnArrow.new()
	_turn_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_turn_arrow)
	_turn_arrow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.hide()

func _cue_label(size: int) -> Label:
	var cue := Label.new()
	cue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cue.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cue.add_theme_font_size_override("font_size", size)
	cue.add_theme_stylebox_override("normal", _panel_style())
	cue.add_theme_color_override("font_color", ACCENT)
	_hud.add_child(cue)
	cue.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	cue.hide()
	return cue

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
	_target = _body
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
	_container().add_child(label)
	return label

func _container() -> VBoxContainer:
	return _target if is_instance_valid(_target) else _body

func _buttons() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_container().add_child(row)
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

## [param wrap_last]: a width for the last column, whose long text then wraps
## there rather than widening the page
func _table(columns: int, wrap_last := 0.0) -> GridContainer:
	var table := GridContainer.new()
	table.columns = columns
	table.set_meta("wrap_last", wrap_last)
	table.add_theme_constant_override("h_separation", 28)
	table.add_theme_constant_override("v_separation", 8)
	_container().add_child(table)
	return table

func _result_row(table: GridContainer, values: Array, color: Color = Color.WHITE) -> void:
	var wrap_last: float = table.get_meta("wrap_last", 0.0)
	for i in values.size():
		var cell := Label.new()
		cell.text = values[i]
		cell.add_theme_font_size_override("font_size", 20)
		cell.add_theme_color_override("font_color", color)
		if wrap_last > 0.0 and i == table.columns - 1:
			cell.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cell.custom_minimum_size.x = wrap_last
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		table.add_child(cell)

func _miss_text(misses: int) -> String:
	if misses == 0:
		return "no misses"
	return "%d %s" % [misses, "miss" if misses == 1 else "misses"]

## Both axes' curves against the saved ones, in °/s on a shared scale
func _curve_plots(rates: Vector2, curves: Array, saved_rates: Vector2, saved_curves: Array) -> void:
	var plots := HBoxContainer.new()
	plots.add_theme_constant_override("separation", 24)
	_container().add_child(plots)
	for axis in 2:
		var column := VBoxContainer.new()
		plots.add_child(column)
		var heading := Label.new()
		heading.text = ["Left / right", "Up / down"][axis]
		heading.add_theme_font_size_override("font_size", 20)
		column.add_child(heading)
		var plot := Control.new()
		plot.set_script(CurvePlot)
		plot.custom_minimum_size = Vector2(440, 200)
		column.add_child(plot)
		plot.show_speeds(curves[axis], rates[axis], saved_curves[axis], saved_rates[axis])
	_label("Stick travel (across) against speed (up). Green: new. Grey: before.", 18, MUTED)

# --- Results layout -----------------------------------------------------------------

## A row of cards, each {label, value, note, color}: the numbers that matter,
## readable at a glance
func _stat_cards(cards: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_container().add_child(row)
	for card: Dictionary in cards:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", _card_style(CARD_COLOR))
		row.add_child(panel)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		panel.add_child(box)
		box.add_child(_card_label(str(card.label).to_upper(), 16, MUTED))
		box.add_child(_card_label(str(card.value), 34, card.get("color", Color.WHITE)))
		if card.has("note"):
			box.add_child(_card_label(str(card.note), 17, Color(1, 1, 1, 0.75)))
	return row

## What the turn arrow looks like, in three screenshots, for a briefing before
## rounds with targets out of view
func _arrow_preview() -> void:
	var pictures: Array[Texture2D] = []
	for path: String in ARROW_PREVIEWS:
		var picture := _picture(path)
		if picture != null:
			pictures.append(picture)
	if not pictures.is_empty():
		_picture_row(pictures)
	_label("When a target appears out of view, an arrow will direct you towards it.", 20, MUTED)

## A row of pictures, framed
func _picture_row(pictures: Array[Texture2D]) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	_container().add_child(row)
	for texture in pictures:
		var frame := PanelContainer.new()
		var style := _card_style(CARD_COLOR)
		style.set_content_margin_all(0)
		style.set_border_width_all(2)
		style.border_color = Color(ACCENT, 0.35)
		style.set_corner_radius_all(4)
		frame.add_theme_stylebox_override("panel", style)
		row.add_child(frame)
		var picture := TextureRect.new()
		picture.texture = texture
		picture.custom_minimum_size = Vector2(288, 162)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.add_child(picture)

## A picture from the game's files: imported if it has been, read straight from
## the file if not (a run that hasn't imported new files yet), or null
static func _picture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	if FileAccess.file_exists(path):
		var image := Image.load_from_file(path)
		if image != null and not image.is_empty():
			return ImageTexture.create_from_image(image)
	return null

## The saved speeds and curves, on one line
func _saved_settings_line() -> Label:
	var rates := SaveManager.get_controller_rates()
	var curves := [Benchmark.curve_name(SaveManager.get_controller_curve()), Benchmark.curve_name(SaveManager.get_controller_vertical_curve())]
	var line := _label("Saved:   %d°/s left/right   •   %d°/s up/down   •   %s" % [roundi(rates.x), roundi(rates.y),
		("%s curve" % curves[0]) if curves[0] == curves[1] else ("%s / %s curves" % curves)], 22, ACCENT)
	line.autowrap_mode = TextServer.AUTOWRAP_OFF
	return line

## A highlighted line for something that needs attention
func _notice(text: String, color: Color = ACCENT) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := _card_style(Color(color, 0.12))
	style.border_width_left = 5
	style.border_color = color
	panel.add_theme_stylebox_override("panel", style)
	_container().add_child(panel)
	var label := _card_label(text, 20, Color.WHITE)
	label.custom_minimum_size.x = 860
	panel.add_child(label)
	return panel

## A results page's details: hidden until "Show all details" (added to
## [param row]) is pressed. Everything added until _end_details goes in.
func _begin_details(row: HBoxContainer) -> VBoxContainer:
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 18)
	details.hide()
	_body.add_child(details)
	var toggle := Button.new()
	toggle.text = "Show all details"
	toggle.custom_minimum_size = Vector2(0, 52)
	toggle.add_theme_font_size_override("font_size", 22)
	toggle.pressed.connect(func():
		details.visible = not details.visible
		toggle.text = "Hide details" if details.visible else "Show all details"
		if details.visible:
			_scroll_to(row))
	row.add_child(toggle)
	_target = details
	var line := HSeparator.new()
	line.add_theme_constant_override("separation", 12)
	details.add_child(line)
	return details

func _end_details() -> void:
	_target = _body

## Opening the details scrolls them into view, the buttons at the top
func _scroll_to(control: Control) -> void:
	await get_tree().process_frame
	if is_instance_valid(control):
		_scroll.scroll_vertical = int(control.global_position.y - _scroll.global_position.y) + _scroll.scroll_vertical - 24

## The right stick scrolls a tall screen: the details hold nothing to focus
func _scroll_with_stick(delta: float) -> void:
	var push := 0.0
	for device in Input.get_connected_joypads():
		var y := Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y)
		if absf(y) > absf(push):
			push = y
	if absf(push) > 0.2:
		_scroll.scroll_vertical += int(signf(push) * (absf(push) - 0.2) / 0.8 * 1400.0 * delta)

func _card_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(12)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 12
	style.content_margin_bottom = 14
	return style

func _card_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label

# --- Controller picker ---------------------------------------------------------------

func _add_device_picker() -> void:
	var row := _buttons()
	_device_picker = OptionButton.new()
	_device_picker.custom_minimum_size = Vector2(460, 48)
	_device_picker.add_theme_font_size_override("font_size", 22)
	row.add_child(_device_picker)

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
	if is_instance_valid(_start_button):
		_start_button.disabled = devices.is_empty()
	if devices.is_empty():
		_device_picker.add_item("Connect a controller to start", -1)
	if is_instance_valid(_status):
		_status.visible = not _status.text.is_empty()

## Takes the picked controller for the run; false if none is connected
func _pick_device() -> bool:
	if Input.get_connected_joypads().is_empty():
		_refresh_controllers()
		return false
	_device = _device_picker.get_selected_id()
	if not Input.get_connected_joypads().has(_device):
		return false
	_device_name = Input.get_joy_name(_device)
	_device_guid = Input.get_joy_guid(_device)
	return true

# --- Rounds --------------------------------------------------------------------------

func _new_round(step: int, rates: Vector2, curve: String, vertical_curve: String, targets: Array, round_seed: int, cue: String, setup: String = "") -> Dictionary:
	return {"step": step, "rates": rates, "curve": curve, "vertical_curve": vertical_curve,
		"targets": targets, "seed": round_seed, "cue": cue, "setup": setup}

func _start_round() -> void:
	if not _selected_controller_connected():
		_interrupt("Controller disconnected. Reconnect it and restart so the measurements stay consistent.")
		return
	_clear_round()
	_round = _queue.pop_front()
	Global.current_scenario = Global.calibrations["aim_test"].duplicate(true)
	_round_cue.text = _round.cue
	_round_cue.modulate.a = 1.0
	_round_cue.show()
	_scenario = AIM_SCENE.instantiate()
	# This flow supplies its own instructions, timer, and results.
	var old_hud := _scenario.get_node("CalibrationHUD")
	_scenario.remove_child(old_hud)
	old_hud.free()
	_spawner = _scenario.get_node("CalibrationTargetSpawner")
	_spawner.sequence_seed = int(_round.seed)
	_spawner.stages = _stages(_round.targets)
	_spawner.finished.connect(_on_finished)
	_spawner.target_spawned.connect(_on_target_spawned)
	_spawner.ui_areas_provider = _covered_areas
	_scenario.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_scenario)
	_scenario.initialize()
	_player = _scenario.get_player()
	_player.controller_only = true
	_player.controller_device = _device
	_player.preview_rates = _round.rates
	_player.preview_curve = _round.curve
	_player.preview_vertical_curve = _round.vertical_curve
	_player.start_curve_recording()
	_player.shooted.connect(_on_shot)
	_scenario.target_hitted.connect(_on_hit)
	_scenario.target_zone_hitted.connect(_on_zone_hit)
	_elapsed = 0
	_last_hit_time = 0
	_shots = 0
	_hits = 0
	_skipped = 0
	_critical_hits = 0
	_general_hits = 0
	_times.clear()
	_engagement = {}
	_engagements = []
	_target_elapsed = 0.0
	_phase = Phase.RUNNING
	_round_active = true
	_screen.hide()
	_hud.show()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_update_hud()

## One single-target stage per entry [kind, direction, radius (optional)],
## from the aim test's own stages (Jeremiah's larger minimum target size
## applies)
func _stages(targets: Array) -> Array[Stage]:
	var templates := {}
	for stage in _spawner.stages:
		templates[int(stage.zone)] = stage
	var zones := {Curves.WIDE: Stage.Zone.OUTER, Curves.MID: Stage.Zone.INTERMEDIATE, Curves.FINE: Stage.Zone.CENTER, Curves.TURN: Stage.Zone.OUTER}
	var stages: Array[Stage] = []
	for entry: Array in targets:
		var stage: Stage = templates[zones[entry[0]]].duplicate()
		stage.hits_required = 1
		stage.target_radius = maxf(stage.target_radius, stage.target_distance * Benchmark.TARGET_RADIUS_RATIO)
		stage.direction = entry[1] if entry.size() > 1 else Stage.Direction.ANY
		if entry.size() > 2:
			stage.target_radius = entry[2]
		if entry[0] == Curves.TURN:
			stage.turn_angle = TURN_ANGLE
			stage.min_distance_from_last = 0.0
		stage.set_meta("kind", entry[0])
		stages.append(stage)
	return stages

func _covered_areas() -> Array[Rect2]:
	var areas: Array[Rect2] = [_hud_panel.get_global_rect().grow(16)]
	if _round_cue.visible:
		areas.append(_round_cue.get_global_rect().grow(16))
	return areas

func _camera() -> Camera3D:
	return _player.get_node("Head/Camera3D") as Camera3D

func _on_target_spawned(target: Target) -> void:
	var stage: Stage = _spawner.stages[_spawner.get_stage_index()]
	var shape: Node = target._target_shape_manager._this_shape
	var radius: Variant = shape.get("general_radius")
	_engagement = {
		"kind": stage.get_meta("kind", Curves.WIDE), "direction": int(stage.direction),
		"start": _player.curve_samples.size(), "origin": _camera().global_position,
		"target": target.global_position, "radius": float(radius) if radius != null else stage.target_radius,
		"shots": [], "hit": false, "zone_hit": "",
	}
	_target_elapsed = 0.0

func _close_engagement(hit: bool) -> void:
	if _engagement.is_empty():
		return
	_engagement.end = _player.curve_samples.size()
	_engagement.hit = hit
	_engagements.append(_engagement)
	_engagement = {}

func _process(delta: float) -> void:
	if _phase != Phase.RUNNING and _screen.visible:
		_scroll_with_stick(delta)
	if _phase != Phase.RUNNING or not _round_active:
		return
	_elapsed += delta
	_target_elapsed += delta
	if not _engagement.is_empty() and _target_elapsed >= Curves.TARGET_TIMEOUT:
		_skipped += 1
		_close_engagement(false)
		_spawner.skip_target()
	_update_hud()
	_update_turn_arrow(delta)

func _update_hud() -> void:
	_round_cue.modulate.a = 1.0 - clampf((_elapsed - CUE_HOLD) / CUE_FADE, 0.0, 1.0)
	_round_cue.visible = _elapsed < CUE_HOLD + CUE_FADE
	var target_number := mini(_hits + _skipped + 1, _round.targets.size())
	var left := ceili(Curves.TARGET_TIMEOUT - _target_elapsed)
	_hud_text.text = "%s\nTarget %d of %d   •   %d s left\nCritical %d   •   General %d\nEsc / Back to pause" % [
		_hud_lines(), target_number, _round.targets.size(), left, _critical_hits, _general_hits]

## The arrow to a target that appears out of view: it pops up beside the
## crosshair pointing the way (up and down too), shrinks as the target gets
## closer to the edge of the screen, and is gone once the target is on screen.
## Targets that appear in view never get one, and once you've seen a target
## it doesn't come back.
func _update_turn_arrow(delta: float) -> void:
	var target := _spawner.get_current_target() if is_instance_valid(_spawner) else null
	if target == null or not is_instance_valid(_player):
		_turn_arrow.clear()
		return
	var camera := _camera()
	var in_view := camera.is_position_in_frustum(target.global_position)
	if target != _arrow_target:
		_arrow_target = target
		_arrow_done = in_view
		_arrow_from = 0.0
		_turn_arrow.clear()
	if _arrow_done:
		return
	if in_view:
		_arrow_done = true
		_turn_arrow.clear()
		return
	var guide := arrow_guide(camera, target.global_position)
	if _arrow_from <= 0.0:
		_arrow_from = guide.angle
		_turn_arrow.color = _target_color()
		_turn_arrow.pop(guide.direction)
	_turn_arrow.point(guide.direction, arrow_share(guide.angle, _arrow_from, guide.edge), delta)

## The targets' colour (a setting), which the turn arrow shares so the eye
## goes to it like it would to a target
func _target_color() -> Color:
	var color: Variant = SaveManager.settings.get_data("video_world", "target_color")
	return color if color is Color else Color(1, 0.749, 0)

## Where a target is from the view: its angle off the crosshair (degrees), the
## way to it on screen, and the angle at which a target that way comes on
## screen. In front, the way is where the target is on screen; behind, it's the
## way to turn (left/right and up/down), since the view can't tip over the top.
## The two blend between, so the arrow turns smoothly.
static func arrow_guide(camera: Camera3D, target: Vector3) -> Dictionary:
	var offset := target - camera.global_position
	var local := camera.global_transform.basis.inverse() * offset
	var ahead := -local.z / maxf(local.length(), 0.001)
	var on_screen := Vector2(local.x, -local.y)
	var view := camera.global_rotation
	var error := Curves.view_error(view.y, view.x, camera.global_position, target)
	var turn := Vector2(error.x * cos(view.x), -error.y)
	var weight := smoothstep(0.0, 0.5, ahead)
	var direction := on_screen.normalized() * weight + turn.normalized() * (1.0 - weight)
	if direction.length() < 0.01:
		direction = turn if turn.length() > 0.0 else Vector2.RIGHT
	direction = direction.normalized()
	# The screen's edge that way, as an angle off the crosshair
	var screen := camera.get_viewport().get_visible_rect().size
	var aspect := screen.x / maxf(screen.y, 1.0)
	var half := tan(deg_to_rad(camera.fov / 2.0))
	var reach := Vector2(half * aspect, half) if camera.keep_aspect == Camera3D.KEEP_HEIGHT else Vector2(half, half / aspect)
	var edge := minf(reach.x / maxf(absf(direction.x), 0.0001), reach.y / maxf(absf(direction.y), 0.0001))
	return {"angle": rad_to_deg(acos(clampf(ahead, -1.0, 1.0))), "direction": direction, "edge": rad_to_deg(atan(edge))}

## How big the arrow is (0–1): full size where it appeared, nothing as the
## target reaches the edge of the screen
static func arrow_share(angle: float, from: float, edge: float) -> float:
	return clampf((angle - edge) / maxf(from - edge, 1.0), 0.0, 1.0)

func _on_shot() -> void:
	if _round_active and _phase == Phase.RUNNING:
		_shots += 1
		if not _engagement.is_empty():
			_engagement.shots.append(_player.curve_samples.size())

func _on_hit() -> void:
	if _round_active and _phase == Phase.RUNNING:
		_hits += 1
		_times.append(_elapsed - _last_hit_time)
		_last_hit_time = _elapsed
		_close_engagement(true)

func _on_zone_hit(zone: StringName) -> void:
	if _round_active and _phase == Phase.RUNNING:
		if zone == &"critical":
			_critical_hits += 1
		elif zone == &"general":
			_general_hits += 1
		if not _engagement.is_empty():
			_engagement.zone_hit = str(zone)

func _on_finished() -> void:
	if not _round_active:
		return
	_round_active = false
	_finish_round.call_deferred()

func _finish_round() -> void:
	if _phase != Phase.RUNNING:
		return
	var samples := _player.stop_curve_recording()
	var targets := []
	for info in _engagements:
		var analyzed := Curves.analyze_target(samples, info)
		analyzed["direction"] = info.direction
		targets.append(analyzed)
	# Henry's per-round recording, with what was on screen
	var trial := {
		"step": _round.step, "speed": _round.rates.x, "rates": _round.rates,
		"curve": _round.curve, "vertical_curve": _round.vertical_curve, "setup": _round.setup,
		"samples": samples, "engagements": _engagements.duplicate(true), "targets": targets,
	}
	_curve_trial_samples.append(trial)
	var count: int = _round.targets.size()
	var result := Benchmark.result(_round.rates.x, _elapsed, _shots, _hits, _times, _device_name, _device_guid,
		count, count * Curves.TARGET_TIMEOUT)
	# Kept with each round (and in the saved profile and export) so later tuning
	# can look at hit quality, not only time and misses
	result["critical_hits"] = _critical_hits
	result["general_hits"] = _general_hits
	result["vertical_speed"] = _round.rates.y
	result["curve"] = _round.curve
	result["vertical_curve"] = _round.vertical_curve
	result["step"] = _round.step
	result["setup"] = _round.setup
	result["skipped"] = _skipped
	trial["result"] = result
	_clear_round()
	_index += 1
	_round_finished(trial)

## Share of the targets in [param trials] that were hit
func _hit_share(trials: Array) -> float:
	var hit := 0
	var total := 0
	for trial in trials:
		for target: Dictionary in trial.targets:
			total += 1
			hit += 1 if target.hit else 0
	return float(hit) / total if total > 0 else 0.0

# --- Fine-tuning in the live range ----------------------------------------------------

## Opens the live range inside this scene, optionally with a draft
## ({rates, curve, vertical_curve, profile}). Apply or Cancel comes back here.
func _open_live_range(draft: Dictionary, back_text: String = "Back") -> void:
	_clear_round()
	var previous := _phase
	_phase = Phase.TUNING
	const LookTuning = preload("res://modules/gameplay_manager/calibration/look_tuning.gd")
	LookTuning.draft = draft
	_live_range = LOOK_TUNING_SCENE.instantiate()
	_live_range.embedded = true
	_live_range.back_text = back_text
	_live_range.closed.connect(_on_live_range_closed.bind(previous))
	_canvas.hide()
	add_child(_live_range)

func _on_live_range_closed(saved: bool, previous: Phase) -> void:
	if is_instance_valid(_live_range):
		remove_child(_live_range)
		_live_range.queue_free()
	_live_range = null
	_canvas.show()
	_phase = previous
	_live_range_closed(saved, previous)

## What to show after the live range closes
func _live_range_closed(saved: bool, _previous: Phase) -> void:
	if saved:
		_show_setup("Saved from fine-tuning. Play and Settings → Controls now use it.")
	else:
		_show_setup()

# --- Pause, disconnects, leaving -----------------------------------------------------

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
		_interrupt("Reconnect the controller and restart calibration. Your saved settings are unchanged.")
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
	elif device == _device and not connected and _phase in [Phase.RUNNING, Phase.PAUSED, Phase.BRIEFING]:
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
	_turn_arrow.clear()
	_arrow_target = null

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
	_show_setup("Calibration cancelled. Your saved settings are unchanged.")

func _back() -> void:
	_clear_round()
	get_tree().change_scene_to_file(Global.MAIN_MENU_PATH)

## A small badge beside the crosshair pointing the way to a target, in the
## targets' colour: filled like a target's bullseye, ringed like its outer part
class TurnArrow extends Control:
	const CHEVRON := Color("1b2a3a")
	## Like the target's outer part (TargetShapeSphere.general_darken)
	const RING_DARKEN := 0.45
	## Full size (radius), as a share of the screen height
	const SIZE := 0.026
	## How far from the crosshair it sits, as a share of the screen height
	const DISTANCE := 0.1
	## How small it gets before it's gone
	const SMALLEST := 0.45
	const POP_SECONDS := 0.15
	const TURN_RATE := 18.0

	var _angle := 0.0
	var _share := 0.0
	var _popped := 1.0
	var showing := false
	## The targets' colour
	var color := Color(1, 0.749, 0)

	## The arrow appears, pointing [param direction]
	func pop(direction: Vector2) -> void:
		_angle = direction.angle()
		_share = 1.0
		_popped = 0.0
		showing = true
		queue_redraw()

	func point(direction: Vector2, share: float, delta: float) -> void:
		_angle = lerp_angle(_angle, direction.angle(), 1.0 - exp(-TURN_RATE * delta))
		_share = share
		_popped = minf(_popped + delta / POP_SECONDS, 1.0)
		queue_redraw()

	func clear() -> void:
		if showing:
			showing = false
			_share = 0.0
			queue_redraw()

	## Its radius now, in pixels
	func radius() -> float:
		if not showing:
			return 0.0
		return size.y * SIZE * lerpf(SMALLEST, 1.0, _share) * _pop_scale()

	func direction() -> Vector2:
		return Vector2.from_angle(_angle)

	func _pop_scale() -> float:
		# Grows in quickly with a slight overshoot
		var t := _popped - 1.0
		return 1.0 + 2.0 * t * t * t + 1.0 * t * t

	func _draw() -> void:
		var r := radius()
		if r < 1.0:
			return
		var alpha := clampf(_share / 0.2, 0.0, 1.0) * clampf(_popped * 3.0, 0.0, 1.0)
		var way := direction()
		var center := size / 2.0 + way * size.y * DISTANCE
		var ring := maxf(r * 0.14, 2.0)
		draw_circle(center, r, Color(color.darkened(RING_DARKEN), alpha))
		draw_circle(center, r - ring, Color(color, alpha))
		var side := way.orthogonal()
		var tip := center + way * r * 0.38
		var chevron := PackedVector2Array([tip - way * r * 0.4 + side * r * 0.42, tip, tip - way * r * 0.4 - side * r * 0.42])
		draw_polyline(chevron, Color(CHEVRON, alpha), maxf(r * 0.17, 2.0), true)
