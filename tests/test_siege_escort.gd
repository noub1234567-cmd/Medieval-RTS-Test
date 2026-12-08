extends SceneTree

func fail(message:String)->void:
        push_error("Siege Escort test failed: "+message)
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
        var catapult:Node2D=make_unit(game,game.CATAPULT_DATA,0,base)
        var spear:Node2D=make_unit(game,game.SPEARMAN_DATA,0,base+Vector2(40,0))
        var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,0,base+Vector2(80,0))
        var enemy:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,base+Vector2(420,0))
        enemy.speed=0.0
        enemy.attack_damage=0
        game.selected.clear()
        game.selected.append(catapult)
        await process_frame
        if game.siege_escort_button.visible:return fail("button needs a siege engine, spearmen and shield bearers")
        game.selected.append(spear)
        game.selected.append(shield)
        await process_frame
        if not game.siege_escort_button.visible:return fail("button visible for siege + spearmen + shields")
        # The siege engine is not advancing toward a hostile target yet.
        game.activate_siege_escort()
        if game.tactic_manager.is_tactic_active("siege_escort",0):return fail("the siege engine must advance toward a hostile target first")
        catapult.attack_target(enemy)
        await process_frame
        var base_speed:float=float(catapult.speed)
        game.activate_siege_escort()
        if not game.tactic_manager.is_tactic_active("siege_escort",0):return fail("the escort forms around an advancing siege engine")
        if game.tactic_manager.get_active_tactic_for_unit(catapult)!="siege_escort":return fail("the siege engine participates")
        if game.tactic_manager.get_active_tactic_for_unit(spear)!="siege_escort":return fail("spearmen participate")
        if game.tactic_manager.get_active_tactic_for_unit(shield)!="siege_escort":return fail("shield bearers participate")
        if game.siege_escort_slots.size()!=2:return fail("two escorts receive ring slots")
        if absf(float(catapult.speed)-base_speed*1.15)>0.5:return fail("siege engine gains +15% speed")
        if absf(float(catapult.modifier_manager.get_final_stat("damage_reduction"))-0.25)>0.001:return fail("siege engine gains +25% damage reduction")
        game.tactic_manager.process(11.0)
        await process_frame
        if game.tactic_manager.is_tactic_active("siege_escort",0):return fail("tactic expires after 10s")
        if not game.siege_escort_slots.is_empty():return fail("escort slots are cleared when the tactic ends")
        if absf(float(catapult.speed)-base_speed)>0.5:return fail("siege speed is restored after expiry")
        print("Siege Escort tests: PASS")
        quit(0)
