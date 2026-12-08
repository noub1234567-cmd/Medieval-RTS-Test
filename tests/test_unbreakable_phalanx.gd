extends SceneTree

func fail(message:String)->void:
	push_error("Unbreakable Phalanx test failed: "+message)
	quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team_id)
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
	for existing in game.units.duplicate():
		if is_instance_valid(existing) and existing.team==1:
			game.units.erase(existing)
			existing.queue_free()
	var base:Vector2=game.grid_to_screen(Vector2i(24,24))
	var spear:Node2D=make_unit(game,game.SPEARMAN_DATA,0,base)
	var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,0,base+Vector2(30,0))
	var cav:Node2D=make_unit(game,game.LIGHT_CAVALRY_DATA,1,base+Vector2(900,0))
	var foot:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(900,60))
	cav.speed=0.0
	foot.speed=0.0
	# Only spearmen selected: cannot brace.
	game.selected.clear()
	game.selected.append(spear)
	await process_frame
	if game.phalanx_button.visible:return fail("button needs both spearmen and shield bearers")
	game.activate_unbreakable_phalanx()
	if game.tactic_manager.is_tactic_active("unbreakable_phalanx",0):return fail("must not start without a shield bearer")
	game.selected.clear()
	game.selected.append(spear)
	game.selected.append(shield)
	await process_frame
	if not game.phalanx_button.visible:return fail("button visible for spearmen + shield bearers")
	if absf(game.get_tactical_attack_damage_multiplier(spear,cav)-1.0)>0.001:return fail("no bonus before bracing")
	# Cavalry already on top of the formation: too late.
	cav.position=base+Vector2(60,0)
	game.activate_unbreakable_phalanx()
	if game.tactic_manager.is_tactic_active("unbreakable_phalanx",0):return fail("cannot brace after cavalry arrived")
	cav.position=base+Vector2(900,0)
	game.activate_unbreakable_phalanx()
	if not game.tactic_manager.is_tactic_active("unbreakable_phalanx",0):return fail("brace before the charge must start the tactic")
	if absf(game.get_tactical_attack_damage_multiplier(spear,cav)-1.5)>0.001:return fail("spearmen +50% against cavalry")
	if absf(game.get_tactical_attack_damage_multiplier(spear,foot)-1.0)>0.001:return fail("no bonus against infantry")
	if absf(game.get_tactical_attack_damage_multiplier(shield,cav)-1.0)>0.001:return fail("shield bearers get no damage bonus")
	if not spear.hold_position or not shield.hold_position:return fail("braced units hold position")
	game.tactic_manager.process(11.0)
	await process_frame
	if spear.hold_position or shield.hold_position:return fail("hold released when the tactic ends")
	if absf(game.get_tactical_attack_damage_multiplier(spear,cav)-1.0)>0.001:return fail("bonus ends with the tactic")
	print("Unbreakable Phalanx tests: PASS")
	quit(0)
