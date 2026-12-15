extends RefCounted
class_name SaveSystem

# A4 + D5 (phase 13): battle save/load, decision log and seed replay support.
#
# The simulation is deterministic (the only global-RNG consumer is the player
# move-order shuffle), so "replay" means: restart with the recorded seed,
# difficulty and archetype - the match then unfolds identically. The decision
# log gives every replay a human-readable trace (waves, tactics, generals).
#
# Load scope (honest boundaries): the snapshot restores the macro state
# (resources, buildings with levels, unit roster with health/cargo, population,
# upgrades, fog, day/night, timers) and clears all active orders, tactics and
# attack groups - the battle resumes from a calm state rather than from frozen
# mid-fight micro-state. This is documented in the phase notes.
#
# D1 note: self-contained system; the game delegates to it.

const SAVE_PATH := "user://medieval_rts_save.json"
const LAST_MATCH_PATH := "user://last_match.json"
const UNIT_DATA_KEYS := {
        "spearman": "SPEARMAN_DATA",
        "light_infantry": "LIGHT_INFANTRY_DATA",
        "heavy_infantry": "HEAVY_INFANTRY_DATA",
        "large_shield_bearer": "LARGE_SHIELD_BEARER_DATA",
        "archer": "ARCHER_DATA",
        "crossbowman": "CROSSBOWMAN_DATA",
        "cavalry": "CAVALRY_DATA",
        "light_cavalry": "LIGHT_CAVALRY_DATA",
        "heavy_cavalry": "HEAVY_CAVALRY_DATA",
        "scout": "SCOUT_DATA",
        "medic": "MEDIC_DATA",
        "battering_ram": "BATTERING_RAM_DATA",
        "catapult": "CATAPULT_DATA",
        "siege_tower": "SIEGE_TOWER_DATA"
}

func snapshot(game: Node) -> Dictionary:
        var data := {}
        data["meta"] = {
                "version": 1,
                "match_seed": int(game.match_seed),
                "difficulty": str(game.enemy_difficulty),
                "archetype": str(game.enemy_archetype),
                "daynight": bool(game.daynight_enabled),
                "sim_time": float(game.sim_time),
                "fog_enabled": bool(game.fog.enabled) if game.fog != null else true,
                "enemy_enabled": bool(game.enemy_enabled),
                "player_auto_attack": bool(game.player_auto_attack),
                # PvP prep (additive, optional keys): controller config travels
                # with the save; older readers ignore these keys entirely.
                "team_controllers": {"0": str(game.controller_of(0)), "1": str(game.controller_of(1))},
                "local_player_team": int(game.local_player_team),
                "team_auto_attack": {"1": bool(game.team_auto_attack_enabled(1))},
                "fallen_generals": {"0": _fallen_general_ids(game.general_manager), "1": _fallen_general_ids(game.enemy_general_manager)}
        }
        data["resources"] = _dict_of_ints(game.resources)
        data["enemy_resources"] = _dict_of_ints(game.enemy_resources)
        data["population"] = {"population": int(game.population), "cap": int(game.population_cap),
                "enemy_population": int(game.enemy_population), "enemy_cap": int(game.enemy_population_cap)}
        data["storage"] = {"player": int(game.storage_capacity), "enemy": int(game.enemy_storage_capacity)}
        data["attack"] = {"level": int(game.enemy_attack_level), "cooldown": float(game.enemy_attack_cooldown),
                "timer": float(game.enemy_attack_timer)}
        data["blacksmith"] = {
                "player": _dict_of_ints(game.blacksmith_upgrades), "player_path": str(game.blacksmith_path),
                "enemy": _dict_of_ints(game.enemy_blacksmith_upgrades), "enemy_path": str(game.enemy_blacksmith_path)}
        data["upgrade_levels"] = _dict_of_ints(game.building_upgrade_levels)
        data["enemy_upgrade_levels"] = _dict_of_ints(game.enemy_building_upgrade_levels)
        data["wall_levels"] = {"0": int(game.get_wall_level(0)), "1": int(game.get_wall_level(1))}
        data["buildings"] = []
        for team in [0, 1]:
                for b in game.team_buildings(team):
                        if not is_instance_valid(b) or b.health <= 0:
                                continue
                        data["buildings"].append({
                                "type": str(b.building_type), "team": team,
                                "x": float(b.position.x), "y": float(b.position.y),
                                "health": int(b.health), "max_health": int(b.max_health),
                                "level": int(b.building_upgrade_level), "complete": bool(b.is_complete),
                                "gate_mode": str(b.gate_mode) if b.is_gate else "",
                                "attachment": str(b.wall_attachment) if b.building_type == "Wall" else ""
                        })
        data["units"] = []
        for u in game.units:
                if not is_instance_valid(u) or u.health <= 0:
                        continue
                var unit_entry := {
                        "team": int(u.team), "x": float(u.position.x), "y": float(u.position.y),
                        "health": int(u.health), "carried": float(u.carried_amount), "carried_type": str(u.carried_type)
                }
                if u.is_general and u.general_data != null:
                        unit_entry["general_id"] = str(u.general_data.general_id)
                elif u.soldier_data != null:
                        unit_entry["unit_id"] = str(u.soldier_data.unit_id)
                else:
                        unit_entry["unit_id"] = "worker"
                data["units"].append(unit_entry)
        data["resource_nodes"] = []
        for node in game.resource_nodes:
                if is_instance_valid(node):
                        data["resource_nodes"].append({"type": str(node.resource_type), "amount": int(node.amount),
                                "x": float(node.position.x), "y": float(node.position.y)})
        data["decision_log"] = game.decision_log.duplicate()
        return data

