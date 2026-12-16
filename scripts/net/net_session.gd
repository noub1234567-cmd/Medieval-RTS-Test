extends Node

# NetSession: Host-authoritative LAN multiplayer session for the RTS.
#
# Architecture (see docs/multiplayer_foundation.md for the full design):
# - Exactly two players. The host runs the ENTIRE simulation (economy, AI
#   hooks, combat, construction, victory) and owns the authoritative state.
#   The client renders replicated state and sends validated command requests.
# - Player registry: peer_id -> team, built ONLY from server-side handshake
#   data. A client never supplies its team; the host derives it from the
#   registry (peer 1 = host = team 0, the single registered client = team 1).
# - Commands: client requests arrive as a whitelisted op + parameters. The
#   host validates ownership (every unit/building id must belong to the
#   sender's registry team), position, and rate, then executes the SAME
#   local gameplay flows under a temporary command context (game.gd
#   mp_execute_remote_command) - no duplicated gameplay logic exists.
# - Replication: reliable world events (spawn/despawn/economy/match-end) +
#   an unreliable 10 Hz state snapshot (positions, health, construction).
#   Units interpolate between snapshots on the client; the client never
#   simulates movement, combat or damage locally.
# - Fog of War privacy: the host sends a hostile unit ONLY while that unit's
#   cell is currently visible to the client team, and a hostile building
#   ONLY once its cell has been explored (traps only while visible). Hidden
#   enemy state never reaches the client's network buffers; the client fog
#   node recomputes its own team's visibility from the replicated entities.
# - PvE safety: with no session running every code path is identical to the
#   offline game (game.mp stays null, unit/building gates see offline games).

signal session_role_changed(role: int)
signal net_status_changed(text: String)
signal session_terminated(reason: String)

const NetGlobalsScript := preload("res://scripts/net/net_globals.gd")

const PROTOCOL_VERSION := 2
const UnitScript := preload("res://scripts/unit.gd")
const BuildingScript := preload("res://scripts/building.gd")
const MAX_COMMAND_UNITS := 1024
const DEFAULT_PORT := 7777
const MIN_PORT := 1024
const MAX_PORT := 65535
const MAX_PLAYERS := 2
const COMMAND_RATE_LIMIT := 30
const STATE_INTERVAL := 0.1
const ECONOMY_INTERVAL := 0.5

enum Role {
        ROLE_NONE,           # offline (classic PvE)
        ROLE_HOSTING,        # ENet server up, waiting for the client
        ROLE_JOINING,        # ENet client connecting
        ROLE_CLIENT_CONFIG,  # handshake done, client world loading
        ROLE_WAITING_WORLD,  # host registered client, waiting for client world
        ROLE_IN_MATCH,       # both players in the authoritative match
}

const HOST_TEAM := 0
const CLIENT_TEAM := 1

var role: int = Role.ROLE_NONE
# Which side of the handshake this session is driving (set by host_game /
# join_game). The authority is always the host side; the client never
# executes gameplay mutations.
var is_host_side := false
var host_port: int = DEFAULT_PORT
var match_seed: int = 0
var match_daynight := false

# Server-side player registry. peer_id -> {"team": int}. The host itself is
# peer 1. Never trust a team value that did not come from this registry.
var players: Dictionary = {}

var game: Node = null
var next_net_id: int = 1
var sent_units: Dictionary = {}
var sent_buildings: Dictionary = {}
# FIX 8: replicated resource nodes are tracked like units/buildings so a
# depleted (or freed) node reliably despawns on the client instead of
# remaining visually available forever.
var sent_resources: Dictionary = {}
var state_clock := 0.0
var economy_clock := 0.0
var command_budget: Dictionary = {}
var command_sequence := 0
var last_command_by_peer: Dictionary = {}
var client_world_ready := false
var last_disconnect_reason := ""

# ---------------- session lifecycle ----------------

func host_game(port: int) -> bool:
        if role != Role.ROLE_NONE:
                _set_status("A session is already running.")
                return false
        var checked_port := clampi(port, MIN_PORT, MAX_PORT)
        var peer := ENetMultiplayerPeer.new()
        var err := peer.create_server(checked_port, MAX_PLAYERS - 1)
        if err != OK:
                _set_status("Could not open port %d (error %d)." % [checked_port, err])
                return false
        multiplayer.multiplayer_peer = peer
        host_port = checked_port
        is_host_side = true
        players = {1: {"team": HOST_TEAM}}
        next_net_id = 1
        last_command_by_peer.clear()
        sent_units.clear()
        sent_buildings.clear()
        sent_resources.clear()
        client_world_ready = false
        role = Role.ROLE_HOSTING
        if not multiplayer.peer_connected.is_connected(_on_peer_connected):
                multiplayer.peer_connected.connect(_on_peer_connected)
        if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
                multiplayer.peer_disconnected.connect(_on_peer_disconnected)
        _set_status("Hosting on port %d - waiting for the second player at %s" % [checked_port, detect_local_ip()])
        session_role_changed.emit(role)
        return true

