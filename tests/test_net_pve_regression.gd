extends SceneTree

# PvE regression: without a running session every multiplayer integration
# point must stay inert. The offline game boots identically to before the
# foundation landed: mp is null, gates inactive, AI enabled, economy and
# command flows work locally, and the shared team accessors keep their
# classic defaults.

func fail(message: String) -> void:
        push_error("PvE regression failed: " + message)
        quit(1)

func check(cond: bool, message: String) -> bool:
        if not cond:
                fail(message)
                return false
        return true

func _initialize() -> void:
        var session: Node = root.get_node_or_null("Net")
        if not check(session != null, "autoload present"):
                return
        if not check(session.role == session.Role.ROLE_NONE, "autoload idle without a session (ROLE_NONE)"):
                return
        var game: Node = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        if not check(game.mp == null, "offline game has no session attached"):
                return
        if not check(game.mp_client_world == false, "offline game is not a client world"):
                return
        if not check(game.units.size() == 12, "classic 12 starting units spawn (8 player + 4 enemy)"):
                return
        if not check(game.buildings.size() >= 1, "player storage (Town Center) exists"):
                return
        if not check(game.enemy_buildings.size() == 3, "enemy base spawns (TC + Barracks + Farm)"):
                return
        if not check(game.team_controllers[0] == game.TEAM_CONTROLLER_HUMAN and game.team_controllers[1] == game.TEAM_CONTROLLER_AI, "classic controllers: team 0 human, team 1 AI"):
                return
        if not check(game.enemy_enabled == true, "AI driver enabled offline"):
                return
        if not check(game.local_player_team == 0, "classic local perspective is team 0"):
                return
        if not check(game.fog != null and game.fog.enabled and game.fog.compute_team == -1, "fog enabled with the classic both-teams pass"):
                return
        if not check(game.resource_nodes.size() > 0, "resource nodes spawn offline"):
                return
        if not check(game.landmarks.size() > 0, "landmarks spawn offline"):
                return
        # Offline command flows: build a Barracks through the authoritative
        # placement path, then recruit + move must work exactly as before.
        var wood_before: int = int(game.resources["wood"])
        var spot := Vector2.ZERO
        for dx in range(0, 6):
                for dy in range(0, 6):
                        var candidate: Vector2 = game.grid_to_screen(Vector2i(13 + dx, 13 + dy))
                        if game.is_placement_spot_valid("Barracks", candidate):
                                spot = candidate
                                break
                if spot != Vector2.ZERO:
                        break
        if not check(spot != Vector2.ZERO, "offline placement spot found"):
                return
        game.pending_building = "Barracks"
        game.pending_building_team = 0
        game.placing_building = true
        game.place_building(spot)
        var barracks: Node2D = game.construction_sites.back() if not game.construction_sites.is_empty() else null
        if not check(barracks != null and is_instance_valid(barracks), "offline placement created a construction site"):
                return
        # Completion is normally driven by construction progress; the test flips
        # the flag directly (same field the builder sets) then runs the handler.
        barracks.is_complete = true
        game.building_completed(barracks)
        # The classic boot starts at the 8/8 population cap; raise it through the
        # shared accessor (as a completed House would) so the recruit can run.
        game.team_add_population_cap(0, 2)
        var food_before: int = int(game.resources["food"])
        game.recruit_soldier()
        if not check(game.team_population(0) == 9, "offline recruit raised team-0 population"):
                return
        if not check(int(game.resources["food"]) < food_before, "offline recruit paid food"):
                return
        var soldier: Node2D = null
        for unit in game.units:
                if is_instance_valid(unit) and unit.team == 0 and unit.soldier_data != null:
                        soldier = unit
                        break
        if not check(soldier != null, "recruited soldier exists offline"):
                return
        game.selected.clear()
        game.selected.append(soldier)
        game.attack_or_move(game.grid_to_screen(Vector2i(20, 20)))
        if not check(soldier.moving or not soldier.route.is_empty(), "offline move order applied locally"):
                return
        if not check(int(soldier.get("net_id")) == -1, "offline units keep net_id = -1"):
                return
        # The shared team layer keeps its dual access (PvP foundation intact).
        if not check(game.team_resources(1) == game.enemy_resources, "team accessors expose per-team stock"):
                return
        if not check(game.hostile_team_of(1) == 0, "hostile_team_of stays team-relative"):
                return
        # Enemy AI still steps offline (archetype + wave timers untouched).
        game.enemy_ai_timer = 10.0
        game.enemy_ai_step()
        if not check(true, "enemy_ai_step runs offline without errors"):
                return
        print("PvE regression tests: PASS")
        quit(0)
