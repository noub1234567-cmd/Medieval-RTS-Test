extends SceneTree

func fail(message:String)->void:
	push_error("Heavy Lancers test failed: "+message)
	quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team_id)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func clear_enemies(game:Node)->void:
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	clear_enemies(game)
	var base:Vector2=game.grid_to_screen(Vector2i(24,24))
	# Short approach: no charge.
	var cav:Node2D=make_unit(game,game.HEAVY_CAVALRY_DATA,0,base)
	var foe:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(60,0))
	foe.attack_damage=0
	foe.speed=0.0
	foe.max_health=100000
	foe.health=100000
	cav.target=foe
	var last:int=foe.health
	var hits:Array=[]
	for i in range(900):
		await process_frame
		if foe.health<last:hits.append(last-foe.health)
		last=foe.health
		if hits.size()>=2:break
	if game.tactic_manager.is_tactic_active("heavy_lancers_charge",0):return fail("a short approach must not count as a charge")
	if hits.size()<2:return fail("control cavalry must land hits (%d)"%hits.size())
	var normal_hit:int=int(hits[1])
	cav.target=null
	game.units.erase(cav)
	cav.queue_free()
	game.units.erase(foe)
	foe.queue_free()
	# Long straight run: charge.
	var rider:Node2D=make_unit(game,game.HEAVY_CAVALRY_DATA,0,base+Vector2(-50,300))
	var victim:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(500,300))
	victim.attack_damage=0
	victim.speed=0.0
	victim.max_health=100000
	victim.health=100000
	rider.target=victim
	last=victim.health
	hits=[]
	for i in range(900):
		await process_frame
		if victim.health<last:hits.append(last-victim.health)
		last=victim.health
		if hits.size()>=2:break
	if hits.size()<2:return fail("rider must land hits (%d)"%hits.size())
	if not game.tactic_manager.is_tactic_active("heavy_lancers_charge",0):return fail("a long straight run into an enemy must activate the tactic")
	if float(hits[0])<float(normal_hit)*1.3:return fail("first collision must be about +40%% (first %d, normal %d)"%[hits[0],normal_hit])
	if absf(float(hits[1])-float(normal_hit))>1.0:return fail("only the first collision is empowered (second %d, normal %d)"%[hits[1],normal_hit])
	if victim.slow_timer<=0.0 or absf(victim.slow_factor-0.8)>0.01:return fail("collided enemy must be slowed by 20%")
	print("Heavy Lancers tests: PASS")
	quit(0)
