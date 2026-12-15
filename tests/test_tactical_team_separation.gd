extends SceneTree

# FIX 3 + FIX 4 - tactical state and wall construction batches are PER-TEAM.
# Simultaneous Team 0 and Team 1 commands must never overwrite each other:
# two patrol routes, two defend zones, two protect-building zones, two
# shielded-advance formations, two volley focuses and two wall batches all
# coexist, and each team's wall batch may only use ITS OWN idle workers.

var failures := 0

func fail(message: String) -> void:
        failures += 1
        push_error("Tactical separation test failed: " + message)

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

func spawn_workers(game: Node, team: int, count: int, base: Vector2i) -> Array:
        var result: Array = []
        for i in range(count):
                var worker: Node2D = load("res://scenes/unit.tscn").instantiate()
                game.add_child(worker)
                worker.set_team(team)
                game.units.append(worker)
                worker.position = game.grid_to_screen(base + Vector2i(i % 3, i / 3))
                result.append(worker)
        return result

func as_team(game: Node, team: int, body: Callable) -> void:
        var saved: int = int(game.local_player_team)
        game.set_local_player_team(team)
        body.call()
        game.set_local_player_team(saved)

func _initialize() -> void:
        var game: Node = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        await process_frame
        game.enemy_enabled = false
        game.player_auto_attack = false

        # ---------------- A: two independent patrol routes ----------------
        var patrol0: Array = [spawn_soldier(game, 0, game.ARCHER_DATA, game.grid_to_screen(Vector2i(12, 12))),
                        spawn_soldier(game, 0, game.ARCHER_DATA, game.grid_to_screen(Vector2i(13, 12)))]
        var patrol1: Array = [spawn_soldier(game, 1, game.ARCHER_DATA, game.grid_to_screen(Vector2i(27, 27))),
                        spawn_soldier(game, 1, game.ARCHER_DATA, game.grid_to_screen(Vector2i(26, 27)))]
        as_team(game, 0, func():
                game.selected.clear()
                for unit in patrol0: game.selected.append(unit)
                game.issue_patrol_route(game.grid_to_screen(Vector2i(8, 8)), game.grid_to_screen(Vector2i(8, 14))))
        as_team(game, 1, func():
                game.selected.clear()
                for unit in patrol1: game.selected.append(unit)
                game.issue_patrol_route(game.grid_to_screen(Vector2i(31, 31)), game.grid_to_screen(Vector2i(31, 25))))
        var route0: Dictionary = game._active_patrol_by_team.get(0, {})
        var route1: Dictionary = game._active_patrol_by_team.get(1, {})
        check(not route0.is_empty(), "team 0 patrol state exists")
        check(not route1.is_empty(), "team 1 patrol state exists (team 0's route did not cancel it)")
        if not route0.is_empty() and not route1.is_empty():
                check(route0.get("point_a") != route1.get("point_a"), "the two patrol routes are independent routes")
                check(int(route0.get("group_id", -1)) != int(route1.get("group_id", -1)), "patrol group ids are distinct")

        # ---------------- B: two independent defend zones ----------------
        var defenders0: Array = [spawn_soldier(game, 0, game.ARCHER_DATA, game.grid_to_screen(Vector2i(14, 12)))]
        var defenders1: Array = [spawn_soldier(game, 1, game.ARCHER_DATA, game.grid_to_screen(Vector2i(25, 27)))]
        as_team(game, 0, func():
                game.selected.clear()
                for unit in defenders0: game.selected.append(unit)
                game.issue_defend_zone(game.grid_to_screen(Vector2i(6, 18))))
        as_team(game, 1, func():
                game.selected.clear()
                for unit in defenders1: game.selected.append(unit)
                game.issue_defend_zone(game.grid_to_screen(Vector2i(33, 21))))
        var zone0: Dictionary = game._active_defend_zone_by_team.get(0, {})
        var zone1: Dictionary = game._active_defend_zone_by_team.get(1, {})
        check(not zone0.is_empty(), "team 0 defend zone exists")
        check(not zone1.is_empty(), "team 1 defend zone exists (team 0's zone did not replace it)")
        check(route0 == game._active_patrol_by_team.get(0, {}) or not game._active_patrol_by_team.get(0, {}).is_empty(),
                        "team 0 patrol survived team 1's defend command")
        check(not game._active_patrol_by_team.get(1, {}).is_empty(), "team 1 patrol survived team 0's defend command")

        # ---------------- C: two independent protect-building zones ----------------
        var tc0: Node2D = null
        for structure in game.buildings:
                if is_instance_valid(structure) and structure.building_type == "Town Center":
                        tc0 = structure
        var tc1: Node2D = null
        for structure in game.enemy_buildings:
                if is_instance_valid(structure) and structure.building_type == "Town Center":
                        tc1 = structure
        var guards0: Array = [spawn_soldier(game, 0, game.ARCHER_DATA, game.grid_to_screen(Vector2i(12, 10)))]
        var guards1: Array = [spawn_soldier(game, 1, game.ARCHER_DATA, game.grid_to_screen(Vector2i(29, 29)))]
        if tc0 != null:
                as_team(game, 0, func():
                        game.selected.clear()
                        for unit in guards0: game.selected.append(unit)
                        game.issue_protect_building(tc0))
        if tc1 != null:
                as_team(game, 1, func():
                        game.selected.clear()
                        for unit in guards1: game.selected.append(unit)
                        game.issue_protect_building(tc1))
        var protect0: Dictionary = game._active_protect_zone_by_team.get(0, {})
        var protect1: Dictionary = game._active_protect_zone_by_team.get(1, {})
        check(not protect0.is_empty(), "team 0 protect zone exists")
        check(not protect1.is_empty(), "team 1 protect zone exists (team 0's zone did not replace it)")
        if not protect0.is_empty() and not protect1.is_empty():
                check(protect0.get("building") != protect1.get("building"), "each team protects its OWN building")

        # ---------------- D: two independent shielded formations ----------------
        var shield_pair0: Array = [spawn_soldier(game, 0, game.LARGE_SHIELD_BEARER_DATA, game.grid_to_screen(Vector2i(15, 13))),
                        spawn_soldier(game, 0, game.LARGE_SHIELD_BEARER_DATA, game.grid_to_screen(Vector2i(16, 13)))]
        var ranged_pair0: Array = [spawn_soldier(game, 0, game.ARCHER_DATA, game.grid_to_screen(Vector2i(15, 14))),
                        spawn_soldier(game, 0, game.ARCHER_DATA, game.grid_to_screen(Vector2i(16, 14)))]
        var shield_pair1: Array = [spawn_soldier(game, 1, game.LARGE_SHIELD_BEARER_DATA, game.grid_to_screen(Vector2i(24, 26))),
                        spawn_soldier(game, 1, game.LARGE_SHIELD_BEARER_DATA, game.grid_to_screen(Vector2i(23, 26)))]
        var ranged_pair1: Array = [spawn_soldier(game, 1, game.ARCHER_DATA, game.grid_to_screen(Vector2i(24, 25))),
                        spawn_soldier(game, 1, game.ARCHER_DATA, game.grid_to_screen(Vector2i(23, 25)))]
        as_team(game, 0, func():
                game.selected.clear()
                for unit in shield_pair0 + ranged_pair0: game.selected.append(unit)
                game.issue_shielded_advance(game.grid_to_screen(Vector2i(10, 20))))
        as_team(game, 1, func():
                game.selected.clear()
                for unit in shield_pair1 + ranged_pair1: game.selected.append(unit)
                game.issue_shielded_advance(game.grid_to_screen(Vector2i(29, 19))))
        var shield0: Dictionary = game._active_shielded_formation_by_team.get(0, {})
        var shield1: Dictionary = game._active_shielded_formation_by_team.get(1, {})
        check(not shield0.is_empty(), "team 0 shielded formation exists")
        check(not shield1.is_empty(), "team 1 shielded formation exists (team 0's formation did not clear it)")

        # ---------------- E: two independent volley focuses ----------------
        var archers0: Array = []
        for i in range(6):
                archers0.append(spawn_soldier(game, 0, game.ARCHER_DATA, game.grid_to_screen(Vector2i(10 + i % 3, 16 + i / 3))))
        var archers1: Array = []
        for i in range(6):
                archers1.append(spawn_soldier(game, 1, game.ARCHER_DATA, game.grid_to_screen(Vector2i(29 - i % 3, 23 + i / 3))))
        as_team(game, 0, func():
                game.selected.clear()
                for unit in archers0: game.selected.append(unit)
                game.issue_volley_focus(game.grid_to_screen(Vector2i(20, 20))))
        as_team(game, 1, func():
                game.selected.clear()
                for unit in archers1: game.selected.append(unit)
                game.issue_volley_focus(game.grid_to_screen(Vector2i(19, 19))))
        var volley0: Dictionary = game._pending_volley_focus_by_team.get(0, {})
        var volley1: Dictionary = game._pending_volley_focus_by_team.get(1, {})
        check(not volley0.is_empty(), "team 0 volley focus exists")
        check(not volley1.is_empty(), "team 1 volley focus exists (team 0's volley did not cancel it)")

        # ---------------- F: per-frame processors advance BOTH teams ----------------
        var pos_a0: Vector2 = patrol0[0].position
        game.process_active_patrol_route(0.05)
        game.process_active_defend_zone(0.05)
        game.process_active_protect_zone(0.05)
        game.process_pending_shielded_advance(0.05)
        game.process_pending_volley_focus(0.05)
        check(not game._active_patrol_by_team.get(0, {}).is_empty(), "team 0 patrol survived per-frame processing")
        check(not game._active_patrol_by_team.get(1, {}).is_empty(), "team 1 patrol survived per-frame processing")
        check(not game._active_defend_zone_by_team.get(1, {}).is_empty(), "team 1 defend zone survived per-frame processing")
        check(not game._pending_volley_focus_by_team.get(1, {}).is_empty(), "team 1 volley survived per-frame processing")

        # ---------------- G: two independent wall batches (FIX 4) ----------------
        game.enemy_resources = {"wood": 9000, "food": 9000, "gold": 9000, "stone": 9000}
        var wall_team0_ok := false
        var wall0_start := Vector2.ZERO
        for dx in range(-2, 3):
                for dy in range(-2, 3):
                        var start: Vector2 = game.grid_to_screen(Vector2i(4 + dx, 24 + dy))
                        var end: Vector2 = game.grid_to_screen(Vector2i(4 + dx, 26 + dy))
                        game.pending_building_team = 0
                        game.wall_preview_mode = true
                        game.wall_preview_has_start = true
                        game.wall_preview_start_pos = start
                        game.wall_preview_end_pos = end
                        game.wall_preview_start_snapped = false
                        game.wall_preview_end_snapped = false
                        game._set_tactical_team(0)
                        game.confirm_wall_preview()
                        game.wall_preview_mode = false
                        game.wall_preview_has_start = false
                        game._set_tactical_team(game.local_player_team)
                        if not (game._wall_batch_by_team.get(0, []) as Array).is_empty():
                                wall_team0_ok = true
                                wall0_start = start
                                break
                if wall_team0_ok:
                        break
        check(wall_team0_ok, "team 0 wall batch started")
        var wall_team1_ok := false
        for dx in range(-2, 3):
                for dy in range(-2, 3):
                        var start: Vector2 = game.grid_to_screen(Vector2i(35 + dx, 24 + dy))
                        var end: Vector2 = game.grid_to_screen(Vector2i(35 + dx, 26 + dy))
                        game.pending_building_team = 1
                        game.wall_preview_mode = true
                        game.wall_preview_has_start = true
                        game.wall_preview_start_pos = start
                        game.wall_preview_end_pos = end
                        game.wall_preview_start_snapped = false
                        game.wall_preview_end_snapped = false
                        game._set_tactical_team(1)
                        game.confirm_wall_preview()
                        game.wall_preview_mode = false
                        game.wall_preview_has_start = false
                        game._set_tactical_team(game.local_player_team)
                        if not (game._wall_batch_by_team.get(1, []) as Array).is_empty():
                                wall_team1_ok = true
                                break
                if wall_team1_ok:
                        break
        check(wall_team1_ok, "team 1 wall batch started (team 0's batch was not replaced)")
        check(not (game._wall_batch_by_team.get(0, []) as Array).is_empty(), "team 0 batch still alive after team 1's wall command")

        # FIX 4 core: each team's batch workers are ONLY that team's workers.
        var workers0: Array = game._wall_batch_workers_by_team.get(0, [])
        var workers1: Array = game._wall_batch_workers_by_team.get(1, [])
        for worker in workers0:
                check(is_instance_valid(worker) and int(worker.team) == 0, "team 0 batch worker belongs to team 0")
        for worker in workers1:
                check(is_instance_valid(worker) and int(worker.team) == 1, "team 1 batch worker belongs to team 1 (never an opposing idle worker)")
        var zero_worker_set: Dictionary = {}
        for worker in workers0:
                zero_worker_set[worker.get_instance_id()] = true
        for worker in workers1:
                check(not zero_worker_set.has(worker.get_instance_id()), "no worker serves both wall batches")

        # Both batches progress to completion independently through the REAL
        # build path (add_build_work -> building_completed -> advance).
        for round_index in range(24):
                game._set_tactical_team(0)
                var batch0: Array = game._wall_batch_by_team.get(0, [])
                if not batch0.is_empty():
                        var site0: Node2D = batch0[game.wall_batch_index]
                        if is_instance_valid(site0):
                                site0.add_build_work(10000.0)
                game._set_tactical_team(1)
                var batch1: Array = game._wall_batch_by_team.get(1, [])
                if not batch1.is_empty():
                        var site1: Node2D = batch1[game.wall_batch_index]
                        if is_instance_valid(site1):
                                site1.add_build_work(10000.0)
                game._set_tactical_team(game.local_player_team)
                if (game._wall_batch_by_team.get(0, []) as Array).is_empty() and (game._wall_batch_by_team.get(1, []) as Array).is_empty():
                        break
                await process_frame
        check((game._wall_batch_by_team.get(0, []) as Array).is_empty(), "team 0 wall batch finished completely")
        check((game._wall_batch_by_team.get(1, []) as Array).is_empty(), "team 1 wall batch finished completely")

        if failures == 0:
                print("Tactical separation tests: PASS")
                quit(0)
        else:
                quit(1)
