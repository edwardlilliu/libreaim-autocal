extends Control
## Stick travel after deadzone correction (X) versus fraction of full turn speed (Y).
var curve := "linear"
var tilt := 0.0

func update_sample(shape: String, magnitude: float) -> void:
	if shape != curve or not is_equal_approx(magnitude, tilt):
		curve = shape
		tilt = magnitude
		queue_redraw()

func _point(travel: float) -> Vector2:
	var speed := SaveManager.Sensitivity.response(Vector2(travel, 0.0), curve).x
	return Vector2(8.0 + (size.x - 16.0) * travel, size.y - 8.0 - (size.y - 16.0) * speed)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#172333"))
	draw_line(Vector2(8, size.y - 8), Vector2(size.x - 8, 8), Color("#526674"), 1.0, true)
	var points := PackedVector2Array()
	for i in 33:
		points.append(_point(i / 32.0))
	draw_polyline(points, Color("#a8e6cf"), 2.0, true)
	draw_circle(_point(tilt), 5.0, Color.WHITE)
