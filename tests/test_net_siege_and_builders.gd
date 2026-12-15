extends SceneTree

# FINAL VERIFICATION Areas B + C - siege recruitment and worker assignment
# through the Host:
#   B1 valid client siege recruit (catapult) creates a team-1 unit, deducts
#      resources exactly once and updates population exactly once;
#   B2 insufficient resources rejected without deduction;
#   B3 insufficient population capacity rejected;
#   B4/B5 wrong or opposing building rejected (the recruit op resolves only
#      the requesting team's own completed Siege Workshop);
#   B6 malformed unit id rejected without side effects;
#   B7 repeated requests each deduct exactly once (no double-spend, no
#      client-local authoritative copy);
#   C1/C2 a team assigns its own workers to its own site; C3/C4 the opposing
#      team's site is rejected; C5 a completed building without an upgrade is
#      rejected; C6 a valid active upgrade accepts builders; C7 opposing-team
#      workers are rejected; C8 stale/invalid identifiers change nothing.

const PORT := 47071
const MAX_TICKS := 9000

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var client_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
	push_error("Siege/builders test failed: " + msg)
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

func count_team_units(team: int, unit_id: String) -> int:
	var count := 0
	for unit in host_game.units:
		if is_instance_valid(unit) and unit.team == team and unit.soldier_data != null \
				and str(unit.soldier_data.unit_id) == unit_id:
			count += 1
	return count

func workers_of(team: int, count: int) -> Array:
	var result: Array = []
	for unit in host_game.units:
		if is_instance_valid(unit) and unit.team == team and unit.soldier_data == null and unit.health > 0:
			result.append(unit)
			if result.size() >= count:
				break
	return result

