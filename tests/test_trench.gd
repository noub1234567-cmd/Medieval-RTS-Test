extends SceneTree

func fail(message:String)->void:
	push_error("Trench test failed: "+message)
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

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	var base:Vector2=game.grid_to_screen(Vector2i(20,20))
	if place(game,"Bridge",base)!=null:return fail("a Bridge must need a Trench")
	var trench:Node2D=place(game,"Trench",base)
	if trench==null:return fail("Trench placement")
	if place(game,"Trench",base+Vector2(10,0))!=null:return fail("Trenches must keep spacing")
	if not trench.is_passable() or game.is_route_point_blocked(base):return fail("Trench must not block pathing")
	var own:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(own)
	own.set_team(0)
	own.apply_soldier_data(game.SPEARMAN_DATA)
	game.units.append(own)
	own.position=base
	await create_timer(1.3).timeout
	if own.terrain_speed_multiplier!=0.5:return fail("Trench must slow units")
	if own.health!=own.max_health:return fail("Trench must not hurt its owner's units")
	var foe:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(foe)
	foe.set_team(1)
	foe.apply_soldier_data(game.SPEARMAN_DATA)
	game.units.append(foe)
	foe.position=base
	own.position=base+Vector2(400,0)
	await create_timer(1.3).timeout
	if foe.health>=foe.max_health:return fail("Trench must hurt enemy units")
	foe.position=base+Vector2(400,100)
	var bridge:Node2D=place(game,"Bridge",base)
	if bridge==null:return fail("Bridge placement over a Trench")
	own.position=base
	await create_timer(0.4).timeout
	if own.terrain_speed_multiplier!=1.0:return fail("extended Bridge must cancel the Trench")
	bridge.set_bridge_extended(false)
	await create_timer(0.4).timeout
	if own.terrain_speed_multiplier!=0.5:return fail("raised Bridge must restore the Trench")
	print("Trench tests: PASS")
	quit(0)
