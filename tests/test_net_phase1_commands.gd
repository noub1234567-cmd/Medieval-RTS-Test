extends SceneTree

# Real ENet host/client worlds, production RPC/dispatch, deterministic frozen
# simulation fixtures. Run with Godot 4.3 --headless --fixed-fps 60 --script.
const PORT := 47101
var host_session: Node
var client_session: Node
var host: Node
var client: Node
var failures := 0
var assertions := 0
var sites: Dictionary = {}
var workers: Dictionary = {}
var soldiers: Dictionary = {}
var resource: Node2D
var ticks := 0

func _process(_delta: float) -> bool:
        ticks += 1
        if ticks > 6000:
                push_error("Phase 1 test timed out (possibly an earlier script error).")
                quit(1)
        return false

func check(value: bool, message: String) -> void:
        assertions += 1
        if not value:
                failures += 1
                push_error("FAIL: " + message)

func make_session(holder_name: String) -> Node:
        var path := "/root/" + holder_name
        var api := SceneMultiplayer.new()
        api.root_path = NodePath(path)
        set_multiplayer(api, NodePath(path))
        var holder := Node.new()
        holder.name = holder_name
        root.add_child(holder)
        var session := Node.new()
        session.name = "Net"
        session.set_script(load("res://scripts/net/net_session.gd"))
        holder.add_child(session)
        return session

func frames(count: int = 12) -> void:
        for i in count:
                if host != null and host_session.role == host_session.Role.ROLE_IN_MATCH:
                        host_session.mp_server_tick(1.0 / 60.0)
                await process_frame

func _initialize() -> void:
        call_deferred("run")

func add_site(kind: String, team: int, index: int) -> Node2D:
        var building: Node2D = host.create_team_building(kind, host.grid_to_screen(Vector2i(50 + index * 3, 50 + team * 15)), team, true)
        host.team_buildings(team).append(building)
        building.process_mode = Node.PROCESS_MODE_DISABLED
        return building

func setup() -> void:
        host_session = make_session("Phase1Host")
        client_session = make_session("Phase1Client")
        check(host_session.host_game(PORT), "ENet host starts")
        check(client_session.join_game("127.0.0.1", PORT), "ENet client connects")
        host = load("res://scenes/main.tscn").instantiate()
        host.mp_session_path_override = "/root/Phase1Host/Net"
        root.add_child(host)
        client = load("res://scenes/main.tscn").instantiate()
        client.mp_session_path_override = "/root/Phase1Client/Net"
        root.add_child(client)
        for i in 900:
                if client_session.role == client_session.Role.ROLE_CLIENT_CONFIG:client_session.notify_client_world_ready()
                if host_session.role == host_session.Role.ROLE_IN_MATCH and client_session.role == client_session.Role.ROLE_IN_MATCH:break
                await process_frame
        check(host_session.role == host_session.Role.ROLE_IN_MATCH and client_session.role == client_session.Role.ROLE_IN_MATCH, "real handshake completes")
        # Freeze unrelated combat/economy; replication/RPCs continue on sessions.
        host.process_mode = Node.PROCESS_MODE_DISABLED
        client.process_mode = Node.PROCESS_MODE_DISABLED
        host.fog.enabled = false
        host.match_end_enabled = false
        for team in [0, 1]:
                host.team_add_population_cap(team, 100)
                if team == 0:host.storage_capacity = 100000
                else:host.enemy_storage_capacity = 100000
                var index := 0
                for kind in ["Generals Hall", "Market", "Blacksmith", "Town Center", "Motivation Center", "Healing Center", "Barracks"]:
                        sites[[team, kind]] = host.find_production_building(kind, true, team) if kind=="Barracks" else add_site(kind, team, index)
                        index += 1
                for unit in host.units:
                        if unit.team == team and unit.soldier_data == null:
                                workers[team] = unit
                                break
                var soldier: Node2D = host.UnitScene.instantiate()
                host.add_child(soldier)
                soldier.set_team(team)
                soldier.apply_soldier_data(host.LIGHT_INFANTRY_DATA)
                soldier.position = sites[[team, "Healing Center"]].position
                host.units.append(soldier)
                soldiers[team] = soldier
                fund(team)
        resource = host.resource_nodes[0]
        host_session._assign_net_ids()
        await frames(45)

