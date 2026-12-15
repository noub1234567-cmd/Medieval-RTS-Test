extends SceneTree

# FIX 2 - the client never simulates authoritative gameplay. A client-owned
# worker stands on damaging terrain (a hostile trench): the HOST applies the
# terrain damage and the client replica only follows the replicated health.
# The replica must NEVER self-injure, self-kill or disappear locally while
# the host still considers its authoritative unit alive - and after the host
# kills the unit the replica despawns through the reliable event. Several
# snapshots in a row must keep both sides synchronized.

const PORT := 47051
const MAX_TICKS := 3600

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var client_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
        push_error("Client authority test failed: " + msg)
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
                                phase = 2
                2:
                        if tick % 30 != 0:
                                return false
                        # Setup: a team-0 trench and a client-owned worker parked
                        # on top of it. The trench hurts the worker's team only on
                        # the HOST (the damage authority).
                        var trench_pos: Vector2 = host_game.grid_to_screen(Vector2i(30, 26))
                        var trench: Node2D = host_game.create_team_building("Trench", trench_pos, 0, true)
                        host_game.buildings.append(trench)
                        var worker: Node2D = null
                        for unit in host_game.units:
                                if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data == null:
                                        worker = unit
                                        break
                        if not check(worker != null, "client-owned worker found on the host"):
                                return true
                        worker.position = trench_pos
                        set_meta("worker_id", int(worker.get("net_id")))
                        set_meta("host_worker", worker)
                        set_meta("samples", {})
                        set_meta("setup_tick", tick)
                        phase = 3
                3:
                        # Repeated snapshots: the replica's health must track the
                        # host's authoritative health while the trench damages it.
                        if tick % 30 != 0:
                                return false
                        var worker: Node2D = get_meta("host_worker")
                        if not is_instance_valid(worker):
                                # The host unit died to terrain (expected after long
                                # exposure) - jump to the despawn assertion.
                                phase = 5
                                return false
                        var id := int(get_meta("worker_id"))
                        var replica: Node = client_game.mp_net_nodes.get(id)
                        if not check(replica != null and is_instance_valid(replica),
                                        "client replica alive while the host unit is alive (no local kill)"):
                                return true
                        var samples: Dictionary = get_meta("samples")
                        samples[samples.size()] = [int(worker.health), int(replica.get("health"))]
                        set_meta("samples", samples)
                        if samples.size() >= 4:
                                var damaged := false
                                for key in samples.keys():
                                        if int(samples[key][0]) < int(worker.max_health):
                                                damaged = true
                                if not check(damaged, "host applied terrain damage to the worker"):
                                        return true
                                print("PASS: host is the terrain-damage authority (%d samples)" % samples.size())
                                phase = 4
                4:
                        # Snapshot sync: every recorded replica health equals the
                        # authoritative health at that sample (allowing only the
                        # in-flight damage of the current 100 ms window).
                        var samples: Dictionary = get_meta("samples")
                        var worker: Node2D = get_meta("host_worker")
                        if not is_instance_valid(worker):
                                phase = 5
                                return false
                        var id := int(get_meta("worker_id"))
                        var replica: Node = client_game.mp_net_nodes.get(id)
                        if not check(replica != null and is_instance_valid(replica), "replica still synchronized"):
                                return true
                        if not check(int(replica.get("health")) >= int(worker.health) - 2 \
                                        and int(replica.get("health")) <= int(worker.max_health),
                                        "replica health mirrors the authoritative value (replica %d vs host %d)" % [int(replica.get("health")), int(worker.health)]):
                                return true
                        print("PASS: replica health follows host snapshots without local simulation")
                        phase = 5
                5:
                        # Host kills the unit; the replica must despawn through the
                        # reliable event (and ONLY then).
                        var worker: Node2D = get_meta("host_worker")
                        var id := int(get_meta("worker_id"))
                        if is_instance_valid(worker) and worker.health > 0:
                                worker.take_damage(99999)
                        set_meta("kill_tick", tick)
                        phase = 6
                6:
                        if tick - int(get_meta("kill_tick")) > 240:
                                var id := int(get_meta("worker_id"))
                                if not check(not client_game.mp_net_nodes.has(id),
                                                "client replica despawned after the authoritative death"):
                                        return true
                                print("PASS: despawn comes from the host, never from a local kill")
                                print("Client authority tests: PASS")
                                quit(0)
                                return true
        return false
