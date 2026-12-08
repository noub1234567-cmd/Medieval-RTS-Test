extends SceneTree

func fail(message:String)->void:
	push_error("Double-Front Pressure test failed: "+message)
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
	var infantry:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,base+Vector2(-250,0))
	var enemy_a:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(-210,0))
	var cavalry:Node2D=make_unit(game,game.LIGHT_CAVALRY_DATA,0,base+Vector2(120,0))
	var enemy_b:Node2D=make_unit(game,game.LIGHT_INFANTRY_DATA,1,base+Vector2(160,0))
	for enemy in [enemy_a,enemy_b]:
		enemy.speed=0.0
		enemy.attack_damage=0
	infantry.attack_target(enemy_a)
	cavalry.attack_target(enemy_b)
	await create_timer(1.2).timeout
	if game.tactic_manager.is_tactic_active("double_front_pressure",0):return fail("fronts closer than the minimum separation never trigger")
	# Pull the cavalry front far away: two distant simultaneous engagements.
	cavalry.position=base+Vector2(280,0)
	enemy_b.position=base+Vector2(320,0)
	cavalry.attack_target(enemy_b)
	var base_speed:float=float(infantry.speed)
	var base_cooldown:float=float(infantry.attack_cooldown)
	await create_timer(1.2).timeout
	if not game.tactic_manager.is_tactic_active("double_front_pressure",0):return fail("two distant simultaneous engagements trigger the tactic")
	for unit in [infantry,cavalry]:
		if game.tactic_manager.get_active_tactic_for_unit(unit)!="double_front_pressure":return fail("both fronts participate")
	if absf(float(infantry.speed)-base_speed*1.15)>0.5:return fail("front units gain +15% move speed")
	if absf(float(infantry.attack_cooldown)-base_cooldown/1.15)>0.1:return fail("front units gain +15% attack speed")
	if absf(float(cavalry.speed)-float(cavalry.get_unit_base_stats()["movement_speed"])*1.15)>0.5:return fail("cavalry front gains +15% move speed")
	game.tactic_manager.process(11.0)
	if game.tactic_manager.is_tactic_active("double_front_pressure",0):return fail("tactic expires after 10s")
	if absf(float(infantry.speed)-base_speed)>0.5:return fail("speed restored after expiry")
	print("Double-Front Pressure tests: PASS")
	quit(0)
