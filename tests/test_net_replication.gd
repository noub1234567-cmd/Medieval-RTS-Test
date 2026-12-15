extends SceneTree

# Phase C - world replication with two FULL game instances: the host runs
# the authoritative simulation, the client boots a client-world replica and
# applies replicated spawns, snapshots, economy and despawns.
# Covers: client world bootstrap (no local world objects), initial spawn
# replication, movement snapshot + interpolation, unit death -> despawn,
# building replication, economy sync, and client-side non-simulation.

const PORT := 47031
const MAX_TICKS := 3000

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var client_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
        push_error("Replication test failed: " + msg)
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

func client_unit_replicas(team: int) -> Array:
        var result: Array = []
        for id in client_game.mp_net_nodes.keys():
                var node: Node = client_game.mp_net_nodes[id]
                if is_instance_valid(node) and node.get("team") != null and int(node.get("team")) == team \
                                and node.has_method("net_apply_state"):
                        result.append(node)
        return result

func _initialize() -> void:
        host_session = make_session("MPHost", "/root/MPHost")
        client_session = make_session("MPClient", "/root/MPClient")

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
                                # The client game boots straight into client-world mode.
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
                                print("PASS: both sides in the authoritative match")
                                phase = 2
                2:
                        # Client world bootstrap: NO locally-created world objects, and
                        # the initial replication has arrived.
                        if client_game.units.size() == 0 or client_game.mp_net_nodes.is_empty():
                                if tick % 120 == 0:
                                        fail("client world received no replicas")
                                        return true
                                return false
                        var own_replicas: Array = client_unit_replicas(1)
                        # FIX 1: PvP starts are EQUAL - team 1 now fields the same
                        # 8 starting workers as team 0 (was 4 in the PvE boot).
                        if not check(own_replicas.size() == 8, "client replicated its 8 team-1 starting workers (got %d)" % own_replicas.size()):
                                return true
                        if not check(client_game.buildings.is_empty() == false or client_game.enemy_buildings.size() == 3, "client replicated team-1 base buildings"):
                                return true
                        if not check(client_game.resource_nodes.size() > 0, "client replicated resource nodes"):
                                return true
                        if not check(client_game.enemy_enabled == false, "client runs no AI driver"):
                                return true
                        print("PASS: initial world replicated to the client")
                        phase = 3
                3:
                        # Client sends a move order; the HOST simulates it and the
                        # client replica follows via snapshots + interpolation.
                        var own_replicas: Array = client_unit_replicas(1)
                        var replica: Node2D = own_replicas[0]
                        set_meta("replica_id", int(replica.get("net_id")))
                        set_meta("replica_before", replica.position)
                        var ids: Array = [int(replica.get("net_id"))]
                        client_session.client_send_command("order", {"pos": client_game.grid_to_screen(Vector2i(60, 95))}, ids)
                        set_meta("order_tick", tick)
                        phase = 4
                4:
                        if tick - int(get_meta("order_tick")) > 180:
                                var replica: Node2D = client_game.mp_net_nodes.get(int(get_meta("replica_id")))
                                if not check(replica != null and is_instance_valid(replica), "replica still alive"):
                                        return true
                                var moved: bool = replica.position.distance_to(get_meta("replica_before")) > 8.0 \
                                                or replica.get("net_has_target")
                                if not check(moved, "client replica moved via replicated snapshots"):
                                        return true
                                var authoritative: Node2D = host_session.resolve_node(int(get_meta("replica_id")))
                                if not check(authoritative != null and authoritative.position.distance_to(get_meta("replica_before")) > 8.0, "host unit actually moved"):
                                        return true
                                print("PASS: movement replicated and interpolated on the client")
                                phase = 5
                5:
                        # Economy sync: host delivers gold to team 1; the client's
                        # replicated stock follows.
                        set_meta("gold_before", int(client_game.enemy_resources.get("gold", 0)))
                        host_game.deliver_resource("gold", 120, 1)
                        set_meta("eco_tick", tick)
                        phase = 6
                6:
                        if tick - int(get_meta("eco_tick")) > 120:
                                var expected: int = int(get_meta("gold_before")) + 120
                                if not check(int(client_game.enemy_resources.get("gold", 0)) == expected, "client stock synced with the host economy"):
                                        return true
                                print("PASS: economy replicated (gold +120)")
                                phase = 7
                7:
                        # Death sync: kill a team-1 worker on the host; the client
                        # replica must despawn through the reliable event.
                        var victim: Node2D = null
                        for unit in host_game.units:
                                if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data == null:
                                        victim = unit
                                        break
                        if not check(victim != null, "victim worker found"):
                                return true
                        set_meta("victim_id", int(victim.get("net_id")))
                        if not check(client_game.mp_net_nodes.has(int(get_meta("victim_id"))), "victim was replicated to the client"):
                                return true
                        victim.take_damage(99999)
                        set_meta("death_tick", tick)
                        phase = 8
                8:
                        if tick - int(get_meta("death_tick")) > 180:
                                if not check(not client_game.mp_net_nodes.has(int(get_meta("victim_id"))), "client replica despawned after authoritative death"):
                                        return true
                                print("PASS: unit death replicated as a despawn")
                                phase = 9
                9:
                        # Building replication: the host builds for team 0 (its own base)
                        # inside the client's explored area - place near the client base
                        # so fog marks it explored quickly.
                        var pos := Vector2.ZERO
                        for dx in range(-5, 6):
                                for dy in range(-5, 6):
                                        var candidate: Vector2 = host_game.grid_to_screen(Vector2i(27 + dx, 27 + dy))
                                        if host_game.is_placement_spot_valid("Barracks", candidate):
                                                pos = candidate
                                                break
                                if pos != Vector2.ZERO:
                                        break
                        if not check(pos != Vector2.ZERO, "team-0 placement spot near client base found"):
                                return true
                        var structure: Node2D = host_game.create_team_building("Barracks", pos, 0, true)
                        host_game.buildings.append(structure)
                        set_meta("hostile_building", structure)
                        set_meta("b_tick", tick)
                        phase = 10
                10:
                        if tick - int(get_meta("b_tick")) > 240:
                                var structure: Node2D = get_meta("hostile_building")
                                var id := int(structure.get("net_id"))
                                if not check(id >= 0, "host assigned an id to the new building"):
                                        return true
                                if not check(client_game.mp_net_nodes.has(id), "host building became visible/explored on the client and was replicated"):
                                        return true
                                var replica: Node = client_game.mp_net_nodes.get(id)
                                if not check(replica != null and str(replica.get("building_type")) == "Barracks", "building replica type matches"):
                                        return true
                                print("PASS: hostile building replicated after exploration")
                                print("Replication tests: PASS")
                                quit(0)
                                return true
        return false
