extends RefCounted

# Enemy strategy. The AI plays by the same rules as the player: it has workers that gather
# resources from the map and deliver them to storage, builds every structure on a construction
# site that a worker finishes, pays the shared building_cost table, respects population and
# storage limits, and trains soldiers that carry SoldierData (class bonuses, armor, roles).

const DIFFICULTIES:={
        "Easy":{"cooldown":1.4,"squad":-1,"walls":false,"traps":0,"workers":5},
        "Normal":{"cooldown":1.0,"squad":0,"walls":true,"traps":0,"workers":7},
        "Hard":{"cooldown":0.75,"squad":2,"walls":true,"traps":4,"workers":9}
}
const DIFFICULTY_ORDER:=["Easy","Normal","Hard"]
# B4 (phase 13): enemy archetypes. A deterministic hash of the match seed picks
# one, giving every match a different enemy personality while tests (seed 0)
# always resolve to "balanced" - their expected build order and counts are
# byte-for-byte unchanged. Archetypes deliberately do NOT touch next_building:
# the build order defines the tested walls/traps counts, so personalities vary
# only HOW the enemy fights (wave cadence, squad size, troop mix, smith path).
const ARCHETYPE_LIST:=["balanced","aggressive","economic","fortress"]
const ARCHETYPES:={
        "balanced":{"cooldown_mult":1.0,"squad_bonus":0,"workers_bonus":0,"smith":"auto"},
        "aggressive":{"cooldown_mult":0.85,"squad_bonus":1,"workers_bonus":0,"smith":"attack"},
        "economic":{"cooldown_mult":1.15,"squad_bonus":-1,"workers_bonus":2,"smith":"attack"},
        "fortress":{"cooldown_mult":1.0,"squad_bonus":0,"workers_bonus":0,"smith":"defense"}
}
# Roster weight multipliers per archetype (troop mix personality).
const ARCHETYPE_WEIGHTS:={
        "aggressive":{"light_cavalry":1.3,"heavy_cavalry":1.3,"spearman":1.2,"heavy_infantry":1.2},
        "economic":{"spearman":1.1},
        "fortress":{"archer":1.3,"crossbowman":1.3}
}

# Stable FNV-1a over the decimal seed string - no RNG consumption, identical on
# every machine, so the same seed always yields the same personality.
static func fnv1a(text:String)->int:
        var hash_value:=2166136261
        for i in range(text.length()):
                hash_value=(hash_value^text.unicode_at(i))*16777619
        return hash_value & 0x7fffffff

static func archetype_for_seed(seed_value:int)->String:
        if seed_value<=0:return "balanced"
        return ARCHETYPE_LIST[fnv1a(str(seed_value))%ARCHETYPE_LIST.size()]

const MAX_WORKERS:=16
const MAX_HOUSES:=6
# An L-shaped wall facing the player's side with two wide gaps so the AI's own army can still leave.
const WALL_CELLS:=[Vector2i(21,21),Vector2i(21,23),Vector2i(21,29),Vector2i(21,27),Vector2i(23,21),Vector2i(29,21),Vector2i(27,21)]
# Hidden traps sit in front of the wall gaps, where attackers funnel through.
const TRAP_CELLS:=[Vector2i(21,26),Vector2i(26,21),Vector2i(19,25),Vector2i(25,19),Vector2i(20,23),Vector2i(23,20)]
const BASE_CELL:=Vector2i(28,28)
const MAX_SQUAD:=14
# Gathering priorities: wood and gold feed construction and soldiers; farms already give free food.
const GATHER_WEIGHTS:={"wood":3.0,"gold":2.0,"food":1.0,"stone":1.0}
const STRATEGY_EVERY_TICKS:=4

var tick_count:int=0
# M3 companion: building types whose spot is currently unplaceable, with the
# tick_count at which they become eligible again (see strategy_step).
var blocked_until:Dictionary={}

