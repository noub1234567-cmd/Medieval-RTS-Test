extends Node2D

# Zone overlay: the square defensive zone drawn in world space. The game
# (camera) node is the parent, so the square is anchored to the ground:
# panning or zooming the camera never moves or distorts it, and it stays on
# screen exactly as long as its zone command (Defend Position or Protect
# Building) is active. The two commands share this one overlay class; they
# only pass a different palette, so every visual stays single-source.

var zone_center := Vector2.ZERO
var zone_half := 220.0
var zone_visible := false
# Optional inner outline marking the footprint of the protected building
# (0 disables it - the Defend Position square has no building at its center).
var footprint_half := 0.0
# Palette (defaults = the original blue-green defensive look).
var fill_color := Color(0.25, 0.85, 0.6, 0.10)
var boundary_color := Color(0.3, 0.95, 0.68, 0.95)
var accent_color := Color(0.55, 1.0, 0.8, 1.0)
var pin_color := Color(0.75, 1.0, 0.9, 1.0)


func show_square(center: Vector2, half: float, building_half: float = 0.0) -> void:
	zone_center = center
	zone_half = maxf(1.0, half)
	footprint_half = maxf(0.0, building_half)
	zone_visible = true
	queue_redraw()


func clear_square() -> void:
	zone_visible = false
	queue_redraw()


func set_palette(p_fill: Color, p_boundary: Color, p_accent: Color, p_pin: Color) -> void:
	fill_color = p_fill
	boundary_color = p_boundary
	accent_color = p_accent
	pin_color = p_pin


func _draw() -> void:
	if not zone_visible:
		return
	var top_left := zone_center - Vector2(zone_half, zone_half)
	var rect := Rect2(top_left, Vector2(zone_half * 2.0, zone_half * 2.0))
	# Translucent interior + solid boundary + corner marks + center pin, so
	# the square reads clearly over any terrain.
	draw_rect(rect, fill_color, true)
	draw_rect(rect, boundary_color, false, 4.0)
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
		draw_line(point, point + Vector2(dir.x * corner_length, 0), accent_color, 6.0)
		draw_line(point, point + Vector2(0, dir.y * corner_length), accent_color, 6.0)
	# Protect Building: outline the guarded footprint so the center clearly
	# reads as "this building is being protected".
	if footprint_half > 0.0:
		var inner := Rect2(zone_center - Vector2(footprint_half, footprint_half), Vector2(footprint_half * 2.0, footprint_half * 2.0))
		draw_rect(inner, accent_color, false, 3.0)
	draw_circle(zone_center, 6.0, pin_color)
