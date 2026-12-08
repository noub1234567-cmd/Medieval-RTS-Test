extends SceneTree

func fail(message:String)->void:
	push_error("Bait & Flank Hammer test failed: "+message)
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
	var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,0,base)
	var infantry:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,base+Vector2(30,0))
	var cavalry:Node2D=make_unit(game,game.LIGHT_CAVALRY_DATA,0,base+Vector2(200,0))
	var enemy:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(90,40))
	enemy.speed=0.0
	enemy.attack_damage=0
	game.selected.clear()
	game.selected.append(shield)
	game.selected.append(infantry)
	# Engage the enemy first, then order a move TOWARD it: an advance, not a bait.
	shield.attack_target(enemy)
	infantry.attack_target(enemy)
	await process_frame
	game.attack_or_move(enemy.position)
	await process_frame
	if not game.pending_bait_flank.is_empty():return fail("moving toward the enemy must not arm the bait")
	# Re-engage, then retreat away from the enemy: arms the 5 second window.
	shield.attack_target(enemy)
	infantry.attack_target(enemy)
	await process_frame
	game.attack_or_move(base+Vector2(-260,120))
	await process_frame
	if game.pending_bait_flank.is_empty():return fail("retreating engaged shield bearers arm the bait window")
	# Infantry hits do not count as the hammer.
	game.notify_tactical_attack_hit(infantry,enemy)
	await process_frame
	if game.tactic_manager.is_tactic_active("bait_and_flank_hammer",0):return fail("only light cavalry can strike the hammer")
	var base_attack:int=int(shield.attack_damage)
	var base_speed:float=float(cavalry.speed)
	game.notify_tactical_attack_hit(cavalry,enemy)
	await process_frame
	if not game.tactic_manager.is_tactic_active("bait_and_flank_hammer",0):return fail("a light cavalry strike inside the window triggers the tactic")
	if absf(float(cavalry.speed)-base_speed*1.25)>0.5:return fail("hammer cavalry gains +25% speed")
	if int(shield.attack_damage)<base_attack:return fail("bait infantry gain +20% attack damage")
	game.tactic_manager.process(9.0)
	if game.tactic_manager.is_tactic_active("bait_and_flank_hammer",0):return fail("tactic expires after 8s")
	print("Bait & Flank Hammer tests: PASS")
	quit(0)
