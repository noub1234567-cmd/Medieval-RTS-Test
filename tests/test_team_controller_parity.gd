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

        # --- K: disable the AI driver while the parity sections below run ---
        game.enemy_enabled=false

        # --- K1: House/Warehouse completion bonuses are identical for both teams ---
        var cap0_before:int=int(game.population_cap)
        var house0:Node2D=game.create_team_building("House",game.grid_to_screen(Vector2i(20,40)),0,true)
        house0.building_upgrade_level=1
        game.building_completed(house0)
        if int(game.population_cap)!=cap0_before+5 or int(house0.population_bonus)!=5:
                fail("team 0 level-1 House completion must add +5")
        var house0_l2:Node2D=game.create_team_building("House",game.grid_to_screen(Vector2i(21,40)),0,true)
        house0_l2.building_upgrade_level=2
        game.building_completed(house0_l2)
        if int(game.population_cap)!=cap0_before+13 or int(house0_l2.population_bonus)!=8:
                fail("team 0 level-2 House completion must add +8")
        var cap1_before:int=int(game.enemy_population_cap)
        var house1:Node2D=game.create_team_building("House",game.grid_to_screen(Vector2i(38,40)),1,true)
        house1.building_upgrade_level=2
        game.building_completed(house1)
        if int(game.enemy_population_cap)!=cap1_before+8 or int(house1.population_bonus)!=8:
                fail("team 1 level-2 House completion must add +8 like team 0")
        var stor0_before:int=int(game.storage_capacity)
        var wh0:Node2D=game.create_team_building("Warehouse",game.grid_to_screen(Vector2i(22,41)),0,true)
        wh0.building_upgrade_level=2
        game.building_completed(wh0)
        if int(game.storage_capacity)!=stor0_before+2000 or int(wh0.storage_bonus)!=2000:
                fail("team 0 level-2 Warehouse completion must add +2000")
        var stor1_before:int=int(game.enemy_storage_capacity)
        var wh1:Node2D=game.create_team_building("Warehouse",game.grid_to_screen(Vector2i(39,41)),1,true)
        wh1.building_upgrade_level=2
        game.building_completed(wh1)
        if int(game.enemy_storage_capacity)!=stor1_before+2000 or int(wh1.storage_bonus)!=2000:
                fail("team 1 level-2 Warehouse completion must add +2000 like team 0")

        # --- K2: building creation applies the owning team's upgrade levels ---
        game.enemy_building_upgrade_levels["Barracks"]=2
        var barracks_inherited:Node2D=game.create_team_building("Barracks",game.grid_to_screen(Vector2i(40,42)),1,true)
        if int(barracks_inherited.building_upgrade_level)!=2:
                fail("team 1 buildings must inherit the team 1 upgrade tracker")
        game.enemy_building_upgrade_levels.erase("Barracks")
        var barracks_default:Node2D=game.create_team_building("Barracks",game.grid_to_screen(Vector2i(41,42)),1,true)
        if int(barracks_default.building_upgrade_level)!=1:
                fail("team 1 buildings default to level 1 when the tracker has no entry")

        # --- K3: unit death accounting follows the dead unit's team ---
        var enemy_pop_before:int=int(game.enemy_population)
        var dead_worker:Node2D=spawn_worker(game,1,Vector2(500,500))
        game.enemy_unit_died(dead_worker)
        if int(game.enemy_population)!=enemy_pop_before-1:
                fail("a team 1 unit death must consume exactly one team 1 population")

        # --- L: patrol/defend target selection is hostile-relative, never team-1-fixed ---
        var patroller:Node2D=spawn_worker(game,1,Vector2(600,600))
        var mate:Node2D=spawn_worker(game,1,Vector2(640,600))
        var hostile:Node2D=spawn_worker(game,0,Vector2(620,600))
        patroller.patrol_active=true
        var patrol_target:Node2D=patroller.patrol_engagement_candidate(game)
        if patrol_target==null or int(patrol_target.team)!=0:
                fail("a team 1 patroller must engage team 0 units, never friendly team 1 units")
        mate.patrol_active=true
        mate.target=hostile
        if not patroller.patrol_enemy_is_taken(game,hostile):
                fail("a same-team patroller with a target must mark the enemy as taken")
        if patroller.patrol_enemy_is_taken(game,mate):
                fail("a friendly unit must never count as a hostile patrol target")
        mate.patrol_active=false
        mate.target=null
        patroller.patrol_active=false
        patroller.defend_zone_managed=true
        mate.defend_zone_managed=true
        mate.target=hostile
        if not patroller.zone_enemy_has_defender(game,hostile):
                fail("the zone allocator must count same-team managed defenders")
        if patroller.zone_enemy_has_defender(game,mate):
                fail("the zone allocator must never treat a friendly unit as an enemy")
        mate.target=null
        patroller.defend_zone_managed=false
        mate.defend_zone_managed=false

        # --- M: Generals Hall data belongs to the hall's own team ---
        var hall1:Node2D=game.create_team_building("Generals Hall",game.grid_to_screen(Vector2i(42,42)),1,true)
        game.enemy_population_cap=60
        var hall_gen_id:String=str(game.enemy_general_manager.get_available_general_ids()[0])
        game.recruit_general(hall_gen_id,hall1,1)
        if str(game.enemy_general_manager.get_general_state(hall_gen_id))!=str(game.GeneralManagerScript.STATE_RECRUITED):
                fail("recruiting through a team 1 hall must use the team 1 pool")
        if str(game.general_manager.get_general_state(hall_gen_id))==str(game.GeneralManagerScript.STATE_RECRUITED):
                fail("the team 0 pool must stay untouched by a team 1 hall recruitment")

        # --- N: blacksmith specialization lock behaves identically for both teams ---
        game.enemy_resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
        var smith1:Node2D=game.create_enemy_building("Blacksmith",game.grid_to_screen(Vector2i(43,43)),true)
        smith1.building_upgrade_level=2
        if int(game.enemy_blacksmith_level())<1:
                fail("the test team 1 blacksmith must be detected")
        if game.enemy_blacksmith_path!="":
                game.enemy_blacksmith_path=""
        if game.purchase_enemy_blacksmith_upgrade("barracks_defense")!=true:
                fail("an unlocked team 1 path must allow the first purchase")
        game.enemy_blacksmith_path="defense"
        if game.purchase_enemy_blacksmith_upgrade("barracks_attack")!=false:
                fail("after locking the defense path, attack keys must be rejected")
        game.enemy_blacksmith_path=""
        game.enemy_blacksmith_upgrades["barracks_defense"]=0
        game.set_team_blacksmith_path(1,"attack")
        var smith_level_check:int=int(game.find_blacksmith_level(1))
        if smith_level_check<1:
                fail("find_blacksmith_level must see the completed team 1 blacksmith")
        game.set_team_blacksmith_path(1,"")

        # --- O: the auto-attack toggle follows the local team ---
        game.set_local_player_team(1)
        var t1_auto_before:=bool(game.team_auto_attack_enabled(1))
        var p_auto_before:=bool(game.player_auto_attack)
        game.toggle_player_auto_attack()
        if bool(game.team_auto_attack_enabled(1))==t1_auto_before:
                fail("the auto-attack toggle must flip the local team's setting")
        if bool(game.player_auto_attack)!=p_auto_before:
                fail("the toggle must not touch team 0's setting under local 1")
        game.team_auto_attack[1]=t1_auto_before

        # --- P: minimap presentation reverses with the local perspective ---
        if game.minimap==null:
                fail("the minimap must exist")
        else:
                if not game.minimap.own_team(1) or game.minimap.own_team(0):
                        fail("local 1: team 1 must be the friendly presentation")
                if str(game.minimap.team_color(1))!=str(game.minimap.PLAYER_COLOR) or str(game.minimap.team_color(0))!=str(game.minimap.ENEMY_COLOR):
                        fail("local 1: minimap colors must follow the perspective")
                game.set_local_player_team(0)
                if not game.minimap.own_team(0) or game.minimap.own_team(1):
                        fail("local 0: team 0 must be the friendly presentation")

        # --- Q: fog keeps independent per-team state across perspective switches ---
        var fog:Node2D=game.fog
        var remote:Node2D=spawn_worker(game,1,Vector2(1500,1500))
        fog.set_enabled(true)
        fog.set_perspective(1)
        fog.update_fog()
        var remote_idx:int=fog.cell_index(fog.world_cell(Vector2(1500,1500)))
        if int(fog.state1[remote_idx])!=2:
                fail("team 1 fog must reveal around its own unit")
        fog.set_perspective(0)
        fog.update_fog()
        if int(fog.state0[remote_idx])==2:
                fail("team 0 fog must not see through team 1 units")
        if int(fog.explored1[remote_idx])!=1:
                fail("switching the perspective must preserve team 1 explored data")
        remote.queue_free()

        # --- R: the battle flow monitor watches the local team ---
        if game.battle_flow==null:
                fail("the battle flow monitor must exist")
        else:
                game.set_local_player_team(1)
                game.battle_flow.cooldowns.clear()
                var now:float=float(game.sim_time)
                game.decision_log.append({"t":now,"type":"unit_death","team":1,"x":100.0,"y":100.0})
                game.decision_log.append({"t":now,"type":"unit_death","team":1,"x":120.0,"y":100.0})
                game.decision_log.append({"t":now,"type":"unit_death","team":1,"x":140.0,"y":100.0})
                var tc1:Node2D=game.battle_flow.find_town_center(game)
                if tc1==null or int(tc1.team)!=1:
                        fail("the monitor must identify the local team's Town Center")
                game.battle_flow.scan_recent_deaths(game)
                if game.battle_flow.cooldowns.is_empty():
                        fail("a collapsing local-team wing must raise a battle-flow alert")
                game.battle_flow.cooldowns.clear()
                game.set_local_player_team(0)

        # --- S: save roundtrip keeps per-team data independent and correct ---
        game.team_auto_attack[1]=false
        var fallen_id:String=str(game.enemy_general_manager.get_available_general_ids()[0])
        game.enemy_general_manager.recruit_general(fallen_id)
        game.enemy_general_manager.mark_general_dead(fallen_id)
        game.set_local_player_team(1)
        game.fog.set_perspective(1)
        game.fog.update_fog()
        var snap:Dictionary=game.save_system.snapshot(game)
        # Mutate away from the snapshot, then restore.
        game.set_local_player_team(0)
        game.team_auto_attack[1]=true
        game.reset_general_managers()
        var enemy_cap_before_load:int=int(game.enemy_population_cap)
        if not game.save_system.load_from(game,snap):
                fail("load_from must accept its own snapshot")
        if int(game.local_player_team)!=1:
                fail("load must restore the local perspective")
        if int(game.fog.perspective_team)!=1:
                fail("load must re-apply the fog perspective")
        if int(game.enemy_population_cap)!=enemy_cap_before_load:
                fail("load must not double-count House/Warehouse bonuses")
        if bool(game.team_auto_attack[1])!=false:
                fail("load must restore team 1's auto-attack setting")
        if str(game.enemy_general_manager.get_general_state(fallen_id))!=str(game.GeneralManagerScript.STATE_DEAD):
                fail("load must keep fallen generals dead")
        var restored_house:Node2D=null
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.building_type=="House":restored_house=b
        if restored_house!=null and int(restored_house.population_bonus)!=(8 if int(restored_house.building_upgrade_level)>=2 else 5):
                fail("a restored team 1 House must carry the same level-aware bonus as team 0")
        # Restore the classic PvE configuration for the remaining checks.
        game.set_local_player_team(0)
        game.team_auto_attack[1]=true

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