func fund(team: int) -> void:
        var stock: Dictionary = host.team_resources(team)
        for key in ["food", "wood", "gold", "stone"]:stock[key] = 3000

func params_for(op: String, team: int) -> Dictionary:
        match op:
                "general":return {"hall": sites[[team, "Generals Hall"]].net_id, "general_id": "ironclad_vanguard"}
                "market":return {"building": sites[[team, "Market"]].net_id, "sell": "food", "buy": "gold", "amount": 100}
                "blacksmith":return {"building": sites[[team, "Blacksmith"]].net_id, "key": "barracks_attack"}
                "blacksmith_path":return {"building": sites[[team, "Blacksmith"]].net_id, "path": "attack"}
                "recall_workers":return {"building": sites[[team, "Town Center"]].net_id}
                "motivation":return {"building": sites[[team, "Motivation Center"]].net_id}
                "healing_release":return {"center": sites[[team, "Healing Center"]].net_id}
                "set_rally":return {"building": sites[[team, "Barracks"]].net_id, "pos": host.grid_to_screen(Vector2i(70, 70))}
                "clear_rally":return {"building": sites[[team, "Barracks"]].net_id}
        return {}

func digest() -> String:
        var state: Array = []
        for team in [0, 1]:
                state.append([host.team_resources(team).duplicate(), host.team_population(team), host.team_general_manager(team).snapshot_states(),
                        host.team_blacksmith_path(team), (host.blacksmith_upgrades if team == 0 else host.enemy_blacksmith_upgrades).duplicate(), host.motivation_time_remaining_for(team)])
        for unit in host.units:
                state.append([unit.get_instance_id(), unit.position, unit.destination, unit.target, unit.harvest_target_node, unit.shelter_tc, unit.sheltered, unit.shelter_pending, unit.moving, unit.route])
        for building in sites.values():state.append([building.has_rally, building.rally_point, building.get_meta("workers_recalled", false)])
        return str(state)

func dispatch(team: int, op: String, params: Dictionary, ids: Array = []) -> bool:
        var peer: int = 1 if team == 0 else client_session.multiplayer.get_unique_id()
        return host.mp_execute_remote_command(peer, {"op": op, "params": params, "units": ids, "team": 1 - team})

func reject(team: int, op: String, params: Dictionary, ids: Array = []) -> void:
        var before := digest()
        var selected_before: Array = host.selected.duplicate()
        var building_before: Node = host.selected_building
        var rally_before: Node = host.rally_setting_building
        check(not dispatch(team, op, params, ids), "%s team %d rejected %s" % [op, team, str(params)])
        check(digest() == before, "%s rejection changes no authoritative state" % op)
        check(host.selected == selected_before and host.selected_building == building_before and host.rally_setting_building == rally_before, "%s preserves host UI context" % op)

func submit(op: String, params: Dictionary, ids: Array = []) -> bool:
        # Each case isolates command semantics from the separately tested flood budget.
        host_session.command_budget.clear()
        var expected: int = client_session.command_sequence + 1
        check(client_session.client_send_command(op, params, ids), op + " submitted to host")
        for i in 180:
                await frames(1)
                if int(client.mp_last_command_result.get("seq", -1)) == expected:return bool(client.mp_last_command_result.ok)
        check(false, op + " timed out waiting for result")
        return false

