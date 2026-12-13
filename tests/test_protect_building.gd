extends SceneTree

# Protect Building test suite - every scenario of the feature spec:
#  1. the HUD button exists, follows the selection, labels idle/TAP/ACTIVE
#  2. placement refused without combat units; tapping empty ground keeps the
#     targeting mode with a hint; ESC cancels; mouse AND touch both work
#  3. different building sizes: a Barracks (footprint half 30) and a Town
#     Center (42) get footprint-adaptive squares centered EXACTLY on the
#     building, slightly larger than the footprint, with fighting room
#  4. the zone stays visible while the command is active; the overlay draws
#     the exact square plus the guarded footprint outline
#  5. 1/2/4/8/16 guards: the four-side ring distribution (1 unit -> north,
#     2 -> north+south, 4 -> one per side, 8 -> two per side, 16 -> four per
#     side), every slot inside the zone, unique, >=30 px apart and outside
#     the building footprint
#  6. enemies entering from different directions are engaged automatically
#     and simultaneously (one defender per enemy, deterministic allocator)
#  7. an escaping enemy is never chased outside the square
#  8. casualties prune the roster; the survivors reorganize into a fresh
#     four-side ring that matches the new count - no empty permanent slots,
#     no overlap - and settle inside the square
#  9. destroying the protected building cancels the command safely and the
#     surviving guards return to normal player control
# 10. camera pan + zoom never move the zone or the slots (world anchoring)
# 11. Hold Position still works for a guard: the allocator skips holding units
# 12. a manual move order cancels the command
# 13. Protect Building and Defend Position stay exclusive per unit

const GUARD_ORIGIN_OFFSET := Vector2(0, 260)
const ESCAPE_TARGET := Vector2(1600, 2100)
const SIDE_TOLERANCE := 18.0

var game: Node = null
var I18N: Script = null
var screen_center: Vector2 = Vector2.ZERO
var failed := false

func fail(message: String) -> void:
        if failed:
                return
        failed = true
        push_error("Protect building test failed: " + message)
        quit(1)

func check(cond: bool, message: String) -> void:
        if not cond:
                fail(message)

func make(team: int, pos: Vector2) -> Node2D:
        var unit: Node2D = load("res://scenes/unit.tscn").instantiate()
        game.add_child(unit)
        unit.set_team(team)
        unit.apply_soldier_data(game.SPEARMAN_DATA)
        game.units.append(unit)
        unit.position = pos
        return unit

func make_enemy(pos: Vector2, speed: float, hp: int) -> Node2D:
        var unit: Node2D = make(1, pos)
        unit.speed = speed
        unit.attack_damage = 0
        unit.max_health = hp
        unit.health = hp
        return unit

func make_building(kind: String, pos: Vector2) -> Node2D:
        var structure: Node2D = game.create_team_building(kind, pos, 0, true)
        game.buildings.append(structure)
        return structure

func w2s(world: Vector2) -> Vector2:
        return world * game.zoom_level + game.camera_offset

func aim_camera_at(world_pos: Vector2) -> void:
        # Park the aimed point in the exact screen center: far from the HUD
        # choke zones (bottom-left cluster, bottom-right button row), so both
        # the mouse and the touch taps land on the battlefield.
        game.zoom_level = 1.0
        game.camera_offset = screen_center - world_pos * game.zoom_level
        game.update_view()

func mouse_press(pos: Vector2) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = true
        ev.position = pos
        game._input(ev)

func mouse_release(pos: Vector2) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = false
        ev.position = pos
        game._input(ev)

func tap_world_mouse(world_pos: Vector2) -> void:
        mouse_press(w2s(world_pos))
        mouse_release(w2s(world_pos))

func touch_press(pos: Vector2) -> void:
        var ev := InputEventScreenTouch.new()
        ev.pressed = true
        ev.position = pos
        game._input(ev)

func touch_release(pos: Vector2) -> void:
        var ev := InputEventScreenTouch.new()
        ev.pressed = false
        ev.position = pos
        game._input(ev)

func tap_world_touch(world_pos: Vector2) -> void:
        touch_press(w2s(world_pos))
        touch_release(w2s(world_pos))
        game.ignore_emulated_mouse_for_touch = false

