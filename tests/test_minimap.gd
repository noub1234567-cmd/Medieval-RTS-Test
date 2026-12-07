extends SceneTree

func fail(message:String)->void:
	push_error("Minimap test failed: "+message)
	quit(1)

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var minimap:Control=game.minimap
	if minimap==null:return fail("minimap exists")
	# Map corners land inside the minimap rectangle.
	for cell in [Vector2i(0,0),Vector2i(game.GRID.x-1,0),Vector2i(0,game.GRID.y-1),Vector2i(game.GRID.x-1,game.GRID.y-1)]:
		var point:Vector2=minimap.world_to_minimap(game.grid_to_screen(cell))
		if not Rect2(Vector2.ZERO,minimap.MAP_SIZE).grow(1.0).has_point(point):return fail("cell %s maps outside the minimap: %s" % [str(cell),str(point)])
	# Round trip.
	var world:Vector2=game.grid_to_screen(Vector2i(12,25))
	if minimap.minimap_to_world(minimap.world_to_minimap(world)).distance_to(world)>0.01:return fail("coordinate round trip")
	# Clicking recentres the camera on that world point.
	var click:InputEventMouseButton=InputEventMouseButton.new()
	click.button_index=MOUSE_BUTTON_LEFT
	click.pressed=true
	click.position=minimap.world_to_minimap(world)
	minimap._gui_input(click)
	var screen_point:Vector2=world*game.zoom_level+game.camera_offset
	var center:Vector2=root.get_visible_rect().size*0.5
	if screen_point.distance_to(center)>1.0:return fail("click must centre the camera (%s vs %s)" % [str(screen_point),str(center)])
	if not game.is_screen_over_placement_controls(minimap.get_global_rect().get_center()):return fail("map taps must not pass through the minimap")
	minimap.queue_redraw()
	await process_frame
	await process_frame
	print("Minimap tests: PASS")
	quit(0)
