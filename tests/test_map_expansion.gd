extends SceneTree

# E2 (phase 17): the battlefield grew to 120x120 (nine times the area). This
# test pins the structural facts every other system relies on: the grid size,
# bounds and point symmetry of deposits and landmarks, deterministic tile
# coloring, the decoration cap, and neutral landmark spawning.

func fail(message:String)->void:
	push_error("Map expansion test failed: "+message)
	quit(1)

func mirrored(cell:Vector2i)->Vector2i:
	return Vector2i(119-cell.x,119-cell.y)

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	if game.GRID!=Vector2i(120,120):return fail("grid must be 120x120")
	if game.LEGACY_MAP_GRID!=Vector2i(40,40):return fail("legacy reference grid is recorded")
	# Every deposit stays inside the map and the expanded ring is a perfect
	# mirrored pair set (same type and amount on both sides).
	var deposits:Array=game.resource_deposits_for_seed(0)
	if deposits.size()<20:return fail("the expanded map must add outer-ring deposits")
	var by_cell:Dictionary={}
	for deposit in deposits:
		var cell:Vector2i=deposit["cell"]
		if cell.x<0 or cell.y<0 or cell.x>=120 or cell.y>=120:return fail("deposit %s outside the map"%str(cell))
		by_cell[cell]=deposit
	for deposit in game.expanded_map_deposits():
		var cell:Vector2i=deposit["cell"]
		var mirror:Vector2i=mirrored(cell)
		if not by_cell.has(mirror):return fail("expanded deposit %s has no mirrored twin"%str(cell))
		if str(by_cell[mirror]["type"])!=str(deposit["type"]):return fail("mirrored deposits must share the resource type")
		if int(by_cell[mirror]["amount"])!=int(deposit["amount"]):return fail("mirrored deposits must share the amount")
	# Landmarks: six neutral capturables in mirrored pairs, actually spawned.
	if game.landmarks.size()!=6:return fail("six landmarks must spawn")
	var shrines:=0
	var ruins:=0
	for landmark in game.landmarks:
		if int(landmark.get("team"))!=-1:return fail("landmarks start neutral")
		if str(landmark.get("landmark_kind"))=="Shrine":shrines+=1
		elif str(landmark.get("landmark_kind"))=="Ruin":ruins+=1
		else:return fail("unknown landmark kind")
	if shrines!=2 or ruins!=4:return fail("layout is two Shrines and four Ruins")
	var kinds_seen:Dictionary={}
	for entry in game.LANDMARK_LAYOUT:
		var cell:Vector2i=entry["cell"]
		if cell.x<0 or cell.y<0 or cell.x>=120 or cell.y>=120:return fail("landmark %s outside the map"%str(cell))
		kinds_seen[str(cell)]=str(entry["kind"])
	for entry in game.LANDMARK_LAYOUT:
		var mirror:Vector2i=mirrored(entry["cell"])
		if not kinds_seen.has(str(mirror)) or kinds_seen[str(mirror)]!=str(entry["kind"]):
			return fail("landmark pairs must be mirrored with the same kind")
	# Tile coloring is deterministic and reflects terrain kinds.
	var grass_cell:=Vector2i(11,20)
	var kind_a:String=game.terrain_kind_for_cell(grass_cell.x,grass_cell.y)
	var kind_b:String=game.terrain_kind_for_cell(grass_cell.x,grass_cell.y)
	if kind_a!=kind_b:return fail("terrain kinds are deterministic")
	var found_forest:=false
	var found_mud:=false
	var found_high:=false
	for x in range(0,120,5):
		for y in range(0,120,5):
			var kind:String=game.terrain_kind_for_cell(x,y)
			if kind=="forest":found_forest=true
			elif kind=="mud":found_mud=true
			elif kind=="high_ground":found_high=true
	if not found_forest or not found_mud or not found_high:return fail("expanded map must contain forest, mud and high ground")
	# Decorations: the original patches always exist and the forest roll is capped.
	if game.tree_positions.size()<9:return fail("the classic woodland patches survive")
	if game.tree_positions.size()>9+380:return fail("forest decorations respect the cap")
	# The inverse isometric lookup round-trips through grid_to_screen.
	for sample in [Vector2i(11,11),Vector2i(28,28),Vector2i(45,75),Vector2i(60,60),Vector2i(100,100)]:
		if game.terrain_kind_at_pos(game.grid_to_screen(sample))!=game.terrain_kind_for_cell(sample.x,sample.y):
			return fail("terrain lookup must round-trip for %s"%str(sample))
	print("Map expansion tests: PASS")
	quit(0)
