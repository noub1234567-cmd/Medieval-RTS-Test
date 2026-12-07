extends SceneTree

func fail(message:String)->void:
	push_error("Fog test failed: "+message)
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
	game.player_auto_attack=false
	var fog:Node2D=game.fog
	if fog==null:return fail("fog exists")
	var far:Vector2=game.grid_to_screen(Vector2i(37,2))
	var foe:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,far)
	foe.attack_damage=0
	foe.speed=0.0
	fog.update_fog()
	if foe.visible:return fail("enemies in unexplored cells must be hidden")
	if fog.is_explored_at(far):return fail("far cell is unexplored")
	# A scout reveals the area and the enemy appears.
	var scout:Node2D=make(game,0,game.SCOUT_DATA,far+Vector2(-120,0))
	fog.update_fog()
	if not foe.visible:return fail("a scout must reveal enemies near it")
	if not fog.is_visible_at(far):return fail("cell near the scout is visible")
	# The scout leaves: the area stays explored but enemy units there are hidden again.
	scout.position=game.grid_to_screen(Vector2i(2,37))
	fog.update_fog()
	if not fog.is_explored_at(far):return fail("explored cells are remembered")
	if foe.visible:return fail("enemy units hide again outside current vision")
	# The player's own base is visible from the start.
	for structure in game.buildings:
		if structure.building_type=="Town Center" and not fog.is_visible_at(structure.position):return fail("own buildings reveal their surroundings")
	# Toggle off shows everything.
	fog.set_enabled(false)
	if not foe.visible:return fail("fog off shows enemies")
	fog.set_enabled(true)
	# Enemy traps keep their own camouflage rules.
	print("Fog tests: PASS")
	quit(0)
