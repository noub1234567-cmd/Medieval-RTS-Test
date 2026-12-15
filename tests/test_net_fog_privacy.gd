extends SceneTree

# Phase D - fog-of-war information isolation with two full game instances.
# The core security property: a hostile (team 0) unit or building whose cell
# the client team has NOT explored never reaches the client - not visually
# hidden, but ABSENT from the replicated state entirely. Explored buildings
# arrive and stay; units that leave current vision are despawned remotely.

const PORT := 47041
const MAX_TICKS := 3000

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var client_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
	push_error("Fog privacy test failed: " + msg)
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

func client_team0_replicas() -> Array:
	var result: Array = []
	for id in client_game.mp_net_nodes.keys():
		var node: Node = client_game.mp_net_nodes[id]
		if is_instance_valid(node) and node.has_method("net_apply_state") and int(node.get("team")) == 0:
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
				client_game = load("res://scenes/main.tscn").instantiate()
				client_game.set("mp_session_path_override", "/root/MPClient/Net")
				root.add_child(client_game)
				phase = 1
		1:
			# Push the host's team-0 units far outside the client's vision
			# BEFORE the initial world diff runs.
			if not host_game.units.is_empty() and host_game.units[0].team == 0:
				for unit in host_game.units:
					if is_instance_valid(unit) and unit.team == 0:
						unit.position = host_game.grid_to_screen(Vector2i(95, 95))
			if host_session.role == host_session.Role.ROLE_IN_MATCH \
					and client_session.role == client_session.Role.ROLE_IN_MATCH:
				phase = 2
		2:
			if tick % 60 != 0:
				return false
			# Privacy: no team-0 unit replica may exist on the client, and
			# the host's sent-set must not contain hidden units either.
			if not check(client_team0_replicas().is_empty(), "hidden hostile units are absent from the client entirely"):
				return true
			for id in host_session.sent_units.keys():
				var unit: Node2D = host_session.sent_units[id]
				if is_instance_valid(unit) and unit.team == 0:
					fail("hidden hostile unit present in the client replication set")
					return true
			if not check(host_game.fog.is_explored_for_team(host_game.grid_to_screen(Vector2i(95, 95)), 1) == false, "far cells stay unexplored for the client team"):
				return true
			print("PASS: hidden hostile units never replicated (no visual-hiding cheat)")
			phase = 3
		3:
			# Walk a hostile unit into the client's base vision.
			var scout: Node2D = null
			for unit in host_game.units:
				if is_instance_valid(unit) and unit.team == 0:
					scout = unit
					break
			if not check(scout != null, "hostile unit found"):
				return true
			set_meta("scout", scout)
			scout.position = host_game.grid_to_screen(Vector2i(29, 29))
			set_meta("reveal_tick", tick)
			phase = 4
		4:
			if tick - int(get_meta("reveal_tick")) > 240:
				var replicas: Array = client_team0_replicas()
				if not check(replicas.size() >= 1, "hostile unit inside client vision was replicated"):
					return true
				if not check(host_game.fog.is_visible_for_team(host_game.grid_to_screen(Vector2i(29, 29)), 1), "cell around the client base is visible to team 1"):
					return true
				print("PASS: hostile unit replicated while visible")
				phase = 5
		5:
			# Walk it back out: the replica must despawn remotely.
			var scout: Node2D = get_meta("scout")
			scout.position = host_game.grid_to_screen(Vector2i(95, 95))
			set_meta("hide_tick", tick)
			phase = 6
		6:
			if tick - int(get_meta("hide_tick")) > 240:
				if not check(client_team0_replicas().is_empty(), "hostile unit replica despawned once it left vision"):
					return true
				print("PASS: hostile unit despawned remotely on vision loss")
				phase = 7
		7:
			# Building privacy: an UNEXPLORED team-0 building is not sent;
			# once a team-1 unit explores the area, it arrives and stays.
			var far_pos: Vector2 = host_game.grid_to_screen(Vector2i(88, 88))
			var structure: Node2D = host_game.create_team_building("Watchtower", far_pos, 0, true)
			host_game.buildings.append(structure)
			set_meta("tower", structure)
			set_meta("tower_tick", tick)
			phase = 8
		8:
			if tick - int(get_meta("tower_tick")) > 240:
				var tower: Node2D = get_meta("tower")
				var id := int(tower.get("net_id"))
				if not check(not client_game.mp_net_nodes.has(id), "unexplored hostile building NOT replicated"):
					return true
				# Send a team-1 scout toward the tower to explore the cell.
				var scout_unit: Node2D = null
				for unit in host_game.units:
					if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data == null:
						scout_unit = unit
						break
				if not check(scout_unit != null, "team-1 worker found for exploration"):
					return true
				scout_unit.position = host_game.grid_to_screen(Vector2i(89, 89))
				set_meta("explore_tick", tick)
				phase = 9
		9:
			if tick - int(get_meta("explore_tick")) > 300:
				var tower: Node2D = get_meta("tower")
				var id := int(tower.get("net_id"))
				if not check(host_game.fog.is_explored_for_team(tower.position, 1), "client team explored the tower cell"):
					return true
				if not check(client_game.mp_net_nodes.has(id), "explored hostile building replicated"):
					return true
				print("PASS: hostile building arrives only after exploration")
				phase = 10
		10:
			# Client fog is computed locally from replicated entities: the
			# client's own base must be visible in its own fog pair.
			if not check(client_game.fog.is_visible_for_team(client_game.grid_to_screen(Vector2i(28, 28)), 1), "client fog shows its own base"):
				return true
			print("PASS: client computes its team-1 fog locally")
			print("Fog privacy tests: PASS")
			quit(0)
			return true
	return false
