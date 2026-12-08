extends SceneTree

func fail(message:String)->void:
	push_error("Deep Raid test failed: "+message)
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
	var cavalry:Array=[]
	for i in range(3):
		var c:Node2D=make_unit(game,game.LIGHT_CAVALRY_DATA,0,base+Vector2(-20.0,float(i)*14.0))
		c.speed=0.0
		cavalry.append(c)
	var base_speed:float=float(cavalry[0].get_unit_base_stats()["movement_speed"])
	# Target inside a large enemy group: not isolated.
	var group:Array=[]
	for i in range(5):
		var e:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(10.0+float(i)*20.0,float(i)*10.0))
		e.attack_damage=0
		e.speed=0.0
		group.append(e)
	for c in cavalry:c.target=group[0]
	await create_timer(1.0).timeout
	if game.tactic_manager.is_tactic_active("deep_raid",0):return fail("must not trigger against the main enemy group")
	# Isolated target: remove all but one enemy.
	for i in range(1,5):
		game.units.erase(group[i])
		group[i].queue_free()
	for c in cavalry:c.target=group[0]
	await create_timer(1.0).timeout
	if not game.tactic_manager.is_tactic_active("deep_raid",0):return fail("three light cavalry on an isolated target must trigger")
	for c in cavalry:
		if game.tactic_manager.get_active_tactic_for_unit(c)!="deep_raid":return fail("all raiders participate")
	if absf(float(cavalry[0].speed)-base_speed*1.2)>0.5:return fail("raiders gain +20% speed (got %f, base %f)"%[cavalry[0].speed,base_speed])
	game.tactic_manager.process(11.0)
	if game.tactic_manager.is_tactic_active("deep_raid",0):return fail("tactic expires after 10s")
	if absf(float(cavalry[0].speed)-base_speed)>0.5:return fail("speed returns to normal after expiry")
	print("Deep Raid tests: PASS")
	quit(0)
