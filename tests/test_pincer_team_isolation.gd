extends SceneTree

# FINAL VERIFICATION Area E/F - the Pincer Flank attack chain is TEAM-AWARE:
#   1. issue_pincer_formation_attack starts the monitor for the COMMANDING
#      team (the old code hardcoded team 0, so a team-1 pincer could never
#      record its opening hit through the host);
#   2. notify_tactical_attack_hit resolves the pincer owner by the ATTACKER's
#      team and activates the tactic for that team;
#   3. pincer_tactic_group_id is per-team: team 1's completion cannot clear
#      or overwrite team 0's group id, and both tactics can be active at the
#      same time;
#   4. the pincer AREA queue of one team is not blocked by the other team's
#      active pincer tactic (the old gate checked team 0 for both teams).

var failures := 0

func fail(message: String) -> void:
        failures += 1
        push_error("Pincer team isolation test failed: " + message)

func check(cond: bool, message: String) -> void:
        if not cond:
                fail(message)

func spawn_soldier(game: Node, team: int, data: Resource, pos: Vector2) -> Node2D:
        var unit: Node2D = load("res://scenes/unit.tscn").instantiate()
        game.add_child(unit)
        unit.set_team(team)
        unit.apply_soldier_data(data)
        game.units.append(unit)
        unit.position = pos
        return unit

func as_team(game: Node, team: int, body: Callable) -> void:
        var saved: int = int(game.local_player_team)
        game.set_local_player_team(team)
        body.call()
        game.set_local_player_team(saved)

func make_pincer_state(game: Node, team: int, infantry: Array, left: Array, right: Array) -> void:
        # Build the SAME dictionary shape the real toggle_pincer_flank flow
        # produces once the formation has assembled, but without walking time:
        # this test isolates the team-ownership logic, not unit pathfinding.
        var all: Array = infantry + left + right
        var group_id: int = int(game.next_formation_group_id)
        game.next_formation_group_id += 1
        var destinations: Dictionary = {}
        for unit in all:
                unit.formation_group_id = group_id
                destinations[unit] = unit.position
        as_team(game, team, func():
                game.pending_pincer_flank.clear()
                game.active_pincer_flank = {
                        "center": infantry.duplicate(),
                        "left": left.duplicate(),
                        "right": right.duplicate(),
                        "participants": all.duplicate(),
                        "destinations": destinations,
                        "forward": Vector2.RIGHT,
                        "group_id": group_id,
                        "elapsed": 0.0,
                        "target": null,
                        "attack_pending": false,
                        "cavalry_release_timer": -1.0,
                })

func aim_target_at(enemy: Node2D, toward: Node2D) -> void:
        enemy.has_facing_order = true
        enemy.facing_direction = (toward.position - enemy.position).normalized()

func complete_pincer(game: Node, infantry: Array, left: Array, right: Array, enemy: Node2D) -> void:
        aim_target_at(enemy, infantry[0])
        game.notify_tactical_attack_hit(infantry[0], enemy)
        game.notify_tactical_attack_hit(left[0], enemy)
        game.notify_tactical_attack_hit(left[1], enemy)
        game.notify_tactical_attack_hit(right[0], enemy)
        game.notify_tactical_attack_hit(right[1], enemy)

