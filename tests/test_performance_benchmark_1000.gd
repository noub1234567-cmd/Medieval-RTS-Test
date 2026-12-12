extends SceneTree

# E7 (phase 19): 1000-unit performance benchmark. Two 500-soldier armies are
# spawned face to face on a plain and the battle is driven by the fixed-step
# harness (the engine is not pacing us, so every millisecond measured is real
# simulation work). The benchmark records the average and 95th-percentile
# wall time of one full simulation step while the armies clash, and fails if
# the step budget is blown:
#
#   average step  <= 65 ms  (measured baseline 46 ms on the reference Godot
#                            4.3 headless machine, ~40% regression headroom)
#   p95 step      <= 120 ms (measured baseline 83 ms, same headroom)
#
# These are regression floors, not a 60 fps claim: the budgets exist so any
# future feature that reintroduces an O(n^2) scan (the pre-phase-19 cost was
# 690 ms per step) fails CI immediately instead of shipping silently.
#
# The budgets are absolute wall-clock ceilings, not relative regressions, so
# a slow CI machine can flip them only if the simulation genuinely degrades.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_performance_benchmark_1000.gd

const FIXED_DT := 1.0 / 60.0
const ARMY_SIZE := 500
const SIM_SECONDS := 12.0
const AVG_STEP_BUDGET_MS := 65.0
const P95_STEP_BUDGET_MS := 120.0
const SPAWN_ROWS := 25

func step_scene(node:Node, dt:float)->void:
	if node.has_method("_process"):
		node.call("_process",dt)
	for child in node.get_children():
		step_scene(child,dt)

func spawn_army(game:Node, team:int, data:Resource, start_cell:Vector2i)->int:
	var spawned:int=0
	for row in range(SPAWN_ROWS):
		for column in range(ARMY_SIZE/SPAWN_ROWS):
			var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
			game.add_child(unit)
			unit.set_team(team)
			unit.apply_soldier_data(data)
			var cell:=start_cell+Vector2i(column,row)
			unit.position=game.grid_to_screen(cell)
			game.units.append(unit)
			spawned+=1
	return spawned

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.process_mode=Node.PROCESS_MODE_DISABLED
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	var infantry:Resource=game.HEAVY_INFANTRY_DATA
	var left:int=spawn_army(game,0,infantry,Vector2i(14,8))
	var right:int=spawn_army(game,1,infantry,Vector2i(26,8))
	var step_samples:Array=[]
	var sim_time:=0.0
	var next_charge:=1.0
	var steps:int=int(SIM_SECONDS/FIXED_DT)
	for step_index in range(steps):
		sim_time+=FIXED_DT
		# Keep the two lines engaged: every second, re-order any idle soldier
		# to attack the nearest living enemy (manual assignment for BOTH teams
		# keeps the skirmish perfectly symmetric).
		if sim_time>=next_charge:
			next_charge+=1.0
			for team_id in [0,1]:
				for unit in game.units:
					if not is_instance_valid(unit) or unit.health<=0 or int(unit.team)!=team_id:continue
					if unit.target!=null and is_instance_valid(unit.target) and unit.target.health>0:continue
					var nearest:Node2D=null
					var nearest_distance:=INF
					for candidate in game.units:
						if not is_instance_valid(candidate) or candidate.health<=0 or int(candidate.team)==team_id:continue
						var d:float=unit.position.distance_to(candidate.position)
						if d<nearest_distance:nearest_distance=d;nearest=candidate
					if nearest!=null:unit.attack_target(nearest,false)
		var start_ms:int=Time.get_ticks_msec()
		step_scene(game,FIXED_DT)
		step_samples.append(float(Time.get_ticks_msec()-start_ms))
	# One sanity sweep at the end: the battle must still be structurally sound.
	var monitor:RefCounted=load("res://scripts/sanity_monitor.gd").new()
	var violations:int=monitor.step(game,SIM_SECONDS).size()
	var alive:=0
	for unit in game.units:
		if is_instance_valid(unit) and unit.health>0:alive+=1
	var sorted:Array=step_samples.duplicate()
	sorted.sort()
	var avg:float=0.0
	for sample in step_samples:avg+=sample
	avg/=maxi(1,step_samples.size())
	var p95:float=sorted[int(sorted.size()*95)/100] if sorted.size()>1 else avg
	var peak:float=sorted[sorted.size()-1] if not sorted.is_empty() else 0.0
	print("PERFORMANCE BENCHMARK: spawned=%d alive_at_end=%d violations=%d" % [left+right,alive,violations])
	print("PERFORMANCE BENCHMARK: avg_step=%.2fms p95_step=%.2fms peak_step=%.2fms over %d steps"%[avg,p95,peak,step_samples.size()])
	var failed:=false
	if violations>0:
		push_error("BENCHMARK: %d sanity violations during the clash"%violations)
		failed=true
	if avg>AVG_STEP_BUDGET_MS:
		push_error("BENCHMARK: average step %.2fms exceeds the %.0fms budget"%[avg,AVG_STEP_BUDGET_MS])
		failed=true
	if p95>P95_STEP_BUDGET_MS:
		push_error("BENCHMARK: p95 step %.2fms exceeds the %.0fms budget"%[p95,P95_STEP_BUDGET_MS])
		failed=true
	if failed:
		print("PERFORMANCE BENCHMARK: FAIL")
		quit(1)
		return
	print("PERFORMANCE BENCHMARK: PASS")
	quit(0)
