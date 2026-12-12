extends RefCounted

# Player-side bot used by the bot-vs-bot soak test (tests/test_bot_vs_bot_soak.gd).
# Team 0 plays by exactly the same rules the enemy AI has followed since the parity
# work: workers gather from the map and deliver to storage, every building is a
# construction site paid from the shared building_cost table, population and storage
# limits apply, and soldiers come from real production buildings. The bot never
# touches the HUD, the selection or the camera, so it also works headless inside CI.

const BASE_CELL := Vector2i(12, 12)
const RETREAT_CELL := Vector2i(13, 13)
const ENEMY_BASE_CELL := Vector2i(28, 28)
const MAX_WORKERS := 16
const BASE_WORKERS := 8
const MAX_HOUSES := 6
const MAX_SQUAD := 14
# Gathering priorities: wood and gold feed construction and soldiers; farms already give free food.
const GATHER_WEIGHTS := {"wood": 3.0, "gold": 2.0, "food": 1.0, "stone": 1.0}
const STRATEGY_EVERY_TICKS := 4
const MILITARY_TYPES := ["Barracks", "Archery Range", "Stable", "Guard Tower", "Archer Tower", "Cannon Tower"]
# Guard tower spots facing the enemy side of the map.
const TOWER_CELLS := [Vector2i(15, 15), Vector2i(15, 18), Vector2i(18, 15), Vector2i(14, 16), Vector2i(16, 14)]

var tick_count := 0
var attack_timer := 25.0
var attack_level := 0
var attack_active := false
var attack_phase := 0  # 1 = mustering, 2 = advancing
var muster_timer := 0.0
var attack_group: Array[Node2D] = []
var buildings_built := 0
var soldiers_recruited := 0
var attacks_launched := 0
# Worker shelter state (same mechanics as the player's Recall Workers button).
var workers_recalled := false
var threat_clear_ticks := 0

# Candidate building spots around the base, nearest first.
static func ring_cells() -> Array:
        var cells: Array = []
        for dx in range(-8, 9, 2):
                for dy in range(-8, 9, 2):
                        if absi(dx) < 2 and absi(dy) < 2: continue
                        cells.append(Vector2i(dx, dy))
        cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.length_squared() < b.length_squared())
        return cells

static func tower_cell(index: int) -> Vector2i:
        return TOWER_CELLS[index % TOWER_CELLS.size()]

# Squad size scales with the attack level (mirrors the enemy AI difficulty "Normal").
static func squad_size_for(level: int) -> int:
        return clampi(3 + level * 2, 2, MAX_SQUAD + 2)

static func attack_cooldown_for(level: int) -> float:
        return maxf(15.0, 42.0 - float(level) * 4.0)

func count_type(game: Node, type: String, only_complete: bool = false) -> int:
        var count := 0
        for b in game.buildings:
                if is_instance_valid(b) and b.team == 0 and b.health > 0 and b.building_type == type and (b.is_complete or not only_complete): count += 1
        return count

func player_workers(game: Node) -> Array:
        var workers: Array = []
        for u in game.units:
                if is_instance_valid(u) and u.team == 0 and u.health > 0 and u.soldier_data == null: workers.append(u)
        return workers

func army_size(game: Node) -> int:
        var count := 0
        for u in game.units:
                if is_instance_valid(u) and u.team == 0 and u.health > 0 and u.soldier_data != null: count += 1
        return count

func can_afford(game: Node, type: String) -> bool:
        if not game.building_cost.has(type): return false
        var cost: Dictionary = game.building_cost[type]
        for key in cost:
                if int(game.resources.get(key, 0)) < int(cost[key]): return false
        return true

# Picks a valid spot for the building type; fixed cells for all tower types.
func find_spot(game: Node, type: String) -> Variant:
        if type in ["Guard Tower", "Archer Tower", "Cannon Tower"]:
                return game.grid_to_screen(tower_cell(tower_count(game)))
        for offset in ring_cells():
                var pos: Vector2 = game.grid_to_screen(BASE_CELL + offset)
                if game.is_placement_spot_valid(type, pos): return pos
        return null

func tower_count(game: Node) -> int:
        return count_type(game, "Guard Tower") + count_type(game, "Archer Tower") + count_type(game, "Cannon Tower")

