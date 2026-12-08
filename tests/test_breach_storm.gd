extends SceneTree

func fail(message:String)->void:
	push_error("Breach & Storm test failed: "+message)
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
	var base:Vector2=game.grid_to_screen(Vector2i(24,24))
	game.create_enemy_building("Enemy Wall",base)
	var wall:Node2D=game.enemy_buildings[game.enemy_buildings.size()-1]
	var ram:Node2D=make_unit(game,game.BATTERING_RAM_DATA,0,base+Vector2(-40,0))
	ram.speed=0.0
	var infantry:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,base+Vector2(-150,0))
	infantry.speed=0.0
	var far:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,base+Vector2(-1500,0))
	var base_speed:float=infantry.speed
	var base_building_damage:float=float(infantry.get_unit_base_stats()["building_damage"])
	await process_frame
	await process_frame
	if game.tactic_manager.is_tactic_active("breach_and_storm",0):return fail("must not trigger while the wall stands")
	# A wall destroyed without any siege engine attacking it must not trigger.
	wall.take_damage(99999)
	await process_frame
	await process_frame
	if game.tactic_manager.is_tactic_active("breach_and_storm",0):return fail("a wall that no siege engine attacked must not trigger")
	# Second wall: the ram targets it, then it falls.
	game.create_enemy_building("Enemy Wall",base+Vector2(0,200))
	var wall2:Node2D=game.enemy_buildings[game.enemy_buildings.size()-1]
	ram.position=base+Vector2(-40,200)
	infantry.position=base+Vector2(-150,200)
	ram.target=wall2
	await process_frame
	await process_frame
	wall2.take_damage(99999)
	await process_frame
	await process_frame
	if not game.tactic_manager.is_tactic_active("breach_and_storm",0):return fail("siege kill with infantry nearby must trigger")
	if game.tactic_manager.get_active_tactic_for_unit(infantry)!="breach_and_storm":return fail("nearby heavy infantry must participate")
	if game.tactic_manager.is_unit_reserved(far):return fail("distant infantry must not participate")
	var final_building_damage:float=float(infantry.building_damage)
	if final_building_damage<=base_building_damage*1.19:return fail("infantry building damage must rise by 20%")
	infantry.refresh_modified_stats()
	game.tactic_manager.process(9.0)
	infantry.refresh_modified_stats()
	if absf(float(infantry.building_damage)-base_building_damage)>0.01:return fail("bonus must expire after the duration")
	print("Breach & Storm tests: PASS")
	quit(0)
