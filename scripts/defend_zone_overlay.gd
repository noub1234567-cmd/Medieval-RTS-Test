extends Node2D

# Defend Position overlay: the square defensive zone drawn in world space.
# The game (camera) node is the parent, so the square is anchored to the
# ground: panning or zooming the camera never moves or distorts it, and it
# stays on screen exactly as long as the Defend Position command is active.

var zone_center := Vector2.ZERO
var zone_half := 220.0
var zone_visible := false


func show_square(center: Vector2, half: float) -> void:
	zone_center = center
	zone_half = maxf(1.0, half)
	zone_visible = true
	queue_redraw()


func clear_square() -> void:
	zone_visible = false
	queue_redraw()


func _draw() -> void:
	if not zone_visible:
		return
	var top_left := zone_center - Vector2(zone_half, zone_half)
	var rect := Rect2(top_left, Vector2(zone_half * 2.0, zone_half * 2.0))
	# Translucent interior + solid boundary + corner marks + center pin, so
	# the square reads clearly over any terrain (blue-green = defensive).
	draw_rect(rect, Color(0.25, 0.85, 0.6, 0.10), true)
	draw_rect(rect, Color(0.3, 0.95, 0.68, 0.95), false, 4.0)
	var corner_length := 22.0
	var corners := [
		[rect.position, Vector2(1, 1)],
		[Vector2(rect.end.x, rect.position.y), Vector2(-1, 1)],
		[Vector2(rect.position.x, rect.end.y), Vector2(1, -1)],
		[rect.end, Vector2(-1, -1)],
	]
	for corner in corners:
		var point: Vector2 = corner[0]
		var dir: Vector2 = corner[1]
		draw_line(point, point + Vector2(dir.x * corner_length, 0), Color(0.55, 1.0, 0.8, 1.0), 6.0)
		draw_line(point, point + Vector2(0, dir.y * corner_length), Color(0.55, 1.0, 0.8, 1.0), 6.0)
	draw_circle(zone_center, 6.0, Color(0.75, 1.0, 0.9, 1.0))
