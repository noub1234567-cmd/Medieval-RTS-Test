extends SceneTree

# Patrol Command test suite — every scenario of the feature spec:
#  1. the HUD button exists, follows the combat selection and cycles the
#     configuration labels (Patrol -> TAP POINT A -> TAP POINT B -> ACTIVE)
#  2. configuration parity: a mouse pair of taps and a phone pair of touches
#     both issue the route; too-close points are rejected; ESC cancels; a drag
#     inside the targeting mode neither places nor cancels
#  3. scenario 1: the selected units move continuously back and forth between
#     Point A and Point B (waypoints swap A->B->A without any new order)
#  4. scenario 2: an enemy inside the detection radius is stopped and engaged
#     once it is within the small engagement radius
#  5. scenario 3: an enemy retreating beyond the engagement radius is dropped
#     at once - the patroller never follows it past the engagement circle and
#     immediately resumes the route toward the SAME waypoint (never restarts)
#  6. scenario 4: when every enemy inside the engagement radius is killed the
#     patrol resumes on its own and continues the route
#  7. scenario 5: several enemies inside the engagement radius are engaged
#     while an escaping one is ignored (no chase past the boundary)
#  8. scenario 6: a fighting patroller never leaves its permitted engagement
#     area (position stays inside the anchor circle) nor the patrol corridor
#  9. scenario 7: a manual move order, a manual attack order and Hold Position
#     each cancel that unit's patrol; the rest of the squad keeps patrolling
# 10. scenario 8: deselecting the units does NOT cancel the command, Defend
#     Position takes the patrollers over cleanly, and units NOT on patrol keep
#     their untouched auto-attack behavior

const ROUTE_CENTER := Vector2(700, 1200)
const ESCAPE_TARGET := Vector2(2300, 1900)
const MANUAL_TARGET := Vector2(-900, 400)

var game: Node = null
var failed := false
var point_a: Vector2 = Vector2.ZERO
var point_b: Vector2 = Vector2.ZERO

func fail(message: String) -> void:
        if failed:
                return
        failed = true
        push_error("Patrol test failed: " + message)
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

func make_runner(pos: Vector2) -> Node2D:
        # The escaping raider carries medic data (attack_target() early-returns
        # for medics, so a lucky hit can never flip it into a retaliation chase
        # that would pin it beside the route) and detects nothing itself.
        var unit: Node2D = make(1, pos)
        unit.apply_soldier_data(game.MEDIC_DATA)
        unit.speed = 150.0
        unit.attack_damage = 0
        unit.max_health = 3000
        unit.health = 3000
        unit.detection_range = 0.0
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

func mouse_tap(world: Vector2) -> void:
        mouse_press(w2s(world))
        mouse_release(w2s(world))

func touch_tap_world(world: Vector2) -> void:
        var ev := InputEventScreenTouch.new()
        ev.pressed = true
        ev.position = w2s(world)
        game._input(ev)
        var end := InputEventScreenTouch.new()
        end.pressed = false
        end.position = w2s(world)
        game._input(end)
        game.ignore_emulated_mouse_for_touch = false

func seg_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
        var ab := b - a
        var length_squared := ab.length_squared()
        if length_squared < 0.001:
                return p.distance_to(a)
        var t := clampf((p - a).dot(ab) / length_squared, 0.0, 1.0)
        return p.distance_to(a + ab * t)

func patrol_units() -> Array:
        var alive: Array = []
        for unit in game.active_patrol.get("participants", []):
                if is_instance_valid(unit) and unit.health > 0 and unit.patrol_active:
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

func clear_ground_near(center: Vector2) -> Vector2:
        # Deterministic nearest-first lattice probe (no RNG): find a spot clear
        # of trees and buildings so the route corridor and the engagement
        # circles stay free of obstacle nudges.
        var offsets: Array = [Vector2.ZERO]
        for oy in range(-16, 17):
                for ox in range(-16, 17):
                        if ox == 0 and oy == 0:
                                continue
                        offsets.append(Vector2(float(ox) * 80.0, float(oy) * 80.0))
        offsets.sort_custom(func(a: Vector2, b: Vector2) -> bool:
                return a.length_squared() < b.length_squared())
        for offset in offsets:
                var candidate: Vector2 = center + offset
                if candidate.x < -2800.0 or candidate.x > 2800.0 or candidate.y < 400.0 or candidate.y > 3200.0:
                        continue
                var tap_screen: Vector2 = candidate * game.zoom_level + game.camera_offset
                if game.is_over_hud(tap_screen):
                        continue
                var clear := true
                for tree_pos in game.tree_positions:
                        if candidate.distance_to(tree_pos) < 170.0:
                                clear = false
                                break
                if not clear:
                        continue
                for structure in game.buildings:
                        if is_instance_valid(structure) and structure.health > 0 and candidate.distance_to(structure.position) < 170.0:
                                clear = false
                                break
                if not clear:
                        continue
                for structure in game.enemy_buildings:
                        if is_instance_valid(structure) and structure.health > 0 and candidate.distance_to(structure.position) < 170.0:
                                clear = false
                                break
                if clear:
                        return candidate
        return center

