extends SceneTree

# E2 (phase 17): landmark capture flow. Shrines grant +8% attack damage each
# while held, Ruins trickle 1 gold every 6 seconds, contested circles pause
# progress, ownership flips are recorded in the decision log and alerted, and
# every courier is released when its mission resolves.

func fail(message:String)->void:
        push_error("Landmark test failed: "+message)
        quit(1)

func make(game:Node,team:int,data:Resource,pos:Vector2)->Node2D:
        var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
        game.add_child(unit)
        unit.set_team(team)
        unit.apply_soldier_data(data)
        game.units.append(unit)
        unit.position=pos
        return unit

func find_landmark(game:Node,kind:String)->Node2D:
        for landmark in game.landmarks:
                if is_instance_valid(landmark) and str(landmark.get("landmark_kind"))==kind:
                        return landmark
        return null

func _initialize()->void:
        var game:Node=load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        game.enemy_enabled=false
        game.player_auto_attack=false
        var shrine:Node2D=find_landmark(game,"Shrine")
        var ruin:Node2D=find_landmark(game,"Ruin")
        if shrine==null or ruin==null:return fail("both landmark kinds must exist")
        if int(shrine.get("team"))!=-1:return fail("landmarks start neutral")
        # 1. Capture: two soldiers inside the circle flip ownership after the
        # capture window; the event is logged and alerted.
        var before_log:int=game.decision_log.size()
        var capturer_a:Node2D=make(game,0,game.ARCHER_DATA,shrine.position+Vector2(10,10))
        var capturer_b:Node2D=make(game,0,game.ARCHER_DATA,shrine.position+Vector2(-10,14))
        capturer_a.moving=false
        capturer_b.moving=false
        shrine.call("step_capture",13.0,game.units,game)
        if int(shrine.get("team"))!=0:return fail("soldiers inside the circle must capture the shrine")
        if game.decision_log.size()!=before_log+1:return fail("capture is recorded in the decision log")
        if str(game.decision_log.back()["type"])!="landmark_captured":return fail("the log entry has the landmark_captured type")
        if game.alert_center.toasts.is_empty():return fail("the capture alerts the player")
        # 2. Shrine buff: the owning team fights 8% harder through the central
        # damage multiplier. Measured as one clean pair - neutral first, then held
        # - because the multiplier path consumes one-shot ambush strikes per call.
        var attacker:Node2D=make(game,0,game.ARCHER_DATA,Vector2(0,0))
        var defender:Node2D=make(game,1,game.HEAVY_INFANTRY_DATA,Vector2(40,0))
        shrine.set("team",-1)
        var neutral:float=float(game.get_tactical_attack_damage_multiplier(attacker,defender))
        shrine.set("team",0)
        var with_shrine:float=float(game.get_tactical_attack_damage_multiplier(attacker,defender))
        if absf(with_shrine-neutral*1.08)>0.0001:return fail("a held shrine grants exactly +8% damage")
        if absf(game.landmark_damage_multiplier(0)-1.08)>0.0001:return fail("one shrine doubles down as a single 1.08 multiplier")
        if absf(game.landmark_damage_multiplier(1)-1.0)>0.0001:return fail("the enemy gains nothing while it holds no shrine")
        # 3. Contested circles pause progress instead of flipping.
        if int(ruin.get("team"))!=-1:return fail("the ruin is still neutral")
        var player_b:Node2D=make(game,0,game.ARCHER_DATA,ruin.position+Vector2(8,8))
        var enemy_b:Node2D=make(game,1,game.ARCHER_DATA,ruin.position+Vector2(-8,8))
        player_b.moving=false
        enemy_b.moving=false
        if int(ruin.call("capturing_team",game.units))!=-1:return fail("both teams inside means contested")
        ruin.call("step_capture",30.0,game.units,game)
        if int(ruin.get("team"))!=-1:return fail("a contested landmark never flips")
        # 4. Recapture by the enemy: the flip is mirrored and couriers are released.
        player_b.position=Vector2(2000,2000)
        enemy_b.position=ruin.position+Vector2(8,8)
        ruin.set("team",0)
        var courier:Node2D=make(game,0,game.ARCHER_DATA,Vector2(500,500))
        courier.set("landmark_capture_target",ruin)
        var log_len:int=game.decision_log.size()
        ruin.call("step_capture",13.0,game.units,game)
        if int(ruin.get("team"))!=1:return fail("the enemy recaptures an owned landmark")
        if game.decision_log.size()!=log_len+1:return fail("recapture is logged too")
        if courier.get("landmark_capture_target")!=null:return fail("couriers are released when the capture resolves")
        # The team-0 shrine captured in step 1 still stands, so team 0 keeps its
        # +8%; team 1 now holds only a Ruin, which grants no damage bonus.
        if absf(game.landmark_damage_multiplier(0)-1.08)>0.0001:return fail("the held shrine keeps its bonus")
        # E9 balance rule: a second shrine must NOT stack the damage bonus.
        var second_shrine:Node2D=find_landmark(game,"Shrine")
        if second_shrine!=null and second_shrine!=shrine:
                second_shrine.set("team",0)
                if absf(game.landmark_damage_multiplier(0)-1.08)>0.0001:
                        return fail("a second shrine must not stack the bonus")
                second_shrine.set("team",-1)
        if absf(game.landmark_damage_multiplier(1)-1.0)>0.0001:return fail("a ruin grants no damage bonus")
        # 5. Ruin trickle: exactly 1 gold per 6 seconds to the owner.
        ruin.set("team",0)
        var player_gold:int=int(game.resources["gold"])
        ruin.set("trickle_clock",11.9)
        ruin.call("step_trickle",0.3,game)
        if int(game.resources["gold"])!=player_gold+1:return fail("a held ruin trickles 1 gold per 12 seconds")
        ruin.set("team",1)
        var enemy_gold:int=int(game.enemy_resources["gold"])
        ruin.set("trickle_clock",11.9)
        ruin.call("step_trickle",0.3,game)
        if int(game.enemy_resources["gold"])!=enemy_gold+1:return fail("an enemy ruin trickles to the enemy stock")
        # 6. Bot dispatch: idle soldiers are sent to capture, and the courier
        # flag releases on arrival. The mid-game time gate is satisfied first.
        # The dispatch gates demand a ten-soldier army, mid-game time, and the
        # enemy having entered its attack cycle (the first-wave requirement).
        game.sim_time=200.0
        game.enemy_attack_level=1
        for landmark in game.landmarks:landmark.set("team",-1)
        ruin.set("team",0)
        var ai:RefCounted=load("res://scripts/enemy_ai.gd").new()
        # The dispatch gate demands a ten-soldier army before expeditions run.
        for i in range(8):
                make(game,1,game.ARCHER_DATA,Vector2(900.0+float(i)*20.0,900.0))
        var idle_a:Node2D=make(game,1,game.ARCHER_DATA,Vector2(300,300))
        var idle_b:Node2D=make(game,1,game.ARCHER_DATA,Vector2(340,300))
        idle_a.moving=false
        idle_b.moving=false
        ai.call("landmark_step",game)
        var dispatched:=0
        for u in game.units:
                if is_instance_valid(u) and int(u.get("team"))==1 and u.get("landmark_capture_target")!=null:dispatched+=1
        if dispatched<1:return fail("the enemy bot dispatches couriers to an unclaimed landmark in reach")
        # Arrived couriers release their flag on the next dispatch tick.
        idle_a.moving=false
        ai.call("landmark_step",game)
        if idle_a.get("landmark_capture_target")!=null and not bool(idle_a.get("moving")):
                return fail("an arrived courier is released")
        print("Landmark tests: PASS")
        quit(0)
