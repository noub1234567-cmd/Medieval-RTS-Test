extends SceneTree

# E3 (phase 18): economy delta audit. A short bot-vs-bot battle runs with the
# economy ledger active; every resource mutation site reports its net flow, so
# at any moment: stock_end - stock_start == ledger net, exactly, per (team,
# resource). A single uninstrumented mutation site anywhere in the codebase
# breaks the integer identity and fails the test - which is how missed sites
# are meant to be discovered. Resources also never go negative mid-battle.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_economy_delta_audit.gd

const FIXED_FPS := 60.0
const TIME_SCALE := 10.0
const SIM_SECONDS_PER_FRAME := TIME_SCALE / FIXED_FPS
const MATCH_SEED := 8888
const MAX_SIM_SECONDS := 180.0
const BOT_EVERY := 5.0
const SWEEP_EVERY := 3.0

func _stock(game:Node)->Dictionary:
	var stock:Dictionary={}
	for key in game.resources:stock["0|"+str(key)]=int(game.resources[key])
	for key in game.enemy_resources:stock["1|"+str(key)]=int(game.enemy_resources[key])
	return stock

func _count_negatives(game:Node)->int:
	var count:=0
	for key in game.resources:
		if int(game.resources[key])<0:count+=1
	for key in game.enemy_resources:
		if int(game.enemy_resources[key])<0:count+=1
	return count

func _initialize()->void:
	Engine.time_scale=TIME_SCALE
	seed(MATCH_SEED)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.match_seed=MATCH_SEED
	await process_frame
	await process_frame
	game.enemy_enabled=true
	game.player_auto_attack=true
	var bot:RefCounted=load("res://scripts/player_bot.gd").new()
	# The ledger must be armed before the first mutation, and the starting
	# stock snapshot taken after the scene is fully set up.
	game.economy_audit_active=true
	var stock_start:Dictionary=_stock(game)
	var sim_time:=0.0
	var next_bot:=BOT_EVERY
	var next_sweep:=SWEEP_EVERY
	var negative_hits:=0
	var end_reason:="time limit reached"
	while sim_time<MAX_SIM_SECONDS:
		await process_frame
		sim_time+=SIM_SECONDS_PER_FRAME
		if game.match_over:
			end_reason="match ended"
			break
		if sim_time>=next_bot:
			bot.step(game,BOT_EVERY)
			next_bot+=BOT_EVERY
		if sim_time>=next_sweep:
			negative_hits+=_count_negatives(game)
			next_sweep+=SWEEP_EVERY
	var stock_end:Dictionary=_stock(game)
	Engine.time_scale=1.0
	if negative_hits>0:
		push_error("ECONOMY AUDIT: %d resource stocks went negative mid-battle"%negative_hits)
		print("ECONOMY DELTA AUDIT: FAIL (negative stock)")
		quit(1)
		return
	var ledger:Dictionary=game.economy_ledger
	var problems:Array=[]
	for key in stock_start:
		var delta:int=int(stock_end[key])-int(stock_start[key])
		var net:int=int(ledger.get(key,0))
		if delta!=net:problems.append("%s: stock delta %d != ledger net %d"%[key,delta,net])
	for key in ledger:
		if not stock_start.has(key):problems.append("ledger key %s has no stock counterpart"%key)
	if not problems.is_empty():
		for problem in problems:push_error("ECONOMY AUDIT: "+problem)
		print("ECONOMY DELTA AUDIT: FAIL (%d mismatches) at %s"%[problems.size(),end_reason])
		quit(1)
		return
	var activity:int=int(bot.soldiers_recruited)+int(bot.buildings_built)
	print("ECONOMY DELTA AUDIT: PASS (%s; %d ledger keys, %d bot actions) | %s" % ["conservation holds", ledger.size(), activity, end_reason])
	quit(0)
