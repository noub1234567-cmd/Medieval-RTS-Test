extends SceneTree

# Defend Position test suite — every scenario of the feature spec:
#  1. the HUD button exists, hidden without a combat selection, visible with one
#  2. placement input parity: a mouse click and a phone touch both place the zone
#  3. placement is refused without combat units, and ESC cancels the targeting mode
#  4. 16 defenders -> a balanced 4x4 square: one slot each, unique, inside the zone
#  5. the square stays visible while the command is active and vanishes on cancel
#  6. camera pan + zoom never move the zone or the slots (world-space anchoring)
#  7. an enemy entering the zone is engaged automatically
#  8. enemies entering from different directions are engaged simultaneously
#     (one defender per enemy, allocated deterministically)
#  9. an escaping enemy is never chased outside: the target is dropped and every
#     defender stays inside the square
# 10. casualties during combat prune the roster without cancelling the command
# 11. after combat the survivors reorganize into a fresh balanced square
#     (12 survivors -> 4x3) with unique, non-overlapping slots, and settle in
# 12. Hold Position still works for a defender: the allocator skips holding
#     units, they fight only inside weapon reach
# 13. a manual move order cancels the command and releases every defender

const DEFENDER_ORIGIN := Vector2(400, 1500)
const ZONE_CENTER := Vector2(700, 1200)
const ESCAPE_TARGET := Vector2(1500, 1900)

var game: Node = null
var failed := false

func fail(message: String) -> void:
        if failed:
                return
        failed = true
        push_error("Defend position test failed: " + message)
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

func w2s(world: Vector2) -> Vector2:
        return world * game.zoom_level + game.camera_offset

func mouse_press(pos: Vector2) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = true
        ev.position = pos
        game._input(ev)

func mouse_move(pos: Vector2, relative := Vector2.ZERO) -> void:
        var ev := InputEventMouseMotion.new()
        ev.position = pos
        ev.relative = relative
        game._input(ev)

func mouse_release(pos: Vector2) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = false
        ev.position = pos
        game._input(ev)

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

func zone_rect() -> Rect2:
        return Rect2(game.defend_zone_center - Vector2(game.DEFEND_ZONE_HALF, game.DEFEND_ZONE_HALF), Vector2(game.DEFEND_ZONE_HALF * 2.0, game.DEFEND_ZONE_HALF * 2.0))

func inside_zone(p: Vector2) -> bool:
        return zone_rect().has_point(p)

func defenders_alive() -> Array:
        var alive: Array = []
        for unit in game.active_defend_zone.get("participants", []):
                if is_instance_valid(unit) and unit.health > 0:
                        alive.append(unit)
        return alive

func all_settled() -> bool:
        if game.active_defend_zone.is_empty():
                return false
        var alive := defenders_alive()
        if alive.size() != 12:
                return false
        # settled means REORGANIZED: the slot book must already reflect the
        # survivor count, otherwise a settled pre-casualty square would pass
        # while the regroup timer is still counting down
        if game.active_defend_zone.get("slots", {}).size() != 12:
                return false
        for unit in alive:
                if unit.target != null or unit.moving or unit.path_pending:
                        return false
                if not inside_zone(unit.position):
                        return false
                if float(unit.position.distance_to(unit.defend_slot)) > 12.0:
                        return false
        return true

func wait_until(predicate: Callable, timeout: float) -> bool:
        var elapsed := 0.0
        while elapsed < timeout:
                if predicate.call():
                        return true
                await create_timer(0.25).timeout
                elapsed += 0.25
        return predicate.call()