# Pays the shared cost, lays a construction site (same path the player's place_building
# uses) and sends the nearest free worker to build it.
func build(game: Node, type: String) -> Node2D:
        if not can_afford(game, type): return null
        var spot: Variant = find_spot(game, type)
        if spot == null: return null
        var cost: Dictionary = game.building_cost[type]
        for key in cost: game.resources[key] = int(game.resources[key]) - int(cost[key]); game.economy_ledger_spend(0, key, int(cost[key]))
        var site: Node2D = game.create_team_building(type, spot, 0, false)
        game.buildings.append(site)
        game.construction_sites.append(site)
        assign_builder(game, site)
        buildings_built += 1
        return site

# Prefer idle workers; otherwise pull a gatherer that is not carrying cargo off its task.
func assign_builder(game: Node, site: Node2D) -> bool:
        var builder: Node2D = null
        var nearest := INF
        for allow_busy in [false, true]:
                for worker in player_workers(game):
                        if allow_busy:
                                if worker.build_target_site != null or worker.carried_amount > 0 or worker.sheltered: continue
                        elif not game.is_worker_idle(worker): continue
                        var d: float = worker.position.distance_to(site.position)
                        if d < nearest:
                                nearest = d
                                builder = worker
                if builder != null: break
        if builder == null: return false
        builder.build_target(site)
        return true

# Decide the next building according to the current attack level (0..5).
# The build list mirrors what the enemy AI builds, so both sides field the same toolkit.
func next_building(game: Node) -> String:
        if game.population >= game.population_cap - 1 and count_type(game, "House") < MAX_HOUSES: return "House"
        if count_type(game, "Barracks") < 1: return "Barracks"
        if count_type(game, "Farm") < 2: return "Farm"
        if count_type(game, "Lumber Mill") < 1: return "Lumber Mill"
        if count_type(game, "Gold Mine") < 1: return "Gold Mine"
        var level := attack_level
        # Defense first: the enemy's first raid arrives around the first minute, so a
        # fighting tower (Archer Tower actually shoots) must exist before anything else.
        if tower_count(game) < 1: return "Guard Tower"
        if level >= 1 and count_type(game, "Archery Range") < 1: return "Archery Range"
        if level >= 1 and tower_count(game) < mini(1 + level, 5):
                if count_type(game, "Archer Tower") < 2: return "Archer Tower"
                if level >= 4 and count_type(game, "Cannon Tower") < 1: return "Cannon Tower"
                return "Guard Tower"
        if level >= 2 and count_type(game, "Stable") < 1: return "Stable"
        if level >= 3 and count_type(game, "Blacksmith") < 1: return "Blacksmith"
        if level >= 3 and count_type(game, "Barracks") < 2: return "Barracks"
        if level >= 3 and count_type(game, "Healing Center") < 1: return "Healing Center"
        if level >= 4 and count_type(game, "Keep") < 1: return "Keep"
        if count_type(game, "Farm") < 2 + level / 2: return "Farm"
        if count_type(game, "Gold Mine") < 1 + level / 2: return "Gold Mine"
        if count_type(game, "Lumber Mill") < 1 + level / 3: return "Lumber Mill"
        return ""

func target_worker_count() -> int:
        return mini(MAX_WORKERS, BASE_WORKERS + attack_level)

# --- Economy: workers build unfinished sites first, then gather where the stock is thinnest. ---

func gathered_type(worker: Node2D) -> String:
        var node: Variant = worker.harvest_target_node if is_instance_valid(worker.harvest_target_node) else worker.resume_harvest_node
        if is_instance_valid(node): return str(node.resource_type)
        return str(worker.carried_type) if worker.carried_amount > 0 else ""

func choose_gather_type(game: Node, workers: Array) -> String:
        var counts := {"wood": 0, "gold": 0, "food": 0, "stone": 0}
        for worker in workers:
                var kind := gathered_type(worker)
                if counts.has(kind): counts[kind] += 1
        var best := ""
        var best_score := INF
        var base_pos: Vector2 = game.grid_to_screen(BASE_CELL)
        for kind in GATHER_WEIGHTS:
                if kind == "stone" and attack_level < 2: continue
                if game.get_nearest_resource_node(base_pos, kind) == null: continue
                var score: float = (float(counts[kind]) + 0.5) / float(GATHER_WEIGHTS[kind])
                if score < best_score:
                        best_score = score
                        best = kind
        return best

