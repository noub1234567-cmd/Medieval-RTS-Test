extends RefCounted
class_name AlertCenter

# A5 (phase 13): central alert system. One entry point (push) feeds both the
# on-screen toast stack (a VBoxContainer on the HUD) and the minimap pulse list
# that scripts/minimap.gd reads while drawing. Per-key cooldowns stop the same
# event from spamming (the old watchtower help-label message fired on a bare
# 15s global cooldown and nothing else had any protection at all).
#
# D1 note: self-contained system - the game only calls AlertCenter.push(...).
# Simulation-time is supplied by the game (game.sim_time), so pausing freezes
# alerts exactly like everything else.

const TOAST_LIFETIME := 6.0
const PULSE_LIFETIME := 3.0

var toasts: Array = []            # {"text","until","node"}
var pulses: Array = []            # {"pos","until","color"}
var cooldowns: Dictionary = {}    # cooldown_key -> sim_time when allowed again
var toast_box: VBoxContainer = null

func setup(hud: CanvasLayer) -> void:
        toast_box = VBoxContainer.new()
        toast_box.name = "AlertToasts"
        toast_box.anchor_left = 1.0
        toast_box.anchor_right = 1.0
        toast_box.offset_left = -420.0
        toast_box.offset_right = -12.0
        toast_box.offset_top = 60.0
        toast_box.offset_bottom = 260.0
        toast_box.add_theme_constant_override("separation", 4)
        hud.add_child(toast_box)

func push(text: String, pos: Variant = null, color: Color = Color(1.0, 0.42, 0.3), cooldown_key: String = "", cooldown: float = 8.0, sim_time: float = 0.0) -> void:
        if cooldown_key != "":
                var ready_time := float(cooldowns.get(cooldown_key, -1.0))
                if sim_time < ready_time:
                        return
                cooldowns[cooldown_key] = sim_time + cooldown
        if pos != null:
                pulses.append({"pos": pos, "until": sim_time + PULSE_LIFETIME, "color": color})
        _add_toast(text, sim_time)

func _add_toast(text: String, sim_time: float) -> void:
        var node: Label = null
        if toast_box != null:
                node = Label.new()
                node.text = text
                node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                node.add_theme_font_size_override("font_size", 13)
                node.add_theme_color_override("font_color", Color(1.0, 0.92, 0.8))
                var style := StyleBoxFlat.new()
                style.bg_color = Color(0.08, 0.1, 0.14, 0.88)
                style.border_color = Color(0.55, 0.72, 0.85)
                style.set_border_width_all(1)
                style.set_corner_radius_all(4)
                style.content_margin_left = 8.0
                style.content_margin_right = 8.0
                style.content_margin_top = 4.0
                style.content_margin_bottom = 4.0
                node.add_theme_stylebox_override("normal", style)
                toast_box.add_child(node)
                # Retire the oldest toast by NODE TRACKING, never by child_count:
                # queue_free() is deferred to the end of the frame, so a
                # `while get_child_count() > N` loop never terminates (the count
                # does not drop inside the same frame) - the exact infinite loop
                # that froze the seed-1337 soak at the fifth toast.
                while toasts.size() >= 4:
                        var oldest: Dictionary = toasts.pop_front()
                        if oldest["node"] != null and is_instance_valid(oldest["node"]):
                                oldest["node"].queue_free()
        toasts.append({"text": text, "until": sim_time + TOAST_LIFETIME, "node": node})

func process(sim_time: float) -> void:
        while not toasts.is_empty() and sim_time > float(toasts[0]["until"]):
                var entry: Dictionary = toasts.pop_front()
                if entry["node"] != null and is_instance_valid(entry["node"]):
                        entry["node"].queue_free()
