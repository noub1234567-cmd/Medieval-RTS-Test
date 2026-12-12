extends SceneTree

func fail(message:String)->void:
        push_error("Enemy orders test failed: "+message)
        quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
        var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
        game.add_child(unit)
        unit.set_team(team_id)
        unit.apply_soldier_data(data)
        game.units.append(unit)
        unit.position=pos
        return unit

func new_game()->Node:
        var game:Node=load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        game.enemy_enabled=true
        game.enemy_ai_timer=-100000.0
        game.enemy_attack_timer=-100000.0
        game.player_auto_attack=false
        for existing in game.units.duplicate():
                if is_instance_valid(existing) and existing.team==1:
                        game.units.erase(existing)
                        existing.queue_free()
        return game

func pin(unit:Node2D)->void:
        unit.speed=0.0
        unit.max_health=100000
        unit.health=100000
        unit.attack_damage=0

func _initialize()->void:
        var origin:Vector2
        # --- Unbreakable Phalanx: player cavalry approach enemy spearmen and shield bearers.
        var game:Node=await new_game()
        origin=game.grid_to_screen(Vector2i(24,24))
        var spear:Node2D=make_unit(game,game.SPEARMAN_DATA,1,origin)
        var shield:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(30,0))
        var rider:Node2D=make_unit(game,game.LIGHT_CAVALRY_DATA,0,origin+Vector2(300,0))
        pin(rider)
        await create_timer(1.5).timeout
        if not game.tactic_manager.is_tactic_active("unbreakable_phalanx",1):return fail("approaching cavalry should make the AI brace a Phalanx")
        if game.tactic_manager.is_tactic_active("unbreakable_phalanx",0):return fail("the player's side must not be braced")
        if not spear.hold_position or not shield.hold_position:return fail("braced units hold position")
        game.queue_free()
        await process_frame
        # Too late: cavalry already on top of the formation -> no brace.
        game=await new_game()
        origin=game.grid_to_screen(Vector2i(24,24))
        make_unit(game,game.SPEARMAN_DATA,1,origin)
        make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(30,0))
        pin(make_unit(game,game.LIGHT_CAVALRY_DATA,0,origin+Vector2(80,0)))
        await create_timer(1.5).timeout
        if game.tactic_manager.is_tactic_active("unbreakable_phalanx",1):return fail("no brace when cavalry are already on the formation")
        game.queue_free()
        await process_frame
        # --- Fighting Retreat: outnumbered archers fall back behind their shield bearers.
        game=await new_game()
        origin=game.grid_to_screen(Vector2i(24,24))
        var archers:Array=[]
        for i in range(2):
                archers.append(make_unit(game,game.ARCHER_DATA,1,origin+Vector2(float(i)*20.0,0)))
        var guard:Node2D=make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(0,30))
        for i in range(5):
                pin(make_unit(game,game.SPEARMAN_DATA,0,origin+Vector2(150,float(i)*16.0)))
        await create_timer(1.5).timeout
        if not game.tactic_manager.is_tactic_active("fighting_retreat",1):return fail("outnumbered archers+shield should start Fighting Retreat")
        if not guard.hold_position:return fail("the shield bearer holds the rear guard")
        game.queue_free()
        await process_frame
        # No retreat when the group is not in combat.
        game=await new_game()
        origin=game.grid_to_screen(Vector2i(24,24))
        for i in range(2):
                make_unit(game,game.ARCHER_DATA,1,origin+Vector2(float(i)*20.0,0))
        make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(0,30))
        await create_timer(1.5).timeout
        if game.tactic_manager.is_tactic_active("fighting_retreat",1):return fail("no retreat without combat")
        game.queue_free()
        await process_frame
        # --- Volley Focus: six archers coordinate a volley on a distant player unit.
        game=await new_game()
                # E2 (phase 17): the scenario lives inside the legacy grass battlefield
        # (the outer ring carries interactive terrain that shifts volley
        # assembly geometry).
        origin=game.grid_to_screen(Vector2i(36,32))
        var volley_archers:Array=[]
        for i in range(6):
                var a:Node2D=make_unit(game,game.ARCHER_DATA,1,origin+Vector2(float(i%3)*30.0,float(i/3)*30.0))
                volley_archers.append(a)
        var victim:Node2D=make_unit(game,game.SPEARMAN_DATA,0,origin+Vector2(-500,0))
        pin(victim)
        var fired:=false
        for step in range(80):
                await create_timer(0.5).timeout
                if game.enemy_orders.volley.size()>0 and str(game.enemy_orders.volley.get("phase",""))=="fired":
                        fired=true
                        break
        if not fired:return fail("six enemy archers should coordinate a Volley Focus")
        for a in volley_archers:
                if not is_instance_valid(a) or a.team!=1:return fail("volley archers stay enemy units")
        # The opening volley is only the first shot: the formation must sustain
        # fire while the target is still alive inside range, not stop after it.
        var sustained:=false
        for step in range(10):
                await create_timer(0.5).timeout
                if str(game.enemy_orders.volley.get("phase",""))=="sustained":
                        sustained=true
                        break
        if not sustained:return fail("the volley should sustain fire after the opening shot")
        for step in range(5):
                await create_timer(0.5).timeout
                var v:Dictionary=game.enemy_orders.volley
                if v.is_empty() or str(v.get("phase",""))!="sustained":return fail("sustained fire must continue while the target is alive inside range")
        for a in volley_archers:
                if not is_instance_valid(a) or not bool(a.volley_focus_managed):return fail("sustained archers stay managed by the formation")
        if float(victim.health)>=100000.0:return fail("sustained volleys keep firing arrows at the target")
        game.queue_free()
        await process_frame
        # --- Volley Focus sustains fire until every enemy inside range is wiped out.
        game=await new_game()
                # E2 (phase 17): the scenario lives inside the legacy grass battlefield
        # (the outer ring carries interactive terrain that shifts volley
        # assembly geometry).
        origin=game.grid_to_screen(Vector2i(36,32))
        var wipe_archers:Array=[]
        for i in range(6):
                wipe_archers.append(make_unit(game,game.ARCHER_DATA,1,origin+Vector2(float(i%3)*30.0,float(i/3)*30.0)))
        var wipe_squad:Array=[]
        for i in range(2):
                var s:Node2D=make_unit(game,game.SPEARMAN_DATA,0,origin+Vector2(-500.0-float(i)*20.0,0))
                s.speed=0.0
                s.attack_damage=0
                s.max_health=30
                s.health=30
                wipe_squad.append(s)
        var wipe_fired:=false
        for step in range(80):
                await create_timer(0.5).timeout
                if game.enemy_orders.volley.size()>0 and str(game.enemy_orders.volley.get("phase",""))=="fired":
                        wipe_fired=true
                        break
        if not wipe_fired:return fail("the wipe squad should still coordinate an opening Volley Focus")
        var wipe_cleared:=false
        for step in range(40):
                await create_timer(0.5).timeout
                if game.enemy_orders.volley.is_empty():
                        wipe_cleared=true
                        break
        if not wipe_cleared:return fail("the formation should keep firing until the range is clear, then release the archers")
        for s in wipe_squad:
                if is_instance_valid(s) and float(s.health)>0.0:return fail("sustained fire must wipe out every enemy inside range")
        for a in wipe_archers:
                if not is_instance_valid(a) or bool(a.volley_focus_managed) or int(a.formation_group_id)!=-1:
                        return fail("surviving archers are released once the range is clear")
        game.queue_free()
        await process_frame
        # --- The formation dissolves as soon as fewer than 6 soldiers remain.
        game=await new_game()
                # E2 (phase 17): the scenario lives inside the legacy grass battlefield
        # (the outer ring carries interactive terrain that shifts volley
        # assembly geometry).
        origin=game.grid_to_screen(Vector2i(36,32))
        var short_archers:Array=[]
        for i in range(6):
                short_archers.append(make_unit(game,game.ARCHER_DATA,1,origin+Vector2(float(i%3)*30.0,float(i/3)*30.0)))
        pin(make_unit(game,game.SPEARMAN_DATA,0,origin+Vector2(-500,0)))
        var short_fired:=false
        for step in range(80):
                await create_timer(0.5).timeout
                if game.enemy_orders.volley.size()>0 and str(game.enemy_orders.volley.get("phase",""))=="fired":
                        short_fired=true
                        break
        if not short_fired:return fail("the six archers should start another Volley Focus")
        var short_sustained:=false
        for step in range(10):
                await create_timer(0.5).timeout
                if str(game.enemy_orders.volley.get("phase",""))=="sustained":
                        short_sustained=true
                        break
        if not short_sustained:return fail("the volley should be sustaining when a soldier falls")
        # A soldier dies: 5 survivors violate the formation requirement of 6.
        short_archers[0].health=0
        var dissolved:=false
        for step in range(8):
                await create_timer(0.5).timeout
                if game.enemy_orders.volley.is_empty():
                        dissolved=true
                        break
        if not dissolved:return fail("the formation must dissolve when fewer than 6 soldiers remain")
        for a in short_archers:
                if not is_instance_valid(a):continue
                if bool(a.volley_focus_managed):return fail("dissolution releases every surviving archer")
        game.queue_free()
        await process_frame
        # --- Shielded Advance: shield bearers lead the ranged units in a formation before the attack.
        game=await new_game()
        origin=game.grid_to_screen(Vector2i(24,24))
        var squad:Array=[]
        for i in range(2):
                squad.append(make_unit(game,game.LARGE_SHIELD_BEARER_DATA,1,origin+Vector2(float(i)*30.0,0)))
                squad.append(make_unit(game,game.ARCHER_DATA,1,origin+Vector2(float(i)*30.0,40)))
        var goal:Node2D=game.buildings[0]
        var core:Array=game.enemy_orders.begin_shielded_advance(game,squad,goal)
        if core.size()!=4:return fail("two shields and two archers form the advance core")
        var activated:=false
        for step in range(120):
                await create_timer(0.5).timeout
                if game.tactic_manager.is_tactic_active("shielded_advance",1):
                        activated=true
                        break
        if not activated:return fail("the formation should activate the Shielded Advance tactic for the enemy")
        if game.tactic_manager.is_tactic_active("shielded_advance",0):return fail("the player's side must not be affected")
        print("Enemy orders test passed.")
        quit(0)