# Candidate building spots around the base, nearest first.
static func ring_cells()->Array:
        var cells:Array=[]
        for dx in range(-8,9,2):
                for dy in range(-8,9,2):
                        if absi(dx)<2 and absi(dy)<2:continue
                        cells.append(Vector2i(dx,dy))
        cells.sort_custom(func(a:Vector2i,b:Vector2i)->bool:return a.length_squared()<b.length_squared())
        return cells

static func tower_cell(index:int)->Vector2i:
        var line:=[Vector2i(23,23),Vector2i(23,26),Vector2i(26,23),Vector2i(22,25),Vector2i(25,22),Vector2i(21,24)]
        return line[index%line.size()]

func tower_count(game:Node)->int:
        return count_type(game,"Guard Tower")+count_type(game,"Archer Tower")+count_type(game,"Cannon Tower")

func count_type(game:Node,type:String,only_complete:bool=false)->int:
        var count:=0
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.building_type==type and (b.is_complete or not only_complete):count+=1
        return count

func enemy_workers(game:Node)->Array:
        var workers:Array=[]
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.health>0 and u.soldier_data==null:workers.append(u)
        return workers

func can_afford(game:Node,type:String)->bool:
        if not game.building_cost.has(type):return false
        var cost:Dictionary=game.building_cost[type]
        for key in cost:
                if int(game.enemy_resources.get(key,0))<int(cost[key]):return false
        return true

# Picks a valid spot for the building type; fixed cells for towers, walls and traps.
func find_spot(game:Node,type:String)->Variant:
        # M3: the fixed cells (towers/walls/traps) were returned unchecked, so the
        # enemy could lay a building over a player building, a resource node or
        # a tree that claimed the cell first (create_enemy_building never checks
        # occupancy). Validate the fixed cell exactly like any other spot.
        # Towers fall back to the base ring when their fixed cell is blocked
        # (a camping unit, a claimed tree): the tower cap in next_building
        # (mini(level,5)) bounds how many can exist either way. Walls and
        # traps deliberately do NOT fall back - they are a fixed defensive
        # line, and re-routing them into the base ring produced a layered
        # fortress the player bot cannot crack (seed 1337 flipped to a
        # 38-building enemy). A blocked wall/trap cell is simply skipped and
        # retried on a later strategy tick; strategy_step keeps the economy
        # running meanwhile.
        if type in ["Guard Tower","Archer Tower","Cannon Tower"]:
                var fixed_pos:Vector2=game.grid_to_screen(tower_cell(tower_count(game)))
                if game.is_placement_spot_valid(type,fixed_pos,true):return fixed_pos
        elif type=="Wall":
                # M3: first free designed cell, in line order - a permanently
                # blocked cell (an economy building claimed it) must not stall
                # the rest of the wall line.
                for wall_cell in WALL_CELLS:
                        var wall_pos:Vector2=game.grid_to_screen(wall_cell)
                        if game.is_placement_spot_valid(type,wall_pos,true):return wall_pos
                return null
        elif type=="Spike Trap" or type=="Pit Trap":
                # M3: same first-free-cell scan as walls - the count-indexed
                # cell stayed blocked forever when a wall ended up 36px from it
                # (cells 0/4/5 in the seed 1337 probe) and the trap line never
                # started.
                for trap_cell in TRAP_CELLS:
                        var trap_pos:Vector2=game.grid_to_screen(trap_cell)
                        if game.is_placement_spot_valid(type,trap_pos,true):return trap_pos
                return null
        for offset in ring_cells():
                var pos:Vector2=game.grid_to_screen(BASE_CELL+offset)
                if game.is_placement_spot_valid(type,pos):return pos
        return null