func write_save(game: Node) -> bool:
        var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
        if file == null:
                return false
        file.store_string(JSON.stringify(snapshot(game)))
        file.close()
        return true

func has_save() -> bool:
        return FileAccess.file_exists(SAVE_PATH)

func read_save() -> Dictionary:
        if not has_save():
                return {}
        var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
        if file == null:
                return {}
        var parsed: Variant = JSON.parse_string(file.get_as_text())
        file.close()
        return parsed if parsed is Dictionary else {}

func load_from(game: Node, data: Dictionary) -> bool:
        if data.is_empty() or int(data.get("meta", {}).get("version", 0)) != 1:
                return false
        _wipe_state(game)
        var meta: Dictionary = data["meta"]
        game.match_seed = int(meta.get("match_seed", 0))
        game.enemy_difficulty = str(meta.get("difficulty", "Normal"))
        game.enemy_archetype = str(meta.get("archetype", "balanced"))
        game.daynight_enabled = bool(meta.get("daynight", false))
        game.sim_time = float(meta.get("sim_time", 0.0))
        game.enemy_enabled = bool(meta.get("enemy_enabled", true))
        game.player_auto_attack = bool(meta.get("player_auto_attack", true))
        # PvP prep (optional keys, default = classic PvE: team 0 human, team 1 AI).
        var controllers: Dictionary = meta.get("team_controllers", {})
        game.team_controllers[0] = str(controllers.get("0", game.TEAM_CONTROLLER_HUMAN))
        game.team_controllers[1] = str(controllers.get("1", game.TEAM_CONTROLLER_AI))
        game.local_player_team = int(meta.get("local_player_team", 0))
        # Team 1's auto-attack toggle (additive key; default keeps the classic
        # enabled-by-default rule for v1 saves).
        var team_auto: Dictionary = meta.get("team_auto_attack", {})
        if team_auto.has("1"):
                game.team_auto_attack[1] = bool(team_auto["1"])
        if game.fog != null and game.fog.has_method("set_perspective"):
                game.fog.set_perspective(int(game.local_player_team))
        if game.has_method("_update_tactic_own_teams"):
                game._update_tactic_own_teams()
        if game.fog != null:
                game.fog.set_enabled(bool(meta.get("fog_enabled", true)))
        for key in data.get("resources", {}):
                game.resources[key] = int(data["resources"][key])
        for key in data.get("enemy_resources", {}):
                game.enemy_resources[key] = int(data["enemy_resources"][key])
        var population: Dictionary = data.get("population", {})
        game.population = int(population.get("population", 8))
        game.population_cap = int(population.get("cap", 8))
        game.enemy_population = int(population.get("enemy_population", 4))
        game.enemy_population_cap = int(population.get("enemy_cap", 8))
        var storage: Dictionary = data.get("storage", {})
        game.storage_capacity = int(storage.get("player", 4000))
        game.enemy_storage_capacity = int(storage.get("enemy", 4000))
        var attack: Dictionary = data.get("attack", {})
        game.enemy_attack_level = int(attack.get("level", 0))
        game.enemy_attack_cooldown = float(attack.get("cooldown", 35.0))
        game.enemy_attack_timer = float(attack.get("timer", 0.0))
        var blacksmith: Dictionary = data.get("blacksmith", {})
        for key in blacksmith.get("player", {}):
                game.blacksmith_upgrades[key] = int(blacksmith["player"][key])
        game.blacksmith_path = str(blacksmith.get("player_path", ""))
        for key in blacksmith.get("enemy", {}):
                game.enemy_blacksmith_upgrades[key] = int(blacksmith["enemy"][key])
        game.enemy_blacksmith_path = str(blacksmith.get("enemy_path", ""))
        for key in data.get("upgrade_levels", {}):
                game.building_upgrade_levels[key] = int(data["upgrade_levels"][key])
        for key in data.get("enemy_upgrade_levels", {}):
                game.enemy_building_upgrade_levels[key] = int(data["enemy_upgrade_levels"][key])
        var wall_levels: Dictionary = data.get("wall_levels", {})
        game.wall_levels_by_team[0] = int(wall_levels.get("0", game.get_wall_level(0)))
        game.wall_levels_by_team[1] = int(wall_levels.get("1", 1))
        _restore_general_managers(game, data)
        for building_entry in data.get("buildings", []):
                _restore_building(game, building_entry)
        for unit_entry in data.get("units", []):
                _restore_unit(game, unit_entry)
        for node_entry in data.get("resource_nodes", []):
                var node := Node2D.new()
                node.set_script(game.ResourceNodeScript)
                node.resource_type = str(node_entry["type"])
                node.amount = int(node_entry["amount"])
                node.position = Vector2(float(node_entry["x"]), float(node_entry["y"]))
                game.add_child(node)
                game.resource_nodes.append(node)
        game.decision_log = data.get("decision_log", []).duplicate()
        game.clear_selection()
        game.update_status()
        return true

