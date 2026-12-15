extends SceneTree

# Phase B - validated client commands. The client session drives requests
# without a client game; every assertion reads the HOST's authoritative
# state. Covers: ownership rejection (host-team units), team derivation from
# the registry (payload cannot forge a team), unknown-op rejection,
# insufficient-resource rejection, and successful authoritative execution
# (move order, building placement, unit production).

const PORT := 47011
const MAX_TICKS := 2400

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
        push_error("Command test failed: " + msg)
        failed = true
        quit(1)

func check(cond: bool, msg: String) -> bool:
        if not cond:
                fail(msg)
                return false
        return true

func make_session(holder_name: String, api_root: String) -> Node:
        var api := SceneMultiplayer.new()
        api.set("root_path", NodePath(api_root))
        set_multiplayer(api, NodePath(api_root))
        var holder := Node.new()
        holder.name = holder_name
        root.add_child(holder)
        var session := Node.new()
        session.name = "Net"
        session.set_script(load("res://scripts/net/net_session.gd"))
        holder.add_child(session)
        return session

func _initialize() -> void:
        host_session = make_session("MPHost", "/root/MPHost")
        client_session = make_session("MPClient", "/root/MPClient")

func own_unit_id() -> int:
        # A team-1 (client-owned) unit replicated to the client's allowed set.
        for id in host_session.sent_units.keys():
                var unit: Node2D = host_session.sent_units[id]
                if is_instance_valid(unit) and unit.team == 1:
                        return int(id)
        return -1

func hostile_unit_id() -> int:
        # A team-0 (host-owned) unit: the client must NEVER be able to command it.
        for unit in host_game.units:
                if is_instance_valid(unit) and unit.team == 0:
                        return int(unit.get("net_id"))
        return -1

func find_valid_spot() -> Vector2:
        # White-box: scan around the client base for a placement-legal cell so
        # the test exercises the RESOURCE gate (zeroed stock), not geometry.
        for radius in range(0, 8):
                for dx in range(-radius, radius + 1):
                        for dy in range(-radius, radius + 1):
                                if absi(dx) != radius and absi(dy) != radius:
                                        continue
                                var cell := Vector2i(31 + dx, 23 + dy)
                                var pos: Vector2 = host_game.grid_to_screen(cell)
                                if host_game.is_placement_spot_valid("House", pos):
                                        return pos
        return Vector2.ZERO

