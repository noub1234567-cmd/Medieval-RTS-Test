extends Node2D

# Patrol Route overlay: the two endpoint pins and the dashed connecting line
# of a patrol route, drawn in world space on the camera node (the parent) so
# panning or zooming never moves or distorts it. The cyan-teal palette is
# deliberately different from the Defend Position (green) square and the
# Protect Building (gold) square, so the route reads as its own command at a
# glance - it is a LINE between two points, never a movement-order marker.
# During configuration only Point A is shown (with its placement ring); once
# Point B is tapped the full route stays visible while the command is active,
# including the faint engagement-radius rings at both endpoints.

const LINE_COLOR := Color(0.30, 0.85, 1.0, 0.95)
const RING_FILL := Color(0.30, 0.85, 1.0, 0.08)
const RING_OUTLINE := Color(0.10, 0.55, 0.85, 0.75)
const PIN_A_COLOR := Color(0.55, 0.95, 1.0, 1.0)
const PIN_B_COLOR := Color(0.08, 0.30, 0.42, 0.9)

var point_a := Vector2.ZERO
var point_b := Vector2.ZERO
var route_visible := false
var pending_point := Vector2.ZERO
var pending_visible := false


func show_route(a: Vector2, b: Vector2) -> void:
        point_a = a
        point_b = b
        route_visible = true
        pending_visible = false
        queue_redraw()


func show_pending(a: Vector2) -> void:
        pending_point = a
        pending_visible = true
        route_visible = false
        queue_redraw()


func clear_route() -> void:
        route_visible = false
        pending_visible = false
        queue_redraw()


func _draw() -> void:
        if pending_visible:
                _draw_pin(pending_point, true)
                draw_arc(pending_point, 22.0, 0.0, TAU, 32, LINE_COLOR, 2.0, true)
                return
        if not route_visible:
                return
        # Faint engagement-radius rings at both endpoints: the patrol's
        # defensive reach is part of the command's on-map meaning.
        draw_circle(point_a, 90.0, RING_FILL)
        draw_circle(point_b, 90.0, RING_FILL)
        draw_arc(point_a, 90.0, 0.0, TAU, 48, RING_OUTLINE, 1.5, true)
        draw_arc(point_b, 90.0, 0.0, TAU, 48, RING_OUTLINE, 1.5, true)
        # The dashed connecting line - the route itself.
        draw_dashed_line(point_a, point_b, LINE_COLOR, 3.0, 14.0)
        _draw_pin(point_a, true)
        _draw_pin(point_b, false)


func _draw_pin(p: Vector2, filled: bool) -> void:
        if filled:
                draw_circle(p, 9.0, PIN_A_COLOR)
        else:
                draw_circle(p, 9.0, PIN_B_COLOR)
                draw_circle(p, 4.5, PIN_A_COLOR)
        draw_arc(p, 12.0, 0.0, TAU, 28, LINE_COLOR, 2.5, true)
