extends SceneTree

func fail(message:String)->void:
	push_error("Citadel Bastion test failed: "+message)
	quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team_id)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func place_keep(game:Node,pos:Vector2)->Node2D:
	for offset in [Vector2.ZERO,Vector2(0,90),Vector2(90,0),Vector2(-90,0),Vector2(0,-90),Vector2(90,90),Vector2(-90,-90)]:
		game.placing_building=true
		game.pending_building="Keep"
		game.resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
		var count:int=game.buildings.size()
		game.place_building(pos+offset)
		if game.buildings.size()>count:
			var keep:Node2D=game.buildings[game.buildings.size()-1]
			keep.is_complete=true
			return keep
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
	var keep:Node2D=place_keep(game,base)
	if keep==null:return fail("keep placement")
	var spear:Node2D=make_unit(game,game.SPEARMAN_DATA,0,keep.position+Vector2(90,0))
	var archer:Node2D=make_unit(game,game.ARCHER_DATA,0,keep.position+Vector2(90,40))
	var heavy:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,0,keep.position+Vector2(90,-40))
	for u in [spear,archer,heavy]:u.speed=0.0
	var far:Node2D=make_unit(game,game.SPEARMAN_DATA,0,keep.position+Vector2(1400,0))
	var foe:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,keep.position+Vector2(200,0))
	foe.attack_damage=0
	foe.speed=0.0
	foe.max_health=100000
	foe.health=100000
	var base_cooldown:float=float(archer.get_unit_base_stats()["attack_cooldown"])
	await create_timer(0.9).timeout
	if game.tactic_manager.is_tactic_active("citadel_last_bastion",0):return fail("no trigger without an engaged fight")
	heavy.target=foe
	await create_timer(0.9).timeout
	if not game.tactic_manager.is_tactic_active("citadel_last_bastion",0):return fail("fighting inside the keep perimeter must trigger")
	for u in [spear,archer,heavy]:
		if game.tactic_manager.get_active_tactic_for_unit(u)!="citadel_last_bastion":return fail("defenders participate")
	if game.tactic_manager.is_unit_reserved(far):return fail("units outside the perimeter must not participate")
	if absf(float(archer.attack_cooldown)-base_cooldown/1.25)>0.01:return fail("archers +25% attack speed")
	if absf(float(spear.modifier_manager.get_final_stat("damage_reduction",0.0))-0.20)>0.01 or absf(float(heavy.modifier_manager.get_final_stat("damage_reduction",0.0))-0.20)>0.01:return fail("infantry and spearmen get a 20% temporary shield")
	game.tactic_manager.process(13.0)
	if absf(float(spear.modifier_manager.get_final_stat("damage_reduction",0.0)))>0.001:return fail("bonus expires")
	print("Citadel Bastion tests: PASS")
	quit(0)