func test_validation() -> void:
        host.selected_building = sites[[0, "Market"]]
        host.rally_setting_building = sites[[0, "Barracks"]]
        host.selected.append(workers[0])
        for team in [0, 1]:
                for op in ["general", "market", "blacksmith", "blacksmith_path", "recall_workers", "motivation", "healing_release", "set_rally", "clear_rally"]:
                        var original := params_for(op, team)
                        var key := "hall" if op == "general" else "center" if op == "healing_release" else "building"
                        for invalid in [-1, 999999, "1", 1.0, null, workers[team].net_id, sites[[1 - team, "Market"]].net_id]:
                                var params := original.duplicate()
                                params[key] = invalid
                                reject(team, op, params)
                        var building: Node = host_session.resolve_node(original[key])
                        building.is_complete = false
                        reject(team, op, original)
                        building.is_complete = true
                        building.health = 0
                        reject(team, op, original)
                        building.health = building.max_health
                        var missing := original.duplicate()
                        missing.erase(key)
                        reject(team, op, missing)
                for ids in [[sites[[team, "Market"]].net_id], [resource.net_id], [host.landmarks[0].net_id], [workers[1 - team].net_id], [999999], [workers[team].net_id, workers[team].net_id], [str(workers[team].net_id)], [null], [workers[team].net_id, sites[[team, "Market"]].net_id]]:
                        for op in ["stop","order","resource_order","patrol","defend","protect","volley","hold","shield_wall","formation","garrison","assign_builders"]:
                                reject(team, op, {"pos": host.grid_to_screen(Vector2i(75, 75)), "resource": resource.net_id}, ids)
                workers[team].health = 0
                reject(team, "stop", {}, [workers[team].net_id])
                workers[team].health = workers[team].max_health
                for bad_target in [999999, workers[team].net_id, sites[[team, "Market"]].net_id, "1"]:
                        reject(team, "resource_order", {"resource": bad_target}, [workers[team].net_id])
                resource.amount = 0
                reject(team, "resource_order", {"resource": resource.net_id}, [workers[team].net_id])
                resource.amount = 1000
                for bad_buy in ["unknown", "", 2, null]:
                        var params := params_for("market", team)
                        params.buy = bad_buy
                        reject(team, "market", params)
                for bad_amount in [-10, 0, 9, 3001, 9223372036854775807, "100", 100.5, null]:
                        var params := params_for("market", team)
                        params.amount = bad_amount
                        reject(team, "market", params)
                for op in ["market", "blacksmith", "motivation"]:
                        var stock: Dictionary = host.team_resources(team)
                        for k in stock:stock[k] = 0
                        reject(team, op, params_for(op, team))
                        fund(team)
                for op in ["blacksmith", "blacksmith_path"]:
                        var params := params_for(op, team)
                        params["key" if op == "blacksmith" else "path"] = "bogus"
                        reject(team, op, params)
                # Wrong building type, same team, valid live ID.
                for op in ["general", "market", "blacksmith", "blacksmith_path", "recall_workers", "motivation", "healing_release", "set_rally"]:
                        var params := params_for(op, team)
                        params["hall" if op == "general" else "center" if op == "healing_release" else "building"] = sites[[team, "Market" if op != "market" else "Generals Hall"]].net_id
                        reject(team, op, params)
                var cap: int = host.team_population_cap(team)
                host.team_add_population_cap(team, host.team_population(team) - cap)
                reject(team, "general", params_for("general", team))
                host.team_add_population_cap(team, cap - host.team_population_cap(team))
                var unknown := params_for("general", team)
                unknown.general_id = "missing_general"
                reject(team, "general", unknown)
                var bad_pos := params_for("set_rally", team)
                bad_pos.pos = Vector2(NAN, INF)
                reject(team, "set_rally", bad_pos)
                var market: Node = sites[[team, "Market"]]
                var original_id: int = market.net_id
                market.net_id = workers[team].net_id
                reject(team, "stop", {}, [workers[team].net_id])
                var ambiguous := params_for("market", team)
                reject(team, "market", ambiguous)
                market.net_id = original_id
                var oversized: Array = []
                oversized.resize(1025)
                oversized.fill(workers[team].net_id)
                reject(team, "stop", {}, oversized)
                var stock: Dictionary = host.team_resources(team)
                stock.food = 1
                stock.wood = host.team_storage_capacity(team) - 1
                stock.gold = 0
                stock.stone = 0
                var overflow := params_for("market", team)
                overflow.sell = "wood"
                overflow.buy = "food"
                # L2 gold -> food produces more than it removes, exceeding capacity.
                stock.gold = 100
                stock.wood -= 100
                overflow.sell = "gold"
                reject(team, "market", overflow)
                fund(team)
        var peer: int = client_session.multiplayer.get_unique_id()
        var before := digest()
        check(not host.mp_execute_remote_command(peer, {"op": "market", "params": [], "units": []}), "malformed dictionary rejected")
        check(not host.mp_execute_remote_command(peer, {"op": "stop", "params": {}, "units": "bad"}), "malformed selection rejected")
        check(not host.mp_execute_remote_command(999999, {"op": "stop", "params": {}, "units": []}), "unregistered peer rejected")
        check(digest() == before, "malformed envelopes are atomic")

