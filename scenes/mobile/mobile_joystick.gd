extends Control
## Visual-only joystick. Finger capture and movement are owned by MobileTouch.

var direction := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func set_direction(value: Vector2) -> void:
	direction = value
	queue_redraw()

func _draw() -> void:
	var radius := minf(size.x, size.y) * 0.5
	var center := size * 0.5
	draw_circle(center, radius - 2.0, Color(0.035, 0.08, 0.13, 0.72))
	draw_arc(center, radius - 3.0, 0, TAU, 64, Color(0.51, 0.87, 1.0, 0.85), 2.0, true)
	for i in range(8):
		var d := Vector2.from_angle(i * TAU / 8)
		draw_line(center + d * radius * 0.76, center + d * radius * 0.88, Color(0.61, 0.83, 0.93, 0.75), 2.0, true)
	draw_circle(center + direction * radius * 0.53, radius * 0.33, Color(0.23, 0.66, 0.83, 0.94))
	draw_arc(center + direction * radius * 0.53, radius * 0.33, 0, TAU, 32, Color(0.78, 0.94, 1.0), 1.5, true)
