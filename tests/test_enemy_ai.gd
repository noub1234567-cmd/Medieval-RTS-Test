extends SceneTree

func fail(message:String)->void:
	push_error("Enemy AI test failed: "+message)
	quit(1)

func enemy_pop_sum(game:Node)->int:
	var total:=0
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.health>0:total+=u.population_cost
	return total

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.enemy_attack_level=4
	game.enemy_resources={"wood":6000,"food":6000,"gold":6000}
	for i in 40:
		game.enemy_ai.step(game)
	var ai=game.enemy_ai
	for type in ["Enemy Farm","Enemy Lumber Mill","Enemy Gold Mine","Enemy Archery Range","Enemy Stable","Enemy Guard Tower","Enemy House"]:
		if ai.count_type(game,type)==0:return fail("AI must build "+type)
	if ai.count_type(game,"Enemy Guard Tower")>3:return fail("tower cap")
	var kinds:={}
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.soldier_data!=null:kinds[u.soldier_data.unit_id]=true
	if kinds.size()<4:return fail("AI must field a mixed army, got %s" % str(kinds.keys()))
	if game.enemy_population>game.enemy_population_cap:return fail("population cap respected")
	if game.enemy_population!=enemy_pop_sum(game):return fail("enemy population accounting %d vs %d" % [game.enemy_population,enemy_pop_sum(game)])
	# Deaths free population by the unit's real cost (Heavy Cavalry costs 2).
	var heavy:Node2D=null
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.soldier_data!=null and u.soldier_data.unit_id=="heavy_cavalry":heavy=u
	if heavy!=null:
		heavy.take_damage(99999)
		await process_frame
		if game.enemy_population!=enemy_pop_sum(game):return fail("population after a heavy cavalry death")
	# Income grows with economic buildings.
	var before:int=game.enemy_resources.food
	ai.collect_income(game)
	if game.enemy_resources.food-before<10+16*2:return fail("farms must raise income")
	var target:Node2D=game.EnemyAIScript.pick_attack_target(game)
	if target==null or target.team!=0:return fail("attack target is a player building")
	# Enemy towers shoot the player's units.
	var tower:Node2D=null
	for b in game.enemy_buildings:
		if b.building_type=="Enemy Guard Tower":tower=b
	var victim:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(victim)
	victim.set_team(0)
	victim.apply_soldier_data(game.HEAVY_INFANTRY_DATA)
	game.units.append(victim)
	victim.position=tower.position+Vector2(120,0)
	await create_timer(1.8).timeout
	if victim.health>=victim.max_health:return fail("Enemy Guard Tower must shoot player units")
	print("Enemy AI tests: PASS")
	quit(0)
