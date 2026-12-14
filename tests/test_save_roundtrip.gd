extends SceneTree

# Phase 0 (pvp branch): full save/load round-trip regression test.
#
# Builds a deterministic representative state for BOTH teams using the
# production helpers, snapshots it with the real SaveSystem, round-trips the
# snapshot through JSON exactly like write_save()/read_save() do, restores it
# with the real load_from(), and compares every serialized field against the
# live state captured before the save. The expected-state collector in this
# file reads game fields directly - it does not call the save system - so the
# comparison is independent of the code under test.
#
# Coverage: match/team meta, both teams' resources, population and caps,
# storage capacities, enemy attack state, blacksmith upgrades and paths for
# both teams, building upgrade levels, buildings (type/team/position/health/
# max_health/level/completion/gate/attachment; dead buildings are dropped and
# must not be recreated), units (workers, soldiers and generals for both
# teams, health, carried cargo; dead units are dropped and must not be
# recreated), resource nodes and the decision log. General manager lifecycle
# states must survive the round trip for both teams.
#
# Also checks: loading a minimal but valid version 1 save still succeeds
# (backward compatibility inside the version 1 format), and empty or
# wrong-version data is rejected WITHOUT wiping the live state.
#
# The real user save file (user://medieval_rts_save.json) is backed up before
# the file-level write_save()/read_save() checks and restored afterwards, so
# this test never modifies real user save data. On a fresh machine (and in
# CI) no user save exists and nothing is left behind.
#
# Run with: godot --headless --path . --script tests/test_save_roundtrip.gd

const MATCH_SEED := 4242
const PLAYER_GENERAL_ID := "ironclad_vanguard"
const ENEMY_GENERAL_ID := "storm_marshal"

var failures: Array[String] = []


func _check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
		push_error("SAVE ROUNDTRIP: " + label)