func clear_center_of_obstacles(center: Vector2) -> Vector2:
        # Deterministic: probe a wide, fixed lattice of candidate centers,
        # nearest first (no RNG), until one is free of trees/buildings so the
        # formation spacing checks stay stable. The original 9-candidate spiral
        # was not enough around the spec point: every candidate sat inside the
        # dense forest lattice, the probe silently fell back to the tree-covered
        # original center, and a tree right next to one grid slot then forced
        # the movement system's obstacle nudge to break the exact 4x4 spacing.
        var offsets: Array = [Vector2.ZERO]
        for oy in range(-20, 21):
                for ox in range(-20, 21):
                        if ox == 0 and oy == 0:
                                continue
                        offsets.append(Vector2(float(ox) * 80.0, float(oy) * 80.0))
        offsets.sort_custom(func(a: Vector2, b: Vector2) -> bool:
                return a.length_squared() < b.length_squared())
        for offset in offsets:
                var candidate: Vector2 = center + offset
                # keep the zone comfortably inside the map so the placement
                # center never needs the engine's map-edge clamp
                if candidate.x < -2800.0 or candidate.x > 2800.0 or candidate.y < 400.0 or candidate.y > 3200.0:
                        continue
                # the placement taps of this suite must land on the map, never on
                # the HUD cluster (is_over_hud swallows such presses), so reuse
                # the game's own HUD choke point to reject covered candidates
                var tap_screen: Vector2 = candidate * game.zoom_level + game.camera_offset
                if game.is_over_hud(tap_screen):
                        continue
                var clear := true
                for tree_pos in game.tree_positions:
                        if candidate.distance_to(tree_pos) < game.DEFEND_ZONE_HALF + 90.0:
                                clear = false
                                break
                if not clear:
                        continue
                for structure in game.buildings:
                        if is_instance_valid(structure) and structure.health > 0 and candidate.distance_to(structure.position) < game.DEFEND_ZONE_HALF + 80.0:
                                clear = false
                                break
                if not clear:
                        continue
                for structure in game.enemy_buildings:
                        if is_instance_valid(structure) and structure.health > 0 and candidate.distance_to(structure.position) < game.DEFEND_ZONE_HALF + 80.0:
                                clear = false
                                break
                if clear:
                        return candidate
        return center

func place_zone_via_mouse(center: Vector2) -> void:
        mouse_press(w2s(center))
        mouse_release(w2s(center))

func place_zone_via_touch(center: Vector2) -> void:
        touch_press(w2s(center))
        touch_release(w2s(center))
        game.ignore_emulated_mouse_for_touch = false