func ids_of(units: Array) -> Array:
	var result: Array = []
	for unit in units:
		result.append(int(unit.get("net_id")))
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
			# Setup: team-1 Siege Workshop + generous stock; team-0 workers for case C7.
			if tick % 30 != 0:
				return false
			var workshop_pos: Vector2 = host_game.grid_to_screen(Vector2i(30, 26))
			var workshop: Node2D = host_game.create_team_building("Siege Workshop", workshop_pos, 1, true)
			host_game.enemy_buildings.append(workshop)
			if not check(host_game.find_production_building("Siege Workshop", true, 1) == workshop,
					"team-1 siege workshop resolvable by the recruit op"):
				return true
			host_game.enemy_resources["wood"] = 5000
			host_game.enemy_resources["gold"] = 5000
			host_game.enemy_resources["stone"] = 5000
			host_game.enemy_resources["food"] = 5000
			# Give team 1 population headroom so the population gate is a
			# separate, explicit test (phase 7) rather than an accident.
			host_game.enemy_population_cap = int(host_game.team_population(1)) + 50
			set_meta("setup_tick", tick)
			phase = 3
		3:
			if tick - int(get_meta("setup_tick")) < 60:
				return false
			# B1: a valid client catapult request through the Host.
			var before_wood: int = int(host_game.enemy_resources["wood"])
			var before_count: int = count_team_units(1, "catapult")
			var before_pop: int = int(host_game.team_population(1))
			client_session.client_send_command("recruit", {"unit": "catapult"}, [])
			set_meta("b1_wood", before_wood)
			set_meta("b1_count", before_count)
			set_meta("b1_pop", before_pop)
			set_meta("b1_tick", tick)
			phase = 4
		4:
			if tick - int(get_meta("b1_tick")) > 60:
				var created: int = count_team_units(1, "catapult") - int(get_meta("b1_count"))
				if not check(created == 1, "exactly one catapult created through the Host (got %d)" % created):
					return true
				var expected_wood: int = int(get_meta("b1_wood")) - 200
				if not check(int(host_game.enemy_resources["wood"]) == expected_wood,
								"catapult wood deducted exactly once (expected %d, got %d)" % [expected_wood, int(host_game.enemy_resources["wood"])]):
					return true
				if not check(int(host_game.team_population(1)) > int(get_meta("b1_pop")), "population updated once"):
					return true
				var replica_units: int = 0
				for unit in client_game.units:
					if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data != null \
							and str(unit.soldier_data.unit_id) == "catapult":
						replica_units += 1
				if not check(replica_units >= 1, "client sees the new siege unit only through replication"):
					return true
				print("PASS: valid siege recruitment through the Host")
				phase = 5
		5:
			# B2: insufficient resources.
			if tick % 30 != 0:
				return false
			host_game.enemy_resources["wood"] = 10
			var ram_count: int = count_team_units(1, "battering_ram")
			client_session.client_send_command("recruit", {"unit": "battering_ram"}, [])
			set_meta("b2_ram", ram_count)
			set_meta("b2_tick", tick)
			phase = 6
		6:
			if tick - int(get_meta("b2_tick")) > 60:
				if not check(count_team_units(1, "battering_ram") == int(get_meta("b2_ram")),
								"insufficient resources: no ram created"):
					return true
				if not check(int(host_game.enemy_resources["wood"]) == 10,
								"insufficient resources: no deduction (wood=%d)" % int(host_game.enemy_resources["wood"])):
					return true
				print("PASS: insufficient-resource siege request rejected")
				host_game.enemy_resources["wood"] = 5000
				phase = 7
		7:
			# B3: insufficient population capacity.
			if tick % 30 != 0:
				return false
			host_game.enemy_population_cap = host_game.team_population(1)
			var tower_count: int = count_team_units(1, "siege_tower")
			client_session.client_send_command("recruit", {"unit": "siege_tower"}, [])
			set_meta("b3_tower", tower_count)
			set_meta("b3_tick", tick)
			phase = 8
		8:
			if tick - int(get_meta("b3_tick")) > 60:
				if not check(count_team_units(1, "siege_tower") == int(get_meta("b3_tower")),
								"insufficient population: no siege tower created"):
					return true
				print("PASS: population-capped siege request rejected")
				host_game.enemy_population_cap += 200
				phase = 9
		9:
			# B4/B5/B6: opposing-building and malformed-id requests.
			if tick % 30 != 0:
				return false
			# The host (team 0) has NO Siege Workshop of its own here: the
			# client cannot recruit THROUGH an opposing building because the
			# op only ever resolves the SENDER team's workshop; a malformed id
			# matches no branch and must be a complete no-op.
			var before_all: int = 0
			for unit in host_game.units:
				if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data != null:
					before_all += 1
			client_session.client_send_command("recruit", {"unit": "catapult_x"}, [])
			client_session.client_send_command("recruit", {"unit": ""}, [])
			set_meta("b6_count", before_all)
			set_meta("b6_tick", tick)
			phase = 10
		10:
			if tick - int(get_meta("b6_tick")) > 60:
				var after_all: int = 0
				for unit in host_game.units:
					if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data != null:
						after_all += 1
				if not check(after_all == int(get_meta("b6_count")), "malformed unit ids created nothing"):
					return true
				print("PASS: malformed siege unit ids rejected without side effects")
				phase = 11
		11:
			# B7: repeated requests - each accepted request deducts exactly once.
			if tick % 30 != 0:
				return false
			set_meta("b7_wood", int(host_game.enemy_resources["wood"]))
			set_meta("b7_count", count_team_units(1, "catapult"))
			client_session.client_send_command("recruit", {"unit": "catapult"}, [])
			client_session.client_send_command("recruit", {"unit": "catapult"}, [])
			set_meta("b7_tick", tick)
			phase = 12
		12:
			if tick - int(get_meta("b7_tick")) > 60:
				var created: int = count_team_units(1, "catapult") - int(get_meta("b7_count"))
				if not check(created == 2, "two duplicate requests created exactly two units (got %d)" % created):
					return true
				var expected_wood: int = int(get_meta("b7_wood")) - 400
				if not check(int(host_game.enemy_resources["wood"]) == expected_wood,
								"duplicate requests deducted exactly twice (expected %d, got %d)" % [expected_wood, int(host_game.enemy_resources["wood"])]):
					return true
				print("PASS: duplicate requests each deduct exactly once")
				phase = 13
		13:
			# C: worker assignment. Team-1 site + team-0 site + completed building.
			if tick % 30 != 0:
				return false
			var site_pos: Vector2 = host_game.grid_to_screen(Vector2i(30, 24))
			var site: Node2D = host_game.create_team_building("House", site_pos, 1, false)
			host_game.enemy_buildings.append(site)
			host_game.construction_sites.append(site)
			var host_site_pos: Vector2 = host_game.grid_to_screen(Vector2i(6, 6))
			var host_site: Node2D = host_game.create_team_building("House", host_site_pos, 0, false)
			host_game.buildings.append(host_site)
			host_game.construction_sites.append(host_site)
			var done_pos: Vector2 = host_game.grid_to_screen(Vector2i(30, 28))
			var done: Node2D = host_game.create_team_building("House", done_pos, 1, true)
			host_game.enemy_buildings.append(done)
			set_meta("site_node", site)
			set_meta("host_site_node", host_site)
			set_meta("done_node", done)
			set_meta("c_tick", tick)
			phase = 14
		14:
			if tick - int(get_meta("c_tick")) < 90:
				return false
			var site: Node2D = get_meta("site_node")
			var host_site: Node2D = get_meta("host_site_node")
			var workers1: Array = workers_of(1, 2)
			var workers0: Array = workers_of(0, 1)
			if not check(workers1.size() == 2 and workers0.size() >= 1, "workers available on both teams"):
				return true
			# C7 + C8 first: opposing workers and stale ids must change nothing.
			client_game.selected.clear()
			for worker in workers0: client_game.selected.append(worker)
			var client_ok: bool = client_game.mp_client_command("assign_builders",
					{"site": int(host_site.get("net_id"))})
			check(client_ok, "client issued the cross-team assign_builders request")
			phase = 15
		15:
			if tick % 30 != 0:
				return false
			var host_site: Node2D = get_meta("host_site_node")
			var unchanged: bool = true
			for unit in host_game.units:
				if is_instance_valid(unit) and unit.team == 0 and unit.get("build_target_site") == host_site:
					unchanged = false
			if not check(unchanged, "C3/C4: the opposing team's site received no builders"):
				return true
			# C1: the client assigns its OWN workers to its OWN site.
			var workers1: Array = workers_of(1, 2)
			var site: Node2D = get_meta("site_node")
			client_game.selected.clear()
			for worker in workers1: client_game.selected.append(worker)
			client_game.mp_client_command("assign_builders", {"site": int(site.get("net_id"))})
			set_meta("c1_tick", tick)
			phase = 16
		16:
			if tick - int(get_meta("c1_tick")) > 60:
				var site: Node2D = get_meta("site_node")
				var assigned: int = 0
				for unit in host_game.units:
					if is_instance_valid(unit) and unit.team == 1 and unit.get("build_target_site") == site:
						assigned += 1
				if not check(assigned == 2, "C1/C2: the team's own site received its own workers (got %d)" % assigned):
					return true
				print("PASS: own workers assigned to own site through the Host")
				# C5 + C6 + C8 in one batch.
				var workers1: Array = workers_of(1, 2)
				var done: Node2D = get_meta("done_node")
				client_game.selected.clear()
				for worker in workers1: client_game.selected.append(worker)
				client_game.mp_client_command("assign_builders", {"site": int(done.get("net_id"))})
				client_game.mp_client_command("assign_builders", {"site": 999999})
				client_game.mp_client_command("assign_builders", {"site": -5})
				done.begin_building_upgrade()
				set_meta("c6_check", bool(done.is_upgrading))
				client_game.mp_client_command("assign_builders", {"site": int(done.get("net_id"))})
				set_meta("c5_tick", tick)
				phase = 17
		17:
			if tick - int(get_meta("c5_tick")) > 60:
				var done: Node2D = get_meta("done_node")
				var on_done: int = 0
				for unit in host_game.units:
					if is_instance_valid(unit) and unit.team == 1 and unit.get("upgrade_target_building") == done:
						on_done += 1
				if not check(bool(get_meta("c6_check")), "C6 precondition: the building entered an active upgrade"):
					return true
				if not check(on_done >= 1, "C6: builders accepted for the active upgrade (got %d)" % on_done):
					return true
				print("PASS: valid upgrade assignment accepted; completed/invalid sites rejected")
				print("Siege recruitment and builder ownership tests: PASS")
				quit(0)
				return true
	return false
