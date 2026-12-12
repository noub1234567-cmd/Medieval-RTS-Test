extends SceneTree

# Enemy parity tests: everything the player has, the AI has too.
# Covers the four parity pillars added in this change:
#   1. Generals — the AI owns its own pool, builds a Generals Hall and recruits a general.
#   2. Full roster — scout, medic and siege tower are trainable by the AI (same prices).
#   3. Building upgrades — the AI pays the same 200/150/100 (Town Center) and 120/80/60
#      (every other building), unlocking tier-2 blacksmith purchases and Level-2 medics.
#   4. Siege tower transport — the AI boards infantry and drops them behind the player's wall.

func fail(message:String)->void:
        push_error("Enemy parity test failed: "+message)
        quit(1)

# Strategy loop skips construction time: every laid site is finished immediately.
func finish_sites(game:Node)->void:
        for site in game.enemy_buildings:
                if is_instance_valid(site) and not site.is_complete:
                        site.is_complete=true
                        game.building_completed(site)

# Building upgrades complete instantly inside the strategy loop.
func finish_upgrades(game:Node)->void:
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.is_upgrading:
                        b.add_upgrade_work(1000.0)

func spawn_worker(game:Node,pos:Vector2)->Node2D:
        var worker:Node2D=load("res://scenes/unit.tscn").instantiate()
        game.add_child(worker)
        worker.set_team(1)
        worker.position=pos
        game.units.append(worker)
        return worker

func spawn_soldier(game:Node,team:int,data:Resource,pos:Vector2)->Node2D:
        var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
        game.add_child(unit)
        unit.set_team(team)
        unit.apply_soldier_data(data)
        unit.position=pos
        game.units.append(unit)
        return unit

func count_unit(game:Node,unit_id:String)->int:
        var count:=0
        for u in game.units:
                if is_instance_valid(u) and u.health>0 and u.soldier_data!=null and u.soldier_data.unit_id==unit_id:count+=1
        return count

func find_enemy_building(game:Node,building_type:String)->Node2D:
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.building_type==building_type:return b
        return null

# One deterministic upgrade: pay, complete the work instantly and assert the level.
# Returns false (and logs the reason) when any expectation fails.
func upgrade_to_level_2(game:Node,building_type:String,tc_cost:bool)->bool:
        var structure:Node2D=find_enemy_building(game,building_type)
        if structure==null:
                push_error("Enemy parity test failed: the AI must own a "+building_type)
                return false
        var level:int=int(structure.town_center_level) if building_type=="Town Center" else int(structure.building_upgrade_level)
        if level<2:
                var before:Dictionary=game.enemy_resources.duplicate()
                if not game.upgrade_enemy_building(structure):
                        push_error("Enemy parity test failed: AI must be able to upgrade its "+building_type)
                        return false
                var wood_cost:=200 if tc_cost else 120
                var gold_cost:=150 if tc_cost else 80
                var stone_cost:=100 if tc_cost else 60
                if int(game.enemy_resources["wood"])!=int(before["wood"])-wood_cost or int(game.enemy_resources["gold"])!=int(before["gold"])-gold_cost or int(game.enemy_resources["stone"])!=int(before["stone"])-stone_cost:
                        push_error("Enemy parity test failed: %s upgrade must cost %d wood, %d gold and %d stone" % [building_type,wood_cost,gold_cost,stone_cost])
                        return false
                structure.add_upgrade_work(1000.0)
                # One frame so the upgrade worker clears his finished assignment and is idle again.
                await process_frame
        var final_level:int=int(structure.town_center_level) if building_type=="Town Center" else int(structure.building_upgrade_level)
        if final_level!=2:
                push_error("Enemy parity test failed: the enemy "+building_type+" must reach Level 2")
                return false
        return true

