extends SceneTree

func fail(message:String)->void:
	Engine.time_scale=1.0
	push_error("Enemy economy test failed: "+message)
	quit(1)

func new_game()->Node:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	return game

func total_stock(game:Node,types:Array)->int:
	var total:=0
	for type in types:total+=int(game.enemy_resources.get(type,0))
	return total

func _initialize()->void:
	Engine.time_scale=10.0
	# Part A: workers really gather from the map and deliver to the enemy Town Center.
	var game:Node=await new_game()
	game.enemy_enabled=false
	game.enemy_worker_training_remaining=999.0
	var ai=game.enemy_ai
	var start_total:=total_stock(game,["wood","gold","stone"])
	var busy:=false
	for i in 70:
		ai.economy_step(game)
		await create_timer(1.0).timeout
		for worker in ai.enemy_workers(game):
			if worker.harvest_target_node!=null or worker.carried_amount>0:busy=true
	if not busy:return fail("idle enemy workers must be sent to gather")
	var gathered:=total_stock(game,["wood","gold","stone"])-start_total
	if gathered<100:return fail("workers must deliver resources (gathered %d)"%gathered)
	game.queue_free()
	await process_frame
	# Part B: a construction site is paid with the shared costs, built by a worker, and a trained worker joins.
	game=await new_game()
	game.enemy_enabled=true
	game.enemy_difficulty="Hard"
	ai=game.enemy_ai
	var wood_before:int=int(game.enemy_resources["wood"])
	var cap_before:int=int(game.enemy_population_cap)
	var site:Node2D=ai.build(game,"House")
	if site==null:return fail("AI must be able to lay a House site")
	if site.is_complete:return fail("a new site starts unfinished")
	if int(game.enemy_resources["wood"])!=wood_before-int(game.building_cost["House"]["wood"]):return fail("the shared building_cost table is paid")
	var workers_before:int=ai.enemy_workers(game).size()
	if not game.enemy_start_worker_training():return fail("enemy worker training must start (50 food)")
	for i in 40:
		await create_timer(1.0).timeout
	if not is_instance_valid(site) or not site.is_complete:return fail("a worker must finish the construction site")
	if int(game.enemy_population_cap)<cap_before+5:return fail("a finished House raises the enemy population cap")
	if ai.enemy_workers(game).size()<=workers_before:return fail("a trained worker must appear")
	Engine.time_scale=1.0
	print("Enemy economy tests: PASS")
	quit(0)