# Pays the shared cost, lays a construction site and sends the nearest idle worker to build it.
func build(game:Node,type:String)->Node2D:
        if not can_afford(game,type):return null
        var spot:Variant=find_spot(game,type)
        if spot==null:return null
        var cost:Dictionary=game.building_cost[type]
        for key in cost:game.enemy_resources[key]=int(game.enemy_resources[key])-int(cost[key]);game.economy_ledger_spend(1,key,int(cost[key]))
        var site:Node2D=game.create_enemy_building(type,spot,false)
        assign_builder(game,site)
        return site

func assign_builder(game:Node,site:Node2D)->bool:
        var builder:Node2D=null
        var nearest:=INF
        # Prefer idle workers; otherwise pull a gatherer that is not carrying cargo off its task.
        for allow_busy in [false,true]:
                for worker in enemy_workers(game):
                        if allow_busy:
                                if worker.build_target_site!=null or worker.carried_amount>0 or worker.sheltered:continue
                        elif not game.is_worker_idle(worker):continue
                        var d:float=worker.position.distance_to(site.position)
                        if d<nearest:
                                nearest=d
                                builder=worker
                if builder!=null:break
        if builder==null:return false
        builder.build_target(site)
        return true

# Decide the next building according to the current threat level (0..5).
func next_building(game:Node,level:int,blocked:Dictionary={}) -> String:
        # M3 companion: `blocked` lists building types whose spot is currently
        # unplaceable (see strategy_step). Skipping them lets lower priorities
        # proceed instead of freezing the whole build order behind one blocked
        # cell (walls stuck at 5/7 starved the trap line in seed 1337 probes).
        if game.enemy_population>=game.enemy_population_cap-1 and count_type(game,"House")<MAX_HOUSES and not blocked.has("House"):return "House"
        # Core economy first, then the military buildings, then more economy.
        if count_type(game,"Farm")<2 and not blocked.has("Farm"):return "Farm"
        if count_type(game,"Lumber Mill")<1 and not blocked.has("Lumber Mill"):return "Lumber Mill"
        if count_type(game,"Gold Mine")<1 and not blocked.has("Gold Mine"):return "Gold Mine"
        if level>=1 and count_type(game,"Archery Range")<1 and not blocked.has("Archery Range"):return "Archery Range"
        if level>=2 and count_type(game,"Stable")<1 and not blocked.has("Stable"):return "Stable"
        if level>=2 and count_type(game,"Quarry")<1 and not blocked.has("Quarry"):return "Quarry"
        if level>=3 and count_type(game,"Blacksmith")<1 and not blocked.has("Blacksmith"):return "Blacksmith"
        if level>=1 and tower_count(game)<mini(level,5):
                if count_type(game,"Guard Tower")<1 and not blocked.has("Guard Tower"):return "Guard Tower"
                if level>=2 and count_type(game,"Archer Tower")<2 and not blocked.has("Archer Tower"):return "Archer Tower"
                if level>=4 and count_type(game,"Cannon Tower")<1 and not blocked.has("Cannon Tower"):return "Cannon Tower"
                if not blocked.has("Guard Tower"):return "Guard Tower"
        if level>=3 and count_type(game,"Barracks")<2 and not blocked.has("Barracks"):return "Barracks"
        if level>=3 and count_type(game,"Generals Hall")<1 and not blocked.has("Generals Hall"):return "Generals Hall"
        if level>=3 and count_type(game,"Siege Workshop")<1 and not blocked.has("Siege Workshop"):return "Siege Workshop"
        if level>=3 and count_type(game,"Healing Center")<1 and not blocked.has("Healing Center"):return "Healing Center"
        if level>=4 and count_type(game,"Keep")<1 and not blocked.has("Keep"):return "Keep"
        var settings:Dictionary=DIFFICULTIES[game.enemy_difficulty]
        if bool(settings["walls"]) and level>=2 and count_type(game,"Wall")<WALL_CELLS.size() and not blocked.has("Wall"):return "Wall"
        var trap_count:=count_type(game,"Spike Trap")+count_type(game,"Pit Trap")
        if level>=2 and trap_count<mini(int(settings["traps"]),TRAP_CELLS.size()) and not blocked.has("Spike Trap") and not blocked.has("Pit Trap"):
                return "Spike Trap" if trap_count%2==0 else "Pit Trap"
        if count_type(game,"Farm")<2+level/2 and not blocked.has("Farm"):return "Farm"
        if count_type(game,"Gold Mine")<1+level/2 and not blocked.has("Gold Mine"):return "Gold Mine"
        if count_type(game,"Lumber Mill")<1+level/3 and not blocked.has("Lumber Mill"):return "Lumber Mill"
        return ""


