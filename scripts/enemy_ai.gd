extends RefCounted

# Enemy strategy: a real build order, income from its economic buildings and a mixed army
# of soldiers that carry SoldierData (so class bonuses, armor and roles apply to them).

const CATALOG:={
	"Enemy House":{"wood":100,"gold":50,"hp":250},
	"Enemy Farm":{"wood":80,"gold":30,"hp":250},
	"Enemy Lumber Mill":{"wood":120,"gold":40,"hp":300},
	"Enemy Gold Mine":{"wood":120,"gold":40,"hp":300},
	"Enemy Barracks":{"wood":150,"gold":80,"hp":300},
	"Enemy Archery Range":{"wood":160,"gold":90,"hp":300},
	"Enemy Stable":{"wood":180,"gold":100,"hp":300},
	"Enemy Guard Tower":{"wood":120,"gold":60,"hp":450},
	"Enemy Wall":{"wood":25,"gold":5,"hp":200},
	"Spike Trap":{"wood":30,"gold":15,"hp":40},
	"Pit Trap":{"wood":40,"gold":10,"hp":40}
}
# Threat tuning per difficulty. "traps" is the number of hidden traps the AI may lay.
const DIFFICULTIES:={
	"Easy":{"income":0.75,"cooldown":1.4,"squad":-1,"walls":false,"traps":0},
	"Normal":{"income":1.0,"cooldown":1.0,"squad":0,"walls":true,"traps":0},
	"Hard":{"income":1.35,"cooldown":0.75,"squad":2,"walls":true,"traps":4}
}
const DIFFICULTY_ORDER:=["Easy","Normal","Hard"]
# An L-shaped wall facing the player's side with two wide gaps so the AI's own army can still leave.
const WALL_CELLS:=[Vector2i(21,21),Vector2i(21,23),Vector2i(21,29),Vector2i(21,27),Vector2i(23,21),Vector2i(29,21),Vector2i(27,21)]
# Hidden traps sit in front of the wall gaps, where attackers funnel through.
const TRAP_CELLS:=[Vector2i(21,26),Vector2i(26,21),Vector2i(19,25),Vector2i(25,19),Vector2i(20,23),Vector2i(23,20)]
const COLORS:={
	"Enemy House":Color(0.62,0.3,0.25),"Enemy Farm":Color(0.62,0.5,0.22),"Enemy Lumber Mill":Color(0.3,0.45,0.22),
	"Enemy Gold Mine":Color(0.68,0.55,0.2),"Enemy Barracks":Color(0.55,0.2,0.2),"Enemy Archery Range":Color(0.5,0.28,0.2),
	"Enemy Stable":Color(0.58,0.3,0.2),"Enemy Guard Tower":Color(0.5,0.22,0.3),"Enemy Wall":Color(0.42,0.36,0.34),
	"Spike Trap":Color(0.5,0.5,0.55),"Pit Trap":Color(0.28,0.2,0.12)
}
const BASE_CELL:=Vector2i(28,28)
const MAX_POPULATION_CAP:=44
const MAX_SQUAD:=14

var used_slots:int=0

# Free build cells around the base. Towers use the side that faces the player.
static func slot_cell(index:int)->Vector2i:
	var ring:=[Vector2i(-2,-2),Vector2i(0,-2),Vector2i(2,-2),Vector2i(-2,2),Vector2i(2,2),Vector2i(-4,0),Vector2i(4,0),Vector2i(0,4),Vector2i(0,-4),
		Vector2i(-4,-4),Vector2i(4,-4),Vector2i(-4,4),Vector2i(4,4),Vector2i(-2,-4),Vector2i(2,-4),Vector2i(-4,2),Vector2i(-4,-2),Vector2i(4,2),Vector2i(2,4),Vector2i(-2,4)]
	return BASE_CELL+ring[index%ring.size()]

static func tower_cell(index:int)->Vector2i:
	var line:=[Vector2i(23,23),Vector2i(23,26),Vector2i(26,23),Vector2i(22,25),Vector2i(25,22)]
	return line[index%line.size()]

func count_type(game:Node,type:String)->int:
	var count:=0
	for b in game.enemy_buildings:
		if is_instance_valid(b) and b.health>0 and b.building_type==type:count+=1
	return count

func can_afford_building(game:Node,type:String)->bool:
	var cost:Dictionary=CATALOG[type]
	return game.enemy_resources.wood>=int(cost["wood"]) and game.enemy_resources.gold>=int(cost["gold"])

func build(game:Node,type:String)->bool:
	if not CATALOG.has(type) or not can_afford_building(game,type):return false
	game.enemy_resources.wood-=int(CATALOG[type]["wood"])
	game.enemy_resources.gold-=int(CATALOG[type]["gold"])
	var cell:Vector2i
	if type=="Enemy Guard Tower":
		cell=tower_cell(count_type(game,type))
	elif type=="Enemy Wall":
		cell=WALL_CELLS[mini(count_type(game,type),WALL_CELLS.size()-1)]
	elif type=="Spike Trap" or type=="Pit Trap":
		cell=TRAP_CELLS[mini(count_type(game,"Spike Trap")+count_type(game,"Pit Trap"),TRAP_CELLS.size()-1)]
	else:
		cell=slot_cell(used_slots)
		used_slots+=1
	game.create_enemy_building(type,game.grid_to_screen(cell))
	if type=="Enemy House":game.enemy_population_cap=mini(game.enemy_population_cap+4,MAX_POPULATION_CAP)
	return true