func _dict_of_ints(source: Dictionary) -> Dictionary:
        var result := {}
        for key in source:
                result[str(key)] = int(source[key])
        return result

func _wipe_state(game: Node) -> void:
        for u in game.units:
                if is_instance_valid(u):
                        u.queue_free()
        game.units.clear()
        for team in [0, 1]:
                for b in game.team_buildings(team):
                        if is_instance_valid(b):
                                b.queue_free()
        game.buildings.clear()
        game.enemy_buildings.clear()
        game.construction_sites.clear()
        game.storage_points.clear()
        for node in game.resource_nodes:
                if is_instance_valid(node):
                        node.queue_free()
        game.resource_nodes.clear()
        game.formation_slot_book.clear()
        game.arranged_tactic_units.clear()
        game.enemy_attack_group.clear()
        game.enemy_attack_active = false
        game.enemy_muster_pending = false
        game.enemy_wave_target = null
        game.enemy_wave_tower = null
        # Wall batches are per-team state (FIX 4): clear BOTH teams' batches
        # and every per-team batch counter through the owning game's helper.
        if game.has_method("clear_wall_batches"):
                game.clear_wall_batches()
        game.tactic_manager.clear()
        game.alert_center.cooldowns.clear()
        game.alert_center.toasts.clear()
        game.alert_center.pulses.clear()

func _restore_general_managers(game: Node, data: Dictionary) -> void:
        var recruited: Array = []
        for unit_entry in data.get("units", []):
                if unit_entry.has("general_id"):
                        recruited.append({"id": str(unit_entry["general_id"]), "team": int(unit_entry["team"])})
        game.reset_general_managers()
        for entry in recruited:
                var manager: Variant = game.general_manager if int(entry["team"]) == 0 else game.enemy_general_manager
                manager.recruit_general(str(entry["id"]))
        # Fallen generals stay fallen (additive key; v1 saves without it keep
        # the old load-agnostic behavior where dead generals resurrected).
        var fallen: Dictionary = data.get("meta", {}).get("fallen_generals", {})
        for team_key in ["0", "1"]:
                var manager: Variant = game.general_manager if team_key == "0" else game.enemy_general_manager
                for general_id in fallen.get(team_key, []):
                        if manager.recruit_general(str(general_id)):
                                manager.mark_general_dead(str(general_id))

func _fallen_general_ids(manager: Variant) -> Array:
        var ids: Array = []
        for general_id in manager.get_registered_general_ids():
                if str(manager.get_general_state(str(general_id))) == str(manager.STATE_DEAD):
                        ids.append(str(general_id))
        return ids

