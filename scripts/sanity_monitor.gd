extends RefCounted

# Sanity monitor for the bot-vs-bot soak test (tests/test_bot_vs_bot_soak.gd).
# Every sweep checks a set of invariants that must hold in any healthy match and
# returns an array of human-readable violations. The soak test fails the run (exit
# code 1) as soon as any violation appears, so the CI step turns red automatically
# instead of a human having to hunt for the bug.

const DEAD_SWEEPS_LIMIT := 3        # a health<=0 unit may linger this many sweeps at most
const STUCK_SWEEPS_LIMIT := 12      # sweeps a unit may be "moving" without actually moving
const FREED_SWEEPS_LIMIT := 3       # sweeps freed references may persist before it counts as a leak
const POP_GRACE := 10               # population may exceed the cap briefly when houses fall
const NODE_GROWTH_LIMIT := 2000     # scene node growth above this signals a leak
const NODE_ABSOLUTE_LIMIT := 6000

var _dead_seen := {}      # instance id -> consecutive sweeps seen with health<=0
var _stuck_pos := {}      # instance id -> last sweep position
var _stuck_sweeps := {}   # instance id -> consecutive sweeps without movement
var _freed_streaks := {}  # array name -> consecutive sweeps containing freed references
var _node_floor := -1     # scene node count on the first sweep
var _stuck_detail_printed := false  # one-time diagnostic dump for the first stuck unit

func reset() -> void:
        _dead_seen.clear()
        _stuck_pos.clear()
        _stuck_sweeps.clear()
        _freed_streaks.clear()
        _node_floor = -1
        _stuck_detail_printed = false

# The game prunes freed references from its arrays every frame, so a freed entry seen in
# a single sweep is a benign one-frame window; only freed references that persist across
# FREED_SWEEPS_LIMIT consecutive sweeps count as a real leak.
func freed_streak(key: String, freed_count: int, label: String, sim_time: float, found: Array) -> void:
        if freed_count > 0:
                var streak: int = int(_freed_streaks.get(key, 0)) + 1
                _freed_streaks[key] = streak
                if streak >= FREED_SWEEPS_LIMIT:
                        found.append("%s: freed references persisted for %d sweeps (%d entries) at sim %.0fs" % [label, streak, freed_count, sim_time])
        else:
                _freed_streaks[key] = 0

func check_resource_map(map: Dictionary, label: String, sim_time: float, found: Array) -> void:
        for key in map:
                var value: float = float(map[key])
                if is_nan(value) or is_inf(value):
                        found.append("%s: resource '%s' is NaN/INF at sim %.0fs" % [label, key, sim_time])
                elif value < 0.0:
                        found.append("%s: resource '%s' went negative (%d) at sim %.0fs" % [label, key, int(value), sim_time])

func check_unit_references(u: Node2D, sim_time: float, found: Array) -> void:
        if u.target != null and not is_instance_valid(u.target):
                found.append("unit holds a freed attack target at sim %.0fs" % sim_time)
        if u.harvest_target_node != null and not is_instance_valid(u.harvest_target_node):
                found.append("worker holds a freed harvest target at sim %.0fs" % sim_time)
        if u.build_target_site != null and not is_instance_valid(u.build_target_site):
                found.append("worker holds a freed build site at sim %.0fs" % sim_time)
        if u.storage_target != null and not is_instance_valid(u.storage_target):
                found.append("worker holds a freed storage target at sim %.0fs" % sim_time)