func economy_step(game: Node) -> void:
        if game.worker_training_remaining <= 0.0 and player_workers(game).size() < target_worker_count():
                game.start_worker_training()
        var workers: Array = player_workers(game)
        # Unfinished sites without a builder get the nearest free worker.
        for site in game.buildings:
                if not is_instance_valid(site) or site.team != 0 or site.is_complete or site.health <= 0: continue
                var has_builder := false
                for worker in workers:
                        if worker.build_target_site == site: has_builder = true; break
                if not has_builder: assign_builder(game, site)
        # Remaining idle workers gather.
        var base_pos: Vector2 = game.grid_to_screen(BASE_CELL)
        for worker in workers:
                if not game.is_worker_idle(worker): continue
                var kind := choose_gather_type(game, workers)
                if kind == "": break
                var node: Node2D = game.get_nearest_resource_node(base_pos, kind)
                if node != null: worker.harvest_target(node)

# --- Military: balanced recruits from real production buildings via the player's own
# recruitment functions, so rally points, blacksmith bonuses and population rules apply. ---

func count_army_of(game: Node, data: Resource) -> int:
        var count := 0
        for u in game.units:
                if is_instance_valid(u) and u.team == 0 and u.health > 0 and u.soldier_data != null and u.soldier_data == data: count += 1
        return count

func recruit(game: Node) -> bool:
        # The same roster the enemy AI trains: [SoldierData, building, weight, minimum level, key].
        var entries := [
                [game.SPEARMAN_DATA, "Barracks", 3.0, 0, "spearman"],
                [game.LIGHT_INFANTRY_DATA, "Barracks", 1.0, 0, "soldier"],
                [game.HEAVY_INFANTRY_DATA, "Barracks", 1.5, 2, "heavy_infantry"],
                [game.LARGE_SHIELD_BEARER_DATA, "Barracks", 1.0, 2, "shield_bearer"],
                [game.ARCHER_DATA, "Archery Range", 2.0, 1, "archer"],
                [game.CROSSBOWMAN_DATA, "Archery Range", 1.0, 3, "crossbowman"],
                [game.LIGHT_CAVALRY_DATA, "Stable", 1.0, 2, "light_cavalry"],
                [game.HEAVY_CAVALRY_DATA, "Stable", 1.0, 4, "heavy_cavalry"],
        ]
        var best_score := INF
        var best_kind := ""
        for entry in entries:
                var data: Resource = entry[0]
                if attack_level < int(entry[3]): continue
                if count_type(game, entry[1], true) == 0: continue
                if game.resources.food < data.food_cost or game.resources.gold < data.gold_cost: continue
                if game.population + data.population_cost > game.population_cap: continue
                # Keep the army balanced: favour the type that is furthest below its weight.
                var score := float(count_army_of(game, data)) / float(entry[2])
                if score < best_score:
                        best_score = score
                        best_kind = entry[4]
        # Medics keep the army alive under the enemy's constant pressure (same rule as
        # the player: a Level 2 Healing Center is required).
        var center: Node2D = null
        for b in game.buildings:
                if is_instance_valid(b) and b.team == 0 and b.health > 0 and b.is_complete and b.building_type == "Healing Center":
                        center = b
                        break
        if center != null and int(center.building_upgrade_level) >= 2 and attack_level >= 3 \
                        and count_army_of(game, game.MEDIC_DATA) < 4 \
                        and game.resources.food >= game.MEDIC_DATA.food_cost and game.resources.gold >= game.MEDIC_DATA.gold_cost \
                        and game.population + game.MEDIC_DATA.population_cost <= game.population_cap:
                var before_medics: int = game.units.size()
                game.recruit_medic(center)
                if game.units.size() > before_medics:
                        soldiers_recruited += 1
                        return true
        if best_kind == "": return false
        var before: int = game.units.size()
        match best_kind:
                "spearman": game.recruit_spearman()
                "soldier": game.recruit_soldier()
                "heavy_infantry": game.recruit_heavy_infantry()
                "shield_bearer": game.recruit_large_shield_bearer()
                "archer": game.recruit_archer()
                "crossbowman": game.recruit_crossbowman()
                "light_cavalry": game.recruit_light_cavalry()
                "heavy_cavalry": game.recruit_heavy_cavalry()
        if game.units.size() > before:
                soldiers_recruited += 1
                return true
        return false

