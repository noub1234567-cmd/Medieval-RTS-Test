extends SceneTree

func fail(message:String)->void:
	push_error("Tower test failed: "+message)
	quit(1)

func place(game:Node,type:String,pos:Vector2)->Node2D:
	# Try the requested spot, then nearby ones, so scenery cannot make the test flaky.
	for offset in [Vector2.ZERO,Vector2(0,70),Vector2(70,0),Vector2(-70,0),Vector2(0,-70),Vector2(70,70),Vector2(-70,-70),Vector2(70,-70),Vector2(-70,70),Vector2(0,140),Vector2(140,0)]:
		var structure:Node2D=try_place(game,type,pos+offset)
		if structure!=null:return structure
	return null

func try_place(game:Node,type:String,pos:Vector2)->Node2D:
	game.placing_building=true
	game.pending_building=type
	game.resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
	var count:int=game.buildings.size()
	game.place_building(pos)
	if game.buildings.size()==count:return null
	var structure:Node2D=game.buildings[game.buildings.size()-1]
	structure.is_complete=true
	return structure

func make_enemy(game:Node,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(1)
	unit.apply_soldier_data(game.HEAVY_INFANTRY_DATA)
	unit.attack_damage=0
	unit.speed=0.0
	game.units.append(unit)
	unit.position=pos
	return unit

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	# Remove the scenario's own enemy units so only the test units are targets.
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()
	var base:Vector2=game.grid_to_screen(Vector2i(24,24))
	# Archer Tower: fast, light shots.
	var archer:Node2D=place(game,"Archer Tower",base)
	if archer==null:return fail("Archer Tower placement")
	if archer.attack_range!=260.0 or archer.attack_cooldown>=1.0:return fail("Archer Tower stats")
	var foe:Node2D=make_enemy(game,base+Vector2(150,0))
	await create_timer(1.6).timeout
	if foe.health>=foe.max_health:return fail("Archer Tower must shoot enemies")
	foe.queue_free()
	game.units.erase(foe)
	archer.queue_free()
	game.buildings.erase(archer)
	# Cannon Tower: splash damage.
	var cannon:Node2D=place(game,"Cannon Tower",base+Vector2(-600,0))
	if cannon==null:return fail("Cannon Tower placement")
	var cannon_pos:Vector2=cannon.position
	var main_target:Node2D=make_enemy(game,cannon_pos+Vector2(250,0))
	var bystander:Node2D=make_enemy(game,cannon_pos+Vector2(280,0))
	await create_timer(2.5).timeout
	if main_target.health>=main_target.max_health:return fail("Cannon Tower must hit its target")
	if bystander.health>=bystander.max_health:return fail("Cannon shells must splash nearby enemies")
	main_target.queue_free()
	bystander.queue_free()
	game.units.erase(main_target)
	game.units.erase(bystander)
	# Beacon Tower: lights up and speeds nearby towers.
	var guard:Node2D=place(game,"Guard Tower",base+Vector2(0,500))
	if guard==null:return fail("Guard Tower placement")
	var beacon:Node2D=place(game,"Beacon Tower",guard.position+Vector2(120,0))
	if beacon==null:return fail("Beacon placement")
	var intruder:Node2D=make_enemy(game,beacon.position+Vector2(300,0))
	await create_timer(1.0).timeout
	if beacon.beacon_active_timer<=0.0:return fail("Beacon must light when enemies approach")
	if guard.alarm_timer<=0.0:return fail("Beacon must alarm nearby towers")
	intruder.queue_free()
	game.units.erase(intruder)
	# Wall defenses.
	var wall:Node2D=place(game,"Wall",base+Vector2(0,-500))
	if wall==null:return fail("Wall placement")
	var before:int=wall.max_health
	game.install_wall_attachment(wall,"walkway")
	if wall.wall_attachment!="walkway" or wall.max_health!=before+100:return fail("Guard Walkway adds HP")
	var slit_wall:Node2D=place(game,"Wall",wall.position+Vector2(200,0))
	if slit_wall==null:return fail("second Wall placement")
	game.install_wall_attachment(slit_wall,"arrow_slit")
	if slit_wall.wall_attachment!="arrow_slit":return fail("Arrow Slit installs")
	var victim:Node2D=make_enemy(game,slit_wall.position+Vector2(120,0))
	await create_timer(1.8).timeout
	if victim.health>=victim.max_health:return fail("Arrow Slit must shoot enemies")
	# Boiling oil: manual, short range, then recharges.
	var oil_wall:Node2D=place(game,"Wall",base+Vector2(-400,-500))
	if oil_wall==null:return fail("oil wall placement")
	game.install_wall_attachment(oil_wall,"boiling_oil")
	if oil_wall.wall_attachment!="boiling_oil":return fail("Boiling Oil installs")
	var near_foe:Node2D=make_enemy(game,oil_wall.position+Vector2(40,0))
	var far_foe:Node2D=make_enemy(game,oil_wall.position+Vector2(300,0))
	if not oil_wall.pour_oil():return fail("pouring oil")
	if near_foe.health>=near_foe.max_health:return fail("oil must scald nearby enemies")
	if far_foe.health<far_foe.max_health:return fail("oil must not reach distant enemies")
	if near_foe.slow_timer<=0.0:return fail("oil must slow")
	if oil_wall.pour_oil():return fail("oil must need recharging")
	var hp_after_pour:int=near_foe.health
	await create_timer(1.2).timeout
	if near_foe.health>=hp_after_pour:return fail("oil pool must keep burning")
	print("Tower tests: PASS")
	quit(0)
