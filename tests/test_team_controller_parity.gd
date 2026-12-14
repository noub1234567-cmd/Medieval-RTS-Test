extends SceneTree

# PvP preparation tests: team identity vs controller type vs local perspective.
# Verifies the controller registry defaults (classic PvE untouched), the team
# state accessors, and that the SAME gameplay cores (recruitment, worker
# training, building placement, match-end judgment) work for Team 1 when a
# human controls it - without creating any duplicated system.

var failures := 0

func fail(message:String)->void:
        failures += 1
        push_error("Team controller parity test failed: "+message)

func spawn_worker(game:Node,team:int,pos:Vector2)->Node2D:
        var worker:Node2D=load("res://scenes/unit.tscn").instantiate()
        game.add_child(worker)
        worker.set_team(team)
        worker.position=pos
        game.units.append(worker)
        return worker

func _initialize()->void:
        var game:Node=load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        await process_frame

        # --- A: default controller registry reproduces classic PvE exactly ---
        if int(game.local_player_team)!=0:
                fail("default local team must be 0")
        if str(game.controller_of(0))!="human" or str(game.controller_of(1))!="ai":
                fail("default controllers must be {0: human, 1: ai}")
        if not game.is_team_human(0) or not game.is_team_ai(1):
                fail("default: team 0 human, team 1 ai")
        if game.enemy_enabled!=true:
                fail("the AI driver must stay enabled by default")

        # --- B: team accessors expose the EXISTING per-team state ---
        if game.team_resources(0)!=game.resources or game.team_resources(1)!=game.enemy_resources:
                fail("team accessors must map onto the legacy per-team state")
        if game.team_population(0)!=int(game.population) or game.team_population(1)!=int(game.enemy_population):
                fail("population accessors must map onto the legacy per-team state")
        if game.other_team(0)!=1 or game.hostile_team_of(1)!=0:
                fail("hostile team helper must flip 0<->1")

        # --- C: one AI strategy tick keeps the PvE loop alive (behavior preserved) ---
        var enemy_units_before:int=0
        for u in game.units:
                if is_instance_valid(u) and u.team==1:enemy_units_before+=1
        if enemy_units_before<4:
                fail("the default base must start with enemy units")
        game.enemy_resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}

        # --- D: switch Team 1 to a human controller and take the local perspective ---
        game.set_team_controller(1,game.TEAM_CONTROLLER_HUMAN)
        if game.is_team_ai(1) or game.enemy_enabled!=false:
                fail("human-controlled Team 1 must detach the AI driver")
        game.set_local_player_team(1)
        if int(game.local_player_team)!=1:
                fail("local perspective must follow set_local_player_team")
        if game.fog==null or int(game.fog.perspective_team)!=1:
                fail("fog must follow the local perspective")
        # Selection must now see team 1 units only.
        var any_team1:Node2D=null
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.health>0:
                        any_team1=u
                        break
        if any_team1!=null:
                var found:Node2D=game.find_player_unit_at(any_team1.position)
                if found==null or found.team!=1:
                        fail("selection must find team 1 units under the team 1 perspective")

        # --- E: the recruitment core works for Team 1 through its own stock ---
        game.enemy_resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
        game.enemy_population_cap=60
        var barracks:Node2D=game.create_enemy_building("Barracks",game.grid_to_screen(Vector2i(33,33)),true)
        if barracks==null or not game.enemy_buildings.has(barracks):
                fail("create_enemy_building must register the team 1 barracks")
        var food_before:int=int(game.enemy_resources["food"])
        var gold_before:int=int(game.enemy_resources["gold"])
        var pop_before:int=int(game.enemy_population)
        game.recruit_data_unit(game.SPEARMAN_DATA,"Barracks","barracks","Spearman",1)
        var recruited:Node2D=null
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.soldier_data!=null and u.soldier_data.unit_id=="spearman":recruited=u
        if recruited==null:
                fail("the recruitment core must train a team 1 spearman")
        else:
                if int(game.enemy_resources["food"])!=food_before-int(recruited.soldier_data.food_cost):
                        fail("team 1 recruitment must pay from the team 1 stock")
                if int(game.enemy_resources["gold"])>=gold_before:
                        fail("team 1 recruitment must pay gold from the team 1 stock")
                if int(game.enemy_population)!=pop_before+int(recruited.soldier_data.population_cost):
                        fail("team 1 recruitment must consume team 1 population")

        # --- F: worker training works for Team 1 (own channel, no AI interference) ---
        var food_before_training:int=int(game.enemy_resources["food"])
        game.start_worker_training(1)
        if float(game.team_worker_training_remaining.get(1,0.0))<=0.0:
                fail("team 1 worker training must start in its own channel")
        if int(game.enemy_resources["food"])!=food_before_training-50:
                fail("team 1 worker training must cost 50 food from the team 1 stock")
        var workers_before:int=0
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.soldier_data==null:workers_before+=1
        game.team_worker_training_remaining[1]=0.01
        await process_frame
        await process_frame
        var workers_after:int=0
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.soldier_data==null:workers_after+=1
        if workers_after!=workers_before+1:
                fail("team 1 worker training must complete into a team 1 worker")

        # --- G: building placement pays and registers for Team 1 ---
        game.enemy_resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
        var wood_before:int=int(game.enemy_resources["wood"])
        var gold_before_build:int=int(game.enemy_resources["gold"])
        var enemy_buildings_before:int=game.enemy_buildings.size()
        game.pending_building_team=1
        game.pending_building="Farm"
        game.placing_building=true
        var placed_pos:Vector2=Vector2.ZERO
        var spot_found:=false
        for cell_x in range(34,42):
                for cell_y in range(34,42):
                        var candidate:Vector2=game.grid_to_screen(Vector2i(cell_x,cell_y))
                        if game.is_placement_spot_valid("Farm",candidate):
                                placed_pos=candidate
                                spot_found=true
                                break
                if spot_found:break
        if not spot_found:
                fail("the test could not find a valid Farm placement spot")
        else:
                game.place_building(placed_pos)
        var farm:Node2D=null
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.team==1 and b.building_type=="Farm":farm=b
        if farm==null:
                fail("team 1 building placement must register in the team 1 roster")
        else:
                var cost:Dictionary=game.building_cost["Farm"]
                if int(game.enemy_resources["wood"])!=wood_before-int(cost.get("wood",0)):
                        fail("team 1 placement must pay wood from the team 1 stock")
                if int(game.enemy_resources["gold"])!=gold_before_build-int(cost.get("gold",0)):
                        fail("team 1 placement must pay gold from the team 1 stock")
        if game.enemy_buildings.size()!=enemy_buildings_before+1:
                fail("team 1 placement must grow the team 1 building array")

        # --- H: match-end judgment follows the local perspective ---
        game.match_over=false
        game.match_result=""
        game.match_end_enabled=true
        var tc0:Node2D=null
        for b in game.buildings:
                if is_instance_valid(b) and b.team==0 and b.building_type=="Town Center":tc0=b
        if tc0!=null:
                game.town_center_destroyed(tc0)
                if str(game.match_result)!="victory":
                        fail("with local team 1, the hostile Town Center falling must be victory")
        # ...and the mirror: local team 0 loses its own Town Center = defeat.
        game.set_local_player_team(0)
        game.match_over=false
        game.match_result=""
        if tc0!=null:
                game.town_center_destroyed(tc0)
                if str(game.match_result)!="defeat":
                        fail("with local team 0, the own Town Center falling must be defeat")

        # --- I: restore the classic PvE configuration ---
        game.set_team_controller(1,game.TEAM_CONTROLLER_AI)
        if not game.is_team_ai(1) or game.enemy_enabled!=true:
                fail("restoring the AI controller must re-enable the AI driver")
        if int(game.local_player_team)!=0:
                fail("restoring must return the local perspective to team 0")

        # --- J: save snapshot carries the controller config as optional meta ---
        var snapshot:Dictionary=game.save_system.snapshot(game)
        var controllers:Dictionary=snapshot.get("meta",{}).get("team_controllers",{})
        if str(controllers.get("0",""))!="human" or str(controllers.get("1",""))!="ai":
                fail("the save snapshot must record the controller registry")

        if failures>0:
                print("Team controller parity tests: FAIL (%d)" % failures)
                quit(1)
                return
        print("Team controller parity tests: PASS")
        quit(0)
