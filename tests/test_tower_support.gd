extends SceneTree

func fail(message:String)->void:
	push_error("Tower Support test failed: "+message)
	quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team_id)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func place_tower(game:Node,pos:Vector2)->Node2D:
	for offset in [Vector2.ZERO,Vector2(0,70),Vector2(70,0),Vector2(-70,0),Vector2(0,-70),Vector2(70,70),Vector2(-70,-70)]:
		game.placing_building=true
		game.pending_building="Archer Tower"
		game.resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
		var count:int=game.buildings.size()
		game.place_building(pos+offset)
		if game.buildings.size()>count:
			var tower:Node2D=game.buildings[game.buildings.size()-1]
			tower.is_complete=true
			return tower
	return null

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
	var base:Vector2=game.grid_to_screen(Vector2i(24,24))
	var tower:Node2D=place_tower(game,base)
	if tower==null:return fail("tower placement")
	var spear:Node2D=make_unit(game,game.SPEARMAN_DATA,0,tower.position+Vector2(60,0))
	var heavy:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,tower.position+Vector2(60,30))
	spear.speed=0.0
	heavy.speed=0.0
	var far_spear:Node2D=make_unit(game,game.SPEARMAN_DATA,0,tower.position+Vector2(1200,0))
	var foe1:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,tower.position+Vector2(150,0))
	foe1.attack_damage=0
	foe1.speed=0.0
	foe1.max_health=100000
	foe1.health=100000
	# One enemy only, not engaged: no trigger.
	await create_timer(0.8).timeout
	if game.tactic_manager.is_tactic_active("tower_support_defense",0):return fail("needs an engaged fight against a real enemy force")
	var foe2:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,tower.position+Vector2(150,40))
	foe2.attack_damage=0
	foe2.speed=0.0
	foe2.max_health=100000
	foe2.health=100000
	await create_timer(0.8).timeout
	if game.tactic_manager.is_tactic_active("tower_support_defense",0):return fail("two enemies but nobody engaged must not trigger")
	spear.target=foe1
	heavy.target=foe2
	var base_cooldown:float=float(spear.get_unit_base_stats()["attack_cooldown"])
	await create_timer(1.0).timeout
	if not game.tactic_manager.is_tactic_active("tower_support_defense",0):return fail("fighting an enemy force inside tower range must trigger")
	if game.tactic_manager.get_active_tactic_for_unit(spear)!="tower_support_defense" or game.tactic_manager.get_active_tactic_for_unit(heavy)!="tower_support_defense":return fail("covered defenders participate")
	if game.tactic_manager.is_unit_reserved(far_spear):return fail("units outside tower coverage must not participate")
	if absf(float(spear.modifier_manager.get_final_stat("damage_reduction",0.0))-0.15)>0.01:return fail("+15% damage reduction")
	if absf(float(spear.attack_cooldown)-base_cooldown/1.10)>0.01:return fail("+10% attack speed (cooldown %f, base %f)"%[spear.attack_cooldown,base_cooldown])
	game.tactic_manager.process(11.0)
	if absf(float(spear.modifier_manager.get_final_stat("damage_reduction",0.0)))>0.001:return fail("bonus expires")
	print("Tower Support tests: PASS")
	quit(0)
