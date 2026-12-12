extends RefCounted

# E6 (phase 18): shared fixed-step battle runner for the behavioral
# fingerprint. The engine stops driving the scene (PROCESS_MODE_DISABLED) and
# this helper steps the whole tree manually with an exact 1/60 s delta in tree
# order, so the integration is bit-identical run to run and machine to
# machine. Every value entering the fingerprint is an integer (counts) or a
# bucketed integer (resources divided into 100s), so the hash is stable by
# construction.

const FIXED_DT := 1.0 / 60.0
const BOT_EVERY := 5.0
const SWEEP_EVERY := 2.0

func setup_scene(tree:SceneTree, seed_value:int)->Node:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(game)
	# Freeze engine processing before its first frame - this runner owns time.
	game.process_mode=Node.PROCESS_MODE_DISABLED
	game.match_seed=seed_value
	await tree.process_frame
	game.enemy_enabled=true
	game.player_auto_attack=true
	return game

func step_scene(node:Node, dt:float)->void:
	if node.has_method("_process"):
		node.call("_process",dt)
	for child in node.get_children():
		step_scene(child,dt)

func run_battle(tree:SceneTree, seed_value:int, sim_seconds:float)->Dictionary:
	seed(seed_value)
	var game:Node=await setup_scene(tree,seed_value)
	var bot:RefCounted=load("res://scripts/player_bot.gd").new()
	var monitor:RefCounted=load("res://scripts/sanity_monitor.gd").new()
	var violation_count:int=0
	var sim_time:=0.0
	var next_bot:=BOT_EVERY
	var next_sweep:=SWEEP_EVERY
	var steps:int=int(sim_seconds/FIXED_DT)
	for step_index in range(steps):
		step_scene(game,FIXED_DT)
		sim_time+=FIXED_DT
		if sim_time>=next_bot:
			bot.step(game,BOT_EVERY)
			next_bot+=BOT_EVERY
		if sim_time>=next_sweep:
			violation_count+=monitor.step(game,next_sweep).size()
			next_sweep+=SWEEP_EVERY
		if game.match_over:break
		if int(sim_time)%5==0:
			await tree.process_frame
	var summary:=capture_summary(game,sim_time,bool(game.match_over),violation_count)
	tree.root.remove_child(game)
	game.free()
	await tree.process_frame
	summary["seed"]=seed_value
	summary["hash"]=summary_hash(summary)
	return summary

func capture_summary(game:Node, sim_time:float, ended:bool, violations:int)->Dictionary:
	var stats:Dictionary={"p_workers":0,"p_soldiers":0,"p_buildings":0,"e_workers":0,"e_soldiers":0,"e_buildings":0}
	for unit in game.units:
		if not is_instance_valid(unit) or unit.health<=0:continue
		if unit.soldier_data==null:
			if int(unit.team)==0:stats["p_workers"]+=1
			else:stats["e_workers"]+=1
		else:
			if int(unit.team)==0:stats["p_soldiers"]+=1
			else:stats["e_soldiers"]+=1
	for building in game.buildings:
		if is_instance_valid(building) and building.health>0 and int(building.team)==0:stats["p_buildings"]+=1
	for building in game.enemy_buildings:
		if is_instance_valid(building) and building.health>0 and int(building.team)==1:stats["e_buildings"]+=1
	var resources:Array=[]
	for key in ["wood","food","gold","stone"]:
		resources.append(int(game.resources[key])/100)
		resources.append(int(game.enemy_resources[key])/100)
	var result:String="ended" if ended else "cap"
	var canonical:String="v1|%s|%d|%s|%d|%d|%d|%s"%[
		result,int(round(sim_time)),str(game.enemy_archetype),
		stats["p_workers"],stats["p_soldiers"],stats["p_buildings"],
		"|".join(resources)]
	return {"result":result,"sim_seconds":int(round(sim_time)),"stats":stats,
		"resources":resources,"violations":violations,"canonical":canonical}

func summary_hash(summary:Dictionary)->int:
	var enemy_ai:RefCounted=load("res://scripts/enemy_ai.gd")
	return int(enemy_ai.fnv1a(str(summary["canonical"])))