func test_execution() -> void:
        for team in [0, 1]:
                fund(team)
                if team==1:
                        host.volley_focus_visible = true
                        host.volley_focus_target_mode = true
                        host.defend_zone_target_mode = true
                        host.patrol_target_mode = true
                        host.patrol_point_a_set = true
                var host_input: Dictionary = host.mp_capture_local_input(team)
                var host_selection: Array = host.selected.duplicate()
                var host_building: Node = host.selected_building
                var pop: int = host.team_population(team)
                check(dispatch(team, "general", params_for("general", team)), "host dispatcher recruits once for team %d" % team)
                check(host.team_population(team) == pop + 1, "general consumes exactly one population")
                check(host.selected == host_selection and host.selected_building == host_building, "recruitment does not replace host selection or action window context")
                reject(team, "general", params_for("general", team))
                var market: Node = sites[[team, "Market"]]
                var host_market: Node = sites[[1 - team, "Market"]]
                var saved_level: int = host_market.building_upgrade_level
                host_market.building_upgrade_level = 2
                host.selected_building = host_market
                market.building_upgrade_level = 1
                check(dispatch(team, "market", params_for("market", team)), "valid L1 exchange with different L2 host selection")
                check(host.team_resources(team).food == 2900 and host.team_resources(team).gold == 3050, "L1 rate ignores host's L2 Market")
                host_market.building_upgrade_level = saved_level
                fund(team)
                market.building_upgrade_level = 2
                host.selected_building = sites[[1 - team, "Barracks"]]
                check(dispatch(team, "market", params_for("market", team)), "valid L2 exchange")
                check(host.team_resources(team).food == 2900 and host.team_resources(team).gold == 3060, "L2 exchange uses explicit Market, +20% gold")
                check(dispatch(team, "blacksmith_path", params_for("blacksmith_path", team)), "permanent specialization accepted")
                var defense := params_for("blacksmith_path", team)
                defense.path = "defense"
                reject(team, "blacksmith_path", defense)
                check(dispatch(team, "blacksmith", params_for("blacksmith", team)), "tier 1 purchase")
                check(soldiers[team].attack_damage == 23, "tier 1 +50% applies only to owning team")
                reject(team, "blacksmith", params_for("blacksmith", team)) # L2 prerequisite.
                sites[[team, "Blacksmith"]].building_upgrade_level = 2
                check(dispatch(team, "blacksmith", params_for("blacksmith", team)), "tier 2 purchase")
                check(soldiers[team].attack_damage == 30, "tier 2 replaces tier 1 with +100%")
                # A purchase without choosing a path must lock it atomically too.
                host.set_team_blacksmith_path(team, "")
                var first_buy := params_for("blacksmith", team)
                first_buy.key = "archery_attack"
                check(dispatch(team, "blacksmith", first_buy) and host.team_blacksmith_path(team) == "attack", "first purchase atomically locks specialization")
                reject(team, "blacksmith", params_for("blacksmith", team))
                var opposite := params_for("blacksmith", team)
                opposite.key = "barracks_defense"
                reject(team, "blacksmith", opposite)
                check(dispatch(team, "motivation", params_for("motivation", team)), "motivation executes")
                check(host.motivation_time_remaining_for(team) > 0, "correct team's motivation active")
                reject(team, "motivation", params_for("motivation", team))
                check(dispatch(team, "recall_workers", params_for("recall_workers", team)), "workers recalled")
                check(workers[team].shelter_tc == sites[[team, "Town Center"]], "workers belong to explicit TC")
                var other_before: bool = sites[[1 - team, "Town Center"]].get_meta("workers_recalled", false)
                check(dispatch(team, "recall_workers", params_for("recall_workers", team)), "workers released")
                check(workers[team].shelter_tc == null and not workers[team].shelter_pending, "worker order restoration clears shelter")
                check(sites[[1 - team, "Town Center"]].get_meta("workers_recalled", false) == other_before, "other team's recall unaffected")
                var soldier: Node = soldiers[team]
                soldier.sheltered = true
                soldier.shelter_tc = sites[[team, "Healing Center"]]
                soldier.visible = false
                soldier.target = workers[1 - team]
                check(dispatch(team, "healing_release", params_for("healing_release", team)), "healing release executes")
                check(soldier.visible and not soldier.sheltered and soldier.shelter_tc == null and soldier.target == null and not soldier.moving, "release clears shelter, movement and stale orders")
                reject(team, "healing_release", params_for("healing_release", team))
                var center: Node = sites[[team, "Healing Center"]]
                soldier.shelter_tc = center
                soldier.shelter_pending = true
                center.health = 0
                host.building_destroyed_for_team(center, team)
                check(soldier.visible and not soldier.shelter_pending and soldier.shelter_tc == null, "destruction handler releases living patients from a dead center")
                center.health = center.max_health
                var pending: Node = host.rally_setting_building
                check(dispatch(team, "set_rally", params_for("set_rally", team)), "rally assignment accepted")
                check(sites[[team, "Barracks"]].has_rally and host.rally_setting_building == pending, "remote rally preserves host targeting mode")
                check(dispatch(team, "order", {"pos": host.grid_to_screen(Vector2i(76, 76))}, [soldier.net_id]), "ordinary order while host targets rally")
                check(host.rally_setting_building == pending and soldier.moving, "ordinary order never consumes host rally mode")
                check(dispatch(team, "resource_order", {"resource": resource.net_id}, [workers[team].net_id, soldier.net_id]), "mixed resource tap handled once")
                check(workers[team].harvest_target_node == resource and soldier.moving and soldier.harvest_target_node == null, "workers gather, soldiers approach resource")
                check(host.mp_capture_local_input(team) == host_input and host._tactical_team == 0, "remote move/resource orders preserve host pending input and tactical selector")
        host.volley_focus_visible = false
        host.volley_focus_target_mode = false
        host.defend_zone_target_mode = false
        host.patrol_target_mode = false
        host.patrol_point_a_set = false
        check(dispatch(1, "formation", {"kind": "phalanx"}, [soldiers[1].net_id]), "non-positional formation commands retain their payload contract")
        # Simultaneous recall flags do not toggle each other.
        check(dispatch(0, "recall_workers", params_for("recall_workers", 0)), "team 0 concurrent recall")
        check(dispatch(1, "recall_workers", params_for("recall_workers", 1)), "team 1 concurrent recall")
        check(sites[[0, "Town Center"]].get_meta("workers_recalled") and sites[[1, "Town Center"]].get_meta("workers_recalled"), "both TCs independently recalled")
        dispatch(0, "recall_workers", params_for("recall_workers", 0))
        dispatch(1, "recall_workers", params_for("recall_workers", 1))
        await frames(45)
        check(client.enemy_general_manager.is_recruited("ironclad_vanguard"), "own GeneralManager replicated")
        check(client.enemy_blacksmith_path == "attack" and client.enemy_blacksmith_upgrades.barracks_attack == 2, "Blacksmith path and tiers replicated")
        var replica: Node = client.mp_net_nodes.get(soldiers[1].net_id)
        check(replica.attack_damage == soldiers[1].attack_damage, "replica Blacksmith modifiers agree")
        var rally_replica: Node = client.mp_net_nodes.get(sites[[1, "Barracks"]].net_id)
        check(rally_replica.has_rally and rally_replica.rally_point == sites[[1, "Barracks"]].rally_point, "rally snapshot replicated")
        check(rally_replica.get_node_or_null("RallyFlag") != null, "authoritative rally flag rendered by replica")

