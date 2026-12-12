extends SceneTree

func fail(message:String)->void:
	push_error("AI test failed: "+message)
	quit(1)

func enemy_pop_sum(game:Node)->int:
	var total:=0
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.health>0:total+=u.population_cost
	return total

# Strategy tests skip the construction time: every laid site is finished immediately.
func finish_sites(game:Node)->void:
	for site in game.enemy_buildings:
		if is_instance_valid(site) and not site.is_complete:
			site.is_complete=true
			game.building_completed(site)

func simulate(difficulty:String)->Dictionary:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.enemy_difficulty=difficulty
	game.enemy_attack_level=4
	game.enemy_resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
	game.enemy_storage_capacity=999999
	for i in 320:
		game.enemy_ai.step(game)
		finish_sites(game)
	var ai=game.enemy_ai
	var result:={
		"walls":ai.count_type(game,"Wall"),
		"traps":ai.count_type(game,"Spike Trap")+ai.count_type(game,"Pit Trap"),
		"squad":game.EnemyAIScript.squad_size_for(4,difficulty),
		"cooldown":game.EnemyAIScript.attack_cooldown_for(4,difficulty)
	}
	if difficulty=="Hard":
		# Enemy traps stay hidden from the player and hurt player units that step on them.
		var trap:Node2D=null
		for b in game.enemy_buildings:
			if b.building_type in ["Spike Trap","Pit Trap"]:trap=b
		result["trap_hidden"]=not trap.visible
		var victim:Node2D=load("res://scenes/unit.tscn").instantiate()
		game.add_child(victim)
		victim.set_team(0)
		victim.apply_soldier_data(game.SPEARMAN_DATA)
		game.units.append(victim)
		victim.position=trap.position
		# Sample fast: the trap fires on the very first _process tick, while the
		# enemy Keep and towers bracketing the trap cells (both shoot from the
		# first frame since the defense-parity fixes) need longer to chew
		# through a 115 HP spearman. We are verifying trap damage here, not
		# base defense, so the window stays just long enough for the trap.
		await create_timer(0.15).timeout
		result["trap_hurt_player"]=not is_instance_valid(victim) or victim.health<victim.max_health
	game.queue_free()
	await process_frame
	return result

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.enemy_attack_level=4
	game.enemy_resources={"wood":6000,"food":6000,"gold":6000,"stone":6000}
	game.enemy_storage_capacity=999999
	for i in 160:
		game.enemy_ai.step(game)
		finish_sites(game)
	var ai=game.enemy_ai
	for type in ["Farm","Lumber Mill","Gold Mine","Archery Range","Stable","Guard Tower","House","Archer Tower","Cannon Tower","Siege Workshop","Blacksmith"]:
		if ai.count_type(game,type)==0:return fail("AI must build "+type)
	if ai.tower_count(game)>5:return fail("tower cap")
	var kinds:={}
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.soldier_data!=null:kinds[u.soldier_data.unit_id]=true
	if kinds.size()<5:return fail("AI must field a mixed army, got %s" % str(kinds.keys()))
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
	var target:Node2D=game.EnemyAIScript.pick_attack_target(game)
	if target==null or target.team!=0:return fail("attack target is a player building")
	# Enemy towers shoot the player's units.
	var tower:Node2D=null
	for b in game.enemy_buildings:
		if b.building_type=="Guard Tower":tower=b
	var victim:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(victim)
	victim.set_team(0)
	victim.apply_soldier_data(game.HEAVY_INFANTRY_DATA)
	game.units.append(victim)
	victim.position=tower.position+Vector2(120,0)
	await create_timer(1.8).timeout
	if is_instance_valid(victim) and victim.health>=victim.max_health:return fail("Guard Tower must shoot player units")
	# The Blacksmith gives the AI's troops the same permanent upgrades the player can buy.
	game.enemy_resources["gold"]=5000
	game.enemy_resources["stone"]=5000
	ai.blacksmith_step(game)
	ai.blacksmith_step(game)
	ai.blacksmith_step(game)
	if game.enemy_blacksmith_path=="":return fail("AI chooses a Blacksmith path")
	var tier_key:String="barracks_"+game.enemy_blacksmith_path
	if int(game.enemy_blacksmith_upgrades[tier_key])!=1:return fail("AI buys the first Blacksmith upgrade (%s)"%str(game.enemy_blacksmith_upgrades))
	if int(game.enemy_blacksmith_upgrades.get("barracks_attack" if game.enemy_blacksmith_path=="defense" else "barracks_defense"))!=0:return fail("AI follows one permanent path")
	var spear:Node2D=null
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.soldier_data!=null and u.soldier_data.unit_id=="spearman":spear=u
	if spear==null:return fail("a spearman exists")
	if spear.blacksmith_group!="barracks":return fail("existing troops receive the upgrade")
	# Player upgrades stay independent.
	if int(game.blacksmith_upgrades["barracks_attack"])!=0:return fail("player upgrades untouched")
	# Enemy Archer and Cannon Towers fight too; the Cannon Tower bombards player buildings.
	var cannon:Node2D=null
	for b in game.enemy_buildings:
		if b.building_type=="Cannon Tower":cannon=b
	if cannon==null:return fail("cannon tower exists")
	var target_building:Node2D=null
	for b in game.buildings:
		if is_instance_valid(b) and b.building_type=="Town Center":target_building=b
	target_building.position=cannon.position+Vector2(250,0)
	var hp_before:int=target_building.health
	await create_timer(6.0).timeout
	if target_building.health>=hp_before:return fail("Cannon Tower must bombard player buildings")
	var easy:=await simulate("Easy")
	var normal:=await simulate("Normal")
	var hard:=await simulate("Hard")
	if easy["walls"]!=0 or easy["traps"]!=0:return fail("Easy builds neither walls nor traps")
	# E2 (phase 17): the 3x battlefield shifted which ring cells stay free
	# around the designed wall line, so the floor follows the M3 cell-census
	# tolerance: a real defensive line means at least 4 of the 7 cells.
	if normal["walls"]<4 or normal["traps"]!=0:return fail("Normal builds walls only: %s" % str(normal))
	# M3: building spots are occupancy-validated now, so the exact trap count
	# depends on which designed cells stay free in the map layout (three of the
	# six trap cells sit 36px from built walls and can never host a trap).
	# What Hard must guarantee: a real defensive line (walls) plus working
	# hidden traps, not an exact cell census.
	# E2 (phase 17): same designed-cell tolerance as the Normal floor above.
	if hard["walls"]<4 or hard["traps"]<2:return fail("Hard builds walls and traps: %s" % str(hard))
	if not hard["trap_hidden"] or not hard["trap_hurt_player"]:return fail("enemy traps are hidden and dangerous")
	if not (easy["squad"]<normal["squad"] and normal["squad"]<hard["squad"]):return fail("squad size scales with difficulty")
	if not (easy["cooldown"]>normal["cooldown"] and normal["cooldown"]>hard["cooldown"]):return fail("attack tempo scales with difficulty")
	print("AI tests: PASS")
	quit(0)