func join_game(ip: String, port: int) -> bool:
        if role != Role.ROLE_NONE:
                _set_status("A session is already running.")
                return false
        var address := ip.strip_edges()
        if address.is_empty() or not address.is_valid_ip_address():
                _set_status("Invalid host IP address: enter the IPv4 shown on the host screen.")
                return false
        var checked_port := clampi(port, MIN_PORT, MAX_PORT)
        var peer := ENetMultiplayerPeer.new()
        var err := peer.create_client(address, checked_port)
        if err != OK:
                _set_status("Could not start connection (error %d)." % err)
                return false
        multiplayer.multiplayer_peer = peer
        is_host_side = false
        role = Role.ROLE_JOINING
        command_sequence = 0
        if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
                multiplayer.connected_to_server.connect(_on_connected_to_server)
        if not multiplayer.connection_failed.is_connected(_on_connection_failed):
                multiplayer.connection_failed.connect(_on_connection_failed)
        if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
                multiplayer.server_disconnected.connect(_on_server_disconnected)
        _set_status("Connecting to %s:%d ..." % [address, checked_port])
        session_role_changed.emit(role)
        return true

func leave_session(reason: String = "Session closed.") -> void:
        var had_session := role != Role.ROLE_NONE
        role = Role.ROLE_NONE
        is_host_side = false
        players.clear()
        sent_units.clear()
        sent_buildings.clear()
        sent_resources.clear()
        command_budget.clear()
        last_command_by_peer.clear()
        client_world_ready = false
        game = null
        if multiplayer.multiplayer_peer != null:
                multiplayer.multiplayer_peer.close()
                multiplayer.multiplayer_peer = null
        _set_status(reason)
        if had_session:
                session_role_changed.emit(role)
                session_terminated.emit(reason)

# ---------------- peer lifecycle (host side) ----------------