func _initialize() -> void:
        game = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        game.enemy_enabled = false
        game.fog.set_enabled(false)
        for existing in game.units.duplicate():
                if is_instance_valid(existing):
                        game.units.erase(existing)
                        existing.queue_free()
        await process_frame

        var center: Vector2 = clear_center_of_obstacles(ZONE_CENTER)
        var defenders: Array = []
        for i in range(16):
                defenders.append(make(0, DEFENDER_ORIGIN + Vector2(float(i % 4) * 40.0, float(i / 4) * 40.0)))
        await process_frame

        # --- 1. the HUD button exists and follows the selection ---
        check(is_instance_valid(game.defend_zone_button), "the Defend Position HUD button must exist")
        check(not game.defend_zone_button.visible, "the button stays hidden with no combat selection")
        game.selected.clear()
        game.selected.append(defenders[0])
        game.add_selection(defenders[0])
        check(game.defend_zone_button.visible, "selecting one combat unit reveals the button")
        check(game.defend_zone_button.text == "Defend Position", "the idle label reads Defend Position")

        # --- 3a. placement is refused without combat units (clear selection first) ---
        game.clear_selection()
        check(not game.defend_zone_button.visible, "clearing the selection hides the button again")
        game.defend_zone_target_mode = true
        game.selected.clear()
        place_zone_via_mouse(center)
        check(not game.defend_zone_target_mode, "a placement tap without combat units clears the mode")
        check(game.active_defend_zone.is_empty(), "no zone is created without combat units")

        # --- 2 + 3b. mouse placement works, ESC cancels first, targeting owns drags ---
        game.selected.clear()
        for unit in defenders:
                game.add_selection(unit)
        game.begin_defend_zone_targeting()
        check(game.defend_zone_target_mode, "the button arms the targeting mode")
        check(game.defend_zone_button.text == "Defend Position: TAP MAP", "the targeting label reads TAP MAP")
        # a long mouse drag inside a targeting mode must stay a no-op
        mouse_press(w2s(center))
        mouse_move(w2s(center) + Vector2(90, 0), Vector2(90, 0))
        mouse_release(w2s(center) + Vector2(90, 0))
        check(game.defend_zone_target_mode, "a drag inside the targeting mode neither places nor cancels")
        check(game.active_defend_zone.is_empty(), "a drag inside the targeting mode places nothing")
        var esc := InputEventKey.new()
        esc.keycode = KEY_ESCAPE
        esc.pressed = true
        game._input(esc)
        check(not game.defend_zone_target_mode, "ESC cancels the targeting mode")
        game.begin_defend_zone_targeting()
        place_zone_via_mouse(center)
        check(not game.defend_zone_target_mode, "the placement tap disarms the targeting mode")
        check(not game.active_defend_zone.is_empty(), "a mouse click on the map places the zone")
        check(game.defend_zone_center == center, "the zone is centered on the tapped point")
        check(game.defend_zone_visible, "the zone becomes visible while the command is active")
        check(game.defend_zone_button.text == "Defend Position: ACTIVE", "the active label reads ACTIVE")

        # --- 4. 16 defenders take a balanced 4x4 square: unique, inside, evenly spaced ---
        var slots: Dictionary = game.active_defend_zone.get("slots", {})
        check(slots.size() == 16, "every defender owns exactly one slot, got %d" % slots.size())
        var xs: Array = []
        var ys: Array = []
        var slot_list: Array = []
        for unit in slots:
                slot_list.append(slots[unit])
                if not xs.has(slots[unit].x):
                        xs.append(slots[unit].x)
                if not ys.has(slots[unit].y):
                        ys.append(slots[unit].y)
                check(inside_zone(slots[unit]), "slot %s must sit inside the square zone" % str(slots[unit]))
                check(is_instance_valid(unit) and unit.defend_zone_managed, "each defender is managed by the zone")
                check(unit.defend_zone_half == game.DEFEND_ZONE_HALF, "each defender carries the zone geometry")
        check(xs.size() == 4 and ys.size() == 4, "16 defenders form a 4x4 grid (xs=%d, ys=%d)" % [xs.size(), ys.size()])
        var min_gap := INF
        for a in range(slot_list.size()):
                for b in range(a + 1, slot_list.size()):
                        min_gap = minf(min_gap, slot_list[a].distance_to(slot_list[b]))
        check(min_gap >= 30.0, "no two slots overlap (min gap %.1f)" % min_gap)

        # --- 5. the overlay mirrors the square; --- 6. camera moves cannot drag it ---
        var overlay: Node = game.defend_zone_overlay
        check(is_instance_valid(overlay) and overlay.zone_visible, "the square overlay is drawn while active")
        check(overlay.zone_center == game.defend_zone_center and overlay.zone_half == game.DEFEND_ZONE_HALF, "the overlay draws the exact square")
        var slots_before: Dictionary = {}
        for unit in slots:
                slots_before[unit] = unit.defend_slot
        game.camera_offset += Vector2(240, -160)
        game.zoom_level = 1.6
        game.update_view()
        check(game.defend_zone_center == center, "a camera pan + zoom never moves the zone")
        check(overlay.zone_center == center and overlay.zone_half == game.DEFEND_ZONE_HALF, "the overlay stays anchored in world space")
        for unit in slots_before:
                check(unit.defend_slot == slots_before[unit], "the formation slots ignore the camera")
        game.camera_offset -= Vector2(240, -160)
        game.zoom_level = 1.0
        game.update_view()

        # --- settle: wait for the defenders to reach their slots ---
        var assembled_pred := func() -> bool:
                for unit in defenders:
                        if unit.moving or unit.path_pending:
                                return false
                return true
        var assembled := await wait_until(assembled_pred, 20.0)
        check(assembled, "all 16 defenders must reach their square slots")

        # --- 7. an enemy entering from the north is engaged automatically ---
        var north := make_enemy(center + Vector2(0, -160), 0.0, 3000)
        var engaged_pred := func() -> bool:
                for unit in defenders:
                        if is_instance_valid(unit) and unit.target == north:
                                return true
                return false
        var engaged := await wait_until(engaged_pred, 4.0)
        check(engaged, "a defender must engage the enemy that entered the zone")
        north.queue_free()
        game.units.erase(north)
        await process_frame
        var disengaged_pred := func() -> bool:
                for unit in defenders:
                        if is_instance_valid(unit) and unit.target != null:
                                return false
                return true
        await wait_until(disengaged_pred, 6.0)

        # --- 8. three enemies from different directions are engaged simultaneously ---
        var east := make_enemy(center + Vector2(180, 40), 0.0, 3000)
        var west := make_enemy(center + Vector2(-180, -40), 0.0, 3000)
        var south := make_enemy(center + Vector2(20, 180), 0.0, 3000)
        await process_frame
        var simultaneous_pred := func() -> bool:
                var targets: Array = []
                for unit in defenders:
                        if is_instance_valid(unit) and unit.target != null and not targets.has(unit.target):
                                targets.append(unit.target)
                return targets.size() >= 3
        var simultaneous := await wait_until(simultaneous_pred, 6.0)
        check(simultaneous, "enemies entering from different directions must be engaged simultaneously")

        # --- 9. an escaping enemy is never chased outside the square ---
        # The runner spawns in a far corner of the square so it can leave before
        # any defender can close into weapon reach (it outruns them, 150 vs 105),
        # carries medic data (attack_target() early-returns for medics, so a
        # lucky hit can never flip it into a retaliation chase that would pin it
        # inside the zone) and detects nothing itself (no self-acquired pin).
        # The defenders still engage it through the zone allocator, which is the
        # behavior this scenario actually verifies.
        var runner := make_enemy(center + Vector2(-180, -180), 150.0, 3000)
        runner.apply_soldier_data(game.MEDIC_DATA)
        runner.speed = 150.0
        runner.attack_damage = 0
        runner.max_health = 3000
        runner.health = 3000
        runner.detection_range = 0.0
        await process_frame
        var runner_pred := func() -> bool:
                for unit in defenders:
                        if is_instance_valid(unit) and unit.target == runner:
                                return true
                return false
        var runner_engaged := await wait_until(runner_pred, 6.0)
        check(runner_engaged, "the escaping enemy is engaged while it is inside the zone")
        runner.move_to(ESCAPE_TARGET, false)
        await create_timer(6.0).timeout
        check(not inside_zone(runner.position), "the runner must have escaped the square for the check")
        for unit in defenders:
                if not is_instance_valid(unit):
                        continue
                check(inside_zone(unit.position), "no defender may stand outside the square (unit at %s)" % str(unit.position))
                check(unit.target != runner, "a defender must drop a target that left the zone")
        east.queue_free()
        west.queue_free()
        south.queue_free()
        runner.queue_free()
        for enemy in [east, west, south, runner]:
                game.units.erase(enemy)
        await process_frame

        # --- 10. casualties during combat prune the roster, the command survives ---
        check(defenders_alive().size() == 16, "the whole roster is alive before the casualties")
        for i in range(4):
                defenders[i].take_damage(99999)
        await process_frame
        await process_frame
        check(defenders_alive().size() == 12, "the dead defenders are pruned from the participants")
        check(not game.active_defend_zone.is_empty(), "casualties must not cancel the command")
        check(game.defend_zone_visible, "the zone stays visible while defenders survive")

        # --- 11. after combat the 12 survivors reorganize into a fresh balanced square ---
        var regrouped := await wait_until(all_settled, 30.0)
        check(regrouped, "the 12 survivors must reorganize and settle inside the square")
        var new_slots: Dictionary = game.active_defend_zone.get("slots", {})
        check(new_slots.size() == 12, "the reorganized formation owns 12 slots, got %d" % new_slots.size())
        var new_xs: Array = []
        var new_ys: Array = []
        var new_list: Array = []
        for unit in new_slots:
                new_list.append(new_slots[unit])
                if not new_xs.has(new_slots[unit].x):
                        new_xs.append(new_slots[unit].x)
                if not new_ys.has(new_slots[unit].y):
                        new_ys.append(new_slots[unit].y)
                check(inside_zone(new_slots[unit]), "reorganized slots stay inside the zone")
        check(new_xs.size() == 4 and new_ys.size() == 3, "12 survivors form a balanced 4x3 square (xs=%d, ys=%d)" % [new_xs.size(), new_ys.size()])
        var new_min_gap := INF
        for a in range(new_list.size()):
                for b in range(a + 1, new_list.size()):
                        new_min_gap = minf(new_min_gap, new_list[a].distance_to(new_list[b]))
        check(new_min_gap >= 30.0, "no two reorganized slots overlap (min gap %.1f)" % new_min_gap)
        for unit in defenders_alive():
                check(inside_zone(unit.position), "every survivor stands inside the square after reorganizing")

        # --- 12. Hold Position still works for a defender ---
        var holder: Node2D = defenders_alive()[0]
        holder.hold_position = true
        var far_enemy := make_enemy(center + Vector2(150, 150), 0.0, 3000)
        await create_timer(2.0).timeout
        check(is_instance_valid(holder) and holder.target == null, "a holding defender is never pulled by the allocator")
        check(is_instance_valid(holder) and float(holder.position.distance_to(holder.defend_slot)) < 26.0, "a holding defender stays at its slot")
        check(far_enemy.health >= far_enemy.max_health or holder.target == null, "a holding defender fights only within weapon reach")
        holder.hold_position = false
        far_enemy.queue_free()
        game.units.erase(far_enemy)
        await process_frame

        # --- 13. a manual move order cancels the command ---
        check(not game.active_defend_zone.is_empty(), "the command is still active before the manual order")
        var survivors: Array = defenders_alive()
        check(survivors.size() == 12, "12 survivors remain before the manual order")
        var mover: Node2D = survivors[0]
        mover.move_to(DEFENDER_ORIGIN, false)
        check(game.active_defend_zone.is_empty(), "a manual order must cancel Defend Position")
        for unit in survivors:
                check(is_instance_valid(unit) and not unit.defend_zone_managed, "every defender is released after the manual order")
        check(not game.defend_zone_visible, "the square disappears when the command ends")
        check(not is_instance_valid(game.defend_zone_overlay) or not game.defend_zone_overlay.zone_visible, "the overlay clears with the command")

        # --- 2b. touch placement parity on a fresh command ---
        game.selected.clear()
        for unit in survivors:
                if is_instance_valid(unit):
                        game.add_selection(unit)
        check(game.defend_zone_button.visible, "the button returns with a fresh combat selection")
        game.begin_defend_zone_targeting()
        check(game.defend_zone_target_mode, "the targeting mode arms again")
        place_zone_via_touch(center + Vector2(40, 0))
        check(not game.active_defend_zone.is_empty(), "a phone touch on the map places the zone too")
        check(game.defend_zone_center == center + Vector2(40, 0), "the touch tap centers the zone exactly")
        var touch_roster: Array = defenders_alive()
        game.cancel_defend_zone("")
        check(game.active_defend_zone.is_empty() and not game.defend_zone_visible, "an explicit cancel releases the command cleanly")
        for unit in touch_roster:
                check(is_instance_valid(unit) and not unit.defend_zone_managed and unit.defend_zone_half == 0.0, "released defenders carry no zone state")

        if failed:
                return
        print("Defend position tests: PASS")
        quit(0)