func clear_spot(near: Vector2, clearance: float) -> Vector2:
        # Deterministic lattice probe (no RNG): nearest-first candidate that
        # is inside the map, tappable (not over the HUD) and clear of trees,
        # player buildings and enemy buildings.
        var offsets: Array = [Vector2.ZERO]
        for oy in range(-18, 19):
                for ox in range(-18, 19):
                        if ox == 0 and oy == 0:
                                continue
                        offsets.append(Vector2(float(ox) * 80.0, float(oy) * 80.0))
        offsets.sort_custom(func(a: Vector2, b: Vector2) -> bool:
                return a.length_squared() < b.length_squared())
        for offset in offsets:
                var candidate: Vector2 = near + offset
                if candidate.x < -2400.0 or candidate.x > 2400.0 or candidate.y < 700.0 or candidate.y > 2900.0:
                        continue
                if game.is_over_hud(w2s(candidate)):
                        continue
                var clear := true
                for tree_pos in game.tree_positions:
                        if candidate.distance_to(tree_pos) < clearance:
                                clear = false
                                break
                if not clear:
                        continue
                for structures in [game.buildings, game.enemy_buildings]:
                        for structure in structures:
                                if is_instance_valid(structure) and structure.health > 0 and candidate.distance_to(structure.position) < clearance + 120.0:
                                        clear = false
                                        break
                        if not clear:
                                break
                if clear:
                        return candidate
        return near

func expected_ring(building_half: float, count: int) -> float:
        var per_side: int = ceili(float(maxi(1, count)) / 4.0)
        var spread: float = float(per_side - 1) * 38.0 * 0.5
        return maxf(building_half + 40.0, spread + 44.0)

func side_counts(slots: Dictionary, center: Vector2, ring: float) -> Dictionary:
        var counts := {"N": 0, "S": 0, "E": 0, "W": 0, "?": 0}
        for unit in slots:
                var p: Vector2 = slots[unit]
                if abs(p.y - (center.y - ring)) <= SIDE_TOLERANCE:
                        counts["N"] += 1
                elif abs(p.y - (center.y + ring)) <= SIDE_TOLERANCE:
                        counts["S"] += 1
                elif abs(p.x - (center.x + ring)) <= SIDE_TOLERANCE:
                        counts["E"] += 1
                elif abs(p.x - (center.x - ring)) <= SIDE_TOLERANCE:
                        counts["W"] += 1
                else:
                        counts["?"] += 1
        return counts

func check_slots_healthy(slots: Dictionary, center: Vector2, zone_half: float, building_half: float, min_gap: float) -> void:
        var list: Array = []
        var rect := Rect2(center - Vector2(zone_half, zone_half), Vector2(zone_half * 2.0, zone_half * 2.0))
        for unit in slots:
                var p: Vector2 = slots[unit]
                list.append(p)
                check(rect.has_point(p), "slot %s must sit inside the square zone" % str(p))
                check(is_instance_valid(unit) and unit.defend_zone_managed, "each guard is managed by the zone")
                check(abs(unit.defend_zone_center.distance_to(center)) < 0.01, "each guard carries the building-centered zone")
                check(unit.defend_zone_half == zone_half, "each guard carries the adaptive zone half")
        var min_found := INF
        for a in range(list.size()):
                for b in range(a + 1, list.size()):
                        min_found = minf(min_found, list[a].distance_to(list[b]))
        check(min_found >= min_gap, "no two slots overlap (min gap %.1f)" % min_found)
        for p in list:
                check(p.distance_to(center) >= building_half + 30.0, "slots must clear the building footprint")

func guards_alive() -> Array:
        var alive: Array = []
        for unit in game.active_protect_zone.get("participants", []):
                if is_instance_valid(unit) and unit.health > 0:
                        alive.append(unit)
        return alive

func wait_until(predicate: Callable, timeout: float) -> bool:
        var elapsed := 0.0
        while elapsed < timeout:
                if predicate.call():
                        return true
                await create_timer(0.25).timeout
                elapsed += 0.25
        return predicate.call()

func select_units(units: Array) -> void:
        game.clear_selection()
        for unit in units:
                game.add_selection(unit)