func target_worker_count(game:Node)->int:
        var base:int=int(DIFFICULTIES[game.enemy_difficulty]["workers"])
        base+=int(ARCHETYPES.get(str(game.enemy_archetype),{}).get("workers_bonus",0))
        return mini(MAX_WORKERS,base+game.enemy_attack_level/2)

# --- Economy: workers build unfinished sites first, then gather where the stock is thinnest. ---

func gathered_type(worker:Node2D)->String:
        var node:Variant=worker.harvest_target_node if is_instance_valid(worker.harvest_target_node) else worker.resume_harvest_node
        if is_instance_valid(node):return str(node.resource_type)
        return str(worker.carried_type) if worker.carried_amount>0 else ""

func choose_gather_type(game:Node,workers:Array)->String:
        var counts:Dictionary={"wood":0,"gold":0,"food":0,"stone":0}
        for worker in workers:
                var kind:=gathered_type(worker)
                if counts.has(kind):counts[kind]+=1
        var best:=""
        var best_score:=INF
        for kind in GATHER_WEIGHTS:
                if kind=="stone" and game.enemy_attack_level<2:continue
                if game.get_nearest_resource_node(game.grid_to_screen(BASE_CELL),kind)==null:continue
                var score:float=(float(counts[kind])+0.5)/float(GATHER_WEIGHTS[kind])
                if score<best_score:
                        best_score=score
                        best=kind
        return best

func economy_step(game:Node)->void:
        if game.enemy_worker_training_remaining<=0.0 and enemy_workers(game).size()<target_worker_count(game):
                game.enemy_start_worker_training()
        var workers:Array=enemy_workers(game)
        # Unfinished sites without a builder get the nearest idle worker.
        for site in game.enemy_buildings:
                if not is_instance_valid(site) or site.is_complete or site.health<=0:continue
                var has_builder:=false
                for worker in workers:
                        if worker.build_target_site==site:has_builder=true;break
                if not has_builder:assign_builder(game,site)
        # Remaining idle workers gather.
        var base_pos:Vector2=game.grid_to_screen(BASE_CELL)
        for worker in workers:
                if not game.is_worker_idle(worker):continue
                var kind:=choose_gather_type(game,workers)
                if kind=="":break
                var node:Node2D=game.get_nearest_resource_node(base_pos,kind)
                if node!=null:worker.harvest_target(node)

# --- Blacksmith: pick one permanent path, then buy that path's upgrades for each troop group. ---

func blacksmith_step(game:Node)->void:
        if game.enemy_blacksmith_level()<1:return
        if game.enemy_blacksmith_path=="":
                # B4: the archetype picks the permanent smith path ("auto" keeps
                # the original rule - Hard favours defence, otherwise attack).
                var smith_choice:String=str(ARCHETYPES.get(str(game.enemy_archetype),{}).get("smith","auto"))
                if smith_choice=="auto":
                        game.enemy_blacksmith_path="defense" if game.enemy_difficulty=="Hard" else "attack"
                else:
                        game.enemy_blacksmith_path=smith_choice
        for group in ["barracks","archery","stable"]:
                if game.purchase_enemy_blacksmith_upgrade(group+"_"+game.enemy_blacksmith_path):return

# --- Military ---