func _initialize() -> void:
	seed(MATCH_SEED)
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.match_seed = MATCH_SEED
	await process_frame
	await process_frame

	# ---------------- Build the representative state ----------------
	# Meta and team state. Team identity stays 0 = player, 1 = enemy.
	game.match_seed = MATCH_SEED
	game.enemy_difficulty = "Hard"
	game.enemy_archetype = "aggressive"
	game.daynight_enabled = true
	game.sim_time = 123.5
	game.enemy_enabled = true
	game.player_auto_attack = true

	# Economy for both teams.
	game.resources = {"wood": 1234, "food": 567, "gold": 89, "stone": 101}
	game.enemy_resources = {"wood": 900, "food": 800, "gold": 700, "stone": 600}
	game.storage_capacity = 7000
	game.enemy_storage_capacity = 6000
	game.enemy_attack_level = 3
	game.enemy_attack_cooldown = 41.0
	game.enemy_attack_timer = 9.5

	# Team-specific upgrade data for both teams.
	game.blacksmith_upgrades = {"barracks_attack": 2, "barracks_defense": 1, "archery_attack": 0, "archery_defense": 2, "stable_attack": 1, "stable_defense": 0}
	game.blacksmith_path = "attack"
	game.enemy_blacksmith_upgrades = {"barracks_attack": 1, "barracks_defense": 0, "archery_attack": 1, "archery_defense": 0, "stable_attack": 0, "stable_defense": 2}
	game.enemy_blacksmith_path = "defense"
	game.building_upgrade_levels["Barracks"] = 2

	# Extra buildings for both teams through the production helper. Mirror
	# place_building()/_restore_building(): create, then append to the team
	# building list.
	var player_house: Node2D = game.create_team_building("House", game.grid_to_screen(Vector2i(16, 20)), 0, true)
	game.buildings.append(player_house)
	var player_warehouse: Node2D = game.create_team_building("Warehouse", game.grid_to_screen(Vector2i(17, 20)), 0, true)
	game.buildings.append(player_warehouse)
	# A level 2 Barracks: created while building_upgrade_levels["Barracks"]==2
	# (so create_team_building assigns level 2), then the same +150 max/health
	# effect the game applies on upgrade completion, then combat damage.
	var player_barracks: Node2D = game.create_team_building("Barracks", game.grid_to_screen(Vector2i(16, 21)), 0, true)
	game.buildings.append(player_barracks)
	player_barracks.max_health += 150
	player_barracks.health += 150
	player_barracks.health -= 100
	# A damaged level 1 house.
	player_house.health = 60
	# An unfinished building (saved with complete:false).
	var player_site: Node2D = game.create_team_building("Watchtower", game.grid_to_screen(Vector2i(18, 20)), 0, false)
	game.buildings.append(player_site)
	# A dead building: must be dropped by the snapshot and not recreated.
	var player_dead: Node2D = game.create_team_building("Guard Tower", game.grid_to_screen(Vector2i(19, 20)), 0, true)
	game.buildings.append(player_dead)
	player_dead.health = 0

	var enemy_house: Node2D = game.create_team_building("House", game.grid_to_screen(Vector2i(28, 14)), 1, true)
	game.enemy_buildings.append(enemy_house)
	var enemy_warehouse: Node2D = game.create_team_building("Warehouse", game.grid_to_screen(Vector2i(29, 14)), 1, true)
	game.enemy_buildings.append(enemy_warehouse)

	# Units for both teams: soldiers, generals and worker cargo.
	var spearman: Node2D = game.UnitScene.instantiate()
	game.add_child(spearman)
	spearman.set_team(0)
	spearman.apply_soldier_data(game.SPEARMAN_DATA)
	spearman.position = game.grid_to_screen(Vector2i(15, 21))
	spearman.health = 42
	game.units.append(spearman)

	var enemy_archer: Node2D = game.UnitScene.instantiate()
	game.add_child(enemy_archer)
	enemy_archer.set_team(1)
	enemy_archer.apply_soldier_data(game.ARCHER_DATA)
	enemy_archer.position = game.grid_to_screen(Vector2i(27, 13))
	enemy_archer.health = 17
	game.units.append(enemy_archer)

	game.general_manager.recruit_general(PLAYER_GENERAL_ID)
	var player_general: Node2D = game.UnitScene.instantiate()
	game.add_child(player_general)
	player_general.set_team(0)
	player_general.apply_general_data(game.general_manager.get_general(PLAYER_GENERAL_ID))
	player_general.position = game.grid_to_screen(Vector2i(15, 22))
	player_general.health = 77
	game.units.append(player_general)

	game.enemy_general_manager.recruit_general(ENEMY_GENERAL_ID)
	var enemy_general: Node2D = game.UnitScene.instantiate()
	game.add_child(enemy_general)
	enemy_general.set_team(1)
	enemy_general.apply_general_data(game.enemy_general_manager.get_general(ENEMY_GENERAL_ID))
	enemy_general.position = game.grid_to_screen(Vector2i(27, 12))
	enemy_general.health = 55
	game.units.append(enemy_general)

	# Worker cargo: the first living team 0 worker carries wood.
	for u in game.units:
		if is_instance_valid(u) and int(u.team) == 0 and u.soldier_data == null and not u.is_general:
			u.carried_amount = 7.5
			u.carried_type = "wood"
			break

	# A dead enemy worker: must be dropped by the snapshot and not recreated.
	for i in range(game.units.size() - 1, -1, -1):
		var u: Node2D = game.units[i]
		if is_instance_valid(u) and int(u.team) == 1 and u.soldier_data == null and not u.is_general:
			u.health = 0
			break

	# Population counts track the living units; caps are explicit values that
	# the load must reproduce exactly.
	var living0: int = 0
	var living1: int = 0
	for u in game.units:
		if is_instance_valid(u) and u.health > 0:
			if int(u.team) == 0:
				living0 += 1
			else:
				living1 += 1
	game.population = living0
	game.population_cap = 23
	game.enemy_population = living1
	game.enemy_population_cap = 17

	# Resource nodes: mutate the first one deterministically.
	if game.resource_nodes.size() > 0 and is_instance_valid(game.resource_nodes[0]) and int(game.resource_nodes[0].amount) > 37:
		game.resource_nodes[0].amount = int(game.resource_nodes[0].amount) - 37

	# Decision log probe entry (all JSON-safe primitives).
	game.decision_log.append({"t": 1.5, "type": "audit_probe", "team": 0})

	# ---------------- Capture the expected (pre-save) state ----------------
	var expected: Dictionary = _collect_state(game)

	# ---------------- Round-trip through the production API ----------------
	# Back up the real user save file, if any.
	var had_user_save: bool = save_system_has_save(game)
	var user_save_raw: String = ""
	if had_user_save:
		var backup_file: FileAccess = FileAccess.open(SAVE_PATH_VALUE, FileAccess.READ)
		if backup_file != null:
			user_save_raw = backup_file.get_as_text()
		backup_file = null

	# 1) Memory round-trip: snapshot -> JSON string -> parse (exactly what
	#    write_save()/read_save() do to the payload).
	var snapshot: Dictionary = game.save_system.snapshot(game)
	var snapshot_json: String = JSON.stringify(snapshot)
	var parsed: Variant = JSON.parse_string(snapshot_json)
	_check(parsed is Dictionary, "snapshot JSON must parse back to a Dictionary")

	# 2) File round-trip through the production write_save()/read_save() API.
	var write_ok: bool = game.save_system.write_save(game)
	_check(write_ok, "write_save() must succeed")
	var from_file: Variant = game.save_system.read_save()
	_check(from_file is Dictionary and not (from_file as Dictionary).is_empty(), "read_save() must return the saved payload")
	if from_file is Dictionary:
		_check(JSON.stringify(from_file) == snapshot_json, "read_save() payload must match the snapshot payload")

	# 3) Restore through the production load_from() API.
	var load_ok: bool = game.save_system.load_from(game, parsed if parsed is Dictionary else {})
	_check(load_ok, "load_from() must accept the version 1 snapshot")
	if load_ok:
		var restored: Dictionary = _collect_state(game)
		_compare_states(expected, restored)

	# 4) Restore the user save file exactly as it was found.
	if had_user_save:
		var restore_file: FileAccess = FileAccess.open(SAVE_PATH_VALUE, FileAccess.WRITE)
		if restore_file != null:
			restore_file.store_string(user_save_raw)
		restore_file = null
	elif save_system_has_save(game):
		var user_dir: DirAccess = DirAccess.open("user://")
		if user_dir != null:
			user_dir.remove(SAVE_FILE_NAME)

	# 5) Backward compatibility inside version 1: a minimal but valid version
	#    1 payload (missing optional sections) must still load.
	var minimal_v1: Dictionary = {
		"meta": {"version": 1, "match_seed": 77, "difficulty": "Normal", "archetype": "balanced",
			"daynight": false, "sim_time": 0.0, "fog_enabled": true, "enemy_enabled": true,
			"player_auto_attack": true},
		"resources": {"wood": 100, "food": 100, "gold": 100, "stone": 100},
		"population": {"population": 3, "cap": 8},
		"units": [],
		"buildings": []
	}
	var minimal_load_ok: bool = game.save_system.load_from(game, minimal_v1)
	_check(minimal_load_ok, "a minimal version 1 save must still load (backward compatibility)")
	_check(int(game.match_seed) == 77, "minimal version 1 save must restore its meta fields")

	# 6) Rejections: empty data and wrong-version data must be refused without
	#    wiping the live state.
	var pop_before_reject: int = int(game.population)
	_check(not game.save_system.load_from(game, {}), "load_from() must reject empty data")
	_check(not game.save_system.load_from(game, {"meta": {"version": 2}}), "load_from() must reject a future version")
	_check(int(game.population) == pop_before_reject, "rejected loads must not wipe the live state")

	# ---------------- Report ----------------
	if failures.is_empty():
		print("SAVE ROUNDTRIP: PASS (both teams, %d buildings, %d units, %d resource nodes, version 1 compat + rejections verified)" % [expected["building_count"], expected["unit_count"], expected["node_count"]])
		game.queue_free()
		quit(0)
	else:
		print("SAVE ROUNDTRIP: FAIL (%d mismatches)" % failures.size())
		for failure in failures:
			print("  - " + failure)
		game.queue_free()
		quit(1)