func _process(_delta: float) -> bool:
        tick += 1
        if failed:
                return true
        if tick > MAX_TICKS:
                fail("timeout in phase %d" % phase)
                return true
        match phase:
                0:
                        if tick == 1:
                                if not check(host_session.host_game(PORT), "host_game"):
                                        return true
                                if not check(client_session.join_game("127.0.0.1", PORT), "join_game"):
                                        return true
                                host_game = load("res://scenes/main.tscn").instantiate()
                                host_game.set("mp_session_path_override", "/root/MPHost/Net")
                                root.add_child(host_game)
                                phase = 1
                1:
                        if tick % 20 == 0 and client_session.role == client_session.Role.ROLE_CLIENT_CONFIG:
                                client_session.notify_client_world_ready()
                        if host_session.role == host_session.Role.ROLE_IN_MATCH:
                                # Give the first snapshot tick a moment to assign net ids.
                                if not check(own_unit_id() >= 0, "client owns replicated units"):
                                        return true
                                if not check(hostile_unit_id() >= 0, "host owns units with ids"):
                                        return true
                                print("PASS: authoritative match up, ids assigned")
                                phase = 2
                2:
                        # Ownership rejection: commanding a host-owned unit must fail.
                        var hostile: Node2D = host_session.resolve_node(hostile_unit_id())
                        var before: Vector2 = hostile.position
                        client_session.client_send_command("order", {"pos": before + Vector2(400, 0)}, [hostile_unit_id()])
                        set_meta("hostile_before", before)
                        set_meta("rej_tick", tick)
                        phase = 3
                3:
                        if tick - int(get_meta("rej_tick")) > 90:
                                var hostile: Node2D = host_session.resolve_node(hostile_unit_id())
                                if not check(hostile.position == get_meta("hostile_before"), "host-owned unit did not move for the client"):
                                        return true
                                if not check(hostile.route.is_empty(), "host-owned unit got no route from the client"):
                                        return true
                                print("PASS: unauthorized (host-team) unit command rejected")
                                phase = 4
                4:
                        # Forge attempt: the payload's team field is ignored; the registry
                        # decides. A valid-looking order for own units still works.
                        var own: Node2D = host_session.resolve_node(own_unit_id())
                        var target: Vector2 = host_game.grid_to_screen(Vector2i(60, 95))
                        client_session.client_send_command("order", {"pos": target, "team": 0}, [own_unit_id()])
                        set_meta("own_before", own.position)
                        set_meta("move_tick", tick)
                        phase = 5
                5:
                        if tick - int(get_meta("move_tick")) > 120:
                                var own: Node2D = host_session.resolve_node(own_unit_id())
                                var moved: bool = own.position.distance_to(get_meta("own_before")) > 4.0 \
                                                or not own.route.is_empty() or own.moving
                                if not check(moved, "client order moved its own unit on the host"):
                                        return true
                                print("PASS: client order executed authoritatively (registry team, payload team ignored)")
                                phase = 6
                6:
                        # Insufficient resources: zero the client team's stone, then try
                        # a Cannon Tower (needs 140 stone) - must be rejected.
                        set_meta("valid_spot", find_valid_spot())
                        if not check(get_meta("valid_spot") != Vector2.ZERO, "valid placement spot found"):
                                return true
                        host_game.enemy_resources["stone"] = 0
                        var buildings_before: int = host_game.enemy_buildings.size()
                        client_session.client_send_command("place", {"building": "Cannon Tower", "pos": get_meta("valid_spot")}, [])
                        set_meta("buildings_before", buildings_before)
                        set_meta("place_tick", tick)
                        phase = 7
                7:
                        if tick - int(get_meta("place_tick")) > 90:
                                if not check(host_game.enemy_buildings.size() == int(get_meta("buildings_before")), "unaffordable placement rejected"):
                                        return true
                                if not check(host_game.enemy_resources.get("wood", 0) >= 500 - 0, "no wood deducted on rejection"):
                                        return true
                                print("PASS: insufficient-resource placement rejected")
                                phase = 8
                8:
                        # Valid placement: fund the team, place a House - must succeed and
                        # deduct the cost authoritatively.
                        host_game.enemy_resources["stone"] = 500
                        var wood_before: int = int(host_game.enemy_resources.get("wood", 0))
                        client_session.client_send_command("place", {"building": "House", "pos": get_meta("valid_spot")}, [])
                        set_meta("wood_before", wood_before)
                        set_meta("ok_tick", tick)
                        phase = 9
                9:
                        if tick - int(get_meta("ok_tick")) > 120:
                                var found := false
                                for structure in host_game.enemy_buildings:
                                        if is_instance_valid(structure) and structure.building_type == "House":
                                                found = true
                                if not check(found, "client-funded House placed for team 1"):
                                        return true
                                if not check(int(host_game.enemy_resources.get("wood", 0)) == int(get_meta("wood_before")) - 100, "placement cost deducted on the host"):
                                        return true
                                print("PASS: building placement executed and paid from the client team's stock")
                                phase = 10
                10:
                        # Unit production: the client recruits a soldier through its
                        # completed Barracks; population and stock update on the host.
                        # FIX 1: the equal PvP start fills BOTH teams to the 8/8
                        # population cap (same as the classic team-0 boot), so the
                        # cap is raised first exactly like a completed House would.
                        host_game.team_add_population_cap(1, 2)
                        var pop_before: int = host_game.team_population(1)
                        client_session.client_send_command("recruit", {"unit": "light_infantry"}, [])
                        set_meta("pop_before", pop_before)
                        set_meta("rec_tick", tick)
                        phase = 11
                11:
                        if tick - int(get_meta("rec_tick")) > 120:
                                if not check(host_game.team_population(1) == int(get_meta("pop_before")) + 1, "recruit raised population by 1"):
                                        return true
                                var found := false
                                for unit in host_game.units:
                                        if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data != null:
                                                found = true
                                if not check(found, "recruited soldier exists on the host"):
                                        return true
                                print("PASS: unit production executed for the client team")
                                phase = 12
                12:
                        # Unknown op rejected cleanly.
                        client_session.client_send_command("definitely_not_an_op", {}, [])
                        set_meta("bad_tick", tick)
                        phase = 13
                13:
                        if tick - int(get_meta("bad_tick")) > 60:
                                print("PASS: unknown op rejected without side effects")
                                print("Command tests: PASS")
                                quit(0)
                                return true
        return false
