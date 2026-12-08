extends SceneTree

func fail(message:String)->void:
        push_error("Vanguard Perimeter Hold test failed: "+message)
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
        var center:Vector2=game.map_center()
        var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,0,center+Vector2(-20,0))
        var spear:Node2D=make_unit(game,game.SPEARMAN_DATA,0,center+Vector2(20,0))
        var archer:Node2D=make_unit(game,game.ARCHER_DATA,0,center+Vector2(0,30))
        var enemy:Node2D=make_unit(game,game.HEAVY_INFANTRY_DATA,1,center+Vector2(520,0))
        enemy.speed=0.0
        enemy.attack_damage=0
        # Holding a point far from the middle of the map never progresses.
        for unit in [shield,spear,archer]:
                unit.speed=0.0
                unit.hold_position=true
        for unit in [shield,spear,archer]:
                unit.position+=Vector2(700,0)
        enemy.position=center+Vector2(700+110,0)
        await create_timer(1.2).timeout
        if game.tactic_manager.is_tactic_active("vanguard_perimeter_hold",0):return fail("points outside the mid-map area never trigger")
        # Move the hold to the middle of the map with the enemy pressing the line.
        shield.position=center+Vector2(-20,0)
        spear.position=center+Vector2(20,0)
        archer.position=center+Vector2(0,30)
        enemy.position=center+Vector2(110,0)
        await create_timer(6.0).timeout
        if game.tactic_manager.is_tactic_active("vanguard_perimeter_hold",0):return fail("the hold needs 12 seconds under combat")
        await create_timer(7.0).timeout
        if not game.tactic_manager.is_tactic_active("vanguard_perimeter_hold",0):return fail("12s of holding under combat triggers the tactic")
        for unit in [shield,spear,archer]:
                if game.tactic_manager.get_active_tactic_for_unit(unit)!="vanguard_perimeter_hold":return fail("all holders participate")
                var reduction:float=float(unit.modifier_manager.get_final_stat("damage_reduction"))
                if absf(reduction-0.20)>0.001:return fail("holders gain +20% damage reduction (got %f)"%reduction)
        archer.health=50
        await create_timer(2.4).timeout
        if int(archer.health)<=50:return fail("holders regenerate health slowly while the tactic is active")
        var health_before:int=int(archer.health)
        game.tactic_manager.process(11.0)
        await process_frame
        if game.tactic_manager.is_tactic_active("vanguard_perimeter_hold",0):return fail("tactic expires after 10s")
        await create_timer(2.4).timeout
        if int(archer.health)!=health_before:return fail("regeneration stops when the tactic ends")
        print("Vanguard Perimeter Hold tests: PASS")
        quit(0)
