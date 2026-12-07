extends SceneTree

func fail(message:String)->void:
	push_error("Auto-attack test failed: "+message)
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
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()
	var base:Vector2=game.grid_to_screen(Vector2i(20,20))
	var spear:Node2D=make(game,0,game.SPEARMAN_DATA,base)
	var foe:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,base+Vector2(150,0))
	foe.attack_damage=0
	foe.speed=0.0
	await create_timer(2.5).timeout
	if foe.health>=foe.max_health:return fail("an idle soldier must attack an enemy inside its detection range")
	# Switched off: no engagement.
	game.player_auto_attack=false
	var calm:Node2D=make(game,0,game.SPEARMAN_DATA,base+Vector2(0,600))
	var dummy:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,calm.position+Vector2(120,0))
	dummy.attack_damage=0
	dummy.speed=0.0
	await create_timer(2.0).timeout
	if dummy.health<dummy.max_health:return fail("auto-attack OFF must be respected")
	game.player_auto_attack=true
	# Units given a move order keep walking instead of stopping to fight.
	var marcher:Node2D=make(game,0,game.SPEARMAN_DATA,base+Vector2(-600,0))
	var bystander:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,marcher.position+Vector2(0,150))
	bystander.attack_damage=0
	bystander.speed=0.0
	marcher.move_to(marcher.position+Vector2(-300,0),false)
	await create_timer(0.8).timeout
	if marcher.target!=null:return fail("a marching unit must not be diverted")
	# Medics and scouts never auto-attack.
	var scout:Node2D=make(game,0,game.SCOUT_DATA,base+Vector2(600,0))
	var scout_foe:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,scout.position+Vector2(100,0))
	scout_foe.attack_damage=0
	scout_foe.speed=0.0
	await create_timer(2.0).timeout
	if scout_foe.health<scout_foe.max_health:return fail("scouts must not auto-attack")
	print("Auto-attack tests: PASS")
	quit(0)