# Blacksmith: mirror of the enemy path — one permanent attack path, tier 1 then tier 2
# (tier 2 needs the Blacksmith itself at Level 2, exactly like the player's rule).
func blacksmith_step(game: Node) -> void:
        if count_type(game, "Blacksmith", true) == 0: return
        for group in ["barracks", "archery", "stable"]:
                var key: String = group + "_attack"
                if int(game.blacksmith_upgrades.get(key, 0)) >= 2: continue
                if game.resources.gold < 100 or game.resources.stone < 80: return
                var tier_before: int = int(game.blacksmith_upgrades.get(key, 0))
                game.activate_blacksmith_upgrade(key)
                if int(game.blacksmith_upgrades.get(key, 0)) > tier_before: return

# Building upgrades mirror the player's path: Town Center Level 2 first (it gates every
# other upgrade), then Blacksmith and Healing Center Level 2 for tier-2 smith purchases
# and medics. Same costs the player pays.
const BUILDING_UPGRADE_COST := {"wood": 120, "gold": 80, "stone": 60}
const TC_UPGRADE_COST := {"wood": 200, "gold": 150, "stone": 100}

func upgrades_step(game: Node) -> void:
        for type in ["Town Center", "Blacksmith", "Healing Center"]:
                var structure: Node2D = null
                for b in game.buildings:
                        if is_instance_valid(b) and b.team == 0 and b.health > 0 and b.is_complete and b.building_type == type:
                                structure = b
                                break
                if structure == null: continue
                var level: int = int(structure.town_center_level) if type == "Town Center" else int(structure.building_upgrade_level)
                if level >= 2: continue
                var cost: Dictionary = TC_UPGRADE_COST if type == "Town Center" else BUILDING_UPGRADE_COST
                if type != "Town Center" and find_town_center_level(game) < 2: return
                var affordable := true
                for key in cost:
                        if int(game.resources.get(key, 0)) < int(cost[key]): affordable = false
                if not affordable: return
                var worker: Node2D = null
                var nearest := INF
                for w in game.units:
                        if is_instance_valid(w) and w.team == 0 and w.health > 0 and w.soldier_data == null and game.is_worker_idle(w):
                                var d: float = w.position.distance_to(structure.position)
                                if d < nearest:
                                        nearest = d
                                        worker = w
                if worker == null: return
                for key in cost: game.resources[key] = int(game.resources[key]) - int(cost[key]); game.economy_ledger_spend(0, key, int(cost[key]))
                if type == "Town Center": structure.begin_upgrade()
                else: structure.begin_building_upgrade()
                if not worker.upgrade_target(structure):
                        structure.cancel_upgrade()
                        for key in cost: game.resources[key] = int(game.resources[key]) + int(cost[key]); game.economy_ledger_gain(0, key, int(cost[key]))
                        return
                return

func find_town_center_level(game: Node) -> int:
        for b in game.buildings:
                if is_instance_valid(b) and b.team == 0 and b.building_type == "Town Center": return int(b.town_center_level)
        return 1

# --- Offense: mirror of the enemy attack squad flow (muster, advance, retreat at half strength). ---

func pick_attack_target(game: Node) -> Node2D:
        var base: Vector2 = game.grid_to_screen(BASE_CELL)
        var best: Node2D = null
        var best_distance := INF
        for b in game.enemy_buildings:
                if not is_instance_valid(b) or b.health <= 0 or b.is_terrain_work(): continue
                var d: float = base.distance_to(b.position)
                # Military and defensive buildings are slightly preferred.
                if b.building_type in MILITARY_TYPES: d *= 0.8
                if d < best_distance:
                        best_distance = d
                        best = b
        return best

