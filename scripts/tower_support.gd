extends RefCounted

# Tower Support Defense: spearmen with archers or heavy infantry fight an enemy force
# inside the attack range of a friendly tower.

const UNIT_IDS:Array=["spearman","archer","heavy_infantry"]
const TOWER_TYPES:Array=["Guard Tower","Watchtower","Archer Tower","Cannon Tower"]
const MIN_ENEMIES:=2

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
	return 1-own_team

static func tower_range(tower:Node)->float:
	var kind:String=str(tower.get("building_type"))
	if kind=="Guard Tower" or kind=="Watchtower":
		return float(tower.call("get_watchtower_range"))
	return float(tower.get("attack_range"))

static func _unit_id(unit:Node)->String:
	var data:Variant=unit.get("soldier_data")
	return "" if data==null else str(data.get("unit_id"))

# Returns the defending units covered by a tower that has a real enemy force inside its range.
# Empty unless at least one defender is actively fighting an enemy.
func detect(buildings:Array,all_units:Array)->Array:
	for tower in buildings:
		if not is_instance_valid(tower) or int(tower.get("team"))!=own_team or int(tower.get("health"))<=0:continue
		if not bool(tower.get("is_complete")) or not TOWER_TYPES.has(str(tower.get("building_type"))):continue
		var reach:=tower_range(tower)
		var enemies:=0
		var defenders:Array=[]
		var engaged:=false
		for unit in all_units:
			if not is_instance_valid(unit) or int(unit.get("health"))<=0 or unit.get("soldier_data")==null:continue
			var distance:float=unit.position.distance_to(tower.position)
			if distance>reach:continue
			if int(unit.get("team"))==foe_team():
				enemies+=1
			elif int(unit.get("team"))==own_team and UNIT_IDS.has(_unit_id(unit)):
				defenders.append(unit)
				var target:Variant=unit.get("target")
				if target!=null and is_instance_valid(target) and target is Node2D and int(target.get("team"))==foe_team() and target.get("soldier_data")!=null:engaged=true
		if enemies>=MIN_ENEMIES and engaged and not defenders.is_empty():return defenders
	return []

static func defender_modifiers()->Dictionary:
	return {
		"damage_reduction":{"mode":"reduction","value":0.15},
		"attack_cooldown":{"mode":"multiplicative","value":1.0/1.10}
	}