func step(game: Node, sim_time: float) -> Array:
        var found: Array = []

        # --- units array integrity: validity, duplicates, NaN, dead linger, stuck movers ---
        var seen := {}
        var freed_units := 0
        for u in game.units:
                if not is_instance_valid(u):
                        freed_units += 1
                        continue
                var id: int = u.get_instance_id()
                if seen.has(id):
                        found.append("duplicate unit reference in game.units at sim %.0fs" % sim_time)
                seen[id] = true
                if is_nan(u.position.x) or is_nan(u.position.y) or is_inf(u.position.x) or is_inf(u.position.y):
                        found.append("unit position is NaN/INF at sim %.0fs" % sim_time)
                if is_nan(float(u.health)) or is_inf(float(u.health)):
                        found.append("unit health is NaN/INF at sim %.0fs" % sim_time)
                check_unit_references(u, sim_time, found)
                if u.health <= 0:
                        var dead: int = int(_dead_seen.get(id, 0)) + 1
                        _dead_seen[id] = dead
                        if dead >= DEAD_SWEEPS_LIMIT:
                                found.append("unit with health<=0 still listed for %d sweeps at sim %.0fs" % [dead, sim_time])
                else:
                        _dead_seen.erase(id)
                # Stuck while ordered to move: "moving" without a path, a target or any task,
                # yet the position never changes.
                if u.health > 0 and u.moving and not u.path_pending and u.target == null \
                                and u.harvest_target_node == null and u.build_target_site == null:
                        var pos: Vector2 = Vector2(u.position)
                        var last: Variant = _stuck_pos.get(id)
                        if last != null and pos.distance_to(last) < 0.5:
                                var sweeps: int = int(_stuck_sweeps.get(id, 0)) + 1
                                _stuck_sweeps[id] = sweeps
                                if sweeps >= STUCK_SWEEPS_LIMIT:
                                        found.append("unit stuck 'moving' without progress for %d sweeps at sim %.0fs" % [sweeps, sim_time])
                                        if not _stuck_detail_printed:
                                                _stuck_detail_printed = true
                                                var unit_id := "worker"
                                                if u.soldier_data != null: unit_id = str(u.soldier_data.unit_id)
                                                print("STUCK DETAIL: team=%d unit_id=%s pos=%s moving=%s path_pending=%s route_size=%d speed=%.1f sheltered=%s stunned=%.1f shelter_pending=%s shelter_tc=%s shelter_cd=%.1f storage=%s upgrade=%s volley=%s target=%s harvest=%s build=%s dest=%s carried=%.1f hp=%.1f" % [u.team, unit_id, pos, u.moving, u.path_pending, u.route.size(), u.speed, u.sheltered, u.stunned_timer, u.shelter_pending, u.shelter_tc != null, u.shelter_cooldown, u.storage_target != null, u.upgrade_target_building != null, u.volley_focus_managed, u.target != null, u.harvest_target_node != null, u.build_target_site != null, u.destination, u.carried_amount, u.health])
                        else:
                                _stuck_sweeps[id] = 0
                        _stuck_pos[id] = pos
                else:
                        _stuck_sweeps.erase(id)
                        _stuck_pos.erase(id)
        freed_streak("units", freed_units, "game.units", sim_time, found)

        # --- resources and population ---
        check_resource_map(game.resources, "player", sim_time, found)
        check_resource_map(game.enemy_resources, "enemy", sim_time, found)
        if game.population > game.population_cap + POP_GRACE:
                found.append("player population %d exceeds cap %d at sim %.0fs" % [game.population, game.population_cap, sim_time])
        if game.enemy_population > game.enemy_population_cap + POP_GRACE:
                found.append("enemy population %d exceeds cap %d at sim %.0fs" % [game.enemy_population, game.enemy_population_cap, sim_time])

        # --- building arrays: validity and NaN health ---
        var freed_buildings := 0
        for b in game.buildings:
                if not is_instance_valid(b):
                        freed_buildings += 1
                elif is_nan(float(b.health)) or is_inf(float(b.health)):
                        found.append("building health is NaN/INF at sim %.0fs" % sim_time)
        freed_streak("buildings", freed_buildings, "game.buildings", sim_time, found)
        var freed_enemy_buildings := 0
        for b in game.enemy_buildings:
                if not is_instance_valid(b):
                        freed_enemy_buildings += 1
                elif is_nan(float(b.health)) or is_inf(float(b.health)):
                        found.append("enemy building health is NaN/INF at sim %.0fs" % sim_time)
        freed_streak("enemy_buildings", freed_enemy_buildings, "game.enemy_buildings", sim_time, found)

        # --- selection: freed units must not stay selected ---
        var freed_selected := 0
        if game.selected != null:
                for s in game.selected:
                        if not is_instance_valid(s):
                                freed_selected += 1
        freed_streak("selected", freed_selected, "game.selected", sim_time, found)

        # --- scene node explosion (projectile/effect leak heuristic) ---
        var node_count: int = game.get_child_count()
        if _node_floor < 0: _node_floor = node_count
        if node_count - _node_floor > NODE_GROWTH_LIMIT:
                found.append("scene grew by %d nodes since the match start (possible leak) at sim %.0fs" % [node_count - _node_floor, sim_time])
        if node_count > NODE_ABSOLUTE_LIMIT:
                found.append("scene node count %d exceeds the absolute limit %d at sim %.0fs" % [node_count, NODE_ABSOLUTE_LIMIT, sim_time])

        return found