func issue_route_via_mouse(a: Vector2, b: Vector2) -> void:
        game.begin_patrol_targeting()
        check(game.patrol_target_mode, "the Patrol button arms the targeting mode")
        mouse_tap(a)
        check(game.patrol_point_a_set, "the first tap places Point A")
        mouse_tap(b)
        check(not game.patrol_target_mode, "the second tap issues the route and disarms the mode")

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

        point_a = clear_ground_near(ROUTE_CENTER)
        point_b = clear_ground_near(point_a + Vector2(600, 0))
        if point_b.distance_to(point_a) < game.PATROL_MIN_POINT_DISTANCE:
                point_b = point_a + Vector2(600, 0)
        var midpoint: Vector2 = (point_a + point_b) * 0.5
        var patrol: Array = []
        for i in range(4):
                patrol.append(make(0, point_a + Vector2(float(i % 2) * 44.0 - 22.0, float(i / 2) * 44.0 - 22.0)))
        await process_frame

        # --- 1. the HUD button exists and follows the selection ---
        check(is_instance_valid(game.patrol_button), "the Patrol HUD button must exist")
        check(not game.patrol_button.visible, "the button stays hidden with no combat selection")
        game.selected.clear()
        game.add_selection(patrol[0])
        check(game.patrol_button.visible, "selecting one combat unit reveals the button")
        check(game.patrol_button.text == "Patrol", "the idle label reads Patrol")
        game.clear_selection()
        check(not game.patrol_button.visible, "clearing the selection hides the button again")

        # --- 2. configuration flow: labels, ESC, drag guard, too-close reject ---
        for unit in patrol:
                game.add_selection(unit)
        game.begin_patrol_targeting()
        check(game.patrol_target_mode, "the targeting mode arms")
        check(game.patrol_button.text == "Patrol: TAP POINT A", "the label asks for Point A")
        mouse_press(w2s(point_a))
        mouse_move(w2s(point_a) + Vector2(90, 0), Vector2(90, 0))
        mouse_release(w2s(point_a) + Vector2(90, 0))
        check(game.patrol_target_mode, "a drag inside the targeting mode neither places nor cancels")
        check(not game.patrol_point_a_set, "a drag inside the targeting mode places nothing")
        var esc := InputEventKey.new()
        esc.keycode = KEY_ESCAPE
        esc.pressed = true
        game._input(esc)
        check(not game.patrol_target_mode, "ESC cancels the targeting mode")
        game.begin_patrol_targeting()
        mouse_tap(point_a)
        check(game.patrol_point_a_set, "the first tap places Point A")
        check(game.patrol_button.text == "Patrol: TAP POINT B", "the label asks for Point B")
        check(is_instance_valid(game.patrol_route_overlay) and game.patrol_route_overlay.pending_visible, "Point A is already visible during configuration")
        mouse_tap(point_a + Vector2(40, 0))
        check(game.patrol_target_mode and game.patrol_point_a_set, "a too-close Point B is rejected")
        mouse_tap(point_b)
        check(not game.patrol_target_mode, "the second tap issues the route")
        check(not game.active_patrol.is_empty(), "the patrol command is active")
        check(game.active_patrol.get("point_a") == point_a and game.active_patrol.get("point_b") == point_b, "the route stores the exact two points")
        check(game.patrol_button.text == "Patrol: ACTIVE", "the active label reads ACTIVE")
        check(game.patrol_route_overlay.route_visible, "the route overlay (A, B and the connecting line) is visible while active")

        # --- 3. every participant owns the route and marches at once ---
        check(patrol_units().size() == 4, "all four selected combat units joined the route")
        for unit in patrol:
                check(unit.patrol_active, "each patroller carries the route")
                check(unit.patrol_waypoint == point_a, "each patroller starts toward Point A")
        var marching_pred := func() -> bool:
                for unit in patrol:
                        if not unit.moving and not unit.path_pending:
                                return false
                return true
        check(await wait_until(marching_pred, 5.0), "every patroller starts marching immediately")

        # --- 4. scenario 1: continuous back-and-forth between A and B ---
        var swap_to_b := func() -> bool:
                for unit in patrol:
                        if is_instance_valid(unit) and unit.patrol_waypoint == point_b:
                                return true
                return false
        check(await wait_until(swap_to_b, 30.0), "a patroller that reached Point A swaps its waypoint to Point B")
        var reached_b := func() -> bool:
                for unit in patrol:
                        if is_instance_valid(unit) and unit.position.distance_to(point_b) < 55.0:
                                return true
                return false
        check(await wait_until(reached_b, 30.0), "the patroller physically reaches Point B")
        var swap_back_a := func() -> bool:
                for unit in patrol:
                        if is_instance_valid(unit) and unit.patrol_waypoint == point_a:
                                return true
                return false
        check(await wait_until(swap_back_a, 30.0), "the route turns around at Point B and heads back to Point A")
        for unit in patrol:
                var corridor := seg_distance(unit.position, point_a, point_b)
                check(corridor <= 300.0, "patrollers stay inside the route corridor (deviation %.0f)" % corridor)

        # --- 5. scenario 2: an enemy inside the detection radius is engaged ---
        var sentry := make_enemy(midpoint + Vector2(0, 60), 0.0, 3000)
        await process_frame
        var engaged_pred := func() -> bool:
                for unit in patrol_units():
                        if unit.target == sentry:
                                return true
                return false
        check(await wait_until(engaged_pred, 25.0), "a patroller engages the enemy that enters its radius")
        var damaged_pred := func() -> bool:
                return sentry.health < sentry.max_health
        check(await wait_until(damaged_pred, 12.0), "the engagement deals damage to the intruder")
        var fighter: Node2D = null
        for unit in patrol_units():
                if unit.target == sentry:
                        fighter = unit
        check(fighter != null, "the engaging patroller is identified")
        var waypoint_before_fight: Vector2 = fighter.patrol_waypoint
        sentry.queue_free()
        game.units.erase(sentry)
        await process_frame
        var disengaged := func() -> bool:
                for unit in patrol_units():
                        if unit.target != null:
                                return false
                return true
        check(await wait_until(disengaged, 10.0), "the killed/removed enemy releases every patroller")
        check(fighter.patrol_waypoint == waypoint_before_fight, "the route continues toward the SAME waypoint (never restarts)")
        var resumed := func() -> bool:
                return fighter.moving or fighter.path_pending
        check(await wait_until(resumed, 8.0), "the patroller resumes marching after the fight")

        # --- 6. scenario 3 + 6: an escaping enemy is never chased past the circle ---
        var runner := make_runner(midpoint + Vector2(20, 0))
        await process_frame
        var runner_pred := func() -> bool:
                for unit in patrol_units():
                        if unit.target == runner:
                                return true
                return false
        check(await wait_until(runner_pred, 25.0), "the runner is engaged while it stands inside the engagement radius")
        var chaser: Node2D = null
        for unit in patrol_units():
                if unit.target == runner:
                        chaser = unit
        check(chaser != null, "the chasing patroller is identified")
        var anchor: Vector2 = chaser.patrol_anchor
        runner.move_to(ESCAPE_TARGET, false)
        # Sample the whole escape: while the target is held, the patroller must
        # stay inside its engagement circle; once the runner is out, the target
        # must drop and the route must resume without any pursuit.
        var dropped := false
        var escaped := false
        var elapsed := 0.0
        while elapsed < 14.0:
                await create_timer(0.25).timeout
                elapsed += 0.25
                if not is_instance_valid(chaser) or not is_instance_valid(runner):
                        break
                if chaser.target == runner:
                        check(chaser.position.distance_to(anchor) <= chaser.PATROL_ENGAGE_RADIUS + 1.0,
                                "a fighting patroller never leaves its engagement circle (dist %.1f)" % chaser.position.distance_to(anchor))
                if runner.position.distance_to(anchor) > chaser.PATROL_ENGAGE_RADIUS:
                        escaped = true
                        if chaser.target != runner:
                                dropped = true
                                break
        check(escaped, "the runner must have left the engagement radius for the check")
        check(dropped or (is_instance_valid(chaser) and chaser.target != runner), "the escaping enemy is dropped the moment it leaves the engagement radius")
        check(is_instance_valid(chaser) and chaser.patrol_ignored.has(runner.get_instance_id()), "the escaped enemy is briefly ignored so it can never drag the patrol")
        check(is_instance_valid(chaser) and chaser.target != runner, "no patroller may keep chasing the escaped enemy")
        var runner_far := func() -> bool:
                return is_instance_valid(runner) and seg_distance(runner.position, point_a, point_b) > 800.0
        check(await wait_until(runner_far, 12.0), "the runner really escaped the patrol area")
        for unit in patrol_units():
                check(seg_distance(unit.position, point_a, point_b) <= 300.0,
                        "no patroller may leave the patrol corridor after an enemy escapes (deviation %.0f)" % seg_distance(unit.position, point_a, point_b))
        var resumed_route := func() -> bool:
                if not is_instance_valid(chaser):
                        return false
                return (chaser.moving or chaser.path_pending) and chaser.target == null
        check(await wait_until(resumed_route, 10.0), "the patroller returns to its patrol route after the escape")
        runner.queue_free()
        game.units.erase(runner)
        await process_frame

        # --- 7. scenario 4: all enemies inside the radius killed -> patrol resumes ---
        var weak := make_enemy(midpoint + Vector2(-10, 20), 0.0, 30)
        await process_frame
        var weak_pred := func() -> bool:
                for unit in patrol_units():
                        if unit.target == weak:
                                return true
                return false
        check(await wait_until(weak_pred, 25.0), "the weak intruder is engaged")
        var weak_id := weak.get_instance_id()
        var killed := func() -> bool:
                for u in game.units:
                        if is_instance_valid(u) and u.get_instance_id() == weak_id:
                                return u.health > 0
                return true
        check(await wait_until(killed, 20.0), "the patrol kills the enemy inside its engagement radius")
        check(await wait_until(disengaged, 10.0), "every patroller releases the dead enemy")
        var back_on_route := func() -> bool:
                for unit in patrol_units():
                        if not unit.moving and not unit.path_pending:
                                return false
                return true
        check(await wait_until(back_on_route, 10.0), "the patrol resumes the A-to-B route after the fight")
        for unit in patrol_units():
                check(unit.patrol_active, "the patrol command survives combat")

        # --- 8. scenario 5: several enemies engaged, the escaping one ignored ---
        var east := make_enemy(midpoint + Vector2(0, -40), 0.0, 3000)
        var west := make_enemy(midpoint + Vector2(6, 46), 0.0, 3000)
        var raider := make_runner(midpoint + Vector2(-30, 10))
        await process_frame
        var multi_pred := func() -> bool:
                var targets: Array = []
                for unit in patrol_units():
                        if unit.target != null and not targets.has(unit.target):
                                targets.append(unit.target)
                return targets.size() >= 2
        check(await wait_until(multi_pred, 25.0), "several enemies inside the engagement radius are engaged simultaneously")
        raider.move_to(ESCAPE_TARGET, false)
        elapsed = 0.0
        var raider_dropped := false
        while elapsed < 12.0:
                await create_timer(0.25).timeout
                elapsed += 0.25
                var still_holds := false
                for unit in patrol_units():
                        if not is_instance_valid(unit):
                                continue
                        if unit.target == raider:
                                still_holds = true
                        check(seg_distance(unit.position, point_a, point_b) <= 300.0,
                                "patrollers stay in the corridor while other enemies are engaged")
                if seg_distance(raider.position, point_a, point_b) > 200.0 and not still_holds:
                        raider_dropped = true
                        break
        check(raider_dropped, "the escaping raider is dropped while the nearby enemies stay engaged")
        var others_engaged := func() -> bool:
                var targets: Array = []
                for unit in patrol_units():
                        if unit.target == east or unit.target == west:
                                targets.append(unit.target)
                return targets.size() >= 1
        check(others_engaged.call(), "the enemies that stayed inside the radius remain engaged")
        east.queue_free()
        west.queue_free()
        raider.queue_free()
        for enemy in [east, west, raider]:
                game.units.erase(enemy)
        await process_frame
        check(await wait_until(disengaged, 10.0), "the patrol disengages once the area is clear")
        check(await wait_until(back_on_route, 10.0), "the patrol resumes after the multi-enemy fight")

        # --- 9. scenario 7: manual orders cancel patrol per unit ---
        check(patrol_units().size() == 4, "the whole squad is still on the route before the manual orders")
        var mover: Node2D = patrol_units()[0]
        mover.move_to(MANUAL_TARGET, false)
        await process_frame
        await process_frame
        check(not mover.patrol_active, "a manual move order cancels that unit's patrol")
        check(patrol_units().size() == 3, "the rest of the squad keeps patrolling")
        var attacker: Node2D = patrol_units()[0]
        var dummy := make_enemy(MANUAL_TARGET + Vector2(120, 0), 0.0, 100)
        attacker.attack_target(dummy)
        await process_frame
        await process_frame
        check(not attacker.patrol_active, "a manual attack order cancels that unit's patrol")
        check(patrol_units().size() == 2, "two patrollers remain after the attack order")
        var holder: Node2D = patrol_units()[0]
        holder.hold_position = true
        var holder_released := func() -> bool:
                return not is_instance_valid(holder) or not holder.patrol_active
        check(await wait_until(holder_released, 4.0), "Hold Position ends that unit's patrol")
        check(patrol_units().size() == 1, "Hold Position removed only the holding unit")
        var last_one: Node2D = patrol_units()[0]
        last_one.move_to(MANUAL_TARGET, false)
        await process_frame
        await process_frame
        check(game.active_patrol.is_empty(), "releasing the last patroller closes the command")
        check(not game.patrol_route_overlay.route_visible, "the route overlay clears with the command")
        check(game.patrol_button.text == "Patrol", "the button label returns to Patrol")
        dummy.queue_free()
        game.units.erase(dummy)
        await process_frame

        # --- 10. scenario 8: compatibility with the existing systems ---
        var pair: Array = [patrol[1], patrol[2]]
        game.selected.clear()
        for unit in pair:
                game.add_selection(unit)
        issue_route_via_mouse(point_a + Vector2(30, 0), point_b + Vector2(30, 0))
        check(patrol_units().size() == 2, "a fresh route is issued for the pair")
        game.clear_selection()
        check(not game.active_patrol.is_empty(), "deselecting the units must NOT cancel the patrol")
        check(game.patrol_route_overlay.route_visible, "the route stays visible without any selection")
        var still_marching := func() -> bool:
                for unit in patrol_units():
                        if unit.moving or unit.path_pending:
                                return true
                return false
        check(await wait_until(still_marching, 6.0), "the deselected squad keeps patrolling")
        # Defend Position takes the patrollers over: one zone command per unit.
        for unit in patrol_units():
                game.add_selection(unit)
        game.begin_defend_zone_targeting()
        mouse_tap(point_a + Vector2(240, 260))
        check(not game.active_defend_zone.is_empty(), "Defend Position is issued over the patrollers")
        check(game.active_patrol.get("participants", []).is_empty(), "every patroller left the route roster at once")
        await process_frame
        await process_frame
        check(game.active_patrol.is_empty(), "issuing Defend Position cancels the Patrol command")
        for unit in pair:
                check(is_instance_valid(unit) and not unit.patrol_active, "every patroller is released from the route")
                check(is_instance_valid(unit) and unit.defend_zone_managed, "the defenders now belong to the square zone")
        game.cancel_defend_zone("")
        # Units NOT on patrol keep their untouched auto-attack behavior.
        var loner := make(0, point_a + Vector2(-300, -300))
        var loner_bait := make_enemy(loner.position + Vector2(120, 0), 0.0, 3000)
        await process_frame
        var loner_pred := func() -> bool:
                return is_instance_valid(loner) and loner.target == loner_bait
        check(await wait_until(loner_pred, 5.0), "a unit that never joined a patrol keeps its normal auto-attack")
        loner.queue_free()
        loner_bait.queue_free()
        game.units.erase(loner)
        game.units.erase(loner_bait)
        await process_frame

        # --- 11. touch parity for the whole configuration flow ---
        game.selected.clear()
        game.add_selection(patrol[3])
        game.begin_patrol_targeting()
        check(game.patrol_target_mode, "the targeting mode arms for touch")
        touch_tap_world(point_a + Vector2(-40, 60))
        check(game.patrol_point_a_set, "a touch places Point A")
        touch_tap_world(point_b + Vector2(-40, 60))
        check(not game.patrol_target_mode, "a touch places Point B and issues the route")
        check(not game.active_patrol.is_empty() and game.active_patrol.get("point_a") == point_a + Vector2(-40, 60), "the touch route stores the exact points")
        check(patrol_units().size() == 1, "the single touched unit patrols alone")
        # ESC during configuration (Point A placed, Point B pending). The
        # button cancels an ACTIVE command, so the route is released first.
        game.cancel_patrol_route("")
        game.begin_patrol_targeting()
        touch_tap_world(point_a + Vector2(80, 120))
        check(game.patrol_point_a_set, "Point A placed again for the ESC check")
        var esc2 := InputEventKey.new()
        esc2.keycode = KEY_ESCAPE
        esc2.pressed = true
        game._input(esc2)
        check(not game.patrol_target_mode and not game.patrol_point_a_set, "ESC cancels the configuration mid-route")
        game.cancel_patrol_route("")

        if failed:
                return
        print("Patrol tests: PASS")
        quit(0)