# Siege engines cost wood, gold and stone (same prices as the player's Siege Workshop buttons).
const SIEGE_COSTS:={"battering_ram":{"wood":180,"gold":100,"stone":100},"catapult":{"wood":200,"gold":100,"stone":150},"siege_tower":{"wood":250,"gold":150,"stone":200}}

# Candidate soldiers: [SoldierData, producing building type, weight, minimum level, army cap].
func roster(game:Node)->Array:
        return [
                [game.SPEARMAN_DATA,"Barracks",3.0,0,99],
                [game.LIGHT_INFANTRY_DATA,"Barracks",1.0,0,99],
                [game.HEAVY_INFANTRY_DATA,"Barracks",1.5,2,99],
                [game.LARGE_SHIELD_BEARER_DATA,"Barracks",1.0,2,99],
                [game.ARCHER_DATA,"Archery Range",2.0,1,99],
                [game.CROSSBOWMAN_DATA,"Archery Range",1.0,3,99],
                [game.LIGHT_CAVALRY_DATA,"Stable",1.0,2,99],
                [game.HEAVY_CAVALRY_DATA,"Stable",1.0,4,99],
                [game.BATTERING_RAM_DATA,"Siege Workshop",0.5,3,2],
                [game.CATAPULT_DATA,"Siege Workshop",0.4,4,2],
                # The same support and transport units the player can train.
                [game.SCOUT_DATA,"Town Center",0.3,0,2],
                [game.MEDIC_DATA,"Healing Center",0.6,3,3],
                [game.SIEGE_TOWER_DATA,"Siege Workshop",0.3,4,1]
        ]

func count_army_of(game:Node,unit_id:String)->int:
        var count:=0
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.health>0 and u.soldier_data!=null and u.soldier_data.unit_id==unit_id:count+=1
        return count

# Highest completed Healing Center upgrade level (the player needs Level 2 for medics).
func healing_center_level(game:Node)->int:
        var level:=0
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.is_complete and b.building_type=="Healing Center":level=maxi(level,int(b.building_upgrade_level))
        return level

# Resource cost of one unit: SoldierData food/gold, or the siege table.
func unit_cost(data:Resource)->Dictionary:
        if SIEGE_COSTS.has(data.unit_id):return SIEGE_COSTS[data.unit_id]
        return {"food":data.food_cost,"gold":data.gold_cost}

func can_pay(game:Node,cost:Dictionary)->bool:
        for key in cost:
                if int(game.enemy_resources.get(key,0))<int(cost[key]):return false
        return true

func choose_recruit(game:Node,level:int)->Array:
        var best:Array=[]
        var best_score:=INF
        for entry in roster(game):
                var data:Resource=entry[0]
                if level<int(entry[3]) or count_type(game,entry[1],true)==0:continue
                if not can_pay(game,unit_cost(data)):continue
                if game.enemy_population+data.population_cost>game.enemy_population_cap:continue
                var owned:=count_army_of(game,data.unit_id)
                if owned>=int(entry[4]):continue
                # The medic needs a Level 2 Healing Center, exactly like the player's requirement.
                if data.unit_id=="medic" and healing_center_level(game)<2:continue
                # Keep the army balanced: favour the type that is furthest below its weight.
                # B4: the archetype personality shifts the mix weights.
                var archetype_weight:=float(ARCHETYPE_WEIGHTS.get(str(game.enemy_archetype),{}).get(str(data.unit_id),1.0))
                var score:=float(owned)/maxf(0.1,float(entry[2])*archetype_weight)
                # Scarce special units (scout, medic, siege tower) train before the growing
                # army fills the population cap — without this they would almost never appear.
                if int(entry[4])<=3:score-=0.5
                if score<best_score:
                        best_score=score
                        best=entry
        return best

