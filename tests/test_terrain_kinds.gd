extends SceneTree

# E2 (phase 17): interactive terrain behavior. Mud slows movement, high ground
# extends ranged attack range, forests conceal stationary units from idle
# acquisition, the home zones stay clean grass, and every rule is perfectly
# mirrored for both teams.

func fail(message:String)->void:
	push_error("Terrain kinds test failed: "+message)
	quit(1)

func make(game:Node,team:int,data:Resource,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func find_cell(game:Node,kind:String)->Vector2i:
	for x in range(0,120):
		for y in range(0,120):
			if game.terrain_kind_for_cell(x,y)==kind:return Vector2i(x,y)
	return Vector2i(-1,-1)

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	# 1. Fairness: kinds are computed through the 180-degree point symmetry.
	for i in range(200):
		var x:int=(i*17)%120
		var y:int=(i*29)%120
		var mirror:Vector2i=Vector2i(119-x,119-y)
		if game.terrain_kind_for_cell(x,y)!=game.terrain_kind_for_cell(mirror.x,mirror.y):
			return fail("terrain must stay mirrored for (%d,%d)"%[x,y])
	# 2. Home safety: both starting areas are always plain grass.
	for home in game.HOME_SAFE_CELLS:
		for offset in [Vector2i(0,0),Vector2i(9,0),Vector2i(0,9),Vector2i(-9,-9),Vector2i(9,9)]:
			var cell:Vector2i=home+offset
			if game.terrain_kind_for_cell(cell.x,cell.y)!="grass":
				return fail("home zones must stay grass at %s"%str(cell))
	# 3. Mud: movement ground factor drops on mud tiles.
	var mud:Vector2i=find_cell(game,"mud")
	if mud.x<0:return fail("a mud tile must exist")
	if game.terrain_speed_factor_at(game.grid_to_screen(mud))!=game.TERRAIN_MUD_SPEED_FACTOR:
		return fail("mud must reduce the movement ground factor")
	if game.terrain_speed_factor_at(game.grid_to_screen(Vector2i(11,20)))!=1.0:
		return fail("grass keeps the movement factor at 1.0")
	var mud_runner:Node2D=make(game,0,game.LIGHT_INFANTRY_DATA,game.grid_to_screen(mud)+Vector2(4,4))
	if absf(mud_runner.terrain_ground_factor()-game.TERRAIN_MUD_SPEED_FACTOR)>0.001:
		return fail("units standing on mud report the mud factor")
	# 4. High ground: ranged units gain +12% attack range there, melee never does.
	var high:Vector2i=find_cell(game,"high_ground")
	if high.x<0:return fail("a high-ground tile must exist")
	var high_archer:Node2D=make(game,0,game.ARCHER_DATA,game.grid_to_screen(high)+Vector2(4,4))
	var base_range:float=float(high_archer.attack_range)
	if absf(high_archer.effective_attack_range()-base_range*1.12)>0.01:
		return fail("high ground grants ranged units +12% range")
	var grass_archer:Node2D=make(game,0,game.ARCHER_DATA,game.grid_to_screen(Vector2i(11,20)))
	if absf(grass_archer.effective_attack_range()-float(grass_archer.attack_range))>0.01:
		return fail("grass keeps the base ranged range")
	var high_melee:Node2D=make(game,0,game.HEAVY_INFANTRY_DATA,high_archer.position)
	if absf(high_melee.effective_attack_range()-float(high_melee.attack_range))>0.01:
		return fail("melee units gain nothing from high ground")
	# 5. Forest concealment: only stationary units hide, and only in forests.
	var forest:Vector2i=find_cell(game,"forest")
	if forest.x<0:return fail("a forest tile must exist")
	var hidden:Node2D=make(game,1,game.ARCHER_DATA,game.grid_to_screen(forest)+Vector2(4,4))
	hidden.moving=false
	if not hidden.is_concealed():return fail("a stationary unit in a forest is concealed")
	hidden.moving=true
	if hidden.is_concealed():return fail("a marching unit loses concealment")
	hidden.moving=false
	hidden.position=game.grid_to_screen(Vector2i(11,20))
	if hidden.is_concealed():return fail("grass never conceals")
	# 6. Idle acquisition respects concealment: a distant concealed enemy is
	# ignored while the same enemy on grass is acquired.
	var watcher:Node2D=make(game,0,game.ARCHER_DATA,game.grid_to_screen(Vector2i(11,20)))
	hidden.position=watcher.position+Vector2(700.0,0.0)
	var terrain_kind:String=game.terrain_kind_at_pos(hidden.position)
	if terrain_kind!="grass":
		# Park the watcher on a spot whose +700px east neighbour is grass.
		var moved:=false
		for x in range(20,100,4):
			var probe:Vector2=game.grid_to_screen(Vector2i(x,60))
			if game.terrain_kind_at_pos(probe)=="grass" and game.terrain_kind_at_pos(probe+Vector2(700.0,0.0))=="grass":
				watcher.position=probe
				hidden.position=probe+Vector2(700.0,0.0)
				moved=true
				break
		if not moved:return fail("a grass vantage point with grass 700px east must exist")
	hidden.moving=false
	game.player_auto_attack=true
	watcher.auto_acquire_enemy()
	if watcher.target!=null:
		return fail("a distant concealed enemy must not be auto-acquired")
	hidden.position=watcher.position+Vector2(90.0,0.0)
	watcher.target=null
	watcher.auto_acquire_enemy()
	if watcher.target==null:
		return fail("a close enemy is acquired even inside a forest")
	print("Terrain kinds tests: PASS")
	quit(0)
