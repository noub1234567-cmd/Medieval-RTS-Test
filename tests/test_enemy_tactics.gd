extends SceneTree

func fail(message:String)->void:
	push_error("Enemy tactics test failed: "+message)
	quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team_id)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func new_game()->Node:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=true
	game.enemy_ai_timer=-100000.0
	game.enemy_attack_timer=-100000.0
	game.player_auto_attack=false
	# Isolate the scenario: no starting enemy soldiers.
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()
	return game

func _initialize()->void:
	# Deep Raid for the AI: three light cavalry strike one isolated player unit.
	var game:Node=await new_game()
	var corner:Vector2=game.grid_to_screen(Vector2i(6,32))
	var victim:Node2D=make_unit(game,game.SPEARMAN_DATA,0,corner)
	victim.speed=0.0
	victim.max_health=100000
	victim.health=100000
	victim.attack_damage=0
	var raiders:Array=[]
	for i in range(3):
		var cav:Node2D=make_unit(game,game.LIGHT_CAVALRY_DATA,1,corner+Vector2(30.0,float(i)*12.0))
		cav.speed=0.0
		cav.target=victim
		raiders.append(cav)
	await create_timer(1.5).timeout
	if not game.tactic_manager.is_tactic_active("deep_raid",1):return fail("enemy light cavalry on an isolated player unit trigger Deep Raid")
	if game.tactic_manager.is_tactic_active("deep_raid",0):return fail("the player's side must not trigger from the enemy's raid")
	game.queue_free()
	await process_frame
	# Heavy Lancers Charge for the AI: a long straight run into a player unit.
	game=await new_game()
	var start:Vector2=game.grid_to_screen(Vector2i(24,24))+Vector2(-50,300)
	var target:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,game.grid_to_screen(Vector2i(24,24))+Vector2(500,300))
	target.speed=0.0
	target.max_health=100000
	target.health=100000
	target.attack_damage=0
	var rider:Node2D=make_unit(game,game.HEAVY_CAVALRY_DATA,1,start)
	rider.target=target
	var slowed:=false
	for i in range(1500):
		await process_frame
		if target.slow_timer>0.0:
			slowed=true
			break
	if not slowed:return fail("a charging enemy cavalry must slow the struck player unit")
	if not game.tactic_manager.is_tactic_active("heavy_lancers_charge",1):return fail("Heavy Lancers Charge is active for the enemy")
	game.queue_free()
	await process_frame
	# Tower Support for the AI: defenders fight two attackers inside an enemy tower's range.
	game=await new_game()
	var site:Vector2=game.grid_to_screen(Vector2i(8,8))
	var tower:Node2D=game.create_enemy_building("Guard Tower",site)
	var enemy_spear:Node2D=make_unit(game,game.SPEARMAN_DATA,1,site+Vector2(60,0))
	var enemy_archer:Node2D=make_unit(game,game.ARCHER_DATA,1,site+Vector2(60,30))
	enemy_spear.speed=0.0
	enemy_archer.speed=0.0
	var attackers:Array=[]
	for i in range(2):
		var attacker:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,site+Vector2(130,float(i)*30.0))
		attacker.speed=0.0
		attacker.attack_damage=0
		attacker.max_health=100000
		attacker.health=100000
		attackers.append(attacker)
	enemy_spear.target=attackers[0]
	await create_timer(1.5).timeout
	if not game.tactic_manager.is_tactic_active("tower_support_defense",1):return fail("enemy defenders under their own tower trigger Tower Support")
	if game.tactic_manager.is_tactic_active("tower_support_defense",0):return fail("player side unaffected")
	print("Enemy tactics tests: PASS")
	quit(0)