func _initialize()->void:
        var game:Node=load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        game.enemy_enabled=false
        game.enemy_resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
        game.enemy_storage_capacity=999999
        game.enemy_attack_level=4

        # --- A: two independent general pools, 8 generals each ---
        if game.enemy_general_manager.get_registered_general_ids().size()!=8:
                return fail("enemy general pool must hold 8 generals, got %d" % game.enemy_general_manager.get_registered_general_ids().size())
        if game.general_manager.get_registered_general_ids().size()!=8:
                return fail("player general pool must hold 8 generals")

        # --- B: the AI builds the same military buildings and trains the same roster ---
        # Extra population headroom: a siege tower uses 3 population and must be affordable
        # while the army is still growing (mirrors real matches where population fluctuates).
        game.enemy_population_cap+=30
        spawn_worker(game, game.grid_to_screen(Vector2i(27,27)))
        spawn_worker(game, game.grid_to_screen(Vector2i(29,27)))
        var ai=game.enemy_ai
        for i in 320:
                ai.step(game)
                finish_sites(game)
                finish_upgrades(game)
        for building_type in ["Generals Hall","Healing Center","Keep","Siege Workshop"]:
                if ai.count_type(game,building_type)<1:
                        return fail("AI must build a %s (parity with the player)" % building_type)
        for unit_id in ["scout","siege_tower"]:
                if count_unit(game,unit_id)<1:
                        return fail("AI must train a %s (parity with the player roster)" % unit_id)

        # --- C: building upgrades mirror the player's rules and costs ---
        spawn_worker(game, game.grid_to_screen(Vector2i(28,27)))
        if not await upgrade_to_level_2(game,"Town Center",true):quit(1);return
        if not await upgrade_to_level_2(game,"Blacksmith",false):quit(1);return
        if not await upgrade_to_level_2(game,"Healing Center",false):quit(1);return

        # --- D: with a Level 2 Healing Center the AI trains medics ---
        game.enemy_resources={"wood":9000,"food":9000,"gold":9000,"stone":9000}
        game.enemy_population_cap+=10
        for i in 80:
                ai.step(game)
                finish_sites(game)
                finish_upgrades(game)
        if count_unit(game,"medic")<1:
                return fail("AI must train a medic once its Healing Center is Level 2")

        # --- E: tier-2 blacksmith purchases work for the AI (impossible before this change) ---
        var smith:Node2D=find_enemy_building(game,"Blacksmith")
        if smith==null or int(smith.building_upgrade_level)!=2:
                return fail("the enemy Blacksmith must be Level 2 before tier-2 purchases")
        var tier2_reached:=false
        for key in game.enemy_blacksmith_upgrades:
                if int(game.enemy_blacksmith_upgrades[key])>=2:tier2_reached=true
        if not tier2_reached:
                return fail("the AI must purchase a tier-2 blacksmith upgrade with its own stock")
        if game.purchase_enemy_blacksmith_upgrade("barracks_attack"):
                return fail("tier-2 purchases must stop at tier 2")

        # --- F: the AI recruits a general from its own pool ---
        var general:Node2D=null
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.health>0 and u.is_general:general=u
        if general==null:return fail("AI must recruit a general once its Generals Hall is complete")
        if general.team!=1:return fail("the enemy general must be team 1")
        if game.enemy_general_manager.get_general_state(general.general_data.general_id)!=game.GeneralManagerScript.STATE_RECRUITED:
                return fail("the enemy pool must mark its general recruited")
        if game.general_manager.get_general_state(general.general_data.general_id)!=game.GeneralManagerScript.STATE_AVAILABLE:
                return fail("the player pool must stay untouched by enemy recruitment")

        # --- G: enemy medics heal their own team ---
        var medic:Node2D=null
        var spearman:Node2D=null
        for u in game.units:
                if is_instance_valid(u) and u.health>0 and u.soldier_data!=null:
                        if u.soldier_data.unit_id=="medic":medic=u
                        elif u.soldier_data.unit_id=="spearman" and spearman==null:spearman=u
        if medic==null or spearman==null:return fail("a medic and a spearman must exist after the roster loop")
        spearman.health=40
        medic.position=spearman.position+Vector2(40,0)
        var healed:=false
        # E9 (phase 20): the window was 40 raw frames - a frame-count that
        # machine jitter can starve before the medic acquires its target and
        # accumulates the first heal tick. 120 frames (about 2 sim seconds at
        # 60 fps) keep the assertion about the CAPABILITY, not the frame count.
        for i in 120:
                await process_frame
                if spearman.health>40:
                        healed=true
                        break
        if not healed:return fail("an enemy medic must heal enemy soldiers")

        # --- H: enemy scouts never auto-engage ---
        var scout:Node2D=null
        for u in game.units:
                if is_instance_valid(u) and u.health>0 and u.soldier_data!=null and u.soldier_data.unit_id=="scout":scout=u
        if scout==null:return fail("a scout must exist")
        var player_target:Node2D=spawn_soldier(game,0,game.SPEARMAN_DATA,scout.position+Vector2(60,0))
        scout.acquire_player_target()
        if scout.target!=null:return fail("an enemy scout must not auto-engage player units")
        player_target.queue_free()
        await process_frame

        # --- I: siege tower transport across the player's wall ---
        var tower:Node2D=null
        for u in game.units:
                if is_instance_valid(u) and u.health>0 and u.soldier_data!=null and u.soldier_data.unit_id=="siege_tower":tower=u
        if tower==null:return fail("a siege tower must exist")
        tower.position=Vector2(400,640)
        var infantry_a:Node2D=spawn_soldier(game,1,game.SPEARMAN_DATA,Vector2(400,600))
        var infantry_b:Node2D=spawn_soldier(game,1,game.LIGHT_INFANTRY_DATA,Vector2(400,680))
        var wall:Node2D=game.create_team_building("Wall",Vector2(500,640),0,true)
        game.buildings.append(wall)
        var loaded:int=game.load_enemy_soldiers_into_siege_tower(tower)
        if loaded!=2:
                return fail("the AI siege tower must board 2 infantry, boarded %d" % loaded)
        if not infantry_a.sheltered or infantry_a.visible:
                return fail("passengers must be sheltered and hidden inside the tower")
        var target_pos:=Vector2(600,640)
        var unloaded:int=game.enemy_siege_tower_unload_step(tower,target_pos)
        if unloaded!=2:
                return fail("the AI siege tower must unload infantry behind the wall, unloaded %d" % unloaded)
        if infantry_a.sheltered or not infantry_a.visible:
                return fail("passengers must be visible and unsheltered after the drop")
        if not game.siege_tower_crosses_wall_of_team(Vector2(400,640),target_pos,0):
                return fail("the drop segment must cross the player's wall")
        if infantry_a.position.x<=500.0:
                return fail("passengers must land beyond the player's wall line")

        # --- J: a fallen enemy general is tracked in the enemy pool ---
        var fallen_id:String=general.general_data.general_id
        general.take_damage(999)
        await process_frame
        await process_frame
        if game.enemy_general_manager.get_general_state(fallen_id)!=game.GeneralManagerScript.STATE_DEAD:
                return fail("the enemy pool must mark a fallen general dead")

        print("Enemy parity tests: PASS")
        quit(0)
