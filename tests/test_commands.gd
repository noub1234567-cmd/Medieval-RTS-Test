extends SceneTree

func fail(message:String)->void:
        push_error("Command test failed: "+message)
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
        game.fog.set_enabled(false)
        for existing in game.units.duplicate():
                if is_instance_valid(existing) and existing.team==1:
                        game.units.erase(existing)
                        existing.queue_free()
        var base:Vector2=game.grid_to_screen(Vector2i(20,20))
        # Hold position: no chasing, but fights inside weapon reach.
        var holder:Node2D=make(game,0,game.SPEARMAN_DATA,base)
        holder.hold_position=true
        var distant:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,base+Vector2(150,0))
        distant.attack_damage=0
        distant.speed=0.0
        await create_timer(2.0).timeout
        if distant.health<distant.max_health or holder.position.distance_to(base)>2.0:return fail("a holding unit must neither chase nor leave its post")
        var near:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,base+Vector2(40,0))
        near.attack_damage=0
        near.speed=0.0
        await create_timer(2.0).timeout
        if near.health>=near.max_health:return fail("a holding unit must fight enemies in weapon reach")
        game.selected.clear()
        game.selected.append(holder)
        game.toggle_selected_hold()
        if holder.hold_position:return fail("Hold toggles off")
        holder.hold_position=true
        holder.move_to(base+Vector2(100,100),false)
        if holder.hold_position:return fail("a move order cancels Hold")
        # Rally point.
        game.resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
        game.population_cap=200
        game.placing_building=true
        game.pending_building="Barracks"
        var count:int=game.buildings.size()
        var site:Vector2=base+Vector2(300,200)
        for offset in [Vector2.ZERO,Vector2(0,90),Vector2(90,0),Vector2(-90,0),Vector2(0,-90)]:
                game.placing_building=true
                game.pending_building="Barracks"
                game.place_building(site+offset)
                if game.buildings.size()>count:break
        if game.buildings.size()==count:return fail("barracks placement")
        var barracks:Node2D=game.buildings[game.buildings.size()-1]
        barracks.is_complete=true
        game.begin_setting_rally_point(barracks)
        var rally:Vector2=barracks.position+Vector2(0,220)
        game.touch_tap(rally)
        if not barracks.has_rally:return fail("rally point set by a map tap")
        game.selected_building=barracks
        game.recruit_soldier()
        var recruit:Node2D=game.units[game.units.size()-1]
        if recruit.destination.distance_to(rally)>80.0:return fail("new units walk to the rally point (%s vs %s)" % [str(recruit.destination),str(rally)])
        # Volley Focus sustains fire: after the synchronized opening shot the
        # formation keeps shooting until every enemy inside weapon range is
        # wiped out, then releases the archers.
        var volley_archers:Array=[]
        for i in range(6):
                var a:Node2D=make(game,0,game.ARCHER_DATA,base+Vector2(float(i%3)*30.0,60.0+float(i/3)*30.0))
                game.selected.append(a)
                volley_archers.append(a)
        var volley_targets:Array=[]
        for i in range(2):
                var s:Node2D=make(game,1,game.SPEARMAN_DATA,base+Vector2(-140.0-float(i)*20.0,60.0))
                s.speed=0.0
                s.attack_damage=0
                s.max_health=30
                s.health=30
                volley_targets.append(s)
        game.issue_volley_focus(volley_targets[0].position)
        if game.pending_volley_focus.is_empty():return fail("player Volley Focus accepts six selected archers")
        var volley_fired:=false
        for step in range(80):
                await create_timer(0.5).timeout
                if str(game.pending_volley_focus.get("phase",""))=="fired":
                        volley_fired=true
                        break
        if not volley_fired:return fail("the player volley should fire a synchronized opening shot")
        var volley_sustained:=false
        for step in range(10):
                await create_timer(0.5).timeout
                if str(game.pending_volley_focus.get("phase",""))=="sustained":
                        volley_sustained=true
                        break
        if not volley_sustained:return fail("the player volley should sustain fire after the opening shot")
        for a in volley_archers:
                if not is_instance_valid(a) or not bool(a.volley_focus_managed):return fail("player archers stay managed while fire is sustained")
        var volley_cleared:=false
        for step in range(40):
                await create_timer(0.5).timeout
                if game.pending_volley_focus.is_empty():
                        volley_cleared=true
                        break
        if not volley_cleared:return fail("the player formation should keep firing until the range is clear")
        for s in volley_targets:
                if is_instance_valid(s) and float(s.health)>0.0:return fail("sustained player fire wipes out every enemy inside range")
        for a in volley_archers:
                if not is_instance_valid(a) or bool(a.volley_focus_managed):return fail("player archers are released once the range is clear")
        print("Command tests: PASS")
        quit(0)
