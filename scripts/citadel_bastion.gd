extends RefCounted

# Citadel Last Bastion: spearmen, archers and heavy infantry fight an enemy force
# inside the perimeter of the friendly Castle Keep.

const KEEP_TYPE:="Keep"
const PERIMETER:=350.0
const UNIT_IDS:Array=["spearman","archer","heavy_infantry"]

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
	return 1-own_team

static func _unit_id(unit:Node)->String:
	var data:Variant=unit.get("soldier_data")
	return "" if data==null else str(data.get("unit_id"))

# Defenders inside a Keep's perimeter when an enemy is in it and a defender is fighting.
func detect(buildings:Array,all_units:Array)->Array:
	for keep in buildings:
		if not is_instance_valid(keep) or int(keep.get("team"))!=own_team or int(keep.get("health"))<=0:continue
		if str(keep.get("building_type"))!=KEEP_TYPE or not bool(keep.get("is_complete")):continue
		var enemies:=0
		var defenders:Array=[]
		var engaged:=false
		for unit in all_units:
			if not is_instance_valid(unit) or int(unit.get("health"))<=0 or unit.get("soldier_data")==null:continue
			if unit.position.distance_to(keep.position)>PERIMETER:continue
			if int(unit.get("team"))==foe_team():
				enemies+=1
			elif int(unit.get("team"))==own_team and UNIT_IDS.has(_unit_id(unit)):
				defenders.append(unit)
				var target:Variant=unit.get("target")
				if target!=null and is_instance_valid(target) and target is Node2D and int(target.get("team"))==foe_team() and target.get("soldier_data")!=null:engaged=true
		if enemies>0 and engaged and not defenders.is_empty():return defenders
	return []

# Archers shoot 25% faster; infantry and spearmen gain a temporary 20% defensive shield.
static func modifiers_for(unit:Node)->Dictionary:
	if _unit_id(unit)=="archer":
		return {"attack_cooldown":{"mode":"multiplicative","value":1.0/1.25}}
	return {"damage_reduction":{"mode":"reduction","value":0.20}}