func recruit(game:Node,level:int)->Node2D:
        var entry:=choose_recruit(game,level)
        if entry.is_empty():return null
        var data:Resource=entry[0]
        var producer:Node2D=null
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.is_complete and b.building_type==entry[1]:
                        producer=b
                        break
        if producer==null:return null
        var cost:Dictionary=unit_cost(data)
        for key in cost:game.enemy_resources[key]=int(game.enemy_resources[key])-int(cost[key]);game.economy_ledger_spend(1,key,int(cost[key]))
        game.enemy_population+=data.population_cost
        var soldier:Node2D=game.UnitScene.instantiate()
        game.add_child(soldier)
        soldier.apply_soldier_data(data)
        soldier.set_team(1)
        soldier.position=game.find_spawn_position(producer.position)
        game.units.append(soldier)
        # A1 stats (phase 13): the result screen counts enemy recruits too.
        game.stat_enemy_recruits+=1
        var smith_group:String=str(game.BLACKSMITH_GROUP_BY_UNIT.get(data.unit_id,""))
        if smith_group!="":game.apply_blacksmith_bonuses(soldier,smith_group)
        return soldier

func army_size(game:Node)->int:
        var count:=0
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.health>0 and u.soldier_data!=null:count+=1
        return count

# One AI tick (every 2 seconds): the economy runs every tick, the strategy every fourth.
func step(game:Node)->void:
        tick_count+=1
        economy_step(game)
        if tick_count%STRATEGY_EVERY_TICKS==0:strategy_step(game)
        if tick_count%(STRATEGY_EVERY_TICKS*2)==0:blacksmith_step(game)
        if tick_count%(STRATEGY_EVERY_TICKS*2)==0:generals_step(game)
        if tick_count%(STRATEGY_EVERY_TICKS*2)==1:upgrades_step(game)

# Generals: the AI recruits from its own pool like the player does, one living general at a time.
func generals_step(game:Node)->void:
        if count_type(game,"Generals Hall",true)==0:return
        for u in game.units:
                if is_instance_valid(u) and u.team==1 and u.health>0 and u.is_general:return
        var general_id:String=game.best_enemy_general()
        if general_id!="":game.recruit_enemy_general(general_id)

# Building upgrades mirror the player's path: Town Center Level 2 first, then Blacksmith
# and Healing Center (the latter unlocks tier-2 smith purchases and medics), and finally
# the Keep - whose level 2 unlocks the stone attack (M9). Without the Keep here the
# enemy stone attack would stay latent dead code, the exact trap documented in H4/H5.
func upgrades_step(game:Node)->void:
        for type in ["Town Center","Blacksmith","Healing Center","Keep"]:
                var structure:Node2D=null
                for b in game.enemy_buildings:
                        if is_instance_valid(b) and b.health>0 and b.is_complete and b.building_type==type:
                                structure=b
                                break
                if structure==null:continue
                var level:int=int(structure.town_center_level) if type=="Town Center" else int(structure.building_upgrade_level)
                if level>=2:continue
                if game.upgrade_enemy_building(structure):return

func strategy_step(game:Node)->void:
        var level:int=game.enemy_attack_level
        # M3 companion fix: when the wanted building's cell is permanently or
        # temporarily unplaceable (a wall line cell taken by an economy
        # building, a trap cell blocked by an earlier wall), the type must not
        # freeze the whole build order: it is skipped for a few ticks so lower
        # priorities (traps behind an unfinished wall line, extra farms) still
        # execute, and the economy never idles in the "saving" state while
        # resources pile up unspent.
        for btype in blocked_until.keys():
                if tick_count>=int(blocked_until[btype]):blocked_until.erase(btype)
        var wanted:=next_building(game,level,blocked_until)
        var saving:=false
        if wanted!="":
                if find_spot(game,wanted)==null:
                        blocked_until[wanted]=tick_count+8
                else:
                        saving=build(game,wanted)==null
        # While saving for a needed building, only keep a small defensive core instead of spending everything on troops.
        if saving and army_size(game)>=4:return
        var recruited:=0
        while recruited<2 and recruit(game,level)!=null:
                recruited+=1
        # E2 (phase 17): landmark capture - the enemy bot contests Shrines and
        # Ruins inside its reach, mirroring the player bot's dispatch exactly
        # so neither side gets a systematic capture advantage.
        landmark_step(game)