func begin_attack(game: Node) -> bool:
        var squad: Array[Node2D] = []
        for u in game.units:
                if is_instance_valid(u) and u.team == 0 and u.health > 0 and u.soldier_data != null: squad.append(u)
        # Keep a couple of defenders at home: idle defenders auto-engage raiders near the
        # base, so workers are not slaughtered for free.
        var guard_size: int = mini(2, squad.size() / 4)
        var raiders: Array[Node2D] = []
        for i in range(guard_size, squad.size()): raiders.append(squad[i])
        # Cap the requirement so raids keep flowing even while the army is still small;
        # otherwise the growing level threshold could deadlock the offense forever.
        if raiders.size() < 3: return false
        attack_group = raiders
        attack_active = true
        attack_phase = 1
        muster_timer = 0.0
        attacks_launched += 1
        # Muster at the barracks before advancing as a group.
        var muster: Vector2 = game.grid_to_screen(BASE_CELL)
        for b in game.buildings:
                if is_instance_valid(b) and b.team == 0 and b.health > 0 and b.is_complete and b.building_type == "Barracks":
                        muster = b.position
                        break
        for i in range(raiders.size()): raiders[i].move_to(muster + Vector2((i % 3) * 22.0, (i / 3) * 20.0))
        return true

func process_attack(game: Node, delta: float) -> void:
        if attack_phase == 1:
                muster_timer += delta
                if muster_timer < 3.0: return
                attack_phase = 2
                var target: Node2D = pick_attack_target(game)
                if target != null:
                        for soldier in attack_group:
                                if is_instance_valid(soldier) and soldier.health > 0: soldier.attack_target(target)
                else:
                        var fallback: Vector2 = game.grid_to_screen(ENEMY_BASE_CELL)
                        for i in range(attack_group.size()):
                                var soldier: Node2D = attack_group[i]
                                if is_instance_valid(soldier) and soldier.health > 0: soldier.move_to(fallback + Vector2((i % 3) * 24.0, (i / 3) * 24.0))
        elif attack_phase == 2:
                var living := 0
                for soldier in attack_group:
                        if is_instance_valid(soldier) and soldier.health > 0: living += 1
                if attack_group.size() > 0 and living <= attack_group.size() / 2:
                        # Retreat the surviving attack force to its base.
                        var retreat: Vector2 = game.grid_to_screen(RETREAT_CELL)
                        for i in range(attack_group.size()):
                                var soldier2: Node2D = attack_group[i]
                                if is_instance_valid(soldier2) and soldier2.health > 0: soldier2.move_to(retreat + Vector2((i % 3) * 20.0, (i / 3) * 20.0))
                        attack_active = false
                        attack_group.clear()

# One bot tick (every 5 simulated seconds from the soak test): the economy runs every
# tick, the build/recruit strategy every fourth, blacksmith every eighth, attacks on their own cooldown.
func step(game: Node, delta: float) -> void:
        tick_count += 1
        economy_step(game)
        defense_step(game)
        if attack_active:
                process_attack(game, delta)
        else:
                attack_timer += delta
                if attack_timer >= attack_cooldown_for(attack_level):
                        attack_level = mini(attack_level + 1, 5)
                        if begin_attack(game):
                                attack_timer = 0.0
                        else:
                                # Not enough soldiers alive yet: retry in ~15 s instead of
                                # waiting out the whole cooldown, so a bad streak of losses
                                # cannot silence the offense for minutes.
                                attack_timer = attack_cooldown_for(attack_level) - 15.0
        if tick_count % 2 == 0: strategy_step(game)
        landmark_step(game)
        if tick_count % (STRATEGY_EVERY_TICKS * 2) == 0: blacksmith_step(game)
        if tick_count % (STRATEGY_EVERY_TICKS * 2) == 1: upgrades_step(game)

# E2 (phase 17): landmark capture dispatch. Whenever an unclaimed or
# enemy-held landmark lies within reach of home, send the nearest two idle
# soldiers to stand inside it. The courier flag (landmark_capture_target)
# suppresses idle auto-acquire for the march and is released the moment the
# soldier arrives, so the captured tile is then defended like any other post.
const LANDMARK_DISPATCH_RADIUS := 2400.0

