extends SceneTree

# FIX 1 - equal starting conditions for Team 0 and Team 1.
# Part A boots a game and runs the dedicated PvP initialization path
# (mp_equalize_pvp_start, exactly what mp_host_start_match calls): both
# teams must end up with the SAME building mix, the same 8 workers, the
# same Town Center level, the same stock, population, caps and mirrored
# base positions. Part B re-boots a plain offline game and verifies the
# classic PvE start (8 vs 4 workers, TC-only vs TC+Barracks+Farm) is
# completely untouched.

var failures := 0

func fail(message: String) -> void:
        failures += 1
        push_error("PvP equal start test failed: " + message)

func check(cond: bool, message: String) -> void:
        if not cond:
                fail(message)

func count_workers(game: Node, team: int) -> int:
        var n := 0
        for unit in game.units:
                if is_instance_valid(unit) and unit.team == team and unit.soldier_data == null:
                        n += 1
        return n

func buildings_of(game: Node, team: int) -> Dictionary:
        var kinds := {}
        for structure in game.team_buildings(team):
                if is_instance_valid(structure) and structure.health > 0:
                        kinds[str(structure.building_type)] = int(kinds.get(str(structure.building_type), 0)) + 1
        return kinds

func town_center_of(game: Node, team: int) -> Node2D:
        for structure in game.team_buildings(team):
                if is_instance_valid(structure) and structure.building_type == "Town Center":
                        return structure
        return null

func _initialize() -> void:
        # --- A: the dedicated PvP initialization path ---
        var pvp: Node = load("res://scenes/main.tscn").instantiate()
        root.add_child(pvp)
        await process_frame
        pvp.mp_equalize_pvp_start()
        await process_frame

        check(count_workers(pvp, 0) == 8, "team 0 fields 8 starting workers (got %d)" % count_workers(pvp, 0))
        check(count_workers(pvp, 1) == 8, "team 1 fields 8 starting workers (got %d)" % count_workers(pvp, 1))

        var zero_kinds: Dictionary = buildings_of(pvp, 0)
        var one_kinds: Dictionary = buildings_of(pvp, 1)
        check(zero_kinds == one_kinds, "identical building mix (%s vs %s)" % [str(zero_kinds), str(one_kinds)])
        check(int(zero_kinds.get("Town Center", 0)) == 1, "exactly one Town Center for team 0 (%s)" % str(zero_kinds))
        check(int(one_kinds.get("Town Center", 0)) == 1, "exactly one Town Center for team 1 (%s)" % str(one_kinds))
        check(int(zero_kinds.get("Barracks", 0)) == 1, "team 0 owns one Barracks (%s)" % str(zero_kinds))
        check(int(zero_kinds.get("Farm", 0)) == 1, "team 0 owns one Farm (%s)" % str(zero_kinds))

        check(pvp.team_resources(0) == pvp.team_resources(1), "identical starting stock")
        check(int(pvp.team_resources(0).get("wood", 0)) == 500, "500 wood for both teams")
        check(pvp.team_population(0) == pvp.team_population(1), "identical starting population (%d vs %d)" % [pvp.team_population(0), pvp.team_population(1)])
        check(pvp.team_population_cap(0) == pvp.team_population_cap(1), "identical population caps")
        check(pvp.team_storage_capacity(0) == pvp.team_storage_capacity(1), "identical storage capacity")

        var tc0: Node2D = town_center_of(pvp, 0)
        var tc1: Node2D = town_center_of(pvp, 1)
        check(tc0 != null and tc1 != null, "both Town Centers exist")
        if tc0 != null and tc1 != null:
                check(int(tc0.town_center_level) == int(tc1.town_center_level),
                                "identical Town Center levels (%d vs %d)" % [int(tc0.town_center_level), int(tc1.town_center_level)])
                var cell0: Vector2i = pvp.world_to_grid(tc0.position)
                var cell1: Vector2i = pvp.world_to_grid(tc1.position)
                check(pvp.mp_mirror_cell(cell0) == cell1,
                                "bases are mirrored (%s mirrored is %s, team 1 at %s)" % [str(cell0), str(pvp.mp_mirror_cell(cell0)), str(cell1)])
        # Starting workers stay inside their own base quadrant (balanced, no
        # cross-map spawns) and never overlap the other team's worker cells.
        var zero_cells: Dictionary = {}
        for unit in pvp.units:
                if is_instance_valid(unit) and unit.team == 0 and unit.soldier_data == null:
                        zero_cells[pvp.world_to_grid(unit.position)] = true
        for unit in pvp.units:
                if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data == null:
                        var cell: Vector2i = pvp.world_to_grid(unit.position)
                        check(not zero_cells.has(cell), "team-1 worker cell %s never duplicates a team-0 worker cell" % str(cell))

        # --- B: the classic PvE boot is untouched ---
        var pve: Node = load("res://scenes/main.tscn").instantiate()
        root.add_child(pve)
        await process_frame
        check(count_workers(pve, 0) == 8, "PvE keeps 8 team-0 workers (got %d)" % count_workers(pve, 0))
        check(count_workers(pve, 1) == 4, "PvE keeps 4 team-1 workers (got %d)" % count_workers(pve, 1))
        var pve_zero: Dictionary = buildings_of(pve, 0)
        var pve_one: Dictionary = buildings_of(pve, 1)
        check(int(pve_zero.get("Town Center", 0)) == 1 and int(pve_zero.get("Barracks", 0)) == 0,
                        "PvE team 0 keeps the classic TC-only start (%s)" % str(pve_zero))
        check(int(pve_one.get("Barracks", 0)) == 1 and int(pve_one.get("Farm", 0)) == 1,
                        "PvE enemy base keeps Barracks + Farm (%s)" % str(pve_one))
        check(int(pve.team_population(1)) == 4, "PvE enemy population starts at 4 (got %d)" % int(pve.team_population(1)))

        if failures == 0:
                print("PvP equal start tests: PASS")
                quit(0)
        else:
                quit(1)
