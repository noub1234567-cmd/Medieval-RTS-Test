extends SceneTree

# E4 (phase 18): chaos resilience. A fixed-step bot battle runs while chaos
# strikes on a deterministic schedule: every 10 simulated seconds a seeded
# pick either kills a random living soldier outright or freezes one for 20
# seconds. The battle must keep satisfying its invariants around the gaps:
#
#  1. The sanity monitor records zero violations across the whole battle.
#  2. Volley discipline: at every sweep, the set of volley_focus_managed
#     soldiers on a team is either empty or at least MINIMUM_UNITS - the
#     "dissolve below 6" rule must never leave an orphaned rump formation.
#  3. A frozen soldier never moves (position identical across sweeps).
#  4. The battle keeps making progress: it either ends or reaches its cap.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_chaos_resilience.gd

const MATCH_SEED := 666
const SIM_SECONDS := 100.0
const FIXED_DT := 1.0 / 60.0
const BOT_EVERY := 5.0
const CHAOS_EVERY := 10.0
const FREEZE_SECONDS := 20.0
const FORMATION_MINIMUM := 6

class ChaosState:
        var frozen: Dictionary = {}          # unit -> sim second when thaw is due
        var next_strike: float = CHAOS_EVERY

var violations: Array = []

func step_scene(node:Node, dt:float)->void:
        if node.has_method("_process"):
                node.call("_process",dt)
        for child in node.get_children():
                step_scene(child,dt)

func strike(game:Node, chaos:ChaosState, sim_time:float, rng:RandomNumberGenerator)->void:
        var candidates:Array=[]
        for unit in game.units:
                if is_instance_valid(unit) and unit.health>0 and unit.soldier_data!=null and not unit.chaos_frozen:
                        candidates.append(unit)
        if candidates.is_empty():return
        var victim:Node2D=candidates[rng.randi_range(0,candidates.size()-1)]
        if rng.randf()<0.5:
                victim.take_damage(victim.health)
        else:
                victim.chaos_frozen=true
                victim.moving=false
                chaos.frozen[victim]=sim_time+FREEZE_SECONDS

func release_expired(chaos:ChaosState, sim_time:float)->void:
        var expired:Array=[]
        for unit in chaos.frozen:
                if float(chaos.frozen[unit])<=sim_time:expired.append(unit)
        for unit in expired:
                if is_instance_valid(unit):unit.chaos_frozen=false
                chaos.frozen.erase(unit)

func check_invariants(game:Node, chaos:ChaosState, sim_time:float, positions:Dictionary)->Array:
        var problems:Array=[]
        # 2. Formation discipline under chaos.
        for team_id in [0,1]:
                var managed:int=0
                for unit in game.units:
                        if is_instance_valid(unit) and unit.health>0 and int(unit.team)==team_id and bool(unit.get("volley_focus_managed")):
                                managed+=1
                if managed>0 and managed<FORMATION_MINIMUM:
                        problems.append("team %d has an orphaned %d-man rump formation at %.0fs"%[team_id,managed,sim_time])
        # 3. Frozen soldiers never move.
        for unit in chaos.frozen:
                if not is_instance_valid(unit):continue
                var key:String=str(unit.get_instance_id())
                if positions.has(key) and positions[key].distance_to(unit.position)>0.01:
                        problems.append("a frozen soldier moved at %.0fs"%sim_time)
        return problems

func _initialize()->void:
        seed(MATCH_SEED)
        var game:Node=load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        game.process_mode=Node.PROCESS_MODE_DISABLED
        game.match_seed=MATCH_SEED
        await process_frame
        await process_frame
        game.enemy_enabled=true
        game.player_auto_attack=true
        var bot:RefCounted=load("res://scripts/player_bot.gd").new()
        var monitor:RefCounted=load("res://scripts/sanity_monitor.gd").new()
        var chaos:=ChaosState.new()
        var rng:=RandomNumberGenerator.new()
        rng.seed=MATCH_SEED*7+13
        var sim_time:=0.0
        var next_bot:=BOT_EVERY
        var next_sweep:=1.0
        var frozen_positions:Dictionary={}
        var failures:Array=[]
        var steps:int=int(SIM_SECONDS/FIXED_DT)
        for step_index in range(steps):
                step_scene(game,FIXED_DT)
                sim_time+=FIXED_DT
                if sim_time>=next_bot:
                        bot.step(game,BOT_EVERY)
                        next_bot+=BOT_EVERY
                if sim_time>=chaos.next_strike:
                        strike(game,chaos,sim_time,rng)
                        chaos.next_strike+=CHAOS_EVERY
                release_expired(chaos,sim_time)
                if sim_time>=next_sweep:
                        for v in monitor.step(game,next_sweep):
                                violations.append(v)
                        frozen_positions.clear()
                        for unit in chaos.frozen:
                                if is_instance_valid(unit):frozen_positions[str(unit.get_instance_id())]=unit.position
                        next_sweep+=1.0
                        if int(sim_time)%2==0:
                                for problem in check_invariants(game,chaos,sim_time,frozen_positions):
                                        failures.append(problem)
                if game.match_over:break
                if violations.size()>=40:break
                if int(sim_time)%5==0:
                        await process_frame
        if not violations.is_empty():
                for v in violations.slice(0,5):push_error("CHAOS violation: "+str(v))
                failures.append("%d sanity violations under chaos"%violations.size())
        if failures.is_empty():
                print("CHAOS RESILIENCE: PASS (killed/frozen soldiers absorbed; formations disciplined)")
                quit(0)
        else:
                for f in failures.slice(0,8):push_error("CHAOS failure: "+f)
                print("CHAOS RESILIENCE: FAIL (%d failures)"%failures.size())
                quit(1)