func landmark_step(game: Node) -> void:
        if not ("landmarks" in game): return
        # E9 balance fix: landmarks are a mid-game objective. The enemy army
        # out-recruits the player bot's deliberately slow opener, so an early
        # race let one side sweep all six landmarks and snowball the match.
        # Both sides dispatch only after 180 simulated seconds AND only once
        # their attack lane has actually fired - expeditions must never starve
        # the raid lane that the soak liveness gate watches.
        if float(game.sim_time)<180.0: return
        if attacks_launched<1: return
        # E9 fix (phase 20): landmark expeditions only run once the army can
        # spare them - with fewer than ten soldiers the raid lane starves and
        # the bot never reaches its 3-raider attack threshold (soak liveness).
        var soldier_count:int=0
        for u in game.units:
                if is_instance_valid(u) and u.team==0 and u.health>0 and u.soldier_data!=null:soldier_count+=1
        if soldier_count<10:return
        var base: Vector2 = game.grid_to_screen(BASE_CELL)
        var best: Node2D = null
        var best_distance: float = LANDMARK_DISPATCH_RADIUS
        for landmark in game.landmarks:
                if not is_instance_valid(landmark): continue
                if int(landmark.get("team")) == 0: continue
                var d: float = base.distance_to(landmark.position)
                if d < best_distance:
                        best_distance = d
                        best = landmark
        if best == null: return
        var active := 0
        for u in game.units:
                if is_instance_valid(u) and u.team == 0 and u.get("landmark_capture_target") == best:
                        if not u.moving and not u.path_pending:
                                u.set("landmark_capture_target", null)
                        else:
                                active += 1
        if active >= 2: return
        var sent := 0
        for u in game.units:
                if sent >= 2 - active: break
                if not is_instance_valid(u) or u.team != 0 or u.health <= 0: continue
                if u.soldier_data == null: continue
                if u.get("landmark_capture_target") != null: continue
                if u.moving or u.path_pending or u.target != null: continue
                u.set("landmark_capture_target", best)
                u.move_to(best.position + Vector2(float(sent) * 18.0 - 9.0, 10.0))
                sent += 1

# Shelter the workers inside the Town Center only while enemies threaten the workers
# themselves — a wave camping at the base must not freeze the whole economy, so workers
# at distant resource nodes keep gathering. Release uses the game's own recall mechanics.
func defense_step(game: Node) -> void:
        var tc: Node2D = null
        for b in game.buildings:
                if is_instance_valid(b) and b.team == 0 and b.health > 0 and b.is_complete and b.building_type == "Town Center":
                        tc = b
                        break
        if tc == null: return
        var enemies: Array = []
        for u in game.units:
                if is_instance_valid(u) and u.team == 1 and u.health > 0 and u.soldier_data != null: enemies.append(u)
        var workers: Array = player_workers(game)
        if not workers_recalled:
                var threatened := false
                for worker in workers:
                        if worker.sheltered or worker.shelter_pending: continue
                        for e in enemies:
                                if e.position.distance_to(worker.position) < 240.0:
                                        threatened = true
                                        break
                        if threatened: break
                if threatened:
                        game.recall_workers_into_tc(tc)
                        workers_recalled = true
                        threat_clear_ticks = 0
        else:
                # Still threatened? Any enemy near the Town Center or near a worker keeps them in.
                var safe := true
                for e in enemies:
                        if e.position.distance_to(tc.position) < 340.0:
                                safe = false
                                break
                if safe:
                        for worker in workers:
                                for e in enemies:
                                        if e.position.distance_to(worker.position) < 340.0:
                                                safe = false
                                                break
                                if not safe: break
                if safe:
                        threat_clear_ticks += 1
                        if threat_clear_ticks >= 2:
                                game.release_sheltered_workers(tc)
                                workers_recalled = false
                                threat_clear_ticks = 0
                else:
                        threat_clear_ticks = 0

func strategy_step(game: Node) -> void:
        # Up to two buildings per strategy pass: the enemy's raid tempo punishes a slow
        # build order, and the defense (fighting towers) must be up before the first wave.
        var builds := 0
        while builds < 2:
                var wanted := next_building(game)
                if wanted == "": break
                if build(game, wanted) == null: break
                builds += 1
        var recruited := 0
        while recruited < 2 and recruit(game): recruited += 1
