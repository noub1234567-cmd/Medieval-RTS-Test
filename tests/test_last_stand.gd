extends SceneTree

func fail(message:String)->void:
	push_error("Last Stand test failed: "+message)
	quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team_id)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func place_wall(game:Node,pos:Vector2)->Node2D:
	for offset in [Vector2.ZERO,Vector2(0,70),Vector2(70,0),Vector2(-70,0),Vector2(0,-70),Vector2(70,70),Vector2(-70,-70)]:
		game.placing_building=true
		game.pending_building="Wall"
		game.resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
		var count:int=game.buildings.size()
		game.place_building(pos+offset)
		if game.buildings.size()>count:
			var wall:Node2D=game.buildings[game.buildings.size()-1]
			wall.is_complete=true
			return wall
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
	var gate:Node2D=place_wall(game,base)
	if gate==null or not gate.convert_to_gate():return fail("gate setup")
	var infantry:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,gate.position+Vector2(70,0))
	var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,0,gate.position+Vector2(70,40))
	infantry.speed=0.0
	shield.speed=0.0
	var far:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,gate.position+Vector2(1200,0))
	var foe:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,gate.position+Vector2(130,0))
	foe.attack_damage=0
	foe.speed=0.0
	foe.max_health=100000
	foe.health=100000
	infantry.target=foe
	var base_cooldown:float=float(infantry.get_unit_base_stats()["attack_cooldown"])
	# Healthy gate: no trigger.
	await create_timer(0.9).timeout
	if game.tactic_manager.is_tactic_active("last_stand_at_the_gate",0):return fail("a healthy gate must not trigger")
	gate.health=int(float(gate.max_health)*0.39)
	await create_timer(0.9).timeout
	if not game.tactic_manager.is_tactic_active("last_stand_at_the_gate",0):return fail("fighting at a gate below 40% must trigger")
	if game.tactic_manager.get_active_tactic_for_unit(infantry)!="last_stand_at_the_gate" or game.tactic_manager.get_active_tactic_for_unit(shield)!="last_stand_at_the_gate":return fail("infantry and shield bearers participate")
	if game.tactic_manager.is_unit_reserved(far):return fail("distant units must not participate")
	if absf(float(infantry.modifier_manager.get_final_stat("damage_reduction",0.0))-0.20)>0.01:return fail("+20% damage reduction for infantry")
	if absf(float(shield.modifier_manager.get_final_stat("damage_reduction",0.0))-0.20)>0.01:return fail("+20% damage reduction for shield bearers")
	if absf(float(infantry.attack_cooldown)-base_cooldown/1.30)>0.01:return fail("+30% attack speed for infantry")
	if absf(float(shield.attack_cooldown)-float(shield.get_unit_base_stats()["attack_cooldown"]))>0.01:return fail("shield bearers keep their attack speed")
	game.tactic_manager.process(11.0)
	if absf(float(infantry.modifier_manager.get_final_stat("damage_reduction",0.0)))>0.001:return fail("bonus expires")
	print("Last Stand tests: PASS")
	quit(0)