func _on_peer_connected(peer_id: int) -> void:
        if role != Role.ROLE_HOSTING:
                # Not hosting (or session over): refuse any late connection.
                multiplayer.multiplayer_peer.disconnect_peer(peer_id)
                return
        # Hard two-player cap: one registered client plus one that is still
        # completing its handshake. A third connection is rejected outright.
        var known := players.size() - 1
        if known >= MAX_PLAYERS - 1:
                multiplayer.multiplayer_peer.disconnect_peer(peer_id)
                _set_status("A third peer tried to join and was rejected.")
                return
        _set_status("Peer %d connected - waiting for its hello ..." % peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
        if peer_id == 1:
                return
        var was_registered := players.has(peer_id)
        players.erase(peer_id)
        if role == Role.ROLE_IN_MATCH or role == Role.ROLE_WAITING_WORLD:
                var reason := "The other player disconnected."
                last_disconnect_reason = reason
                role = Role.ROLE_NONE
                is_host_side = false
                players.clear()
                if multiplayer.multiplayer_peer != null:
                        multiplayer.multiplayer_peer.close()
                        multiplayer.multiplayer_peer = null
                _set_status(reason)
                session_role_changed.emit(role)
                session_terminated.emit(reason)
        elif was_registered:
                _set_status("Peer %d left before the match started." % peer_id)

# ---------------- handshake ----------------

@rpc("any_peer", "reliable")
func _rpc_c2h_hello(version: int) -> void:
        var sender := multiplayer.get_remote_sender_id()
        if role != Role.ROLE_HOSTING:
                return
        if version != PROTOCOL_VERSION:
                multiplayer.multiplayer_peer.disconnect_peer(sender)
                _set_status("Rejected peer %d: protocol version mismatch." % sender)
                return
        # One registered client max (the host is already in the registry).
        if players.size() >= MAX_PLAYERS:
                multiplayer.multiplayer_peer.disconnect_peer(sender)
                _set_status("Rejected peer %d: the session is full." % sender)
                return
        # The team comes from the SERVER-side registry, never from the client.
        players[sender] = {"team": CLIENT_TEAM}
        role = Role.ROLE_WAITING_WORLD
        session_role_changed.emit(role)
        _set_status("Player registered as Team %d. Waiting for their world ..." % CLIENT_TEAM)
        _rpc_h2c_session_info.rpc_id(sender, {
                "version": PROTOCOL_VERSION,
                "seed": match_seed,
                "daynight": match_daynight,
                "your_team": CLIENT_TEAM,
                "port": host_port,
        })

@rpc("any_peer", "reliable")
func _rpc_c2h_world_ready() -> void:
        var sender := multiplayer.get_remote_sender_id()
        if role != Role.ROLE_WAITING_WORLD or not players.has(sender):
                return
        if game == null or not is_instance_valid(game):
                _set_status("Client world is ready but the host match is not attached.")
                return
        client_world_ready = true
        role = Role.ROLE_IN_MATCH
        session_role_changed.emit(role)
        # The host starts (unpauses) its authoritative match, then replicates the
        # full initial world before letting the client unpause.
        game.call("mp_host_start_match")
        _send_initial_world(sender)
        _rpc_h2c_match_started.rpc_id(sender)
        _set_status("Match running - you are Team %d." % HOST_TEAM)

@rpc("authority", "reliable")
func _rpc_h2c_session_info(info: Dictionary) -> void:
        if role != Role.ROLE_JOINING:
                return
        match_seed = int(info.get("seed", 0))
        match_daynight = bool(info.get("daynight", false))
        var my_team := int(info.get("your_team", CLIENT_TEAM))
        role = Role.ROLE_CLIENT_CONFIG
        session_role_changed.emit(role)
        _set_status("Connected. You are Team %d - loading the match ..." % my_team)
        # The client rebuilds its scene so it boots straight into client mode.
        # (Headless two-peer tests have no current scene; their client game is
        # already a fresh client-world instance, so no reload is needed.)
        var tree := get_tree()
        if game != null and is_instance_valid(game) and game.has_method("restart_match") \
                        and tree != null and tree.current_scene != null:
                game.call("restart_match")

@rpc("authority", "reliable")
func _rpc_h2c_match_started() -> void:
        if role != Role.ROLE_CLIENT_CONFIG and role != Role.ROLE_WAITING_WORLD:
                return
        role = Role.ROLE_IN_MATCH
        session_role_changed.emit(role)
        if game != null and is_instance_valid(game):
                game.call("mp_client_start_match")
        _set_status("Match running - you are Team %d." % CLIENT_TEAM)

func _on_connected_to_server() -> void:
        _rpc_c2h_hello.rpc_id(1, PROTOCOL_VERSION)
        _set_status("Connected - exchanging session info ...")

func _on_connection_failed() -> void:
        _set_status("Connection failed. Check the IP and that both devices are on the same Wi-Fi.")
        role = Role.ROLE_NONE
        multiplayer.multiplayer_peer = null
        session_role_changed.emit(role)

func _on_server_disconnected() -> void:
        var reason := "The host disconnected."
        role = Role.ROLE_NONE
        is_host_side = false
        players.clear()
        multiplayer.multiplayer_peer = null
        _set_status(reason)
        session_role_changed.emit(role)
        session_terminated.emit(reason)

# ---------------- game attachment ----------------

# Called by game.gd on boot and whenever the session role changes. Returns
# true when THIS session now drives the given game (multiplayer only; an
# offline game keeps mp == null and every gate stays inactive).
func attach_game(game_node: Node) -> bool:
        if role == Role.ROLE_NONE or game_node == null:
                return false
        if game != null and game != game_node and is_instance_valid(game):
                return false
        game = game_node
        # The client side renders a replicated world for as long as it stays on
        # the client side of the session (including after match start).
        var client_world := is_client_role()
        game_node.set("mp_client_world", client_world)
        game_node.set("mp_session_team", HOST_TEAM if _is_host_side() else CLIENT_TEAM)
        return true

func _is_host_side() -> bool:
        return is_host_side

func is_client_role() -> bool:
        return role != Role.ROLE_NONE and not is_host_side

func session_team_for_local() -> int:
        return HOST_TEAM if is_host_side else CLIENT_TEAM

func match_seed_value() -> int:
        return match_seed

func match_daynight_value() -> bool:
        return match_daynight

# Server-side registry lookup: the ONLY legitimate source of a peer's team.
func registry_team_for_peer(peer_id: int):
        if players.has(peer_id):
                return players[peer_id]["team"]
        return null

# Strict ownership validation: EVERY id must resolve to a live node owned by
# the sender's registry team; a single failure rejects the whole request.
func resolve_ownership(unit_ids: Array, team: int) -> Array:
        if unit_ids.size() > MAX_COMMAND_UNITS:return []
        var map := _build_id_map()
        var result: Array = []
        var seen: Dictionary = {}
        for id_variant in unit_ids:
                if typeof(id_variant) != TYPE_INT or id_variant < 0 or seen.has(id_variant):return []
                seen[id_variant] = true
                var node: Node = map.get(id_variant)
                if not node is UnitScript or node.is_queued_for_deletion() or node.health <= 0:return []
                if not game.units.has(node) or node.team != team:return []
                result.append(node)
        return result

func resolve_unit(id: int, team: int = -1) -> Node2D:
        var node := resolve_node(id)
        if not node is UnitScript or not game.units.has(node):return null
        if node.is_queued_for_deletion() or node.health <= 0:return null
        if team >= 0 and node.team != team:return null
        return node

func resolve_building(id: int, team: int = -1) -> Node2D:
        var node := resolve_node(id)
        if not node is BuildingScript:return null
        if not game.buildings.has(node) and not game.enemy_buildings.has(node):return null
        if node.is_queued_for_deletion() or node.health <= 0:return null
        if team >= 0 and node.team != team:return null
        return node

func resolve_resource(id: int) -> Node2D:
        var node := resolve_node(id)
        if node == null or not game.resource_nodes.has(node):return null
        if node.is_queued_for_deletion() or node.amount <= 0:return null
        return node

func notify_client_world_ready() -> void:
        if role != Role.ROLE_CLIENT_CONFIG:
                return
        _rpc_c2h_world_ready.rpc_id(1)

func awaiting_client_world() -> bool:
        return role == Role.ROLE_CLIENT_CONFIG

func request_match_config(seed_value: int, daynight: bool) -> void:
        match_seed = clampi(seed_value, 0, 999999999)
        match_daynight = daynight

# ---------------- client -> host commands ----------------

# Client side: send a validated-shape command request. Returns true when the
# request was queued onto the network (the caller must then NOT run the
# action locally).
func client_send_command(op: String, params: Dictionary, unit_ids: Array) -> bool:
        if role != Role.ROLE_IN_MATCH or is_host_side or multiplayer.multiplayer_peer == null:
                return false
        command_sequence += 1
        var cmd := {"op": op, "params": params, "units": unit_ids, "seq": command_sequence}
        return rpc_id(1, "_rpc_c2h_command", cmd) == OK

@rpc("any_peer", "reliable")
func _rpc_c2h_command(cmd: Dictionary) -> void:
        var sender := multiplayer.get_remote_sender_id()
        if not is_host_side or role != Role.ROLE_IN_MATCH:
                return
        if not players.has(sender):
                # Unknown peer: not in the registry -> no team -> no authority.
                return
        var within_budget := _consume_command_budget(sender)
        var seq: Variant = cmd.get("seq")
        if typeof(seq) != TYPE_INT or seq <= 0 or seq <= int(last_command_by_peer.get(sender, 0)):
                send_help_feedback(sender, "Command rejected: invalid or duplicate sequence.")
                _send_command_result(sender, cmd, false)
                return
        last_command_by_peer[sender] = seq
        if not within_budget:
                send_help_feedback(sender, "Command rejected: command rate limit exceeded.")
                _send_command_result(sender, cmd, false)
                return
        if game == null or not is_instance_valid(game):
                _send_command_result(sender, cmd, false)
                return
        var ok: bool = game.call("mp_execute_remote_command", sender, cmd)
        _send_command_result(sender, cmd, ok)

func _send_command_result(sender: int, cmd: Dictionary, ok: bool) -> void:
        _rpc_h2c_event.rpc_id(sender, {"t": "command_result", "seq": cmd.get("seq", -1), "op": cmd.get("op", ""), "ok": ok})

func _consume_command_budget(sender: int) -> bool:
        var now := Time.get_ticks_msec() / 1000
        var entry: Dictionary = command_budget.get(sender, {"second": -1, "count": 0})
        if int(entry["second"]) != int(now):
                entry = {"second": int(now), "count": 0}
        entry["count"] = int(entry["count"]) + 1
        command_budget[sender] = entry
        return int(entry["count"]) <= COMMAND_RATE_LIMIT

# ---------------- host -> client replication ----------------

func mp_server_tick(delta: float) -> void:
        if role != Role.ROLE_IN_MATCH or game == null or not is_instance_valid(game):
                return
        if multiplayer.multiplayer_peer == null:
                return
        _assign_net_ids()
        state_clock -= delta
        if state_clock <= 0.0:
                state_clock = STATE_INTERVAL
                _send_world_diffs()
                _rpc_h2c_state.rpc(_build_state_payload())
        economy_clock -= delta
        if economy_clock <= 0.0:
                economy_clock = ECONOMY_INTERVAL
                _rpc_h2c_state.rpc(_build_economy_payload())

func _assign_net_ids() -> void:
        for node in _tracked_nodes():
                if int(node.get("net_id")) < 0:
                        node.set("net_id", next_net_id)
                        next_net_id += 1

func _tracked_nodes() -> Array:
        # Freed entities (a harvested-out resource node is queue_free()d on the
        # host while its roster entry can linger) must never be touched here:
        # every caller walks the result and reads properties. FIX 8 verification
        # exposed this latent crash - the guards keep roster cleanup order from
        # ever crashing the session tick.
        var result: Array = []
        for unit in game.units:
                if is_instance_valid(unit):
                        result.append(unit)
        for structure in game.buildings:
                if is_instance_valid(structure):
                        result.append(structure)
        for structure in game.enemy_buildings:
                if is_instance_valid(structure):
                        result.append(structure)
        for landmark in game.landmarks:
                if is_instance_valid(landmark):
                        result.append(landmark)
        for node in game.resource_nodes:
                if is_instance_valid(node):
                        result.append(node)
        return result

func _build_id_map() -> Dictionary:
        var map: Dictionary = {}
        for node in _tracked_nodes():
                if is_instance_valid(node) and int(node.get("net_id")) >= 0:
                        var id := int(node.get("net_id"))
                        if map.has(id):map[id] = null
                        else:map[id] = node
        return map

func resolve_node(id: int) -> Node:
        if id < 0 or game == null or not is_instance_valid(game):return null
        var found: Node = null
        for node in _tracked_nodes():
                if is_instance_valid(node) and int(node.get("net_id")) == id:
                        if found != null:return null # Ambiguous IDs are never authoritative identities.
                        found = node
        return found

# Fog-of-war privacy: hostile (team 0) units are replicated only while their
# cell is currently visible to the client team; team 1 units always go.
func _client_may_see_unit(unit: Node2D) -> bool:
        if unit.team == CLIENT_TEAM:
                return true
        var fog: Node = game.fog
        if fog == null or not fog.enabled:
                return true
        return fog.call("is_visible_for_team", unit.position, CLIENT_TEAM)

# Hostile buildings stay shown once explored (classic behavior); traps keep
# their camouflage and need CURRENT visibility.
func _client_may_see_building(structure: Node2D) -> bool:
        if structure.team == CLIENT_TEAM:
                return true
        var fog: Node = game.fog
        if fog == null or not fog.enabled:
                return true
        if structure.is_trap():
                return fog.call("is_visible_for_team", structure.position, CLIENT_TEAM)
        return fog.call("is_explored_for_team", structure.position, CLIENT_TEAM)

func _client_may_see_landmark(landmark: Node) -> bool:
        var fog: Node = game.fog
        if fog == null or not fog.enabled:
                return true
        return fog.call("is_explored_for_team", landmark.position, CLIENT_TEAM)

# FIX 8: resource nodes follow the SAME explored rule as landmarks - a node
# inside an unexplored cell never reaches the client's network buffers.
func _client_may_see_resource(node: Node2D) -> bool:
        var fog: Node = game.fog
        if fog == null or not fog.enabled:
                return true
        return fog.call("is_explored_for_team", node.position, CLIENT_TEAM)

# FIX 7: authoritative presentation flags packed into one int (bit 0
# sheltered, bit 1 shelter pending, bit 2 shield wall, bit 3 hold position).
func _unit_replica_flags(unit: Node2D) -> int:
        var flags := 0
        if bool(unit.get("sheltered")):
                flags |= 1
        if bool(unit.get("shelter_pending")):
                flags |= 2
        if bool(unit.get("shield_wall_active")):
                flags |= 4
        if bool(unit.get("hold_position")):
                flags |= 8
        return flags

func _send_world_diffs() -> void:
        # Units: spawn new, despawn gone (dead or left the client's vision).
        var current_units: Dictionary = {}
        for unit in game.units:
                if not is_instance_valid(unit) or unit.health <= 0:
                        continue
                var id := int(unit.get("net_id"))
                if id < 0:
                        continue
                if _client_may_see_unit(unit):
                        current_units[id] = unit
        for id in sent_units.keys():
                if not current_units.has(id):
                        var previous: Variant = sent_units[id]
                        var dead: bool = not is_instance_valid(previous) or previous.health <= 0
                        _rpc_h2c_event.rpc({"t": "despawn", "id": id, "dead": dead})
        var fog: Node = game.fog
        for id in current_units.keys():
                if not sent_units.has(id):
                        var unit: Node2D = current_units[id]
                        var kind: String = game.call("mp_unit_kind_for", unit)
                        var event := {
                                "t": "spawn_u",
                                "id": id,
                                "team": int(unit.team),
                                "kind": kind,
                                "pos": unit.position,
                                "hp": int(unit.health),
                                # FIX 7: authoritative presentation flags - without
                                # them a sheltered unit stays visible on the client
                                # and shield-wall units render contradictory states.
                                "flags": _unit_replica_flags(unit),
                                "shelter": int(unit.shelter_tc.net_id) if is_instance_valid(unit.shelter_tc) else -1,
                        }
                        if kind == "general":
                                event["general"] = str(game.call("mp_general_id_for", unit))
                        _rpc_h2c_event.rpc(event)
        sent_units = current_units
        # Buildings (includes both teams' structures; visibility-filtered).
        var current_buildings: Dictionary = {}
        for structure in game.buildings:
                if not is_instance_valid(structure) or structure.health <= 0:
                        continue
                var id := int(structure.get("net_id"))
                if id >= 0 and _client_may_see_building(structure):
                        current_buildings[id] = structure
        for structure in game.enemy_buildings:
                if not is_instance_valid(structure) or structure.health <= 0:
                        continue
                var id := int(structure.get("net_id"))
                if id >= 0 and _client_may_see_building(structure):
                        current_buildings[id] = structure
        for id in sent_buildings.keys():
                if not current_buildings.has(id):
                        _rpc_h2c_event.rpc({"t": "despawn", "id": id})
        for id in current_buildings.keys():
                if not sent_buildings.has(id):
                        var structure: Node2D = current_buildings[id]
                        _rpc_h2c_event.rpc({
                                "t": "spawn_b",
                                "id": id,
                                "team": int(structure.team),
                                "type": str(structure.building_type),
                                "pos": structure.position,
                                "complete": bool(structure.is_complete),
                                "level": int(structure.building_upgrade_level),
                                "hp": int(structure.health),
                                # FIX 7: full spawn descriptor so a client-built
                                # replica starts with EVERY gameplay/visual property
                                # that matters (TC level, gate state, fortification,
                                # bridge, wall attachment, both progress bars).
                                "tc_level": int(structure.get("town_center_level")),
                                "is_gate": bool(structure.get("is_gate")),
                                "gate_open": bool(structure.get("gate_is_open")),
                                # FINAL VERIFICATION (Area A/B): the client replica
                                # already reads this key, but the host never sent
                                # it - a gate spawned as a gate always booted as
                                # "automatic" on the client.
                                "gate_mode": str(structure.get("gate_mode")),
                                "fortified": bool(structure.get("keep_fortified")),
                                "bridge_extended": bool(structure.get("bridge_extended")),
                                "attachment": str(structure.get("wall_attachment")),
                                "cprogress": float(structure.get("construction_progress")),
                                "uprogress": float(structure.get("upgrade_progress")),
                                "has_rally": bool(structure.has_rally),
                                "rally_point": structure.rally_point,
                                "recalled": bool(structure.get_meta("workers_recalled", false)),
                        })
        sent_buildings = current_buildings
        # Landmarks (neutral capturables).
        for landmark in game.landmarks:
                if not is_instance_valid(landmark):
                        continue
                var id := int(landmark.get("net_id"))
                if id < 0:
                        continue
                if not landmark.has_meta("mp_sent") and _client_may_see_landmark(landmark):
                        landmark.set_meta("mp_sent", true)
                        _rpc_h2c_event.rpc({
                                "t": "spawn_l",
                                "id": id,
                                "kind": str(landmark.landmark_kind),
                                "pos": landmark.position,
                        })
        # FIX 8: resource nodes now despawn like every other entity - a node
        # depleted (harvested to zero) or freed on the host is removed from
        # the client world through the same reliable despawn event, and new
        # nodes only spawn when their cell has been explored by the client
        # team (same privacy rule as landmarks).
        var current_resources: Dictionary = {}
        for node in game.resource_nodes:
                if not is_instance_valid(node) or int(node.amount) <= 0:
                        continue
                var id := int(node.get("net_id"))
                if id < 0:
                        continue
                if node.has_meta("mp_sent") or _client_may_see_resource(node):
                        current_resources[id] = node
        for id in sent_resources.keys():
                if not current_resources.has(id):
                        _rpc_h2c_event.rpc({"t": "despawn", "id": id})
        for id in current_resources.keys():
                if not sent_resources.has(id):
                        var node: Node2D = current_resources[id]
                        node.set_meta("mp_sent", true)
                        _rpc_h2c_event.rpc({
                                "t": "spawn_r",
                                "id": id,
                                "type": str(node.resource_type),
                                "pos": node.position,
                                "amount": int(node.amount),
                        })
        sent_resources = current_resources

# FINAL VERIFICATION (Area A): properties that can CHANGE after a building
# has already spawned and been replicated. They ride the periodic snapshot as
# compact int codes (gate mode 0/1/2, wall attachment 0-4) so a converted or
# toggled building reaches the client on the next 10 Hz state tick.
const GATE_MODE_CODES: Array[String] = ["automatic", "open", "closed"]
const WALL_ATTACHMENT_CODES: Array[String] = ["", "arrow_slit", "ballista", "walkway", "boiling_oil"]

func _gate_mode_code(mode: String) -> int:
    var index: int = GATE_MODE_CODES.find(mode)
    return index if index >= 0 else 0

func _wall_attachment_code(kind: String) -> int:
    var index: int = WALL_ATTACHMENT_CODES.find(kind)
    return index if index >= 0 else 0

func _build_state_payload() -> Dictionary:
        var unit_rows: Array = []
        for id in sent_units.keys():
                var unit: Node2D = sent_units[id]
                if not is_instance_valid(unit) or unit.health <= 0:
                        continue
                # FIX 7: position + health + presentation flags per snapshot.
                unit_rows.append([id, unit.position.x, unit.position.y, int(unit.health), _unit_replica_flags(unit),
                                int(unit.shelter_tc.net_id) if is_instance_valid(unit.shelter_tc) else -1])
        var building_rows: Array = []
        for id in sent_buildings.keys():
                var structure: Node2D = sent_buildings[id]
                if not is_instance_valid(structure) or structure.health <= 0:
                        continue
                # FIX 7: full dynamic building row - health, completion, both
                # progress bars, TC level, gate state and keep fortification.
                building_rows.append([id, int(structure.health), 1 if structure.is_complete else 0,
                                int(structure.building_upgrade_level), 1 if structure.is_upgrading else 0,
                                int(round(float(structure.get("construction_progress")))),
                                int(round(float(structure.get("upgrade_progress")))),
                                int(structure.get("town_center_level")),
                                1 if bool(structure.get("gate_is_open")) else 0,
                                1 if bool(structure.get("keep_fortified")) else 0,
                                1 if bool(structure.get("is_gate")) else 0,
                                _gate_mode_code(str(structure.get("gate_mode"))),
                                1 if bool(structure.get("bridge_extended")) else 0,
                                _wall_attachment_code(str(structure.get("wall_attachment"))),
                                bool(structure.has_rally), structure.rally_point,
                                bool(structure.get_meta("workers_recalled", false))])
        var landmark_rows: Array = []
        for landmark in game.landmarks:
                if is_instance_valid(landmark) and landmark.has_meta("mp_sent"):
                        landmark_rows.append([int(landmark.get("net_id")), int(landmark.team),
                                        int(landmark.capture_progress), int(landmark.health)])
        var resource_rows: Array = []
        for node in sent_resources.values():
                if is_instance_valid(node):
                        resource_rows.append([int(node.get("net_id")), int(node.amount)])
        var payload := {"u": unit_rows, "b": building_rows, "l": landmark_rows, "r": resource_rows}
        return payload

func _build_economy_payload() -> Dictionary:
        var stock: Dictionary = game.call("team_resources", CLIENT_TEAM)
        return {
                "t": "eco",
                "eco": {
                        "wood": int(stock.get("wood", 0)),
                        "food": int(stock.get("food", 0)),
                        "gold": int(stock.get("gold", 0)),
                        "stone": int(stock.get("stone", 0)),
                },
                "pop": int(game.call("team_population", CLIENT_TEAM)),
                "cap": int(game.call("team_population_cap", CLIENT_TEAM)),
                "store": int(game.call("team_storage_capacity", CLIENT_TEAM)),
                "blacksmith_path": game.call("team_blacksmith_path", CLIENT_TEAM),
                "blacksmith_tiers": game.enemy_blacksmith_upgrades.duplicate(),
                "generals": game.call("team_general_manager", CLIENT_TEAM).snapshot_states(),
                "motivation_time": game.call("motivation_time_remaining_for", CLIENT_TEAM),
                "motivation_multiplier": game.call("motivation_multiplier_for", CLIENT_TEAM),
        }

func _send_initial_world(client_peer: int) -> void:
        _assign_net_ids()
        sent_units.clear()
        sent_buildings.clear()
        sent_resources.clear()
        _send_world_diffs()
        # Initial economy rides the RELIABLE event channel so a dropped packet
        # cannot leave the client without its starting stock.
        _rpc_h2c_event.rpc_id(client_peer, _build_economy_payload())

# Client-side feedback channel: host gameplay flows write their message into
# the host HUD; the message is echoed to the acting client.
func send_help_feedback(client_peer: int, message: String) -> void:
        if role != Role.ROLE_IN_MATCH:
                return
        if is_host_side and client_peer == multiplayer.get_unique_id():
                if is_instance_valid(game.help_label):game.help_label.text = message
                return
        _rpc_h2c_event.rpc_id(client_peer, {"t": "help", "msg": message})

# FIX 9: tactical command echo. After the host ACCEPTS an area command it
# sends the overlay parameters back to the client, which draws the same
# overlay the host HUD shows - pure presentation, no client-side tactical
# state, and only the issuing side receives its own overlay.
func send_tactical_echo(event: Dictionary) -> void:
        if role != Role.ROLE_IN_MATCH:
                return
        var echo := {"t": "tact"}
        for key in event.keys():
                echo[key] = event[key]
        _rpc_h2c_event.rpc(echo)

@rpc("authority", "reliable")
func _rpc_h2c_event(event: Dictionary) -> void:
        if game == null or not is_instance_valid(game):
                return
        game.call("mp_apply_event", event)

@rpc("authority", "unreliable")
func _rpc_h2c_state(payload: Dictionary) -> void:
        if game == null or not is_instance_valid(game):
                return
        game.call("mp_apply_state", payload)

# Client helper: broadcast a match-end verdict computed from the host's
# perspective; the client inverts it.
func broadcast_match_end(host_result: String) -> void:
        if role != Role.ROLE_IN_MATCH:
                return
        _rpc_h2c_event.rpc({"t": "end", "host_result": host_result})

# ---------------- LAN menu UI ----------------

var lan_menu_panel: PanelContainer = null

func detect_local_ip() -> String:
        var fallback := ""
        for address in IP.get_local_addresses():
                if address.find(":") >= 0:
                        continue
                if address.begins_with("127.") or address == "0.0.0.0":
                        continue
                if address.begins_with("192.168.") or address.begins_with("10.") or address.begins_with("172."):
                        return address
                if fallback == "":
                        fallback = address
        return fallback if fallback != "" else "127.0.0.1"

func close_lan_menu() -> void:
        if is_instance_valid(lan_menu_panel):
                lan_menu_panel.queue_free()
        lan_menu_panel = null

func build_lan_menu(hud: CanvasLayer) -> void:
        close_lan_menu()
        lan_menu_panel = PanelContainer.new()
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.10, 0.09, 0.08, 0.97)
        style.border_color = Color(0.68, 0.54, 0.24, 0.95)
        style.set_border_width_all(2)
        style.set_corner_radius_all(6)
        style.content_margin_left = 26.0
        style.content_margin_right = 26.0
        style.content_margin_top = 20.0
        style.content_margin_bottom = 20.0
        lan_menu_panel.add_theme_stylebox_override("panel", style)
        lan_menu_panel.anchor_left = 0.5
        lan_menu_panel.anchor_right = 0.5
        lan_menu_panel.anchor_top = 0.5
        lan_menu_panel.anchor_bottom = 0.5
        lan_menu_panel.offset_left = -290.0
        lan_menu_panel.offset_right = 290.0
        lan_menu_panel.offset_top = -235.0
        lan_menu_panel.offset_bottom = 235.0
        lan_menu_panel.z_index = 290
        hud.add_child(lan_menu_panel)
        var box := VBoxContainer.new()
        box.add_theme_constant_override("separation", 8)
        lan_menu_panel.add_child(box)
        var title := Label.new()
        title.text = "LAN Multiplayer (same Wi-Fi)"
        title.add_theme_font_size_override("font_size", 24)
        title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        box.add_child(title)
        # --- Host section ---
        var host_label := Label.new()
        host_label.text = "Host a game"
        box.add_child(host_label)
        var port_row := HBoxContainer.new()
        box.add_child(port_row)
        var port_label := Label.new()
        port_label.text = "Port:"
        port_row.add_child(port_label)
        var port_edit := LineEdit.new()
        port_edit.name = "HostPortEdit"
        port_edit.text = str(DEFAULT_PORT)
        port_edit.custom_minimum_size = Vector2(110, 34)
        port_edit.text_changed.connect(_digits_only.bind(port_edit))
        port_row.add_child(port_edit)
        var host_button := Button.new()
        host_button.text = "Host Game (Team 0)"
        host_button.custom_minimum_size = Vector2(0, 40)
        host_button.pressed.connect(_on_host_pressed.bind(port_edit))
        box.add_child(host_button)
        var ip_label := Label.new()
        ip_label.name = "HostIpLabel"
        ip_label.text = "Your local IP: %s" % detect_local_ip()
        ip_label.add_theme_font_size_override("font_size", 12)
        box.add_child(ip_label)
        # --- Join section ---
        var join_label := Label.new()
        join_label.text = "Join a game"
        box.add_child(join_label)
        var ip_row := HBoxContainer.new()
        box.add_child(ip_row)
        var join_ip_label := Label.new()
        join_ip_label.text = "Host IP:"
        ip_row.add_child(join_ip_label)
        var join_ip_edit := LineEdit.new()
        join_ip_edit.name = "JoinIpEdit"
        join_ip_edit.placeholder_text = "e.g. 192.168.1.42"
        join_ip_edit.custom_minimum_size = Vector2(180, 34)
        ip_row.add_child(join_ip_edit)
        var join_port_edit := LineEdit.new()
        join_port_edit.name = "JoinPortEdit"
        join_port_edit.text = str(DEFAULT_PORT)
        join_port_edit.custom_minimum_size = Vector2(90, 34)
        join_port_edit.text_changed.connect(_digits_only.bind(join_port_edit))
        ip_row.add_child(join_port_edit)
        var join_button := Button.new()
        join_button.text = "Join Game (Team 1)"
        join_button.custom_minimum_size = Vector2(0, 40)
        join_button.pressed.connect(_on_join_pressed.bind(join_ip_edit, join_port_edit))
        box.add_child(join_button)
        # --- Status + close ---
        var status := Label.new()
        status.name = "LanStatusLabel"
        status.text = "Both devices must be on the same Wi-Fi network."
        status.add_theme_font_size_override("font_size", 12)
        status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        status.custom_minimum_size = Vector2(0, 44)
        box.add_child(status)
        if not net_status_changed.is_connected(_on_status_changed_for_menu):
                net_status_changed.connect(_on_status_changed_for_menu)
        var close_button := Button.new()
        close_button.text = "Back"
        close_button.custom_minimum_size = Vector2(0, 36)
        close_button.pressed.connect(_on_close_menu_pressed)
        box.add_child(close_button)

