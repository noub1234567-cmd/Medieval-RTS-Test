extends SceneTree

# FIX 7 + FIX 8 - replication completeness and fog privacy for every world
# entity. Verifies on ACTUAL replicated data: TC upgrade level, gate type +
# open state, keep fortification, construction and upgrade progress bars,
# sheltered-unit presentation flags, resource node depletion despawn, and
# the fog rule that an UNEXPLORED resource node never reaches the client's
# network buffers until a team-1 unit explores its cell.

const PORT := 47061
const MAX_TICKS := 4800

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var client_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
        push_error("Replication completeness test failed: " + msg)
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
                        # FIX 7a: Town Center upgrade replicates its level.
                        var tc: Node2D = null
                        for structure in host_game.enemy_buildings:
                                if is_instance_valid(structure) and structure.building_type == "Town Center":
                                        tc = structure
                        if not check(tc != null, "team-1 Town Center found"):
                                return true
                        tc.begin_upgrade()
                        tc.add_upgrade_work(10000.0)
                        check(int(tc.town_center_level) == 2, "host TC reached level 2")
                        set_meta("tc_id", int(tc.get("net_id")))
                        set_meta("phase2_tick", tick)
                        phase = 3
                3:
                        if tick - int(get_meta("phase2_tick")) > 180:
                                var replica: Node = client_game.mp_net_nodes.get(int(get_meta("tc_id")))
                                if not check(replica != null and is_instance_valid(replica), "TC replica exists on the client"):
                                        return true
                                if not check(int(replica.get("town_center_level")) == 2,
                                                "client TC level follows the authoritative upgrade (got %d)" % int(replica.get("town_center_level"))):
                                        return true
                                print("PASS: Town Center upgrade level replicated")
                                phase = 4
                4:
                        if tick % 30 != 0:
                                return false
                        # FIX 7b: a converted gate replicates is_gate + open state.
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
                        if not check(wall.convert_to_gate(), "host wall converted to a gate"):
                                return true
                        wall.set_gate_mode("open")
                        check(bool(wall.gate_is_open), "host gate is open")
                        set_meta("gate_node", wall)
                        set_meta("gate_tick", tick)
                        phase = 5
                5:
                        if tick - int(get_meta("gate_tick")) > 180:
                                var wall: Node2D = get_meta("gate_node")
                                var id := int(wall.get("net_id"))
                                if not check(id >= 0, "host assigned a net id to the gate"):
                                        return true
                                var replica: Node = client_game.mp_net_nodes.get(id)
                                if not check(replica != null and is_instance_valid(replica), "gate replica exists on the client"):
                                        return true
                                if not check(bool(replica.get("is_gate")), "client replica is a gate"):
                                        return true
                                if not check(bool(replica.get("gate_is_open")), "client gate open state matches (got %s)" % str(replica.get("gate_is_open"))):
                                        return true
                                print("PASS: gate type and open state replicated")
                                phase = 6
                6:
                        if tick % 30 != 0:
                                return false
                        # FIX 7c: keep fortification replicates.
                        var keep: Node2D = host_game.create_team_building("Keep", host_game.grid_to_screen(Vector2i(31, 31)), 1, true)
                        host_game.enemy_buildings.append(keep)
                        keep.building_upgrade_level = 2
                        keep.begin_keep_fortification()
                        keep.add_building_upgrade_work(10000.0)
                        check(bool(keep.keep_fortified), "host keep fortified")
                        set_meta("keep_node", keep)
                        set_meta("keep_tick", tick)
                        phase = 7
                7:
                        if tick - int(get_meta("keep_tick")) > 180:
                                var keep: Node2D = get_meta("keep_node")
                                var id := int(keep.get("net_id"))
                                if not check(id >= 0, "host assigned a net id to the keep"):
                                        return true
                                var replica: Node = client_game.mp_net_nodes.get(id)
                                if not check(replica != null and is_instance_valid(replica), "keep replica exists on the client"):
                                        return true
                                if not check(bool(replica.get("keep_fortified")), "client keep fortified state matches"):
                                        return true
                                print("PASS: keep fortification replicated")
                                phase = 8
                8:
                        if tick % 30 != 0:
                                return false
                        # FIX 7d: construction + upgrade progress bars replicate.
                        var site_pos: Vector2 = Vector2.ZERO
                        for dx in range(-4, 5):
                                for dy in range(-4, 5):
                                        var candidate: Vector2 = host_game.grid_to_screen(Vector2i(31 + dx, 27 + dy))
                                        if host_game.is_placement_spot_valid("House", candidate):
                                                site_pos = candidate
                                                break
                                if site_pos != Vector2.ZERO:
                                        break
                        if not check(site_pos != Vector2.ZERO, "house spot found"):
                                return true
                        var site: Node2D = host_game.create_team_building("House", site_pos, 1, false)
                        host_game.enemy_buildings.append(site)
                        host_game.construction_sites.append(site)
                        site.add_build_work(50.0)
                        check(not bool(site.is_complete) and absf(float(site.construction_progress) - 50.0) < 1.0,
                                        "host site at 50%% construction")
                        set_meta("site_node", site)
                        set_meta("site_tick", tick)
                        phase = 9
                9:
                        if tick - int(get_meta("site_tick")) > 180:
                                var site: Node2D = get_meta("site_node")
                                var id := int(site.get("net_id"))
                                if not check(id >= 0, "host assigned a net id to the site"):
                                        return true
                                var replica: Node = client_game.mp_net_nodes.get(id)
                                if not check(replica != null and is_instance_valid(replica), "construction site replica exists"):
                                        return true
                                if not check(not bool(replica.get("is_complete")), "client site is still under construction"):
                                        return true
                                if not check(absf(float(replica.get("construction_progress")) - 50.0) <= 1.5,
                                                "client construction progress matches (got %s)" % str(replica.get("construction_progress"))):
                                        return true
                                print("PASS: construction progress replicated")
                                phase = 10
                10:
                        if tick % 30 != 0:
                                return false
                        # FIX 7e: sheltered presentation flags replicate.
                        var worker: Node2D = null
                        for unit in host_game.units:
                                if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data == null:
                                        worker = unit
                                        break
                        if not check(worker != null, "team-1 worker found for shelter test"):
                                return true
                        worker.sheltered = true
                        worker.visible = false
                        set_meta("shelter_id", int(worker.get("net_id")))
                        set_meta("shelter_tick", tick)
                        phase = 11
                11:
                        if tick - int(get_meta("shelter_tick")) > 180:
                                var replica: Node = client_game.mp_net_nodes.get(int(get_meta("shelter_id")))
                                if not check(replica != null and is_instance_valid(replica), "sheltered replica exists"):
                                        return true
                                if not check(bool(replica.get("sheltered")), "client replica sheltered flag matches"):
                                        return true
                                if not check(bool(replica.get("visible")) == false, "client hides the sheltered replica like the host does"):
                                        return true
                                print("PASS: sheltered presentation replicated through flags")
                                phase = 12
                12:
                        if tick % 30 != 0:
                                return false
                        # FIX 8a: resource depletion despawns the client replica.
                        var node: Node2D = null
                        for candidate in client_game.resource_nodes:
                                if is_instance_valid(candidate) and int(candidate.get("net_id")) >= 0:
                                        node = candidate
                                        break
                        if not check(node != null, "client has a replicated resource node"):
                                return true
                        var id := int(node.get("net_id"))
                        var host_node: Node = host_session.resolve_node(id)
                        if not check(host_node != null and is_instance_valid(host_node), "host side of the resource node found"):
                                return true
                        host_node.harvest(int(host_node.amount) + 10)
                        set_meta("resource_id", id)
                        set_meta("resource_tick", tick)
                        phase = 13
                13:
                        if tick - int(get_meta("resource_tick")) > 240:
                                var id := int(get_meta("resource_id"))
                                if not check(not client_game.mp_net_nodes.has(id),
                                                "depleted resource node despawned on the client"):
                                        return true
                                var still_listed := false
                                for candidate in client_game.resource_nodes:
                                        if is_instance_valid(candidate) and int(candidate.get("net_id")) == id:
                                                still_listed = true
                                if not check(not still_listed, "depleted node left the client resource list"):
                                        return true
                                print("PASS: resource depletion replicated as a despawn")
                                phase = 14
                14:
                        if tick % 30 != 0:
                                return false
                        # FIX 8b: fog privacy for resources - an UNEXPLORED node
                        # never reaches the client; exploration reveals it.
                        var far_pos: Vector2 = host_game.grid_to_screen(Vector2i(95, 95))
                        var fresh: Node2D = Node2D.new()
                        fresh.set_script(load("res://scripts/resource_node.gd"))
                        fresh.resource_type = "gold"
                        fresh.amount = 7777
                        fresh.position = far_pos
                        host_game.add_child(fresh)
                        host_game.resource_nodes.append(fresh)
                        set_meta("fresh_node", fresh)
                        set_meta("fresh_tick", tick)
                        phase = 15
                15:
                        if tick - int(get_meta("fresh_tick")) > 240:
                                var fresh: Node2D = get_meta("fresh_node")
                                var id := int(fresh.get("net_id"))
                                if not check(id >= 0, "host assigned a net id to the new node"):
                                        return true
                                if not check(not client_game.mp_net_nodes.has(id),
                                                "UNEXPLORED resource node is absent from the client entirely"):
                                        return true
                                for entry in client_game.resource_nodes:
                                        if is_instance_valid(entry) and int(entry.get("net_id")) == id:
                                                fail("unexplored node listed in the client world")
                                                return true
                                var scout: Node2D = null
                                for unit in host_game.units:
                                        if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data == null:
                                                scout = unit
                                                break
                                if not check(scout != null, "team-1 worker found for exploration"):
                                        return true
                                scout.position = host_game.grid_to_screen(Vector2i(96, 96))
                                set_meta("explore_tick", tick)
                                phase = 16
                16:
                        if tick - int(get_meta("explore_tick")) > 300:
                                var fresh: Node2D = get_meta("fresh_node")
                                var id := int(fresh.get("net_id"))
                                if not check(host_game.fog.is_explored_for_team(fresh.position, 1),
                                                "client team explored the node cell"):
                                        return true
                                if not check(client_game.mp_net_nodes.has(id),
                                                "explored resource node replicated"):
                                        return true
                                print("PASS: resource fog privacy (hidden -> absent, explored -> replicated)")
                                print("Replication completeness tests: PASS")
                                quit(0)
                                return true
        return false
