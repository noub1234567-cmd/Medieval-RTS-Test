extends SceneTree

# E10 (phase 19): Monte Carlo balance - every formation against every
# formation, as many seeded skirmishes as the environment asks for.
#
# Environment knobs:
#   MC_REPS      skirmishes per ordered pair (default 2)
#   MC_CAP       sim-second cap per skirmish (default 30)
#   MC_SEED_BASE first seed; the rest derive deterministically (default 900000)
#   MC_OUT       output CSV path (default user://monte_carlo_matrix.csv)
#
# Output: a per-pair win table on stdout plus the full CSV. Also writes
# res://tools/monte_carlo_matrix.csv so the report lands inside the project.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tools/monte_carlo_balance.gd

const SkirmishScript := preload("res://tools/skirmish_battle.gd")

func _initialize()->void:
        var reps:int=int(OS.get_environment("MC_REPS")) if OS.get_environment("MC_REPS")!="" else 2
        var cap:float=float(OS.get_environment("MC_CAP")) if OS.get_environment("MC_CAP")!="" else 30.0
        var seed_base:int=int(OS.get_environment("MC_SEED_BASE")) if OS.get_environment("MC_SEED_BASE")!="" else 900000
        var ids:Array[String]=SkirmishScript.formation_ids()
        var skirmish:RefCounted=SkirmishScript.new()
        var game:Node=await skirmish.make_game(self)
        var compositions:Dictionary={}
        for id in ids:
                compositions[id]=skirmish.build_composition(id)
        print("MONTE CARLO: %d formations x %d formations x %d reps, cap %.0fs"%[ids.size(),ids.size(),reps,cap])
        var matrix:Dictionary={}
        var total:int=ids.size()*ids.size()*reps
        var done:int=0
        for a in ids:
                for b in ids:
                        var a_wins:int=0
                        var b_wins:int=0
                        var draws:int=0
                        var margin_sum:int=0
                        for rep in range(reps):
                                # Deterministic per-pair-per-rep seed derived from the official
                                # tactic numbers, so the same invocation always replays the
                                # same skirmish set.
                                var battle_seed:int=seed_base+(TacticDefinitions_number(a)*100)+(TacticDefinitions_number(b)*10)+rep
                                var result:Dictionary=await skirmish.run_skirmish(self,game,compositions[a],compositions[b],battle_seed,cap)
                                if int(result["winner"])==0:a_wins+=1
                                elif int(result["winner"])==1:b_wins+=1
                                else:draws+=1
                                margin_sum+=int(result["survivors_a"])-int(result["survivors_b"])
                                done+=1
                                if done%64==0:print("  progress %d/%d"%[done,total])
                        matrix["%s|%s"%[a,b]]={"a_wins":a_wins,"b_wins":b_wins,"draws":draws,"margin":margin_sum}
        var csv:=FileAccess.open("res://tools/monte_carlo_matrix.csv",FileAccess.WRITE)
        if csv!=null:
                var header: Array = ["attacker","defender","a_wins","b_wins","draws","reps","margin_sum"]
                var header_line: String = ",".join(header)
                csv.store_line(header_line)
                for a in ids:
                        var cells:Array=[]
                        for b in ids:
                                var cell:Dictionary=matrix["%s|%s"%[a,b]]
                                cells.append("%d-%d-%d"%[int(cell["a_wins"]),int(cell["b_wins"]),int(cell["draws"])])
                                csv.store_line("%s,%s,%d,%d,%d,%d,%d"%[a,b,int(cell["a_wins"]),int(cell["b_wins"]),int(cell["draws"]),reps,int(cell["margin"])])
                        print("%s: %s"%[a," | ".join(cells)])
                csv.close()
                print("CSV written to res://tools/monte_carlo_matrix.csv")
        quit(0)

static func TacticDefinitions_number(tactic_id:String)->int:
        var defs:RefCounted=load("res://scripts/tactic_definitions.gd")
        return int(defs.TACTICS[tactic_id]["number"])