func _on_host_pressed(port_edit: LineEdit) -> void:
        var port := DEFAULT_PORT
        var text := port_edit.text.strip_edges()
        if text.is_valid_int():
                port = int(text)
        request_match_config(0, false)
        if host_game(port):
                _refresh_lan_menu_state()

func _on_join_pressed(ip_edit: LineEdit, port_edit: LineEdit) -> void:
        var port := DEFAULT_PORT
        var text := port_edit.text.strip_edges()
        if text.is_valid_int():
                port = int(text)
        join_game(ip_edit.text, port)

func _on_close_menu_pressed() -> void:
        if role != Role.ROLE_NONE and role != Role.ROLE_IN_MATCH:
                leave_session("Session cancelled.")
        close_lan_menu()

func _digits_only(new_text: String, line_edit: LineEdit) -> void:
        if new_text.is_empty() or new_text.is_valid_int():
                return
        var filtered := ""
        for character in new_text:
                if character >= "0" and character <= "9":
                        filtered += character
        line_edit.text = filtered
        line_edit.caret_column = filtered.length()

func _refresh_lan_menu_state() -> void:
        _set_status(_current_status_text())

func _current_status_text() -> String:
        match role:
                Role.ROLE_HOSTING:
                        return "Hosting on port %d - your IP: %s" % [host_port, detect_local_ip()]
                Role.ROLE_JOINING:
                        return "Connecting ..."
                Role.ROLE_WAITING_WORLD:
                        return "Player connected - starting the match ..."
                Role.ROLE_CLIENT_CONFIG:
                        return "Connected - loading the match ..."
                Role.ROLE_IN_MATCH:
                        return "Match running."
                _:
                        return "Offline."

func _on_status_changed_for_menu(text: String) -> void:
        if is_instance_valid(lan_menu_panel):
                var label: Label = lan_menu_panel.find_child("LanStatusLabel", true, false)
                if label != null:
                        label.text = text

func _set_status(text: String) -> void:
        net_status_changed.emit(text)

# Convenience for tests and menus.
func status_text() -> String:
        return _current_status_text()