func test_client_ui_and_rpc() -> void:
        fund(1)
        await frames(45)
        var hall: Node = client.mp_net_nodes.get(sites[[1, "Generals Hall"]].net_id)
        client.selected_building = hall
        client.open_building_action_window()
        var buttons: Array = client.building_action_panel.find_children("*", "Button", true, false)
        var before_count: int = client.units.size()
        var pop: int = host.team_population(1)
        for button in buttons:
                if button.text.begins_with("Recruit — "):
                        button.pressed.emit() # Actual bound UI callback, including explicit hall team.
                        break
        check(client.units.size() == before_count, "Hall click creates no local general")
        await frames(45)
        check(host.team_population(1) == pop + 1 and client.units.size() == before_count + 1, "Hall click spawns once on host and once as replica")
        var worker: Node = client.mp_net_nodes.get(workers[1].net_id)
        var soldier: Node = client.mp_net_nodes.get(soldiers[1].net_id)
        var deposit: Node = client.mp_net_nodes.get(resource.net_id)
        workers[1].harvest_target_node = null
        client.selected.clear()
        client.selected.append(worker)
        client.selected.append(soldier)
        client.touch_tap(deposit.position)
        check(worker.harvest_target_node == null and client.selected.is_empty(), "resource tap queues without local orders and clears selection")
        await frames(30)
        check(workers[1].harvest_target_node == resource, "tap reaches authoritative worker")
        # Drive the real host gather/delivery state machine at its two arrival
        # boundaries, without running unrelated combat in this frozen fixture.
        var host_worker: Node = workers[1]
        host_worker.position = resource.position
        host_worker.carried_amount = 0
        host_worker.harvest_timer = 0.0
        host_worker._process(1.5)
        var gathered: int = host_worker.carried_amount
        check(gathered > 0, "authoritative tap order actually gathers cargo")
        var resource_type: String = host_worker.carried_type
        var stock_before: int = host.team_resources(1)[resource_type]
        host_worker.return_to_storage()
        host_worker.position = host_worker.storage_target.position
        host_worker._process(0.01)
        check(host.team_resources(1)[resource_type] == stock_before + gathered, "authoritative harvested cargo reaches team economy")
        await frames(30)
        check(client.enemy_resources[resource_type] == host.enemy_resources[resource_type], "delivered resources replicate to issuing client")
        # Drive actual production UI wrappers on the client.
        var market: Node = client.mp_net_nodes.get(sites[[1, "Market"]].net_id)
        client.selected_building = market
        client.open_market_window()
        client.market_sell_option.select(0)
        client.market_buy_option.select(3)
        client.market_amount_spin.value = 100
        var gold: int = host.enemy_resources.gold
        client.execute_market_exchange()
        check(host.enemy_resources.gold == gold, "Market click waits for host")
        await frames(30)
        check(host.enemy_resources.gold == gold + 60 and client.enemy_resources.gold == host.enemy_resources.gold, "Market UI transacts on host and replicates")
        var replay_seq: int = client_session.command_sequence
        var before := digest()
        client_session._rpc_c2h_command.rpc_id(1, {"op": "market", "params": params_for("market", 1), "units": [], "seq": replay_seq})
        await frames(12)
        check(digest() == before, "replayed paid command changes nothing")
        var forged := params_for("market", 0)
        check(not await submit("market", forged), "real RPC rejects foreign Market")
        check(str(client.help_label.text).contains("rejected"), "rejection reaches issuing client")
        for op in ["general", "market", "blacksmith", "blacksmith_path", "recall_workers", "motivation", "healing_release", "set_rally", "clear_rally"]:
                var params := params_for(op, 1)
                params["hall" if op == "general" else "center" if op == "healing_release" else "building"] = workers[1].net_id
                var before_rpc := digest()
                check(not await submit(op, params), op + " wrong entity type rejected through real RPC")
                check(digest() == before_rpc, op + " RPC rejection atomic")
        var center: Node = sites[[1, "Healing Center"]]
        soldiers[1].sheltered = true
        soldiers[1].shelter_tc = center
        soldiers[1].visible = false
        await frames(20)
        check(soldier.sheltered and soldier.shelter_tc == client.mp_net_nodes.get(center.net_id), "shelter flag and center reference replicated")
        client.release_healing_center_units(client.mp_net_nodes.get(center.net_id))
        check(soldier.sheltered, "release click cannot release replica locally")
        await frames(30)
        check(not soldiers[1].sheltered and not soldier.sheltered and soldier.visible and soldier.shelter_tc == null, "healing release result replicated")
        var barracks: Node = client.mp_net_nodes.get(sites[[1, "Barracks"]].net_id)
        var rally: Vector2 = host.grid_to_screen(Vector2i(80, 80))
        client.begin_setting_rally_point(barracks)
        client.touch_tap(rally)
        check(barracks.rally_point != rally, "rally tap waits for host")
        await frames(20)
        check(barracks.rally_point == rally and sites[[1, "Barracks"]].rally_point == rally, "rally tap executes and replicates")
        var before_spawn: int = host.units.size()
        check(await submit("recruit", {"unit": "light_infantry"}), "recruitment following client rally accepted")
        check(host.units.size() == before_spawn + 1 and host.units.back().moving and host.units.back().destination.distance_to(rally) < 24.0, "new authoritative production unit follows accepted rally")
        await frames(12)
        var recruit: Node = host.units.back()
        check(recruit.attack_damage == 30 and client.mp_net_nodes.get(recruit.net_id).attack_damage == recruit.attack_damage, "newly recruited unit and its replica inherit accepted Blacksmith tier")
        client.clear_building_rally_point(barracks)
        await frames(20)
        check(not barracks.has_rally and not sites[[1, "Barracks"]].has_rally, "clear rally uses authority too")
        client.selected_building = client.mp_net_nodes.get(sites[[1, "Town Center"]].net_id)
        client.toggle_recall_workers()
        await frames(20)
        check(workers[1].shelter_tc == sites[[1, "Town Center"]], "client recall identifies its TC")
        client.toggle_recall_workers()
        await frames(20)
        check(workers[1].shelter_tc == null, "client releases correct TC workers")
        host.motivation_time_by_team[1] = 0.0
        fund(1)
        client.selected_building = client.mp_net_nodes.get(sites[[1, "Motivation Center"]].net_id)
        client.activate_motivation_effect()
        await frames(30)
        check(host.motivation_time_remaining_for(1) > 0 and client.motivation_time_remaining_for(1) > 0, "client motivation executes and replicates")
        # Fresh path fixture for actual client Blacksmith UI.
        host.enemy_blacksmith_path = ""
        host.enemy_blacksmith_upgrades.archery_defense = 0
        # Drain packets describing the previous immutable path before resetting
        # the client fixture. A real match never resets a locked specialization.
        await frames(45)
        client.enemy_blacksmith_path = ""
        var smith: Node = client.mp_net_nodes.get(sites[[1, "Blacksmith"]].net_id)
        client.choose_blacksmith_path("defense", smith)
        check(client.enemy_blacksmith_path == "", "specialization waits for host")
        await frames(30)
        check(host.enemy_blacksmith_path == "defense" and client.enemy_blacksmith_path == "defense", "specialization replicated")
        client.selected_building = smith
        client.activate_blacksmith_upgrade("archery_defense")
        await frames(30)
        check(host.enemy_blacksmith_upgrades.archery_defense == 1 and client.enemy_blacksmith_upgrades.archery_defense == 1, "client upgrade executed and replicated")
        # Enemy general visibility loss is a presentation removal, not death.
        var hidden: Node = null
        for unit in host.units:
                if unit.team == 0 and unit.is_general:hidden = unit
        var hidden_id: int = hidden.net_id
        client.mp_apply_event({"t": "despawn", "id": hidden_id, "dead": false})
        check(client.general_manager.is_recruited("ironclad_vanguard"), "fog despawn does not kill general lifecycle")
        client.mp_apply_event({"t": "spawn_u", "id": hidden_id, "team": 0, "kind": "general", "general": "ironclad_vanguard", "pos": hidden.position, "hp": hidden.health})
        check(client.general_manager.is_recruited("ironclad_vanguard") and client.mp_net_nodes.has(hidden_id), "general can reappear from fog without roster reset")
        # Death is terminal; visibility-only despawn must NOT kill a general.
        var general: Node = null
        for unit in host.units:
                if unit.team == 1 and unit.is_general and unit.general_data.general_id == "ironclad_vanguard":general = unit
        var id: int = general.net_id
        general.take_damage(99999)
        await frames(45)
        check(not client.mp_net_nodes.has(id) and client.enemy_general_manager.get_general_state("ironclad_vanguard") == "dead", "general death and terminal roster replicated")
        var dead_before := digest()
        check(not await submit("general", params_for("general", 1)) and digest() == dead_before, "dead general cannot be recruited again through RPC")
        client.enemy_general_manager.apply_replica_states({"ironclad_vanguard": "available"})
        check(client.enemy_general_manager.get_general_state("ironclad_vanguard") == "dead", "stale snapshot cannot resurrect general")
        var fresh_general := params_for("general", 1)
        fresh_general.general_id = "grand_strategist"
        check(await submit("general", fresh_general), "valid general recruitment through actual client RPC")
        var stale: Node = add_site("Market", 1, 12)
        host_session._assign_net_ids()
        var stale_params := params_for("market", 1)
        stale_params.building = stale.net_id
        stale.queue_free()
        check(not await submit("market", stale_params), "queued/freed stale building ID rejected by real RPC")
        var client_peer: int = client_session.multiplayer.get_unique_id()
        host_session.command_budget[client_peer] = {"second": int(Time.get_ticks_msec() / 1000), "count": host_session.COMMAND_RATE_LIMIT}
        var rate_before := digest()
        check(client_session.client_send_command("market", params_for("market", 1), []), "rate-limited request submitted")
        await frames(12)
        check(not client.mp_last_command_result.ok and digest() == rate_before, "rate rejection returns failure without mutation")
        host_session.command_budget.clear()
        client_session._rpc_c2h_command.rpc_id(1, {"op": "market", "params": params_for("market", 1), "units": [], "seq": client_session.command_sequence})
        await frames(12)
        check(not client.mp_last_command_result.ok and digest() == rate_before, "rate-rejected command sequence cannot execute when replayed later")
        # Queue failure still consumes the UI action: no local fallback.
        var mp_before: Node = client.mp
        client.mp = null
        var roster_before: int = client.units.size()
        client.recruit_general("grand_strategist", hall, 1)
        client.release_healing_center_units(client.mp_net_nodes.get(center.net_id))
        check(client.units.size() == roster_before and str(client.help_label.text).contains("unavailable"), "unavailable client transport cannot fall back locally")
        client.mp = mp_before