# --- user save file helpers (kept tiny; no production code changes) ---

const SAVE_PATH_VALUE := "user://medieval_rts_save.json"
const SAVE_FILE_NAME := "medieval_rts_save.json"

func save_system_has_save(_game: Node) -> bool:
	return FileAccess.file_exists(SAVE_PATH_VALUE)


# --- independent expected-state collector (does NOT use the save system) ---

func _collect_state(game: Node) -> Dictionary:
	var state: Dictionary = {}
	state["meta"] = {
		"match_seed": int(game.match_seed),
		"difficulty": str(game.enemy_difficulty),
		"archetype": str(game.enemy_archetype),
		"daynight": bool(game.daynight_enabled),
		"sim_time": float(game.sim_time),
		"fog_enabled": bool(game.fog.enabled) if game.fog != null else true,
		"enemy_enabled": bool(game.enemy_enabled),
		"player_auto_attack": bool(game.player_auto_attack)
	}
	var resources: Dictionary = {}
	for key in game.resources:
		resources[str(key)] = int(game.resources[key])
	state["resources"] = resources
	var enemy_resources: Dictionary = {}
	for key in game.enemy_resources:
		enemy_resources[str(key)] = int(game.enemy_resources[key])
	state["enemy_resources"] = enemy_resources
	state["population"] = {"population": int(game.population), "cap": int(game.population_cap),
		"enemy_population": int(game.enemy_population), "enemy_cap": int(game.enemy_population_cap)}
	state["storage"] = {"player": int(game.storage_capacity), "enemy": int(game.enemy_storage_capacity)}
	state["attack"] = {"level": int(game.enemy_attack_level), "cooldown": float(game.enemy_attack_cooldown),
		"timer": float(game.enemy_attack_timer)}
	state["blacksmith"] = {
		"player": _int_dict(game.blacksmith_upgrades), "player_path": str(game.blacksmith_path),
		"enemy": _int_dict(game.enemy_blacksmith_upgrades), "enemy_path": str(game.enemy_blacksmith_path)}
	state["upgrade_levels"] = _int_dict(game.building_upgrade_levels)

	# Buildings (living only, mirroring the snapshot filter).
	var buildings: Array = []
	var building_count: int = 0
	for team in [0, 1]:
		for b in game.team_buildings(team):
			if not is_instance_valid(b) or int(b.health) <= 0:
				continue
			building_count += 1
			buildings.append({
				"type": str(b.building_type), "team": int(team),
				"x": float(b.position.x), "y": float(b.position.y),
				"health": int(b.health), "max_health": int(b.max_health),
				"level": int(b.building_upgrade_level), "complete": bool(b.is_complete),
				"gate_mode": str(b.gate_mode) if b.is_gate else "",
				"attachment": str(b.wall_attachment) if b.building_type == "Wall" else ""
			})
	buildings.sort_custom(func(a, b): return JSON.stringify(a) < JSON.stringify(b))
	state["buildings"] = buildings
	state["building_count"] = building_count

	# Units (living only). General positions may be re-spawned by
	# find_spawn_position() on load, so generals are identified without
	# position; workers/soldiers must keep their exact position.
	var units: Array = []
	var unit_count: int = 0
	for u in game.units:
		if not is_instance_valid(u) or int(u.health) <= 0:
			continue
		unit_count += 1
		var entry: Dictionary = {
			"team": int(u.team),
			"health": int(u.health),
			"carried": float(u.carried_amount),
			"carried_type": str(u.carried_type)
		}
		if u.is_general and u.general_data != null:
			entry["kind"] = "general:" + str(u.general_data.general_id)
		elif u.soldier_data != null:
			entry["kind"] = "unit:" + str(u.soldier_data.unit_id)
			entry["x"] = float(u.position.x)
			entry["y"] = float(u.position.y)
		else:
			entry["kind"] = "unit:worker"
			entry["x"] = float(u.position.x)
			entry["y"] = float(u.position.y)
		units.append(entry)
	units.sort_custom(func(a, b): return JSON.stringify(a) < JSON.stringify(b))
	state["units"] = units
	state["unit_count"] = unit_count

	# Resource nodes.
	var nodes: Array = []
	for node in game.resource_nodes:
		if is_instance_valid(node):
			nodes.append({"type": str(node.resource_type), "amount": int(node.amount),
				"x": float(node.position.x), "y": float(node.position.y)})
	nodes.sort_custom(func(a, b): return JSON.stringify(a) < JSON.stringify(b))
	state["resource_nodes"] = nodes
	state["node_count"] = nodes.size()

	# General manager lifecycle states for both teams.
	state["generals"] = {
		"player_recruited": game.general_manager.get_recruited_general_ids(),
		"enemy_recruited": game.enemy_general_manager.get_recruited_general_ids()
	}

	# Decision log (canonical JSON string comparison).
	state["decision_log"] = JSON.stringify(game.decision_log)
	return state


