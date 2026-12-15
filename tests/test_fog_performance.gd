extends SceneTree

# Regression tests for the fog-of-war performance work:
# 1. Reveal/reset semantics are unchanged (visible drops back to explored,
#    explored memory survives, disabling fills everything as visible).
# 2. The world mesh actually rebuilds when vision changes - the previous
#    snapshot was an alias of the live packed array (packed arrays share their
#    buffer on plain assignment in Godot 4.3), so `previous!=state` never
#    fired and the fog mesh froze after its first build.
# 3. The mesh is reused when nothing changed (the intended optimization).
# 4. Per-team independence survives perspective switches (fog follows the
#    active perspective without touching the other team's data).
# 5. Benchmark-style tripwire: updating fog with 120 spread-out units must
#    stay far below the pre-optimization cost (measured ~45 ms locally before
#    the fix, ~13 ms after; budget 40 ms gives CI hardware headroom).

func fail(message:String)->void:
	push_error("Fog performance test failed: "+message)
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
	fog.set_enabled(true)

	# 1. Reveal + reset semantics.
	var spot:Vector2=game.grid_to_screen(Vector2i(60,60))
	var idx:int=fog.cell_index(fog.world_cell(spot))
	fog.update_fog()
	if int(fog.state[idx])!=0:return fail("fresh far cell starts hidden")
	var scout:Node2D=make(game,0,game.SCOUT_DATA,spot)
	fog.update_fog()
	if int(fog.state[idx])!=2:return fail("scout reveals its cell")
	if int(fog.explored[idx])!=1:return fail("revealed cell is remembered as explored")
	# 3. Mesh reuse while nothing changed.
	var stable_mesh:Mesh=fog.mesh
	fog.update_fog()
	if fog.mesh!=stable_mesh:return fail("mesh must be reused while vision is unchanged")
	# Scout leaves: the cell drops back to explored and the mesh rebuilds.
	scout.position=game.grid_to_screen(Vector2i(2,2))
	fog.update_fog()
	if int(fog.state[idx])!=1:return fail("cell drops back to explored after the scout leaves")
	if int(fog.explored[idx])!=1:return fail("explored flag survives the reset")
	if fog.mesh==stable_mesh:return fail("mesh must rebuild when vision changes (frozen-mesh regression)")

	# 2. Disable / enable cycle.
	fog.set_enabled(false)
	if fog.mesh!=null:return fail("disabling releases the fog mesh")
	if int(fog.state[idx])!=2:return fail("disabling fills the state with visible")
	fog.set_enabled(true)
	if fog.mesh==null or fog.mesh.get_surface_count()==0:return fail("re-enabling rebuilds the mesh")
	if int(fog.state[idx])!=1:return fail("re-enabling restores explored (not visible) for the old scout cell")

	# 4. Per-team independence across perspective switches.
	var team1_spot:Vector2=game.grid_to_screen(Vector2i(100,100))
	var idx1:int=fog.cell_index(fog.world_cell(team1_spot))
	make(game,1,game.SCOUT_DATA,team1_spot)
	fog.set_perspective(1)
	fog.update_fog()
	if int(fog.state1[idx1])!=2:return fail("team 1 vision is computed from its own units")
	fog.set_perspective(0)
	fog.update_fog()
	if int(fog.state0[idx1])!=0:return fail("team 1 vision must not leak into team 0 state")
	if int(fog.state1[idx1])!=2:return fail("team 1 state survives the perspective switch")

	# 5. Performance tripwire: 120 heavy infantry spread across the map.
	var data:Resource=game.HEAVY_INFANTRY_DATA
	var rng:=RandomNumberGenerator.new()
	rng.seed=7
	for i in 120:
		var unit:Node2D=make(game,i%2,data,game.grid_to_screen(Vector2i(2+i%116,2+(i/116)%116)))
	fog.update_fog()
	for j in range(game.units.size()-120,game.units.size()):
		game.units[j].position+=Vector2(rng.randf_range(-40.0,40.0),rng.randf_range(-20.0,20.0))
	var t:int=Time.get_ticks_usec()
	fog.timer=0.0
	fog.update_fog()
	var ms:float=(Time.get_ticks_usec()-t)/1000.0
	if ms>40.0:return fail("fog update with 120 spread units took %.1f ms (budget 40 ms)" % ms)

	print("Fog performance tests: PASS (120-unit update %.1f ms)" % ms)
	quit(0)