func _initialize() -> void:
        var game: Node = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        await process_frame
        game.enemy_enabled = false
        game.player_auto_attack = false

        # ---------------- Team 0 pincer: issue the attack through the REAL path ----------------
        var inf0: Array = [spawn_soldier(game, 0, game.LIGHT_INFANTRY_DATA, game.grid_to_screen(Vector2i(14, 13))),
                        spawn_soldier(game, 0, game.LIGHT_INFANTRY_DATA, game.grid_to_screen(Vector2i(15, 13)))]
        var cavL0: Array = [spawn_soldier(game, 0, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(12, 15))),
                        spawn_soldier(game, 0, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(12, 16)))]
        var cavR0: Array = [spawn_soldier(game, 0, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(16, 17))),
                        spawn_soldier(game, 0, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(16, 18)))]
        var enemy0: Node2D = spawn_soldier(game, 1, game.LIGHT_INFANTRY_DATA, game.grid_to_screen(Vector2i(14, 15)))
        enemy0.health = 5000
        make_pincer_state(game, 0, inf0, cavL0, cavR0)
        as_team(game, 0, func():
                game.selected.clear()
                for unit in inf0 + cavL0 + cavR0: game.selected.append(unit)
                game.attack_or_move(enemy0.position + Vector2(6.0, 6.0)))
        check(game.active_pincer_flank.get("target", null) == enemy0, "team-0 pincer attack issued; monitor begun for team 0")
        check(game._pincer_flank_monitor_by_team.has(0) and int(game._pincer_flank_monitor_by_team[0]._team_id) == 0, "team-0 monitor bound to team 0")

        complete_pincer(game, inf0, cavL0, cavR0, enemy0)
        check(game.tactic_manager.is_tactic_active("pincer_flank", 0), "team-0 pincer tactic activated for team 0")
        check(int(game._pincer_tactic_group_id_by_team.get(0, -1)) >= 0, "team-0 pincer group id recorded")
        check(int(game._pincer_tactic_group_id_by_team.get(1, -1)) == -1, "team-1 group id still untouched")

        # ---------------- Team 1 pincer: the same flow from the other team ----------------
        var inf1: Array = [spawn_soldier(game, 1, game.LIGHT_INFANTRY_DATA, game.grid_to_screen(Vector2i(40, 38))),
                        spawn_soldier(game, 1, game.LIGHT_INFANTRY_DATA, game.grid_to_screen(Vector2i(41, 38)))]
        var cavL1: Array = [spawn_soldier(game, 1, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(38, 40))),
                        spawn_soldier(game, 1, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(38, 41)))]
        var cavR1: Array = [spawn_soldier(game, 1, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(42, 42))),
                        spawn_soldier(game, 1, game.CAVALRY_DATA, game.grid_to_screen(Vector2i(42, 43)))]
        var enemy1: Node2D = spawn_soldier(game, 0, game.LIGHT_INFANTRY_DATA, game.grid_to_screen(Vector2i(40, 40)))
        enemy1.health = 5000
        make_pincer_state(game, 1, inf1, cavL1, cavR1)

        # Area queue (gate check): team-0's pincer tactic is ACTIVE, but team-1's
        # own gate must not inherit it. The queue advances for team 1.
        var stale: Node2D = spawn_soldier(game, 0, game.LIGHT_INFANTRY_DATA, game.grid_to_screen(Vector2i(36, 36)))
        stale.health = 5000
        as_team(game, 1, func():
                game.pincer_area_targets.clear()
                game.pincer_area_targets.append(stale)
                game.pincer_area_target_index = 0
                game.pincer_area_visible = true
                game._process_pincer_area_queue_for_team())
        var state1: Dictionary = game._active_pincer_flank_by_team.get(1, {})
        check(state1.get("target", null) == stale,
                        "team-1 area queue advanced although team-0's pincer tactic is active (old gate blocked it)")

        # Re-issue the attack on the real target, then complete team-1's pincer.
        for unit in inf1 + cavL1 + cavR1:
                unit.destination = unit.position
                unit.moving = false
                unit.path_pending = false
                unit.target = null
        as_team(game, 1, func():
                game.selected.clear()
                for unit in inf1 + cavL1 + cavR1: game.selected.append(unit)
                game.attack_or_move(enemy1.position + Vector2(6.0, 6.0)))
        state1 = game._active_pincer_flank_by_team.get(1, {})
        check(state1.get("target", null) == enemy1, "team-1 pincer attack issued under team 1 (old code failed here)")
        check(game._pincer_flank_monitor_by_team.has(1) and int(game._pincer_flank_monitor_by_team[1]._team_id) == 1, "team-1 monitor bound to team 1")

        complete_pincer(game, inf1, cavL1, cavR1, enemy1)
        check(game.tactic_manager.is_tactic_active("pincer_flank", 1), "team-1 pincer tactic activated for team 1 (old code failed start_tactic validation)")
        check(game.tactic_manager.is_tactic_active("pincer_flank", 0), "team-0 tactic still active while team-1 pincer completes")
        var group0: int = int(game._pincer_tactic_group_id_by_team.get(0, -1))
        var group1: int = int(game._pincer_tactic_group_id_by_team.get(1, -1))
        check(group0 >= 0 and group1 >= 0 and group0 != group1, "group ids are per-team and distinct (%d vs %d)" % [group0, group1])

        if failures == 0:
                print("Pincer team isolation tests: PASS")
                quit(0)
        else:
                quit(1)