func _int_dict(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in source:
		result[str(key)] = int(source[key])
	return result


func _compare_states(expected: Dictionary, restored: Dictionary) -> void:
	_check(str(expected["meta"]) == str(restored["meta"]), "meta must survive the round trip (expected %s, got %s)" % [str(expected["meta"]), str(restored["meta"])])
	_check(str(expected["resources"]) == str(restored["resources"]), "player resources must be restored exactly (expected %s, got %s)" % [str(expected["resources"]), str(restored["resources"])])
	_check(str(expected["enemy_resources"]) == str(restored["enemy_resources"]), "enemy resources must be restored exactly (expected %s, got %s)" % [str(expected["enemy_resources"]), str(restored["enemy_resources"])])
	_check(str(expected["population"]) == str(restored["population"]), "population and caps for BOTH teams must be restored exactly (expected %s, got %s)" % [str(expected["population"]), str(restored["population"])])
	_check(str(expected["storage"]) == str(restored["storage"]), "storage capacities for BOTH teams must be restored exactly (expected %s, got %s)" % [str(expected["storage"]), str(restored["storage"])])
	_check(str(expected["attack"]) == str(restored["attack"]), "enemy attack state must be restored exactly")
	_check(str(expected["blacksmith"]) == str(restored["blacksmith"]), "blacksmith upgrades and paths for BOTH teams must be restored exactly (expected %s, got %s)" % [str(expected["blacksmith"]), str(restored["blacksmith"])])
	_check(str(expected["upgrade_levels"]) == str(restored["upgrade_levels"]), "building upgrade levels must be restored exactly")
	_check(int(expected["building_count"]) == int(restored["building_count"]), "living building count must match (expected %d, got %d)" % [int(expected["building_count"]), int(restored["building_count"])])
	_check(int(expected["unit_count"]) == int(restored["unit_count"]), "living unit count must match; dead or invalid units must not be recreated (expected %d, got %d)" % [int(expected["unit_count"]), int(restored["unit_count"])])
	var e_buildings: Array = expected["buildings"]
	var r_buildings: Array = restored["buildings"]
	if e_buildings.size() == r_buildings.size():
		for i in range(e_buildings.size()):
			if JSON.stringify(e_buildings[i]) != JSON.stringify(r_buildings[i]):
				_check(false, "building entry %d changed by the round trip (expected %s, got %s)" % [i, JSON.stringify(e_buildings[i]), JSON.stringify(r_buildings[i])])
				break
	else:
		_check(false, "restored building list size mismatch (expected %d, got %d)" % [e_buildings.size(), r_buildings.size()])
	var e_units: Array = expected["units"]
	var r_units: Array = restored["units"]
	if e_units.size() == r_units.size():
		for i in range(e_units.size()):
			if JSON.stringify(e_units[i]) != JSON.stringify(r_units[i]):
				_check(false, "unit entry %d changed by the round trip (expected %s, got %s)" % [i, JSON.stringify(e_units[i]), JSON.stringify(r_units[i])])
				break
	else:
		_check(false, "restored unit list size mismatch (expected %d, got %d)" % [e_units.size(), r_units.size()])
	_check(JSON.stringify(expected["resource_nodes"]) == JSON.stringify(restored["resource_nodes"]), "resource nodes must be restored exactly")
	_check(str(expected["generals"]["player_recruited"]) == str(restored["generals"]["player_recruited"]), "player general manager state must survive the round trip")
	_check(str(expected["generals"]["enemy_recruited"]) == str(restored["generals"]["enemy_recruited"]), "enemy general manager state must survive the round trip")
	_check(str(expected["decision_log"]) == str(restored["decision_log"]), "decision log must survive the round trip")
