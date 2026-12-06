extends SceneTree

func fail(message:String)->void:
	push_error("Scout test failed: "+message)
	quit(1)

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.resources={"wood":0,"food":200,"gold":0,"stone":0}
	game.population_cap=100
	var before:int=game.population
	var units_before:int=game.units.size()
	game.recruit_scout()
	if game.units.size()!=units_before+1:return fail("scout is recruited from the Town Center without gold")
	var scout:Node2D=game.units[game.units.size()-1]
	if scout.soldier_data.unit_id!="scout" or game.resources.food!=160 or game.population!=before+1:return fail("cost and population")
	if scout.speed<=game.units[0].speed or scout.detection_range<300.0:return fail("scouts are fast with wide vision")
	game.resources.food=10
	game.recruit_scout()
	if game.units.size()!=units_before+1:return fail("needs 40 food")
	print("Scout tests: PASS")
	quit(0)
