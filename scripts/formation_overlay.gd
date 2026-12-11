extends Node2D

# C2 (phase 13): formation discipline indicators. The game refreshes `slots`
# and `names` each frame from formation_slot_book / arranged_tactic_units; this
# node only draws what it was given. Slots show for arranged tactic members,
# the active tactic name floats above the group, and the whole overlay
# disappears when no tactic discipline is active (plain moves stay clean).

var game: Node = null
var slots: Dictionary = {}       # unit -> {"slot": Vector2, "group": int}
var names: Dictionary = {}       # group_id -> {"name": String, "center": Vector2, "count": int}

func refresh(draw_slots: Dictionary, draw_names: Dictionary) -> void:
        slots = draw_slots
        names = draw_names
        queue_redraw()

func _draw() -> void:
        if game == null:
                return
        var sim_time: float = float(game.sim_time)
        for unit in slots:
                if not is_instance_valid(unit):
                        continue
                var slot: Vector2 = slots[unit]["slot"]
                # Pulsing hollow diamond: visible but never mistaken for a unit marker.
                var radius := 9.0 + 2.0 * sin(sim_time * 6.0)
                var color := Color(0.45, 0.85, 1.0, 0.85)
                var points := PackedVector2Array([
                        slot + Vector2(0, -radius), slot + Vector2(radius * 0.8, 0),
                        slot + Vector2(0, radius), slot + Vector2(-radius * 0.8, 0)])
                draw_polyline(points, color, 1.5, true)
        for group_id in names:
                var entry: Dictionary = names[group_id]
                var label_text: String = "%s (%d)" % [str(entry["name"]), int(entry["count"])]
                var font := ThemeDB.fallback_font
                draw_string(font, Vector2(float(entry["center"].x) - 46.0, float(entry["center"].y) - 40.0),
                        label_text, HORIZONTAL_ALIGNMENT_CENTER, 92.0, 11, Color(0.85, 0.93, 1.0, 0.95))
