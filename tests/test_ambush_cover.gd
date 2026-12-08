extends SceneTree

func fail(message:String)->void:
	push_error("Ambush Cover test failed: "+message)
	quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team_id)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()
	var forest:Vector2=game.grid_to_screen(Vector2i(10,10))
	game.tree_positions.append(forest+Vector2(0,-20))
	var archer:Node2D=make_unit(game,game.ARCHER_DATA,0,forest)
	var infantry:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,forest+Vector2(24,0))
	archer.speed=0.0
	infantry.speed=0.0
	var enemy:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,forest+Vector2(420,40))
	enemy.speed=0.0
	enemy.attack_damage=0
	# Stationary beside the forest edge, but no enemy is approaching yet.
	await create_timer(5.6).timeout
	if not game.ambush_cover.is_hidden(archer):return fail("5s stationary beside a forest edge hides the unit")
	if game.tactic_manager.is_tactic_active("ambush_cover",0):return fail("hidden units wait for an approaching enemy")
	# An enemy enters the ambush radius: the tactic springs.
	enemy.position=forest+Vector2(90,10)
	await create_timer(1.0).timeout
	if not game.tactic_manager.is_tactic_active("ambush_cover",0):return fail("an approaching enemy triggers the ambush")
	for ambusher in [archer,infantry]:
		if game.tactic_manager.get_active_tactic_for_unit(ambusher)!="ambush_cover":return fail("all hidden units participate")
	var crit:float=game.get_tactical_attack_damage_multiplier(archer,enemy)
	if absf(crit-1.45)>0.001:return fail("first strike deals +45% critical damage (got %f)"%crit)
	if absf(game.get_tactical_attack_damage_multiplier(archer,enemy)-1.0)>0.001:return fail("the first strike is consumed after one attack")
	game.tactic_manager.process(7.0)
	if game.tactic_manager.is_tactic_active("ambush_cover",0):return fail("tactic expires after 6s")
	print("Ambush Cover tests: PASS")
	quit(0)