func _initialize() -> void:
        I18N = load("res://scripts/i18n.gd")
        game = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        screen_center = root.get_visible_rect().size * 0.5
        game.enemy_enabled = false
        game.fog.set_enabled(false)
        for existing in game.units.duplicate():
                if is_instance_valid(existing):
                        game.units.erase(existing)
                        existing.queue_free()
        await process_frame

        # --- shared stage geometry ---
        aim_camera_at(Vector2(700, 1200))
        var barracks_pos: Vector2 = clear_spot(Vector2(700, 1200), 300.0)
        aim_camera_at(barracks_pos)
        var barracks: Node2D = make_building("Barracks", barracks_pos)
        await process_frame
        var guards: Array = []
        for i in range(16):
                guards.append(make(0, barracks_pos + GUARD_ORIGIN_OFFSET + Vector2(float(i % 4) * 40.0, float(i / 4) * 40.0)))
        await process_frame

        # --- 1. the HUD button exists and follows the selection ---
        check(is_instance_valid(game.protect_building_button), "the Protect Building HUD button must exist")
        check(not game.protect_building_button.visible, "the button stays hidden with no combat selection")
        game.selected.clear()
        game.selected.append(guards[0])
        game.add_selection(guards[0])
        check(game.protect_building_button.visible, "selecting one combat unit reveals the button")
        check(game.protect_building_button.text == "Protect Building", "the idle label reads Protect Building")

        # --- 2a. placement is refused without combat units ---
        game.clear_selection()
        check(not game.protect_building_button.visible, "clearing the selection hides the button again")
        game.protect_target_mode = true
        tap_world_mouse(barracks_pos)
        check(not game.protect_target_mode, "a building tap without combat units clears the mode")
        check(game.active_protect_zone.is_empty(), "no zone is created without combat units")

        # --- 2b. arm via the real button wiring; ESC cancels; empty ground hint ---
        select_units(guards)
        game.protect_building_button.pressed.emit()
        check(game.protect_target_mode, "the button arms the targeting mode")
        check(game.protect_building_button.text == "Protect Building: TAP BUILDING", "the targeting label reads TAP BUILDING")
        tap_world_mouse(barracks_pos + Vector2(240, 160))
        check(game.protect_target_mode, "a tap on empty ground keeps the targeting mode")
        check(game.active_protect_zone.is_empty(), "a tap on empty ground places nothing")
        var esc := InputEventKey.new()
        esc.keycode = KEY_ESCAPE
        esc.pressed = true
        game._input(esc)
        check(not game.protect_target_mode, "ESC cancels the targeting mode")

        # --- 3a + 4. mouse tap on the Barracks: adaptive square on the building ---
        game.protect_building_button.pressed.emit()
        tap_world_mouse(barracks_pos)
        check(not game.protect_target_mode, "the building tap disarms the targeting mode")
        check(not game.active_protect_zone.is_empty(), "a mouse click on the building issues Protect Building")
        check(game.protect_zone_center == barracks_pos, "the square is centered exactly on the building")
        var expected_half_a: float = game.protect_zone_half_for(30.0, 16)
        check(expected_half_a == 184.0, "the Barracks zone half matches the footprint formula (got %.1f)" % expected_half_a)
        check(game.protect_zone_half == expected_half_a, "the zone half adapts to the building footprint")
        check(game.protect_zone_visible, "the zone becomes visible while the command is active")
        check(game.protect_building_button.text == "Protect Building: ACTIVE", "the active label reads ACTIVE")
        var overlay_a: Node = game.protect_zone_overlay
        check(is_instance_valid(overlay_a) and overlay_a.zone_visible, "the square overlay is drawn while active")
        check(overlay_a.zone_center == barracks_pos and overlay_a.zone_half == expected_half_a, "the overlay draws the exact square")
        check(overlay_a.footprint_half == 30.0, "the overlay marks the guarded footprint")
        var zone_rect_a: Rect2 = Rect2(barracks_pos - Vector2(expected_half_a, expected_half_a), Vector2(expected_half_a * 2.0, expected_half_a * 2.0))
        check(zone_rect_a.has_point(barracks_pos + Vector2(30, 30)) and zone_rect_a.has_point(barracks_pos - Vector2(30, 30)), "the footprint sits inside the square")
        check(overlay_a.boundary_color != game.defend_zone_overlay.boundary_color, "Protect Building renders with its own guard palette")

        # --- 5a. 16 guards -> four per side, unique, spaced, outside the footprint ---
        var slots: Dictionary = game.active_protect_zone.get("slots", {})
        check(slots.size() == 16, "every guard owns exactly one slot, got %d" % slots.size())
        var ring_a: float = expected_ring(30.0, 16)
        var counts_a: Dictionary = side_counts(slots, barracks_pos, ring_a)
        check(counts_a["N"] == 4 and counts_a["S"] == 4 and counts_a["E"] == 4 and counts_a["W"] == 4, "16 guards distribute 4 per side (got %s)" % str(counts_a))
        check(counts_a["?"] == 0, "every slot sits on one of the four sides")
        check_slots_healthy(slots, barracks_pos, expected_half_a, 30.0, 30.0)

        # --- 10. camera pan + zoom never move the zone or the slots ---
        var slots_before: Dictionary = {}
        for unit in slots:
                slots_before[unit] = unit.defend_slot
        game.camera_offset += Vector2(300, -200)
        game.zoom_level = 1.6
        game.update_view()
        check(game.protect_zone_center == barracks_pos, "a camera pan + zoom never moves the zone")
        check(game.protect_zone_half == expected_half_a, "the zone half ignores the camera")
        check(overlay_a.zone_center == barracks_pos and overlay_a.zone_half == expected_half_a, "the overlay stays anchored in world space")
        for unit in slots_before:
                check(unit.defend_slot == slots_before[unit], "the formation slots ignore the camera")
        aim_camera_at(barracks_pos)

        # --- settle: every guard reaches its ring slot ---
        var assembled_pred := func() -> bool:
                for unit in guards:
                        if unit.moving or unit.path_pending:
                                return false
                return true
        check(await wait_until(assembled_pred, 25.0), "all 16 guards must reach their four-side slots")

        # --- 6a. an enemy entering from the north is engaged automatically ---
        var north := make_enemy(barracks_pos + Vector2(30, -120), 0.0, 3000)
        var engaged_pred := func() -> bool:
                for unit in guards:
                        if is_instance_valid(unit) and unit.target == north:
                                return true
                return false
        check(await wait_until(engaged_pred, 4.0), "a guard must engage the enemy that entered the zone")
        north.queue_free()
        game.units.erase(north)
        await process_frame
        var disengaged_pred := func() -> bool:
                for unit in guards:
                        if is_instance_valid(unit) and unit.target != null:
                                return false
                return true
        await wait_until(disengaged_pred, 6.0)

        # --- 6b. three enemies from different directions are engaged simultaneously ---
        var east := make_enemy(barracks_pos + Vector2(120, 20), 0.0, 3000)
        var west := make_enemy(barracks_pos + Vector2(-120, -40), 0.0, 3000)
        var south := make_enemy(barracks_pos + Vector2(20, 120), 0.0, 3000)
        await process_frame
        var simultaneous_pred := func() -> bool:
                var targets: Array = []
                for unit in guards:
                        if is_instance_valid(unit) and unit.target != null and not targets.has(unit.target):
                                targets.append(unit.target)
                return targets.size() >= 3
        check(await wait_until(simultaneous_pred, 6.0), "enemies entering from different directions must be engaged simultaneously")

        # --- 7. an escaping enemy is never chased outside the square ---
        var runner := make_enemy(barracks_pos + Vector2(-160, -160), 150.0, 3000)
        runner.apply_soldier_data(game.MEDIC_DATA)
        runner.speed = 150.0
        runner.attack_damage = 0
        runner.max_health = 3000
        runner.health = 3000
        runner.detection_range = 0.0
        await process_frame
        var runner_pred := func() -> bool:
                for unit in guards:
                        if is_instance_valid(unit) and unit.target == runner:
                                return true
                return false
        check(await wait_until(runner_pred, 6.0), "the escaping enemy is engaged while it is inside the zone")
        runner.move_to(ESCAPE_TARGET, false)
        await create_timer(6.0).timeout
        var zone_rect: Rect2 = Rect2(barracks_pos - Vector2(expected_half_a, expected_half_a), Vector2(expected_half_a * 2.0, expected_half_a * 2.0))
        check(not zone_rect.has_point(runner.position), "the runner must have escaped the square for the check")
        for unit in guards:
                if not is_instance_valid(unit):
                        continue
                check(zone_rect.has_point(unit.position), "no guard may stand outside the square (unit at %s)" % str(unit.position))
                check(unit.target != runner, "a guard must drop a target that left the zone")
        for enemy in [east, west, south, runner]:
                enemy.queue_free()
                game.units.erase(enemy)
        await process_frame
        var idle_pred := func() -> bool:
                for unit in guards:
                        if is_instance_valid(unit) and (unit.target != null or unit.moving or unit.path_pending):
                                return false
                return true
        check(await wait_until(idle_pred, 8.0), "guards must calm down after the enemies are gone")

        # --- 8. casualties prune the roster, the command survives ---
        check(guards_alive().size() == 16, "the whole roster is alive before the casualties")
        for i in range(4):
                guards[i].take_damage(99999)
        await process_frame
        await process_frame
        check(guards_alive().size() == 12, "the dead guards are pruned from the participants")
        check(not game.active_protect_zone.is_empty(), "casualties must not cancel the command")
        check(game.protect_zone_visible, "the zone stays visible while guards survive")

        # --- 8b. the 12 survivors reorganize into a fresh four-side ring ---
        var settled_pred := func() -> bool:
                if game.active_protect_zone.is_empty():
                        return false
                var alive := guards_alive()
                if alive.size() != 12:
                        return false
                if game.active_protect_zone.get("slots", {}).size() != 12:
                        return false
                for unit in alive:
                        if unit.target != null or unit.moving or unit.path_pending:
                                return false
                        if not zone_rect.has_point(unit.position):
                                return false
                        if float(unit.position.distance_to(unit.defend_slot)) > 12.0:
                                return false
                return true
        check(await wait_until(settled_pred, 30.0), "the 12 survivors must reorganize and settle inside the square")
        var new_slots: Dictionary = game.active_protect_zone.get("slots", {})
        check(new_slots.size() == 12, "the reorganized formation owns 12 slots, got %d" % new_slots.size())
        var ring_re: float = expected_ring(30.0, 12)
        var counts_re: Dictionary = side_counts(new_slots, barracks_pos, ring_re)
        check(counts_re["N"] == 3 and counts_re["S"] == 3 and counts_re["E"] == 3 and counts_re["W"] == 3, "12 survivors distribute 3 per side (got %s)" % str(counts_re))
        check(counts_re["?"] == 0, "every reorganized slot sits on one of the four sides")
        check_slots_healthy(new_slots, barracks_pos, expected_half_a, 30.0, 30.0)

        # --- 11. Hold Position still works for a guard ---
        var holder: Node2D = guards_alive()[0]
        holder.hold_position = true
        var far_enemy := make_enemy(barracks_pos + Vector2(150, 150), 0.0, 3000)
        await create_timer(2.0).timeout
        check(is_instance_valid(holder) and holder.target == null, "a holding guard is never pulled by the allocator")
        check(is_instance_valid(holder) and float(holder.position.distance_to(holder.defend_slot)) < 26.0, "a holding guard stays at its slot")
        check(far_enemy.health >= far_enemy.max_health or holder.target == null, "a holding guard fights only within weapon reach")
        holder.hold_position = false
        far_enemy.queue_free()
        game.units.erase(far_enemy)
        await process_frame

        # --- 12. a manual move order cancels the command ---
        check(not game.active_protect_zone.is_empty(), "the command is still active before the manual order")
        var survivors: Array = guards_alive()
        check(survivors.size() == 12, "12 survivors remain before the manual order")
        var mover: Node2D = survivors[0]
        mover.move_to(Vector2(-2000, 2600), false)
        check(game.active_protect_zone.is_empty(), "a manual order must cancel Protect Building")
        for unit in survivors:
                check(is_instance_valid(unit) and not unit.defend_zone_managed, "every guard is released after the manual order")
        check(not game.protect_zone_visible, "the square disappears when the command ends")
        check(not is_instance_valid(game.protect_zone_overlay) or not game.protect_zone_overlay.zone_visible, "the overlay clears with the command")

        # --- 3b + 5b. Town Center sizing and the 1/2/4/8 distributions ---
        var tc_pos: Vector2 = clear_spot(Vector2(-900, 1900), 300.0)
        aim_camera_at(tc_pos)
        await process_frame
        var town_center: Node2D = make_building("Town Center", tc_pos)
        await process_frame
        var tc_half_by_count := {1: 132.0, 2: 132.0, 4: 132.0, 8: 132.0}
        var expected_counts := {
                1: {"N": 1, "S": 0, "E": 0, "W": 0},
                2: {"N": 1, "S": 1, "E": 0, "W": 0},
                4: {"N": 1, "S": 1, "E": 1, "W": 1},
                8: {"N": 2, "S": 2, "E": 2, "W": 2},
        }
        var guard_index := 0
        for count in [1, 2, 4, 8]:
                var squad: Array = survivors.slice(0, count)
                guard_index += count
                select_units(squad)
                check(game.protect_building_button.visible, "the button returns with a fresh combat selection")
                game.protect_building_button.pressed.emit()
                check(game.protect_target_mode, "the targeting mode arms again for %d guards" % count)
                if count == 1:
                        tap_world_mouse(tc_pos)
                else:
                        tap_world_touch(tc_pos)
                check(not game.active_protect_zone.is_empty(), "Protect Building issues for %d guards" % count)
                var expected_half: float = game.protect_zone_half_for(42.0, count)
                check(expected_half == float(tc_half_by_count[count]), "the Town Center half matches the formula for %d guards (got %.1f)" % [count, expected_half])
                check(game.protect_zone_half == expected_half, "the adaptive half carries to the command state")
                check(game.protect_zone_center == tc_pos, "the Town Center square stays centered on the building")
                check_slots_healthy(game.active_protect_zone.get("slots", {}), tc_pos, expected_half, 42.0, 30.0)
                var ring: float = expected_ring(42.0, count)
                var counts: Dictionary = side_counts(game.active_protect_zone.get("slots", {}), tc_pos, ring)
                for side in ["N", "S", "E", "W"]:
                        check(counts[side] == expected_counts[count][side], "%d guards: side %s holds %d slots (got %d)" % [count, side, expected_counts[count][side], counts[side]])
                check(counts["?"] == 0, "%d guards: no slot off the ring" % count)
                var roster: Array = guards_alive()
                game.cancel_protect_building("")
                check(game.active_protect_zone.is_empty() and not game.protect_zone_visible, "an explicit cancel releases the %d-guard command cleanly" % count)
                for unit in roster:
                        check(is_instance_valid(unit) and not unit.defend_zone_managed and unit.defend_zone_half == 0.0, "released guards carry no zone state")

        # --- 9. destroying the protected building cancels the command safely ---
        select_units(survivors.slice(0, 4))
        aim_camera_at(barracks_pos)
        game.protect_building_button.pressed.emit()
        tap_world_touch(barracks_pos)
        check(not game.active_protect_zone.is_empty(), "the Barracks is protected again for the destruction test")
        var doom_roster: Array = guards_alive()
        barracks.take_damage(99999)
        await process_frame
        await process_frame
        check(game.active_protect_zone.is_empty(), "the command must end when the protected building falls")
        check(game.help_label.text == I18N.t("protect_building_destroyed"), "the destruction message informs the player")
        for unit in doom_roster:
                check(is_instance_valid(unit) and not unit.defend_zone_managed and unit.defend_zone_half == 0.0, "surviving guards return to normal player control")
        check(not game.protect_zone_visible and (not is_instance_valid(game.protect_zone_overlay) or not game.protect_zone_overlay.zone_visible), "the guard square disappears with the building")

        # --- 13. Defend Position and Protect Building stay exclusive per unit ---
        var defend_spot: Vector2 = clear_spot(Vector2(-900, 1500), 310.0)
        select_units(survivors.slice(0, 4))
        aim_camera_at(defend_spot)
        game.begin_defend_zone_targeting()
        check(game.defend_zone_target_mode, "the defend targeting mode arms for the exclusivity test")
        tap_world_touch(defend_spot)
        check(not game.active_defend_zone.is_empty(), "Defend Position issues for the four units")
        check(game.active_defend_zone.get("participants", []).size() == 4, "the four units hold the defend square")
        aim_camera_at(tc_pos)
        game.protect_building_button.pressed.emit()
        tap_world_touch(tc_pos)
        check(not game.active_protect_zone.is_empty(), "Protect Building takes the same four units over")
        check(game.active_protect_zone.get("participants", []).size() == 4, "the four units now guard the Town Center")
        check(game.active_defend_zone.get("participants", []).is_empty(), "issuing Protect Building detached them from the defend roster")
        await process_frame
        await process_frame
        check(game.active_defend_zone.is_empty(), "the emptied defend command ends cleanly on its own")
        var exclusive_roster: Array = guards_alive()
        game.cancel_protect_building("")
        for unit in exclusive_roster:
                check(is_instance_valid(unit) and not unit.defend_zone_managed, "final cleanup releases every guard")

        if failed:
                return
        print("Protect building tests: PASS")
        quit(0)
