extends RefCounted

# Vanguard Perimeter Hold: shield bearers, spearmen and archers hold a strategic
# mid-map point in a defensive formation under combat for twelve seconds.

const MEMBER_IDS:Array=["large_shield_bearer","spearman","archer"]
const HOLD_RADIUS:=160.0
const MID_MAP_RADIUS:=320.0
const ENGAGE_RADIUS:=150.0
const HOLD_TIME:=12.0
const PERIMETER_REDUCTION:=0.20
const REGEN_FRACTION_PER_TICK:=0.03

static func is_member(unit:Variant,own_team:int=0)->bool:
	if unit==null or not is_instance_valid(unit):return false
	if int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:return false
	var data:Variant=unit.get("soldier_data")
	return data!=null and MEMBER_IDS.has(str(data.get("unit_id")))

# Units holding position close together near the middle of the map.
func holding_group(all_units:Array,map_center:Vector2,own_team:int=0)->Array:
	var holders:Array=[]
	for unit in all_units:
		if not is_member(unit,own_team):continue
		if not bool(unit.get("hold_position")):continue
		if unit.position.distance_to(map_center)>MID_MAP_RADIUS:continue
		holders.append(unit)
	if holders.is_empty():return []
	var centroid:Vector2=Vector2.ZERO
	for unit in holders:centroid+=unit.position
	centroid/=float(holders.size())
	for unit in holders:
		if unit.position.distance_to(centroid)>HOLD_RADIUS:return []
	return holders

# The group is fighting an enemy directly or has one inside the engage radius.
static func under_combat(holders:Array,all_units:Array,foe_team:int=1)->bool:
	for unit in holders:
		var target:Variant=unit.get("target")
		if target!=null and is_instance_valid(target) and (target is Node2D) and int(target.get("team"))==foe_team:return true
	for enemy in all_units:
		if not is_instance_valid(enemy) or int(enemy.get("team"))!=foe_team or int(enemy.get("health"))<=0:continue
		if enemy.get("soldier_data")==null:continue
		for unit in holders:
			if unit.position.distance_to(enemy.position)<=ENGAGE_RADIUS:return true
	return false

static func perimeter_modifiers()->Dictionary:
	return {"damage_reduction":{"mode":"reduction","value":PERIMETER_REDUCTION}}
