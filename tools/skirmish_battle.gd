extends RefCounted

# E10 (phase 19): the formation-vs-formation skirmish harness shared by the
# Monte Carlo balance tool and its CI smoke test. A composition is derived
# from a tactic definition's required_groups (the same rosters the tactic
# requirement validator enforces in real battles). Both armies spawn at
# mirrored cells on the battlefield and are driven by one identical, fully
# deterministic assignment rule - every second, a soldier without a living
# target attacks the nearest living enemy. No economy, no bots, no tactics -
# pure composition vs composition over the interactive terrain.

const FIXED_DT := 1.0 / 60.0
const COMBAT_EVERY := 1.0
const SIDE_A_ORIGIN := Vector2i(15, 9)
const SIDE_B_ORIGIN := Vector2i(25, 9)

const TacticDefinitionsScript := preload("res://scripts/tactic_definitions.gd")

# Tactic ids in their official numbering order.
static func formation_ids()->Array[String]:
        var ids:Array[String]=[]
        for tactic_id in TacticDefinitionsScript.TACTICS:
                ids.append(str(tactic_id))
        ids.sort_custom(func(a:String,b:String)->bool:
                return int(TacticDefinitionsScript.TACTICS[a]["number"])<int(TacticDefinitionsScript.TACTICS[b]["number"]))
        return ids

# The skirmish roster for one formation: for every required group, take
# minimum_total soldiers cycling through that group's unit-id pool.
static func build_composition(tactic_id:String)->Array[Resource]:
        var definition:Dictionary=TacticDefinitionsScript.TACTICS[tactic_id]
        var roster:Array[Resource]=[]
        for group in definition.get("required_groups",[]):
                var pool:Array=[]
                for unit_id in group.get("any_unit_ids",[]):pool.append(str(unit_id))
                for role_id in group.get("any_role_ids",[]):
                        if not pool.has(str(role_id)):pool.append(str(role_id))
                var minimum:int=int(group.get("minimum_total",1))
                for i in range(minimum):
                        var unit_id:String=pool[i%pool.size()]
                        var data:Resource=load("res://resources/soldiers/%s.tres"%unit_id)
                        if data!=null:roster.append(data)
        return roster

func spawn_army(game:Node, team:int, composition:Array[Resource], origin:Vector2i)->int:
        var spawned:int=0
        for i in range(composition.size()):
                var data:Resource=composition[i]
                var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
                game.add_child(unit)
                unit.set_team(team)
                unit.apply_soldier_data(data)
                var row:=i%10
                var column:=i/10
                var cell:=origin+Vector2i(column,row)+Vector2i(int(team)*-1*2,0)
                unit.position=game.grid_to_screen(cell)
                game.units.append(unit)
                spawned+=1
        return spawned

# One symmetric assignment sweep for both teams.
func combat_tick(game:Node)->void:
        for team_id in [0,1]:
                for unit in game.units:
                        if not is_instance_valid(unit) or unit.health<=0 or int(unit.team)!=team_id:continue
                        if unit.target!=null and is_instance_valid(unit.target) and unit.target.health>0:continue
                        var nearest:Node2D=null
                        var nearest_distance:=INF
                        for candidate in game.units:
                                if not is_instance_valid(candidate) or candidate.health<=0 or int(candidate.team)==team_id:continue
                                var d:float=unit.position.distance_to(candidate.position)
                                if d<nearest_distance:nearest_distance=d;nearest=candidate
                        if nearest!=null:unit.attack_target(nearest,false)

func living_side(game:Node, team:int)->int:
        var alive:int=0
        for unit in game.units:
                if is_instance_valid(unit) and unit.health>0 and int(unit.team)==team:alive+=1
        return alive

func clear_field(game:Node)->void:
        for unit in game.units:
                if is_instance_valid(unit):unit.queue_free()
        game.units.clear()

# One skirmish. Returns {"winner": 0|1|-1 (draw), "survivors_a": int,
# "survivors_b": int, "sim_seconds": float}. The game scene is provided by the
# caller and survives across skirmishes; this function owns the armies.
func run_skirmish(tree:SceneTree, game:Node, comp_a:Array[Resource], comp_b:Array[Resource], battle_seed:int, cap_seconds:float)->Dictionary:
        seed(battle_seed)
        clear_field(game)
        spawn_army(game,0,comp_a,SIDE_A_ORIGIN)
        spawn_army(game,1,comp_b,SIDE_B_ORIGIN)
        var sim_time:=0.0
        var next_combat:=COMBAT_EVERY
        var steps:int=int(cap_seconds/FIXED_DT)
        var winner:int=-1
        for step_index in range(steps):
                step_scene(game,FIXED_DT)
                sim_time+=FIXED_DT
                if sim_time>=next_combat:
                        combat_tick(game)
                        next_combat+=COMBAT_EVERY
                var a:int=living_side(game,0)
                var b:int=living_side(game,1)
                if a==0 or b==0:
                        winner=1 if a==0 else 0
                        break
                if int(sim_time)%5==0:
                        await tree.process_frame
        var survivors_a:int=living_side(game,0)
        var survivors_b:int=living_side(game,1)
        if winner<0:
                if survivors_a>survivors_b:winner=0
                elif survivors_b>survivors_a:winner=1
        return {"winner":winner,"survivors_a":survivors_a,"survivors_b":survivors_b,"sim_seconds":snappedf(sim_time,0.1)}

func step_scene(node:Node, dt:float)->void:
        if node.has_method("_process"):
                node.call("_process",dt)
        for child in node.get_children():
                step_scene(child,dt)

func make_game(tree:SceneTree)->Node:
        var game:Node=load("res://scenes/main.tscn").instantiate()
        tree.root.add_child(game)
        game.process_mode=Node.PROCESS_MODE_DISABLED
        await tree.process_frame
        game.enemy_enabled=false
        game.player_auto_attack=false
        return game
