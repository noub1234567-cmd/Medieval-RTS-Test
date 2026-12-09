extends RefCounted

# Siege Escort: spearmen and shield bearers surround a siege engine that is advancing
# toward a hostile target, escorting it and shielding it from melee attacks.

const SIEGE_IDS:Array=["battering_ram","catapult"]
const SPEARMAN_ID:="spearman"
const SHIELD_ID:="large_shield_bearer"
const ESCORT_RING:=95.0
const FOLLOW_DISTANCE:=110.0
const SIEGE_SPEED_BONUS:=0.15
const SIEGE_DAMAGE_REDUCTION:=0.25

static func is_siege_unit(unit:Variant,own_team:int=0)->bool:
	if unit==null or not is_instance_valid(unit):return false
	if int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:return false
	var data:Variant=unit.get("soldier_data")
	return data!=null and SIEGE_IDS.has(str(data.get("unit_id")))

static func is_escort_unit(unit:Variant,own_team:int=0)->bool:
	if unit==null or not is_instance_valid(unit):return false
	if int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:return false
	var data:Variant=unit.get("soldier_data")
	if data==null:return false
	return [SPEARMAN_ID,SHIELD_ID].has(str(data.get("unit_id")))

# The siege engine must be advancing toward a hostile unit or building.
static func has_hostile_target(siege:Node,foe_team:int=1)->bool:
	var target:Variant=siege.get("target")
	return target!=null and is_instance_valid(target) and (target is Node2D) and int(target.get("team"))==foe_team

# Evenly distributed escort slots on a ring around the siege engine.
static func escort_slots(escort_count:int)->Array[Vector2]:
	var slots:Array[Vector2]=[]
	var count:=maxi(1,escort_count)
	for i in range(escort_count):
		var angle:=TAU*float(i)/float(count)
		slots.append(Vector2(cos(angle),sin(angle))*ESCORT_RING)
	return slots

# The damage reduction applies while the tactic is active; the modifier system
# cannot scope it by attacker class, so it covers infantry and cavalry alike.
static func siege_modifiers()->Dictionary:
	return {
		"movement_speed":{"mode":"additive_percent","value":SIEGE_SPEED_BONUS},
		"damage_reduction":{"mode":"reduction","value":SIEGE_DAMAGE_REDUCTION}
	}
