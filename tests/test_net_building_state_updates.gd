extends SceneTree

# FINAL VERIFICATION Area A/B/C/D/G - late building-state changes AFTER the
# initial spawn event must reach the remote client through the periodic state
# snapshot, and the building-panel mutations must run through the Host:
#   A. a wall replicated as a WALL is later converted to a gate -> the client
#      sees is_gate + the initial gate mode;
#   B. the gate mode changes after spawn -> replicated;
#   C. open/close transitions after spawn -> both replicated;
#   D. an upgrade started after spawn advances over MULTIPLE snapshots and
#      both peers agree on the final level;
#   G. bridge raise/extend and wall attachment after spawn -> replicated;
#   R. client requests for the opposing team's buildings are rejected by the
#      Host without state changes.

const PORT := 47063
const MAX_TICKS := 9000

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var client_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
        push_error("Building state update test failed: " + msg)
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

func replica_of(game: Node, id: int) -> Node:
        return game.mp_net_nodes.get(id)

func wait_replica(meta_key: String, next_phase: int) -> bool:
        var node: Node2D = get_meta(meta_key)
        var id := int(node.get("net_id"))
        if id < 0:
                return false
        if replica_of(client_game, id) != null:
                set_meta(meta_key.trim_suffix("_node") + "_id", id)
                phase = next_phase
        return false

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
                                client_game = load("res://scenes/main.tscn").instantiate()
                                client_game.set("mp_session_path_override", "/root/MPClient/Net")
                                root.add_child(client_game)
                                phase = 1
                1:
                        if tick % 20 == 0 and client_session.role == client_session.Role.ROLE_CLIENT_CONFIG \
                                        and client_game != null and is_instance_valid(client_game):
                                client_game.mp.call("notify_client_world_ready")
                        if host_session.role == host_session.Role.ROLE_IN_MATCH \
                                        and client_session.role == client_session.Role.ROLE_IN_MATCH:
                                set_meta("wait_tick", tick)
                                phase = 2
                2:
                        # A: spawn a team-1 WALL, let it replicate AS A WALL first.
                        if tick - int(get_meta("wait_tick")) < 90:
                                return false
                        if tick % 30 != 0:
                                return false
                        var wall_pos: Vector2 = Vector2.ZERO
                        for dx in range(-4, 5):
                                for dy in range(-4, 5):
                                        var candidate: Vector2 = host_game.grid_to_screen(Vector2i(31 + dx, 24 + dy))
                                        if host_game.is_placement_spot_valid("Wall", candidate):
                                                wall_pos = candidate
                                                break
                                if wall_pos != Vector2.ZERO:
                                        break
                        if not check(wall_pos != Vector2.ZERO, "wall spot found near team-1 base"):
                                return true
                        var wall: Node2D = host_game.create_team_building("Wall", wall_pos, 1, true)
                        host_game.enemy_buildings.append(wall)
                        set_meta("wall_node", wall)
                        set_meta("wall_tick", tick)
                        phase = 3
                3:
                        if tick - int(get_meta("wall_tick")) > 240 and not has_meta("wall_id"):
                                if not wait_replica("wall_node", 4):
                                        if tick - int(get_meta("wall_tick")) > 480:
                                                fail("wall was never replicated as a wall")
                                                return true
                        elif has_meta("wall_id"):
                                phase = 4
                4:
                        # The wall is now known to the client as a WALL. Convert it AFTER
                        # the initial spawn and change its mode: both changes must arrive
                        # through the periodic snapshot (Area A test cases A + B).
                        if tick % 30 != 0:
                                return false
                        var wall: Node2D = get_meta("wall_node")
                        if not check(wall.convert_to_gate(), "host converts the replicated wall into a gate"):
                                return true
                        wall.set_gate_mode("closed")
                        check(not bool(wall.gate_is_open), "host gate closed after conversion")
                        set_meta("gate_tick", tick)
                        phase = 5
                5:
                        if tick - int(get_meta("gate_tick")) > 240:
                                var wall: Node2D = get_meta("wall_node")
                                var replica: Node = replica_of(client_game, int(get_meta("wall_id")))
                                if not check(replica != null and is_instance_valid(replica), "wall replica still exists on the client"):
                                        return true
                                if not check(bool(replica.get("is_gate")), "client sees the LATE wall->gate conversion"):
                                        return true
                                if not check(str(replica.get("gate_mode")) == "closed", "client gate mode is 'closed' (got '%s')" % str(replica.get("gate_mode"))):
                                        return true
                                if not check(not bool(replica.get("gate_is_open")), "client gate is closed after conversion"):
                                        return true
                                print("PASS: late wall->gate conversion + gate mode replicated")
                                var wall_node: Node2D = get_meta("wall_node")
                                wall_node.set_gate_mode("open")
                                set_meta("open_tick", tick)
                                phase = 6
                6:
                        # C1: open transition after spawn.
                        if tick - int(get_meta("open_tick")) > 240:
                                var replica: Node = replica_of(client_game, int(get_meta("wall_id")))
                                if not check(replica != null, "gate replica exists (open phase)"):
                                        return true
                                if not check(bool(replica.get("gate_is_open")), "client sees the gate OPEN transition"):
                                        return true
                                if not check(str(replica.get("gate_mode")) == "open", "client gate mode is 'open'"):
                                        return true
                                print("PASS: gate open transition replicated")
                                var wall_node: Node2D = get_meta("wall_node")
                                wall_node.set_gate_mode("closed")
                                set_meta("close_tick", tick)
                                phase = 7
                7:
                        # C2: close transition after spawn.
                        if tick - int(get_meta("close_tick")) > 240:
                                var replica: Node = replica_of(client_game, int(get_meta("wall_id")))
                                if not check(replica != null, "gate replica exists (close phase)"):
                                        return true
                                if not check(not bool(replica.get("gate_is_open")), "client sees the gate CLOSE transition"):
                                        return true
                                print("PASS: gate close transition replicated")
                                set_meta("house_tick", tick)
                                phase = 8
                8:
                        # D: upgrade started AFTER spawn, advanced over multiple snapshots.
                        if tick % 30 != 0:
                                return false
                        var house_pos: Vector2 = Vector2.ZERO
                        for dx in range(-4, 5):
                                for dy in range(-4, 5):
                                        var candidate: Vector2 = host_game.grid_to_screen(Vector2i(31 + dx, 27 + dy))
                                        if host_game.is_placement_spot_valid("House", candidate):
                                                house_pos = candidate
                                                break
                                if house_pos != Vector2.ZERO:
                                        break
                        if not check(house_pos != Vector2.ZERO, "house spot found"):
                                return true
                        var house: Node2D = host_game.create_team_building("House", house_pos, 1, true)
                        host_game.enemy_buildings.append(house)
                        set_meta("house_node", house)
                        set_meta("house_tick", tick)
                        phase = 9
                9:
                        if tick - int(get_meta("house_tick")) > 240 and not has_meta("house_id"):
                                wait_replica("house_node", 10)
                        elif has_meta("house_id"):
                                phase = 10
                10:
                        if tick % 30 != 0:
                                return false
                        var house: Node2D = get_meta("house_node")
                        house.begin_building_upgrade()
                        if not check(bool(house.is_upgrading), "host starts the house upgrade after spawn"):
                                return true
                        house.add_building_upgrade_work(2.0)
                        set_meta("upg_tick", tick)
                        phase = 11
                11:
                        # Mid-upgrade: the client must see upgrading state + progress.
                        if tick - int(get_meta("upg_tick")) > 240:
                                var replica: Node = replica_of(client_game, int(get_meta("house_id")))
                                if not check(replica != null, "house replica exists (upgrade phase)"):
                                        return true
                                if not check(bool(replica.get("is_upgrading")), "client sees the house UPGRADING state"):
                                        return true
                                var progress: float = float(replica.get("upgrade_progress"))
                                if not check(progress > 0.0 and progress < 100.0,
                                                                "client sees mid-upgrade progress (got %s)" % str(progress)):
                                        return true
                                print("PASS: mid-upgrade state + progress replicated across snapshots")
                                var house: Node2D = get_meta("house_node")
                                house.add_building_upgrade_work(10000.0)
                                if not check(int(house.building_upgrade_level) == 2 and not bool(house.is_upgrading), "host upgrade completed to level 2"):
                                        return true
                                set_meta("upg_done_tick", tick)
                                phase = 12
                12:
                        if tick - int(get_meta("upg_done_tick")) > 240:
                                var replica: Node = replica_of(client_game, int(get_meta("house_id")))
                                if not check(replica != null, "house replica exists (completion phase)"):
                                        return true
                                if not check(int(replica.get("building_upgrade_level")) == 2, "client agrees on final level 2 (got %s)" % str(replica.get("building_upgrade_level"))):
                                        return true
                                if not check(not bool(replica.get("is_upgrading")), "client agrees the upgrade finished"):
                                        return true
                                print("PASS: upgrade completion agrees on both peers")
                                set_meta("bridge_tick", tick)
                                phase = 13
                13:
                        # G1: bridge extended state changes after spawn. A Bridge may only
                        # exist spanning a Trench, so lay the trench first and build the
                        # bridge on top of it (direct creation, like the other phases).
                        if tick % 30 != 0:
                                return false
                        var bridge_pos: Vector2 = Vector2.ZERO
                        for dx in range(-4, 5):
                                for dy in range(-4, 5):
                                        var candidate: Vector2 = host_game.grid_to_screen(Vector2i(31 + dx, 33 + dy))
                                        if host_game.is_placement_spot_valid("Trench", candidate):
                                                bridge_pos = candidate
                                                break
                                if bridge_pos != Vector2.ZERO:
                                        break
                        if not check(bridge_pos != Vector2.ZERO, "trench spot found for the bridge"):
                                return true
                        var trench: Node2D = host_game.create_team_building("Trench", bridge_pos, 1, true)
                        host_game.enemy_buildings.append(trench)
                        var bridge: Node2D = host_game.create_team_building("Bridge", bridge_pos, 1, true)
                        host_game.enemy_buildings.append(bridge)
                        set_meta("bridge_node", bridge)
                        set_meta("bridge_tick", tick)
                        phase = 14
                14:
                        if tick - int(get_meta("bridge_tick")) > 240 and not has_meta("bridge_id"):
                                wait_replica("bridge_node", 15)
                        elif has_meta("bridge_id"):
                                phase = 15
                15:
                        if tick % 30 != 0:
                                return false
                        var bridge: Node2D = get_meta("bridge_node")
                        bridge.set_bridge_extended(false)
                        if not check(not bool(bridge.bridge_extended), "host bridge raised after spawn"):
                                return true
                        set_meta("bridge_raise_tick", tick)
                        phase = 16
                16:
                        if tick - int(get_meta("bridge_raise_tick")) > 240:
                                var replica: Node = replica_of(client_game, int(get_meta("bridge_id")))
                                if not check(replica != null, "bridge replica exists (raise phase)"):
                                        return true
                                if not check(not bool(replica.get("bridge_extended")), "client sees the bridge RAISED after spawn"):
                                        return true
                                print("PASS: bridge raise replicated")
                                var bridge: Node2D = get_meta("bridge_node")
                                bridge.set_bridge_extended(true)
                                set_meta("bridge_extend_tick", tick)
                                phase = 17
                17:
                        if tick - int(get_meta("bridge_extend_tick")) > 240:
                                var replica: Node = replica_of(client_game, int(get_meta("bridge_id")))
                                if not check(replica != null, "bridge replica exists (extend phase)"):
                                        return true
                                if not check(bool(replica.get("bridge_extended")), "client sees the bridge EXTENDED again"):
                                        return true
                                print("PASS: bridge extension replicated")
                                set_meta("attach_tick", tick)
                                phase = 18
                18:
                        # G2: wall attachment installed after spawn (host-side purchase).
                        if tick % 30 != 0:
                                return false
                        host_game.enemy_resources["wood"] = 2000
                        host_game.enemy_resources["gold"] = 2000
                        host_game.enemy_resources["stone"] = 2000
                        var wall: Node2D = get_meta("wall_node")
                        var before_wood: int = int(host_game.enemy_resources["wood"])
                        if not check(host_game._install_wall_attachment_for_team(1, wall, "ballista"), "host installs ballista on the team-1 wall"):
                                return true
                        if not check(int(host_game.enemy_resources["wood"]) < before_wood, "attachment cost deducted exactly once"):
                                return true
                        set_meta("attach_done_tick", tick)
                        phase = 19
                19:
                        if tick - int(get_meta("attach_done_tick")) > 240:
                                var replica: Node = replica_of(client_game, int(get_meta("wall_id")))
                                if not check(replica != null, "gate replica exists (attachment phase)"):
                                        return true
                                if not check(str(replica.get("wall_attachment")) == "ballista", "client sees the LATE wall attachment (got '%s')" % str(replica.get("wall_attachment"))):
                                        return true
                                print("PASS: late wall attachment replicated")
                                set_meta("reject_tick", tick)
                                phase = 20
                20:
                        # R: client requests against the opposing team's property must be
                        # rejected by the Host without changing anything.
                        if tick % 30 != 0:
                                return false
                        var tc: Node2D = null
                        for structure in host_game.buildings:
                                if is_instance_valid(structure) and structure.building_type == "Town Center":
                                        tc = structure
                        if not check(tc != null, "host (team-0) Town Center found"):
                                return true
                        if not check(not bool(tc.get("is_gate")), "host TC is not a gate before the attack"):
                                return true
                        var enemy_bridge: Node2D = get_meta("bridge_node")
                        var bridge_state_before: bool = bool(enemy_bridge.bridge_extended)
                        var host_wood_before: int = int(host_game.team_resources(0).get("wood", 0))
                        set_meta("bridge_state_before", bridge_state_before)
                        set_meta("host_wood_before", host_wood_before)
                        client_session.client_send_command("convert_gate", {"building": int(tc.get("net_id"))}, [])
                        # The host-owned Town Center is not a Bridge and not the client's:
                        # both ownership and type validation must reject the toggle.
                        client_session.client_send_command("bridge_toggle", {"building": int(tc.get("net_id"))}, [])
                        client_session.client_send_command("wall_attachment", {"building": int(tc.get("net_id")), "kind": "arrow_slit"}, [])
                        set_meta("reject_check_tick", tick)
                        phase = 21
                21:
                        if tick - int(get_meta("reject_check_tick")) > 240:
                                var tc: Node2D = null
                                for structure in host_game.buildings:
                                        if is_instance_valid(structure) and structure.building_type == "Town Center":
                                                tc = structure
                                if not check(not bool(tc.get("is_gate")), "opposing-team convert_gate request rejected (host TC unchanged)"):
                                        return true
                                var enemy_bridge: Node2D = get_meta("bridge_node")
                                if not check(bool(enemy_bridge.bridge_extended) == bool(get_meta("bridge_state_before")), "opposing-team bridge_toggle rejected"):
                                        return true
                                if not check(str(tc.get("wall_attachment")) == "", "opposing-team wall_attachment rejected (no attachment, no cost)"):
                                        return true
                                if not check(int(host_game.team_resources(0).get("wood", 0)) == int(get_meta("host_wood_before")), "host resources untouched by rejected requests"):
                                        return true
                                print("PASS: cross-team building mutations rejected without side effects")
                                print("Building state update tests: PASS")
                                quit(0)
                                return true
        return false
