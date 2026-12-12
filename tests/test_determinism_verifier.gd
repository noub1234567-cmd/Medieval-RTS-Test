extends SceneTree

# E1 (phase 18): determinism verifier over a FIXED-STEP harness.
#
# The engine passes variable frame deltas, so two wall-clock-paced runs of the
# same battle integrate the same movement into slightly different float sums
# and per-pixel state hashes legitimately diverge. That is a property of the
# frame pacing, not of the battle logic. This verifier removes pacing from the
# equation entirely: the scene is put in PROCESS_MODE_DISABLED (the engine
# stops driving it) and the whole node tree is stepped manually with a fixed
# 1/60 s delta, in tree order, exactly like the engine would. Identical delta
# sequences make the integration bit-identical, so the per-second world-state
# hashes of two runs of the same seed must match EXACTLY.
#
# It also pins the seed-derived layers that must be identical regardless of
# stepping: enemy archetype, deposit layout, terrain kinds, landmark layout
# and the initial spawn roster (spawn_index identities restart with every
# match thanks to the phase-18 spawn-counter reset).
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_determinism_verifier.gd

const MATCH_SEED := 777
const SIM_SECONDS := 60.0
const FIXED_DT := 1.0 / 60.0
const BOT_EVERY := 5.0

func setup_scene()->Node:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	# Freeze the engine's automatic processing BEFORE the first engine frame:
	# _ready has already run synchronously, and from here this test drives
	# every _process call with an exact, identical delta. Any engine-paced
	# frame would add wall-clock jitter to the simulation clock.
	game.process_mode=Node.PROCESS_MODE_DISABLED
	game.match_seed=MATCH_SEED
	await process_frame
	await process_frame
	game.enemy_enabled=true
	game.player_auto_attack=true
	return game

func step_scene(node:Node, dt:float)->void:
	if node.has_method("_process"):
		node.call("_process",dt)
	for child in node.get_children():
		step_scene(child,dt)

func run_once(run_index:int)->Dictionary:
	seed(MATCH_SEED)
	var game:Node=await setup_scene()
	var bot:RefCounted=load("res://scripts/player_bot.gd").new()
	var timeline:Dictionary={}
	var structure:Dictionary=capture_structure(game)
	var steps:int=int(SIM_SECONDS/FIXED_DT)
	var sim_time:=0.0
	var next_second:=1
	var next_bot:=BOT_EVERY
	for step_index in range(steps):
		step_scene(game,FIXED_DT)
		sim_time+=FIXED_DT
		if sim_time>=next_bot:
			bot.step(game,BOT_EVERY)
			next_bot+=BOT_EVERY
		if sim_time>=float(next_second):
			timeline[next_second]=state_hash(game)
			next_second+=1
			# Flush deferred frees once per simulated second.
			if next_second%5==0:await process_frame
		if game.match_over:break
	root.remove_child(game)
	game.free()
	await process_frame
	timeline["__structure"]=structure
	timeline["__steps"]=steps
	return timeline

# Seed-derived structure: pure functions of the seed plus the initial roster.
func capture_structure(game:Node)->Dictionary:
	var data:Dictionary={}
	data["archetype"]=str(game.enemy_archetype)
	var deposit_cells:Array=[]
	for node in game.resource_nodes:
		if is_instance_valid(node):deposit_cells.append("%d@%d,%d"%[int(node.amount),roundi(node.position.x),roundi(node.position.y)])
	deposit_cells.sort()
	data["deposits"]=deposit_cells
	var kinds:Array=[]
	for sample in [Vector2i(20,30),Vector2i(60,60),Vector2i(90,80),Vector2i(15,90),Vector2i(100,15)]:
		kinds.append(game.terrain_kind_for_cell(sample.x,sample.y))
	data["terrain"]=kinds
	var landmarks:Array=[]
	for landmark in game.landmarks:
		landmarks.append("%s@%d,%d"%[str(landmark.get("landmark_kind")),roundi(landmark.position.x),roundi(landmark.position.y)])
	landmarks.sort()
	data["landmarks"]=landmarks
	var roster:Array=[]
	for unit in game.units:
		if is_instance_valid(unit):roster.append("%d:%s:%d"%[int(unit.team),str(unit.soldier_data.unit_id) if unit.soldier_data!=null else "worker",int(unit.get("spawn_index"))])
	roster.sort()
	data["roster"]=roster
	return data

func state_hash(game:Node)->int:
	var entries:Array=[]
	for unit in game.units:
		if not is_instance_valid(unit) or unit.health<=0:continue
		entries.append("u%d:%d:%d:%d" % [int(unit.team), roundi(unit.position.x), roundi(unit.position.y), int(unit.health)])
	for building in game.buildings:
		if is_instance_valid(building) and building.health>0:
			entries.append("b%d:%d:%d" % [int(building.team), roundi(building.position.x), int(building.health)])
	for building in game.enemy_buildings:
		if is_instance_valid(building) and building.health>0:
			entries.append("e%d:%d:%d" % [int(building.team), roundi(building.position.x), int(building.health)])
	for landmark in game.landmarks:
		if is_instance_valid(landmark):
			entries.append("l%d" % [int(landmark.get("team"))])
	for resource_node in game.resource_nodes:
		if is_instance_valid(resource_node):
			entries.append("r%d" % [int(resource_node.amount)])
	entries.append("s%d" % [int(game.resources.gold)+int(game.resources.food)+int(game.resources.wood)+int(game.resources.stone)])
	entries.append("s%d" % [int(game.enemy_resources.gold)+int(game.enemy_resources.food)+int(game.enemy_resources.wood)+int(game.enemy_resources.stone)])
	entries.sort()
	var enemy_ai:RefCounted=load("res://scripts/enemy_ai.gd")
	return int(enemy_ai.fnv1a("|".join(entries)))

func _initialize()->void:
	var run_a:Dictionary=await run_once(1)
	var run_b:Dictionary=await run_once(2)
	var problems:Array=[]
	if run_a["__steps"]!=run_b["__steps"]:problems.append("different step counts")
	if run_a["__structure"]!=run_b["__structure"]:
		problems.append("seed-derived structure differs between runs")
	if run_a.size()-2<50:problems.append("timeline A has only %d seconds"%int(run_a.size()-2))
	if run_b.size()-2<50:problems.append("timeline B has only %d seconds"%int(run_b.size()-2))
	var common_seconds:Dictionary={}
	for second in run_a:
		if second is int and run_b.has(second):common_seconds[second]=true
	var diverged:Array=[]
	for second in common_seconds:
		if run_a[second]!=run_b[second]:diverged.append(second)
	if not diverged.is_empty():problems.append("%d diverging seconds, first: %s"%[diverged.size(),str(diverged.slice(0,5))])
	if not problems.is_empty():
		for problem in problems:push_error("DETERMINISM: "+problem)
		print("DETERMINISM VERIFIER: FAIL")
		quit(1)
		return
	print("DETERMINISM VERIFIER: PASS (structure identical, %d per-second state hashes identical)"%int(run_a.size()-2))
	quit(0)