func _restore_building(game: Node, entry: Dictionary) -> void:
        var building_type: String = str(entry["type"])
        var team: int = int(entry["team"])
        var structure: Node2D = game.create_team_building(building_type, Vector2(float(entry["x"]), float(entry["y"])), team, bool(entry["complete"]))
        # Restore the exact saved integrity: max_health carries upgraded-building
        # bonuses (e.g. a Barracks +150) that a freshly created building lacks.
        structure.max_health = int(entry["max_health"])
        structure.health = int(entry["health"])
        structure.building_upgrade_level = int(entry.get("level", 1))
        if team == 0:
                game.buildings.append(structure)
        else:
                game.enemy_buildings.append(structure)
        var attachment := str(entry.get("attachment", ""))
        if attachment != "" and structure.has_method("set_wall_attachment"):
                structure.set_wall_attachment(attachment)
        var gate_mode := str(entry.get("gate_mode", ""))
        if gate_mode != "" and structure.has_method("set_gate_mode"):
                structure.set_gate_mode(gate_mode)
        if bool(entry["complete"]):
                if team == 0 and building_type == "Town Center":
                        game.storage_points.append(structure)
                # The saved population/storage caps already include every
                # completed building's bonus - stamp the bonus on the structure
                # (so a later demolish/destroy removes exactly what it provides)
                # WITHOUT re-adding it to the caps, which double-counted both
                # teams' bonuses. Both teams use the same level-aware rules.
                if building_type == "House":
                        structure.population_bonus = 8 if int(entry.get("level", 1)) >= 2 else 5
                elif building_type == "Warehouse":
                        structure.storage_bonus = 2000 if int(entry.get("level", 1)) >= 2 else 1000
                        if team == 0:
                                game.storage_points.append(structure)
                elif building_type == "Guard Tower" and int(entry.get("level", 1)) >= 2:
                        # Re-apply the level-2 tower stats the snapshot does not
                        # store (same +50 range / +10 damage the completion path
                        # grants, for both teams).
                        structure.attack_range += 50.0
                        structure.attack_damage += 10
                if structure.has_method("update_health_bar"):
                        structure.update_health_bar()

func _restore_unit(game: Node, entry: Dictionary) -> void:
        var unit: Node2D = game.UnitScene.instantiate()
        game.add_child(unit)
        unit.set_team(int(entry["team"]))
        unit.position = Vector2(float(entry["x"]), float(entry["y"]))
        if entry.has("general_id"):
                var manager: Variant = game.general_manager if int(entry["team"]) == 0 else game.enemy_general_manager
                var general: Variant = manager.get_general(str(entry["general_id"]))
                if general != null and unit.apply_general_data(general):
                        unit.position = game.find_spawn_position(unit.position)
                else:
                        unit.queue_free()
                        return
        else:
                var unit_id := str(entry.get("unit_id", "worker"))
                if unit_id != "worker":
                        var data_key: String = UNIT_DATA_KEYS.get(unit_id, "")
                        if data_key == "" or game.get(data_key) == null:
                                unit.queue_free()
                                return
                        unit.apply_soldier_data(game.get(data_key))
        unit.health = int(entry["health"])
        unit.carried_amount = float(entry.get("carried", 0.0))
        unit.carried_type = str(entry.get("carried_type", ""))
        if unit.has_method("update_health_bar"):
                unit.update_health_bar()
        game.units.append(unit)

# --- D5: decision log + last-match replay info ---

func write_decision_log(game: Node) -> void:
        var file := FileAccess.open("user://decision_log_seed_%d.json" % int(game.match_seed), FileAccess.WRITE)
        if file == null:
                return
        file.store_string(JSON.stringify({"meta": {"seed": int(game.match_seed), "difficulty": str(game.enemy_difficulty),
                "archetype": str(game.enemy_archetype)}, "decisions": game.decision_log}))
        file.close()

func record_last_match(game: Node) -> void:
        var file := FileAccess.open(LAST_MATCH_PATH, FileAccess.WRITE)
        if file == null:
                return
        file.store_string(JSON.stringify({"seed": int(game.match_seed), "difficulty": str(game.enemy_difficulty),
                "archetype": str(game.enemy_archetype), "daynight": bool(game.daynight_enabled)}))
        file.close()

func read_last_match() -> Dictionary:
        if not FileAccess.file_exists(LAST_MATCH_PATH):
                return {}
        var file := FileAccess.open(LAST_MATCH_PATH, FileAccess.READ)
        if file == null:
                return {}
        var parsed: Variant = JSON.parse_string(file.get_as_text())
        file.close()
        return parsed if parsed is Dictionary else {}
