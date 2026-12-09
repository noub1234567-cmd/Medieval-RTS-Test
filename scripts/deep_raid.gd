extends RefCounted

# Trigger detection for Deep Raid: three or more player light cavalry attack isolated
# enemy units (few allies nearby) away from the main enemy army.

const CAVALRY_ID:="light_cavalry"
const ISOLATION_RADIUS:=350.0
const MAX_NEARBY_ALLIES:=2
const ENGAGE_MARGIN:=40.0

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
	return 1-own_team

func is_isolated(target:Node,enemy_units:Array)->bool:
	var nearby:=0
	for other in enemy_units:
		if other==target or not is_instance_valid(other) or int(other.get("team"))!=foe_team() or int(other.get("health"))<=0:continue
		if other.position.distance_to(target.position)<=ISOLATION_RADIUS:nearby+=1
	return nearby<=MAX_NEARBY_ALLIES

# Light cavalry currently striking an isolated enemy unit; returns [] below the minimum group size.
func detect(all_units:Array,min_raiders:int=3)->Array:
	var raiders:Array=[]
	for unit in all_units:
		if not is_instance_valid(unit) or int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:continue
		var data:Variant=unit.get("soldier_data")
		if data==null or str(data.get("unit_id"))!=CAVALRY_ID:continue
		var target:Variant=unit.get("target")
		if target==null or not is_instance_valid(target) or not (target is Node2D) or int(target.get("team"))!=foe_team() or int(target.get("health"))<=0:continue
		if target.get("soldier_data")==null:continue
		if unit.position.distance_to(target.position)>float(unit.get("attack_range"))+ENGAGE_MARGIN:continue
		if is_isolated(target,all_units):raiders.append(unit)
	return raiders if raiders.size()>=min_raiders else []

static func raider_modifiers()->Dictionary:
	return {"movement_speed":{"mode":"additive_percent","value":0.20}}