# Decide the next building according to the current threat level (0..5).
func next_building(game:Node,level:int)->String:
	if game.enemy_population>=game.enemy_population_cap-1 and game.enemy_population_cap<MAX_POPULATION_CAP:return "Enemy House"
	# Core economy first, then the military buildings, then more economy.
	if count_type(game,"Enemy Farm")<2:return "Enemy Farm"
	if count_type(game,"Enemy Lumber Mill")<1:return "Enemy Lumber Mill"
	if count_type(game,"Enemy Gold Mine")<1:return "Enemy Gold Mine"
	if level>=1 and count_type(game,"Enemy Archery Range")<1:return "Enemy Archery Range"
	if level>=2 and count_type(game,"Enemy Stable")<1:return "Enemy Stable"
	if level>=1 and count_type(game,"Enemy Guard Tower")<mini(level,3):return "Enemy Guard Tower"
	if level>=3 and count_type(game,"Enemy Barracks")<2:return "Enemy Barracks"
	var settings:Dictionary=DIFFICULTIES[game.enemy_difficulty]
	if bool(settings["walls"]) and level>=2 and count_type(game,"Enemy Wall")<WALL_CELLS.size():return "Enemy Wall"
	var trap_count:=count_type(game,"Spike Trap")+count_type(game,"Pit Trap")
	if level>=2 and trap_count<mini(int(settings["traps"]),TRAP_CELLS.size()):
		return "Spike Trap" if trap_count%2==0 else "Pit Trap"
	if count_type(game,"Enemy Farm")<2+level/2:return "Enemy Farm"
	if count_type(game,"Enemy Gold Mine")<1+level/2:return "Enemy Gold Mine"
	if count_type(game,"Enemy Lumber Mill")<1+level/3:return "Enemy Lumber Mill"
	return ""

func collect_income(game:Node)->void:
	var income:float=float(DIFFICULTIES[game.enemy_difficulty]["income"])
	game.enemy_resources.food+=roundi(float(10+16*count_type(game,"Enemy Farm"))*income)
	game.enemy_resources.wood+=roundi(float(12+14*count_type(game,"Enemy Lumber Mill"))*income)
	game.enemy_resources.gold+=roundi(float(8+14*count_type(game,"Enemy Gold Mine"))*income)

# Candidate soldiers: [SoldierData, producing building type, weight, minimum level].
func roster(game:Node)->Array:
	return [
		[game.SPEARMAN_DATA,"Enemy Barracks",3.0,0],
		[game.LARGE_SHIELD_BEARER_DATA,"Enemy Barracks",1.0,2],
		[game.ARCHER_DATA,"Enemy Archery Range",2.0,1],
		[game.CROSSBOWMAN_DATA,"Enemy Archery Range",1.0,3],
		[game.LIGHT_CAVALRY_DATA,"Enemy Stable",1.0,2],
		[game.HEAVY_CAVALRY_DATA,"Enemy Stable",1.0,4]
	]

func count_army_of(game:Node,unit_id:String)->int:
	var count:=0
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.health>0 and u.soldier_data!=null and u.soldier_data.unit_id==unit_id:count+=1
	return count

func choose_recruit(game:Node,level:int)->Array:
	var best:Array=[]
	var best_score:=INF
	for entry in roster(game):
		var data:Resource=entry[0]
		if level<int(entry[3]) or count_type(game,entry[1])==0:continue
		if game.enemy_resources.food<data.food_cost or game.enemy_resources.gold<data.gold_cost:continue
		if game.enemy_population+data.population_cost>game.enemy_population_cap:continue
		# Keep the army balanced: favour the type that is furthest below its weight.
		var score:=float(count_army_of(game,data.unit_id))/float(entry[2])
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
		if is_instance_valid(b) and b.health>0 and b.building_type==entry[1]:
			producer=b
			break
	if producer==null:return null
	game.enemy_resources.food-=data.food_cost
	game.enemy_resources.gold-=data.gold_cost
	game.enemy_population+=data.population_cost
	var soldier:Node2D=game.UnitScene.instantiate()
	game.add_child(soldier)
	soldier.apply_soldier_data(data)
	soldier.set_team(1)
	soldier.position=producer.position+Vector2(randf_range(-30.0,30.0),34.0+randf_range(0.0,14.0))
	game.units.append(soldier)
	return soldier

func army_size(game:Node)->int:
	var count:=0
	for u in game.units:
		if is_instance_valid(u) and u.team==1 and u.health>0:count+=1
	return count

func step(game:Node)->void:
	collect_income(game)
	var level:int=game.enemy_attack_level
	var wanted:=next_building(game,level)
	var saving:=false
	if wanted!="":
		saving=not build(game,wanted)
	# While saving for a needed building, only keep a small defensive core instead of spending everything on troops.
	if saving and army_size(game)>=4:return
	var recruited:=0
	while recruited<2 and recruit(game,level)!=null:
		recruited+=1

# Squad size scales with the threat level; the target is the player's building closest to the enemy base.
static func squad_size_for(level:int,difficulty:String="Normal")->int:
	return clampi(3+level*2+int(DIFFICULTIES[difficulty]["squad"]),2,MAX_SQUAD+2)

static func attack_cooldown_for(level:int,difficulty:String="Normal")->float:
	return maxf(15.0,(42.0-float(level)*4.0)*float(DIFFICULTIES[difficulty]["cooldown"]))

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
