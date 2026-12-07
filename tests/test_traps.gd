extends SceneTree

func fail(message:String)->void:
	push_error("Trap test failed: "+message)
	quit(1)

func place(game:Node,type:String,pos:Vector2)->Node2D:
	game.placing_building=true
	game.pending_building=type
	game.resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
	var count:int=game.buildings.size()
	game.place_building(pos)
	if game.buildings.size()==count:return null
	var structure:Node2D=game.buildings[game.buildings.size()-1]
	structure.is_complete=true
	return structure

func place_anywhere(game:Node,type:String,origin:Vector2)->Node2D:
	for offset in [Vector2(0,300),Vector2(-300,0),Vector2(0,-300),Vector2(300,300),Vector2(-300,-300),Vector2(-300,300),Vector2(300,-300),Vector2(-500,0)]:
		var structure:Node2D=place(game,type,origin+offset)
		if structure!=null:return structure
	return null

func make_unit(game:Node,team:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team)
	unit.apply_soldier_data(game.SPEARMAN_DATA)
	game.units.append(unit)
	unit.position=pos
	return unit

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	var base:Vector2=game.grid_to_screen(Vector2i(20,20))
	var spike:Node2D=place(game,"Spike Trap",base)
	var pit:Node2D=place(game,"Pit Trap",base+Vector2(200,0))
	if spike==null or pit==null:return fail("trap placement")
	if place(game,"Pit Trap",base+Vector2(10,0))!=null:return fail("traps keep spacing")
	if not spike.is_passable() or game.is_route_point_blocked(base):return fail("traps must not block pathing")
	if not spike.visible:return fail("owner sees own traps")
	# Own units never trigger own traps.
	var own:Node2D=make_unit(game,0,base)
	await create_timer(0.4).timeout
	if not is_instance_valid(spike) or own.health!=own.max_health:return fail("own units must not trigger own traps")
	own.position=base+Vector2(900,0)
	# Enemy unit triggers the spike trap once.
	var foe:Node2D=make_unit(game,1,base)
	await create_timer(0.4).timeout
	if foe.health>=foe.max_health:return fail("spike trap must damage enemies")
	if is_instance_valid(spike) and spike.health>0:return fail("spike trap is consumed")
	# Pit trap also immobilises.
	var foe2:Node2D=make_unit(game,1,base+Vector2(200,0))
	await create_timer(0.4).timeout
	if foe2.stunned_timer<=0.0:return fail("pit trap must immobilise")
	foe.position=base+Vector2(900,300)
	foe2.position=base+Vector2(900,400)
	# Camouflage: traps owned by the enemy are hidden until detected.
	var hidden:Node2D=place_anywhere(game,"Spike Trap",base)
	if hidden==null:return fail("hidden trap placement")
	hidden.team=1
	await create_timer(0.3).timeout
	if hidden.visible:return fail("enemy traps must be hidden")
	var tower:Node2D=place(game,"Watchtower",hidden.position+Vector2(0,100))
	if tower==null:return fail("watchtower placement")
	await create_timer(0.3).timeout
	if not hidden.visible:return fail("a tower must reveal nearby enemy traps")
	# Revealed enemy traps are avoided by the player's pathfinding.
	var lane_start:Vector2=game.grid_to_screen(Vector2i(10,30))
	var lane_end:Vector2=game.grid_to_screen(Vector2i(16,30))
	var lane_mid:Vector2=(lane_start+lane_end)/2.0
	var snare:Node2D=place_anywhere(game,"Spike Trap",lane_mid)
	if snare==null:return fail("snare placement")
	snare.team=1
	snare.position=game.grid_to_screen(Vector2i(13,30))
	var walker:Node2D=make_unit(game,0,lane_start)
	walker.attack_damage=0
	var direct:PackedVector2Array=game.find_path_basic(lane_start,lane_end,walker)
	var passes_close:=false
	for point in direct:
		if point.distance_to(snare.position)<game.TRAP_AVOID_RADIUS:passes_close=true
	if not passes_close:return fail("test lane must run over the trap when it is hidden")
	snare.trap_revealed=true
	game.blocked_cell_cache_frame=-1
	var detour:PackedVector2Array=game.find_path_basic(lane_start,lane_end,walker)
	for point in detour:
		if point.distance_to(snare.position)<24.0:return fail("routes must avoid a revealed trap")
	if detour.size()<2:return fail("a detour route exists")
	print("Trap tests: PASS")
	quit(0)
