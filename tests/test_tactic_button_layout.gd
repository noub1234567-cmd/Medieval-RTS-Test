extends SceneTree

# Tactic button layout regression test.
# Every tactic/command button must be visible under the right selection AND
# must not be covered by a later-drawn sibling (draw order = add_child order),
# which previously hid Formation behind Shield Wall (86%) and Add Units behind
# Hold Position (93%).

const BTN_NAMES := [
        "shield_wall_button", "shielded_advance_button", "pincer_flank_button",
        "volley_focus_button", "phalanx_button", "fighting_retreat_button",
        "siege_escort_button", "hold_button",
        "add_selection_mode_button", "pincer_attack_area_button",
        "siege_tower_load_button", "siege_tower_unload_button"
]
const OCCLUSION_THRESHOLD := 0.25

func fail(message:String)->void:
        push_error("Tactic button layout test failed: "+message)
        quit(1)

func make_unit(game:Node,data:Resource,team_id:int,pos:Vector2)->Node2D:
        var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
        game.add_child(unit)
        unit.set_team(team_id)
        unit.apply_soldier_data(data)
        game.units.append(unit)
        unit.position=pos
        return unit

func biggest_cover_fraction(game:Node,btn:Button)->float:
        var rect:=Rect2(btn.global_position,btn.size)
        var worst:=0.0
        for child in btn.get_parent().get_children():
                if child==btn or not (child is Control):continue
                if not child.visible:continue
                if child.get_index()<=btn.get_index():continue
                var inter:=rect.intersection(Rect2(child.global_position,child.size))
                if inter.size.x>4.0 and inter.size.y>4.0:
                        worst=maxf(worst,inter.get_area()/maxf(rect.get_area(),1.0))
        return worst

func assert_visible_and_clear(game:Node,btn_name:String)->void:
        var btn:Button=game.get(btn_name)
        if btn==null or not is_instance_valid(btn):return fail(btn_name+" does not exist")
        if not btn.visible:return fail(btn_name+" should be visible")
        var covered:=biggest_cover_fraction(game,btn)
        if covered>OCCLUSION_THRESHOLD:
                return fail("%s is %.0f%% covered by a later-drawn sibling" % [btn_name,covered*100.0])

func assert_hidden(game:Node,btn_name:String)->void:
        var btn:Button=game.get(btn_name)
        if btn==null or not is_instance_valid(btn):return fail(btn_name+" does not exist")
        if btn.visible:return fail(btn_name+" should be hidden")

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
        var base:Vector2=game.grid_to_screen(Vector2i(20,20))
        var spearmen:Array=[]
        var archers:Array=[]
        var shields:Array=[]
        for i in range(6):
                spearmen.append(make_unit(game,game.SPEARMAN_DATA,0,base+Vector2(i*40,0)))
                archers.append(make_unit(game,game.ARCHER_DATA,0,base+Vector2(i*40,40)))
                shields.append(make_unit(game,game.LARGE_SHIELD_BEARER_DATA,0,base+Vector2(i*40,80)))
        var ram:Node2D=make_unit(game,game.BATTERING_RAM_DATA,0,base+Vector2(0,120))
        var catapult:Node2D=make_unit(game,game.CATAPULT_DATA,0,base+Vector2(40,120))

        # Mixed selection: every matching tactic and command button shows unobstructed.
        game.selected.clear()
        for unit in shields+archers+spearmen:game.selected.append(unit)
        await process_frame
        for btn_name in ["shield_wall_button","phalanx_button","fighting_retreat_button","volley_focus_button","hold_button","add_selection_mode_button"]:
                assert_visible_and_clear(game,btn_name)
        assert_hidden(game,"siege_escort_button")
        assert_hidden(game,"siege_tower_load_button")
        assert_hidden(game,"siege_tower_unload_button")

        # Siege escort selection: escort button joins the row unobstructed.
        game.selected.clear()
        for unit in [ram,catapult]+spearmen.slice(0,3)+shields.slice(0,3):game.selected.append(unit)
        await process_frame
        for btn_name in ["siege_escort_button","shield_wall_button","phalanx_button","hold_button","add_selection_mode_button"]:
                assert_visible_and_clear(game,btn_name)
        assert_hidden(game,"fighting_retreat_button")

        # Whole-grid sweep: no visible button is covered by a later-drawn sibling.
        for btn_name in BTN_NAMES:
                var btn:Button=game.get(btn_name)
                if btn!=null and is_instance_valid(btn) and btn.visible:
                        var covered:=biggest_cover_fraction(game,btn)
                        if covered>OCCLUSION_THRESHOLD:
                                return fail("%s is %.0f%% covered" % [btn_name,covered*100.0])

        # Empty selection: only the always-on Add Units toggle stays visible.
        game.selected.clear()
        await process_frame
        for btn_name in BTN_NAMES:
                if btn_name=="add_selection_mode_button":continue
                assert_hidden(game,btn_name)

        print("Tactic Button Layout tests: PASS")
        quit(0)
