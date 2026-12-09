extends SceneTree

func fail(message:String)->void:
	Engine.time_scale=1.0
	push_error("Enemy orders (group) test failed: "+message)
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
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()
	return game

func pin(unit:Node2D)->void:
	unit.speed=0.0
	unit.max_health=100000
	unit.health=100000
	unit.attack_damage=0

func wait_for(check:Callable,max_steps:int)->bool:
	for step in range(max_steps):
		await create_timer(0.5).timeout
		if check.call():return true
	return false

func _initialize()->void:
	Engine.time_scale=5.0
	var origin:Vector2
	# --- Siege Escort: a ram and its spearmen/shield bearers leave together.
	var game:Node=await new_game()
	origin=game.grid_to_screen(Vector2i(24,24))
	var ram:Node2D=make_unit(game,game.BATTERING_RAM_DATA,1,origin)
	var spear:Node2D=make_unit(game,game.SPEARMAN_DATA,1,origin+Vector2(30,0))
	var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(-30,0))
	var goal:Node2D=game.buildings[0]
	var claimed:Array=game.enemy_orders._begin_escort(game,[ram,spear,shield],goal)
	if claimed.size()!=3:return fail("ram + spearman + shield bearer form an escort")
	if not game.tactic_manager.is_tactic_active("siege_escort",1):return fail("the escort tactic starts for the enemy")
	if game.tactic_manager.is_tactic_active("siege_escort",0):return fail("the player's side must not be affected")
	game.queue_free()
	await process_frame
	# --- Vanguard Perimeter Hold: shield, spearman and archer hold the map centre under combat.
	game=await new_game()
	origin=game.map_center()
	var core:Array=[]
	core.append(make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(0,40)))
	core.append(make_unit(game,game.SPEARMAN_DATA,1,origin+Vector2(30,40)))
	core.append(make_unit(game,game.ARCHER_DATA,1,origin+Vector2(60,40)))
	var objective:Node2D=game.buildings[0]
	var held:Array=game.enemy_orders._begin_vanguard(game,core,objective)
	if held.size()!=3:return fail("shield + spearman + archer form the vanguard")
	await create_timer(3.0).timeout
	for i in range(2):
		pin(make_unit(game,game.SPEARMAN_DATA,0,origin+Vector2(float(i)*20.0,110)))
	var ok:bool=await wait_for(func()->bool:return game.tactic_manager.is_tactic_active("vanguard_perimeter_hold",1),160)
	if not ok:return fail("holding the centre under combat for 12s should start Vanguard Perimeter Hold")
	if game.tactic_manager.is_tactic_active("vanguard_perimeter_hold",0):return fail("player's side unaffected")
	game.queue_free()
	await process_frame
	# --- Bait & Flank Hammer: retreating shield bearer draws the foe, light cavalry strike it.
	game=await new_game()
	origin=game.grid_to_screen(Vector2i(24,24))
	var victim:Node2D=make_unit(game,game.SPEARMAN_DATA,0,origin)
	pin(victim)
	var bait_shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(50,0))
	var bait_spear:Node2D=make_unit(game,game.SPEARMAN_DATA,1,origin+Vector2(60,30))
	bait_shield.target=victim
	var rider:Node2D=make_unit(game,game.LIGHT_CAVALRY_DATA,1,origin+Vector2(250,150))
	ok=await wait_for(func()->bool:return game.tactic_manager.is_tactic_active("bait_and_flank_hammer",1),60)
	if not ok:return fail("bait retreat followed by a cavalry hit should start Bait & Flank Hammer")
	if game.tactic_manager.is_tactic_active("bait_and_flank_hammer",0):return fail("player's side unaffected")
	game.queue_free()
	await process_frame
	# --- Pincer Flank: two infantry in the centre and two cavalry per wing strike one target.
	game=await new_game()
	origin=game.grid_to_screen(Vector2i(24,24))
	var prey:Node2D=make_unit(game,game.SPEARMAN_DATA,0,origin)
	pin(prey)
	prey.has_facing_order=true
	prey.facing_direction=Vector2(1,0)
	var army_base:Vector2=origin+Vector2(520,0)
	for i in range(2):
		make_unit(game,game.SPEARMAN_DATA,1,army_base+Vector2(0,float(i)*40.0-20.0))
	for i in range(4):
		make_unit(game,game.LIGHT_CAVALRY_DATA,1,army_base+Vector2(50,float(i)*40.0-60.0))
	ok=await wait_for(func()->bool:return game.tactic_manager.is_tactic_active("pincer_flank",1),240)
	if not ok:return fail("infantry front + cavalry on both wings should complete a Pincer Flank")
	if game.tactic_manager.is_tactic_active("pincer_flank",0):return fail("player's side unaffected")
	Engine.time_scale=1.0
	print("Enemy orders (group) test passed.")
	quit(0)
