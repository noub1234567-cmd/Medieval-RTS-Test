extends SceneTree

func fail(message:String)->void:
	push_error("Command test failed: "+message)
	quit(1)

func make(game:Node,team:int,data:Resource,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.fog.set_enabled(false)
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()
	var base:Vector2=game.grid_to_screen(Vector2i(20,20))
	# Hold position: no chasing, but fights inside weapon reach.
	var holder:Node2D=make(game,0,game.SPEARMAN_DATA,base)
	holder.hold_position=true
	var distant:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,base+Vector2(150,0))
	distant.attack_damage=0
	distant.speed=0.0
	await create_timer(2.0).timeout
	if distant.health<distant.max_health or holder.position.distance_to(base)>2.0:return fail("a holding unit must neither chase nor leave its post")
	var near:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,base+Vector2(40,0))
	near.attack_damage=0
	near.speed=0.0
	await create_timer(2.0).timeout
	if near.health>=near.max_health:return fail("a holding unit must fight enemies in weapon reach")
	game.selected.clear()
	game.selected.append(holder)
	game.toggle_selected_hold()
	if holder.hold_position:return fail("Hold toggles off")
	holder.hold_position=true
	holder.move_to(base+Vector2(100,100),false)
	if holder.hold_position:return fail("a move order cancels Hold")
	# Formation: melee in front, ranged behind, group speed matched to the slowest unit.
	game.formation="Line"
	var group:Array[Node2D]=[]
	for i in 4:group.append(make(game,0,game.SPEARMAN_DATA,base+Vector2(-500+i*30,0)))
	for i in 2:group.append(make(game,0,game.ARCHER_DATA,base+Vector2(-500+i*30,60)))
	var target:Vector2=base+Vector2(-100,0)
	var pairs:Array=game.formation_positions(group,target,"Line")
	if pairs.size()!=6:return fail("every unit gets a slot")
	var melee_depth:float=0.0
	var ranged_depth:float=0.0
	var direction:Vector2=(target-Vector2(base.x-470.0,30.0)).normalized()
	for pair in pairs:
		var depth:float=-(pair[1]-target).dot(direction)
		if pair[0].soldier_data.unit_id=="archer":ranged_depth=maxf(ranged_depth,depth)
		else:melee_depth=maxf(melee_depth,depth)
	if ranged_depth<melee_depth-1.0:return fail("ranged units stand behind the melee line")
	game.order_formation_move(group,target)
	var slowest:float=INF
	for unit in group:slowest=minf(slowest,unit.speed)
	for unit in group:
		if absf(unit.speed_cap-slowest)>0.01:return fail("formation speed cap")
	# Rally point.
	game.resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
	game.population_cap=200
	game.placing_building=true
	game.pending_building="Barracks"
	var count:int=game.buildings.size()
	var site:Vector2=base+Vector2(300,200)
	for offset in [Vector2.ZERO,Vector2(0,90),Vector2(90,0),Vector2(-90,0),Vector2(0,-90)]:
		game.placing_building=true
		game.pending_building="Barracks"
		game.place_building(site+offset)
		if game.buildings.size()>count:break
	if game.buildings.size()==count:return fail("barracks placement")
	var barracks:Node2D=game.buildings[game.buildings.size()-1]
	barracks.is_complete=true
	game.begin_setting_rally_point(barracks)
	var rally:Vector2=barracks.position+Vector2(0,220)
	game.touch_tap(rally)
	if not barracks.has_rally:return fail("rally point set by a map tap")
	game.selected_building=barracks
	game.recruit_soldier()
	var recruit:Node2D=game.units[game.units.size()-1]
	if recruit.destination.distance_to(rally)>80.0:return fail("new units walk to the rally point (%s vs %s)" % [str(recruit.destination),str(rally)])
	print("Command tests: PASS")
	quit(0)