# E2 (phase 17): landmark capture dispatch for team 1. Nearest two idle
# soldiers march to the closest unclaimed/enemy landmark; the courier flag
# suppresses idle auto-acquire during the march and releases on arrival.
const LANDMARK_DISPATCH_RADIUS := 2400.0

func landmark_step(game:Node)->void:
        if not ("landmarks" in game):return
        # E9 balance fix: mirrored mid-game gate - see player_bot.landmark_step.
        # The enemy side waits for its own first attack wave instead.
        if float(game.get("sim_time"))<180.0:return
        if int(game.get("enemy_attack_level"))<1:return
        # E9 fix (phase 20): mirrored readiness gate - the enemy contests
        # landmarks only once its own army counts ten soldiers or more.
        var soldier_count:int=0
        for u in game.units:
                if is_instance_valid(u) and int(u.get("team"))==1 and int(u.get("health"))>0 and u.get("soldier_data")!=null:soldier_count+=1
        if soldier_count<10:return
        var base:Vector2=game.grid_to_screen(BASE_CELL)
        var best:Node2D=null
        var best_distance:float=LANDMARK_DISPATCH_RADIUS
        for landmark in game.landmarks:
                if not is_instance_valid(landmark):continue
                if int(landmark.get("team"))==1:continue
                var d:float=base.distance_to(landmark.position)
                if d<best_distance:
                        best_distance=d
                        best=landmark
        if best==null:return
        var active:=0
        for u in game.units:
                if is_instance_valid(u) and int(u.get("team"))==1 and u.get("landmark_capture_target")==best:
                        if not bool(u.get("moving")) and not bool(u.get("path_pending")):
                                u.set("landmark_capture_target",null)
                        else:
                                active+=1
        if active>=2:return
        var sent:=0
        for u in game.units:
                if sent>=2-active:break
                if not is_instance_valid(u) or int(u.get("team"))!=1 or int(u.get("health"))<=0:continue
                if u.get("soldier_data")==null:continue
                if u.get("landmark_capture_target")!=null:continue
                if bool(u.get("moving")) or bool(u.get("path_pending")) or u.get("target")!=null:continue
                u.set("landmark_capture_target",best)
                u.move_to(best.position+Vector2(float(sent)*18.0-9.0,10.0))
                sent+=1

# Squad size scales with the threat level; the target is the player's building closest to the enemy base.
static func squad_size_for(level:int,difficulty:String="Normal",archetype:String="balanced")->int:
        var archetype_bonus:int=int(ARCHETYPES.get(archetype,{}).get("squad_bonus",0))
        return clampi(3+level*2+int(DIFFICULTIES[difficulty]["squad"])+archetype_bonus,2,MAX_SQUAD+2)

static func attack_cooldown_for(level:int,difficulty:String="Normal",archetype:String="balanced")->float:
        var archetype_mult:=float(ARCHETYPES.get(archetype,{}).get("cooldown_mult",1.0))
        return maxf(15.0,(42.0-float(level)*4.0)*float(DIFFICULTIES[difficulty]["cooldown"])*archetype_mult)

static func pick_attack_target(game:Node)->Node2D:
        var base:Vector2=game.grid_to_screen(BASE_CELL)
        var best:Node2D=null
        var best_distance:=INF
        for b in game.buildings:
                if not is_instance_valid(b) or b.health<=0 or b.is_terrain_work():continue
                var d:=base.distance_to(b.position)
                # Military and defensive buildings are slightly preferred.
                if b.building_type in ["Barracks","Archery Range","Stable","Guard Tower","Archer Tower","Cannon Tower"]:d*=0.8
                if d<best_distance:
                        best_distance=d
                        best=b
        return best
