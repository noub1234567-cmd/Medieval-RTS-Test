extends SceneTree

# E5 (phase 18): property-based battle tests. Four independent fixed-step
# battles (different seeds) each must satisfy the same set of battle
# properties. Unlike scenario tests these properties describe what may NEVER
# happen in any battle, regardless of how it unfolds:
#
#  P1 SANITY     - zero sanity-monitor violations across the whole battle.
#  P2 BOUNDS     - no living unit ever leaves the world bounds.
#  P3 ECONOMY    - no resource stock ever goes negative.
#  P4 FORMATION  - whenever volley_focus_managed soldiers exist on a team,
#                  there are at least 6 of them: the "dissolve below 6" rule
#                  leaves no rump formations, ever.
#  P5 VOLLEY     - while a sustained volley holds with >= 6 soldiers alive and
#                  at least one enemy inside weapon range, fire cannot stall:
#                  within the next few seconds the formation either fires
#                  (sustain_idle resets) or ends. Sampled per second.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_battle_properties.gd

const MATCH_SEEDS := [101, 202, 303, 404]
const SIM_SECONDS := 70.0
const FIXED_DT := 1.0 / 60.0
const BOT_EVERY := 5.0
const FORMATION_MINIMUM := 6
const IDLE_LIMIT := 4.5

func step_scene(node:Node, dt:float)->void:
	if node.has_method("_process"):
		node.call("_process",dt)
	for child in node.get_children():
		step_scene(child,dt)

func world_bounds(game:Node)->Rect2:
	var corners: Array[Vector2] = [
		game.grid_to_screen(Vector2i(0,0)),
		game.grid_to_screen(Vector2i(game.GRID.x-1,0)),
		game.grid_to_screen(Vector2i(0,game.GRID.y-1)),
		game.grid_to_screen(Vector2i(game.GRID.x-1,game.GRID.y-1)),
	]
	var lo:=Vector2(INF,INF)
	var hi:=Vector2(-INF,-INF)
	for c in corners:
		lo=Vector2(minf(lo.x,c.x),minf(lo.y,c.y))
		hi=Vector2(maxf(hi.x,c.x),maxf(hi.y,c.y))
	return Rect2(lo-Vector2(96,96),hi-lo+Vector2(192,192))

func run_battle(seed_value:int)->Array:
	var failures:Array=[]
	seed(seed_value)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.process_mode=Node.PROCESS_MODE_DISABLED
	game.match_seed=seed_value
	await process_frame
	await process_frame
	game.enemy_enabled=true
	game.player_auto_attack=true
	var bot:RefCounted=load("res://scripts/player_bot.gd").new()
	var monitor:RefCounted=load("res://scripts/sanity_monitor.gd").new()
	var bounds:=world_bounds(game)
	var sim_time:=0.0
	var next_bot:=BOT_EVERY
	var next_sweep:=1.0
	var volley_watch:Dictionary={}
	var steps:int=int(SIM_SECONDS/FIXED_DT)
	for step_index in range(steps):
		step_scene(game,FIXED_DT)
		sim_time+=FIXED_DT
		if sim_time>=next_bot:
			bot.step(game,BOT_EVERY)
			next_bot+=BOT_EVERY
		if sim_time>=next_sweep:
			# P1: sanity monitor stays clean.
			for v in monitor.step(game,next_sweep):
				failures.append("P1 seed %d @%.0fs: %s"%[seed_value,next_sweep,str(v)])
			# P2: world bounds.
			for unit in game.units:
				if is_instance_valid(unit) and unit.health>0 and not bounds.has_point(unit.position):
					failures.append("P2 seed %d @%.0fs: unit outside world bounds at %s"%[seed_value,next_sweep,str(unit.position)])
					break
			# P3: resources never negative.
			for key in game.resources:
				if int(game.resources[key])<0:
					failures.append("P3 seed %d @%.0fs: %s stock negative"%[seed_value,next_sweep,str(key)])
			for key in game.enemy_resources:
				if int(game.enemy_resources[key])<0:
					failures.append("P3 seed %d @%.0fs: enemy %s stock negative"%[seed_value,next_sweep,str(key)])
			# P4: no rump formations.
			for team_id in [0,1]:
				var managed:int=0
				for unit in game.units:
					if is_instance_valid(unit) and unit.health>0 and int(unit.team)==team_id and bool(unit.get("volley_focus_managed")):
						managed+=1
				if managed>0 and managed<FORMATION_MINIMUM:
					failures.append("P4 seed %d @%.0fs: team %d holds %d managed soldiers (< %d)"%[seed_value,next_sweep,team_id,managed,FORMATION_MINIMUM])
			# P5: sustained volley fire never stalls while targets are reachable.
			var volley:Dictionary=game.enemy_orders.volley
			if not volley.is_empty() and str(volley.get("phase"))=="sustained":
				var alive:Array=[]
				for unit in volley.get("participants",[]):
					if is_instance_valid(unit) and unit.health>0:alive.append(unit)
				var target_in_range:=false
				for unit in alive:
					for candidate in game.units:
						if is_instance_valid(candidate) and candidate.health>0 and int(candidate.team)!=int(unit.team):
							if unit.position.distance_to(candidate.position)<=float(unit.effective_attack_range()):
								target_in_range=true
								break
					if target_in_range:break
				volley_watch[seed_value]={"idle":float(volley.get("sustain_idle",0.0)),"alive":alive.size(),"target":target_in_range}
			elif volley_watch.has(seed_value):
				# The formation just ended: the last sample must not have been
				# a stalled firing window.
				var last:Dictionary=volley_watch[seed_value]
				if bool(last["target"]) and int(last["alive"])>=FORMATION_MINIMUM and float(last["idle"])>=IDLE_LIMIT:
					failures.append("P5 seed %d: sustained fire stalled %.1fs with a target in range"%[seed_value,float(last["idle"])])
				volley_watch.erase(seed_value)
			next_sweep+=1.0
		if game.match_over:break
		if failures.size()>=20:break
		if int(sim_time)%5==0:
			await process_frame
	# Final P5 check if the battle ended while a sustained volley was active.
	if volley_watch.has(seed_value):
		var last:Dictionary=volley_watch[seed_value]
		if bool(last["target"]) and int(last["alive"])>=FORMATION_MINIMUM and float(last["idle"])>=IDLE_LIMIT:
			failures.append("P5 seed %d: sustained fire stalled %.1fs with a target in range at battle end"%[seed_value,float(last["idle"])])
	root.remove_child(game)
	game.free()
	await process_frame
	return failures

func _initialize()->void:
	var all_failures:Array=[]
	for seed_value in MATCH_SEEDS:
		var failures:Array=await run_battle(seed_value)
		all_failures.append_array(failures)
		print("  seed %d: %s"%[seed_value,"OK" if failures.is_empty() else "%d property violations"%failures.size()])
	if all_failures.is_empty():
		print("BATTLE PROPERTIES: PASS (%d seeds x 5 properties)"%MATCH_SEEDS.size())
		quit(0)
	else:
		for f in all_failures.slice(0,8):push_error("PROPERTY: "+f)
		print("BATTLE PROPERTIES: FAIL (%d violations)"%all_failures.size())
		quit(1)
