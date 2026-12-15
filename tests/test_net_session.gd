extends SceneTree

# Phase A - session foundation: host creation, client connection, registry
# team assignment, third-peer rejection, and disconnect cleanup.
#
# Two local ENet peers in one headless process, laid out symmetrically so
# RPC paths match exactly like two production instances:
#   /root/MPHost/Net    (host session, its own SceneMultiplayer)
#   /root/MPClient/Net  (client session, its own SceneMultiplayer)
# The production autoload at /root/Net stays untouched (offline) so the test
# can never disturb real project state.

const PORT := 47001
const MAX_TICKS := 2000

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
        push_error("Session test failed: " + msg)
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
        # Nodes only; peer calls wait for the first frame (node.multiplayer
        # resolves once the nodes are inside an active tree).
        host_session = make_session("MPHost", "/root/MPHost")
        client_session = make_session("MPClient", "/root/MPClient")

func boot() -> bool:
        if not check(host_session != null and client_session != null, "sessions created"):
                return false
        if not check(host_session.multiplayer != null, "host session resolves its API"):
                return false
        if not check(client_session.multiplayer != null, "client session resolves its API"):
                return false
        if not check(host_session.host_game(PORT), "host_game succeeds"):
                return false
        if not check(host_session.role == host_session.Role.ROLE_HOSTING, "host is hosting"):
                return false
        if not check(client_session.join_game("127.0.0.1", PORT), "join_game succeeds"):
                return false
        if not check(client_session.role == client_session.Role.ROLE_JOINING, "client is joining"):
                return false
        # Host game attaches to the host session through the test override path.
        host_game = load("res://scenes/main.tscn").instantiate()
        host_game.set("mp_session_path_override", "/root/MPHost/Net")
        root.add_child(host_game)
        if not check(host_game.mp != null, "host game attached to the session"):
                return false
        if not check(host_game.mp_client_world == false, "host game is NOT a client world"):
                return false
        if not check(host_game.team_controllers[1] == host_game.TEAM_CONTROLLER_HUMAN, "team 1 detached from AI in session"):
                return false
        if not check(host_game.enemy_enabled == false, "AI driver disabled while team 1 is human"):
                return false
        return true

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
                                if not boot():
                                        return true
                                phase = 1
                1:
                        # ENet connect + hello + registry entry + session info.
                        if client_session.role >= client_session.Role.ROLE_CLIENT_CONFIG \
                                        and host_session.role == host_session.Role.ROLE_WAITING_WORLD:
                                if not check(host_session.players.size() == 2, "registry holds host + client"):
                                        return true
                                var client_peer := -1
                                for peer_id in host_session.players.keys():
                                        if int(peer_id) != 1:
                                                client_peer = int(peer_id)
                                if not check(client_peer > 1, "client peer id is not the host id (1)"):
                                        return true
                                if not check(int(host_session.players[client_peer]["team"]) == 1, "registry assigns client team 1"):
                                        return true
                                if not check(int(host_session.players[1]["team"]) == 0, "registry keeps host team 0"):
                                        return true
                                if not check(client_session.is_client_role(), "client session reports client side"):
                                        return true
                                print("PASS: connection + registry teams + controller wiring")
                                phase = 2
                2:
                        # Client world ready -> authoritative match starts on both sides.
                        # (This test drives the client session without a client game, so
                        # the readiness notification is issued by the harness itself.)
                        if tick % 20 == 0 and client_session.role == client_session.Role.ROLE_CLIENT_CONFIG:
                                client_session.notify_client_world_ready()
                        if host_session.role == host_session.Role.ROLE_IN_MATCH \
                                        and client_session.role == client_session.Role.ROLE_IN_MATCH:
                                if not check(host_game.game_paused == false, "host match unpaused"):
                                        return true
                                print("PASS: handshake completed and match started")
                                phase = 3
                3:
                        # A third peer must be rejected (two-player cap).
                        if tick % 30 != 0:
                                return false
                        var third := ENetMultiplayerPeer.new()
                        if not check(third.create_client("127.0.0.1", PORT) == OK, "third peer dials"):
                                return true
                        set_meta("third_peer", third)
                        set_meta("third_start", tick)
                        phase = 4
                4:
                        var third: ENetMultiplayerPeer = get_meta("third_peer")
                        third.poll()
                        var status := third.get_connection_status()
                        if status == MultiplayerPeer.CONNECTION_CONNECTED:
                                fail("third peer must never be accepted")
                                return true
                        # ENet's own connect timeout takes seconds; the property we assert
                        # is "never accepted" plus an intact two-player registry.
                        if tick - int(get_meta("third_start")) > 600:
                                if not check(host_session.players.size() == 2, "registry still two players after rejection"):
                                        return true
                                print("PASS: third peer rejected, registry intact (status=%d)" % status)
                                phase = 5
                5:
                        # Disconnect cleanup: the client leaves, the host session resets.
                        client_session.leave_session("Test disconnect.")
                        set_meta("leave_tick", tick)
                        phase = 6
                6:
                        if host_session.role == host_session.Role.ROLE_NONE \
                                        and host_session.players.is_empty():
                                print("PASS: disconnect cleared the host session")
                                print("Session tests: PASS")
                                quit(0)
                                return true
                        elif tick - int(get_meta("leave_tick")) > 240:
                                fail("host session did not reset after client disconnect")
                                return true
        return false
