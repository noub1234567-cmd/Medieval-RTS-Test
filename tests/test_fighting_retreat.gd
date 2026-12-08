extends SceneTree

func fail(message:String)->void:
	push_error("Fighting Retreat test failed: "+message)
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
	var archer:Node2D=make_unit(game,game.ARCHER_DATA,0,base)
	var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,0,base+Vector2(30,0))
	var enemy:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(80,0))
	enemy.speed=0.0
	enemy.attack_damage=0
	game.selected.clear()
	game.selected.append(archer)
	await process_frame
	if game.fighting_retreat_button.visible:return fail("button needs archers and shield bearers together")
	game.selected.append(shield)
	await process_frame
	if not game.fighting_retreat_button.visible:return fail("button visible for archers + shield bearers")
	# No enemy pressure: no fighting retreat.
	enemy.position=base+Vector2(600,0)
	game.activate_fighting_retreat()
	if game.tactic_manager.is_tactic_active("fighting_retreat",0):return fail("fighting retreat is ordered during combat only")
	# Under fire: archers fall back, shields hold the rear.
	enemy.position=base+Vector2(80,0)
	var base_speed:float=float(archer.speed)
	game.activate_fighting_retreat()
	if not game.tactic_manager.is_tactic_active("fighting_retreat",0):return fail("ordered retreat under fire activates the tactic")
	if game.tactic_manager.get_active_tactic_for_unit(archer)!="fighting_retreat":return fail("archers participate")
	if game.tactic_manager.get_active_tactic_for_unit(shield)!="fighting_retreat":return fail("rear guard participates")
	if absf(float(archer.speed)-base_speed*1.3)>0.5:return fail("archers gain +30% retreat speed")
	if absf(float(shield.modifier_manager.get_final_stat("damage_reduction"))-0.35)>0.001:return fail("rear guard gains +35% armor")
	if not shield.hold_position:return fail("shield bearers hold the rear guard")
	game.tactic_manager.process(9.0)
	await process_frame
	if game.tactic_manager.is_tactic_active("fighting_retreat",0):return fail("tactic expires after 8s")
	if shield.hold_position:return fail("rear guard hold is released when the tactic ends")
	if absf(float(archer.speed)-base_speed)>0.5:return fail("retreat speed ends with the tactic")
	print("Fighting Retreat tests: PASS")
	quit(0)
