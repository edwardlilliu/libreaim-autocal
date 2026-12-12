extends Control
## Stick travel after deadzone correction (X) versus fraction of full turn speed (Y).
## Left/right and up/down each have a curve (up/down is drawn when set). An
## optional reference curve (e.g. the saved one) is drawn underneath, dimmed.
## With speeds given (show_speeds), curves are drawn in degrees/second on a
## shared scale, so a faster full tilt reaches higher.
const X_COLOR := Color("#a8e6cf")
const Y_COLOR := Color("#7fb7ff")
const REFERENCE_COLOR := Color("#8a9bab")
var curve := "linear"
## Up/down curve; empty = not drawn
var vertical_curve := ""
var reference := ""
var vertical_reference := ""
## Stick travel on each axis, for the live markers
var tilt := Vector2.ZERO
var show_tilt := true
var speed := 0.0
var reference_speed := 0.0

## One curve with a live marker (the stick's overall travel)
func update_sample(shape: String, magnitude: float) -> void:
	if shape != curve or not is_equal_approx(magnitude, tilt.x) or not vertical_curve.is_empty():
		curve = shape
		vertical_curve = ""
		tilt = Vector2(magnitude, 0.0)
		queue_redraw()

## Both axes' curves with live markers for each axis's travel
func update_axes(shape: String, vertical_shape: String, stick: Vector2) -> void:
	stick = stick.abs()
	if shape != curve or vertical_shape != vertical_curve or not stick.is_equal_approx(tilt):
		curve = shape
		vertical_curve = vertical_shape
		tilt = stick
		queue_redraw()

## Shows [param shape] against [param compare_to] without a live stick marker
func show_curves(shape: String, compare_to: String = "") -> void:
	curve = shape
	reference = compare_to
	show_tilt = false
	queue_redraw()

## One axis in degrees/second: [param shape] reaching [param full_speed] at
## full tilt, against [param compare_to] reaching [param compare_speed]
func show_speeds(shape: String, full_speed: float, compare_to: String = "", compare_speed: float = 0.0) -> void:
	curve = shape
	speed = full_speed
	reference = compare_to
	reference_speed = compare_speed
	show_tilt = false
	queue_redraw()

func _scale(full: float) -> float:
	var top := maxf(speed, reference_speed)
	return full / top if top > 0.0 and full > 0.0 else 1.0

func _point(shape: String, travel: float, full: float = 0.0) -> Vector2:
	var value := SaveManager.Sensitivity.response(Vector2(travel, 0.0), shape).x * _scale(full)
	return Vector2(8.0 + (size.x - 16.0) * travel, size.y - 8.0 - (size.y - 16.0) * value)

func _polyline(shape: String, full: float = 0.0) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 65:
		points.append(_point(shape, i / 64.0, full))
	return points

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#172333"))
	for quarter in [0.25, 0.5, 0.75]:
		var x: float = 8.0 + (size.x - 16.0) * quarter
		draw_line(Vector2(x, 8), Vector2(x, size.y - 8), Color("#22344a"), 1.0)
	if speed <= 0.0:
		draw_line(Vector2(8, size.y - 8), Vector2(size.x - 8, 8), Color("#526674"), 1.0, true)
	if not reference.is_empty():
		draw_polyline(_polyline(reference, reference_speed), REFERENCE_COLOR, 2.0, true)
	if not vertical_reference.is_empty():
		draw_polyline(_polyline(vertical_reference), REFERENCE_COLOR.darkened(0.25), 2.0, true)
	if not vertical_curve.is_empty():
		draw_polyline(_polyline(vertical_curve), Y_COLOR, 2.5, true)
	draw_polyline(_polyline(curve, speed), X_COLOR, 2.5, true)
	if show_tilt:
		if not vertical_curve.is_empty():
			draw_circle(_point(vertical_curve, tilt.y), 5.0, Y_COLOR.lightened(0.4))
		draw_circle(_point(curve, tilt.x), 5.0, Color.WHITE)