func test_offline() -> void:
        var game: Node = load("res://scenes/main.tscn").instantiate()
        game.mp_session_path_override = "/root/NoSession"
        root.add_child(game)
        game.process_mode = Node.PROCESS_MODE_DISABLED
        game.team_add_population_cap(0, 10)
        var hall: Node2D = game.create_team_building("Generals Hall", game.grid_to_screen(Vector2i(45, 45)), 0, true)
        game.buildings.append(hall)
        check(game.recruit_general("ironclad_vanguard", hall, 0), "offline general recruitment preserved")
        var worker: Node = game.units[0]
        var deposit: Node = game.resource_nodes[0]
        game.selected.append(worker)
        game.touch_tap(deposit.position)
        check(worker.harvest_target_node == deposit and game.selected.is_empty(), "offline touch gather and selection clearing preserved")
        var tc: Node = game.buildings[0]
        game.selected_building = tc
        game.toggle_recall_workers()
        check(worker.shelter_tc == tc, "offline recall preserved")
        game.toggle_recall_workers()
        check(worker.shelter_tc == null, "offline release preserved")
        var market: Node = game.create_team_building("Market", tc.position, 0, true)
        game.buildings.append(market)
        game.resources.food = 1000
        game.resources.gold = 0
        check(game.market_exchange_for_team(0, "food", "gold", 100, market).ok and game.resources.gold == 50, "offline L1 exchange rate preserved")
        game.begin_setting_rally_point(tc)
        var pos: Vector2 = game.grid_to_screen(Vector2i(15, 15))
        game.finish_setting_rally_point(pos)
        check(tc.has_rally and tc.rally_point == pos, "offline rally interaction preserved")
        var smith: Node = game.create_team_building("Blacksmith", tc.position, 0, true)
        game.buildings.append(smith)
        game.resources.gold = 500
        game.resources.stone = 500
        game.activate_blacksmith_upgrade("barracks_attack")
        check(game.blacksmith_upgrades.barracks_attack == 1 and game.blacksmith_path == "attack", "offline bot/human upgrade uses completed smith and original cost")
        check(game.resources.gold == 400 and game.resources.stone == 420, "offline upgrade cost unchanged")
        var motivation: Node = game.create_team_building("Motivation Center", tc.position, 0, true)
        game.buildings.append(motivation)
        game.resources.gold = 1000
        game.resources.food = 2000
        game.selected_building = motivation
        game.activate_motivation_effect()
        check(game.motivation_time_remaining_for(0) > 0 and game.resources.gold == 500 and game.resources.food == 1200, "offline motivation preserves effect and cost")
        var center: Node = game.create_team_building("Healing Center", tc.position, 0, true)
        game.buildings.append(center)
        var soldier: Node = game.units.back() # General is SoldierData-backed too.
        soldier.sheltered = true
        soldier.shelter_tc = center
        soldier.visible = false
        game.release_healing_center_units(center)
        check(soldier.visible and not soldier.sheltered and soldier.shelter_tc == null, "offline healing release preserved")
        game.queue_free()

func run() -> void:
        await setup()
        test_validation()
        await test_execution()
        await test_client_ui_and_rpc()
        test_offline()
        host_session.leave_session("test complete")
        client_session.leave_session("test complete")
        paused = false
        print("Phase 1 command tests: %d assertions, %d failures" % [assertions, failures])
        quit(1 if failures else 0)
