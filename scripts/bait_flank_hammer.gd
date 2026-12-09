extends RefCounted

# Bait & Flank Hammer: retreating shield bearers draw the enemy forward, then light
# cavalry strike the exposed enemy within a short window to trigger the tactic.

const BAIT_IDS:Array=["large_shield_bearer","light_infantry","heavy_infantry","spearman"]
const HAMMER_ID:="light_cavalry"
const WINDOW:=5.0
const MIN_RETREAT_GAIN:=20.0
const INFANTRY_ATTACK_BONUS:=0.20
const CAVALRY_SPEED_BONUS:=0.25

const BAIT_ATTACK_MODIFIERS:Dictionary={"attack_damage":{"mode":"additive_percent","value":INFANTRY_ATTACK_BONUS}}
const HAMMER_SPEED_MODIFIERS:Dictionary={"movement_speed":{"mode":"additive_percent","value":CAVALRY_SPEED_BONUS}}

static func is_bait_unit(unit:Variant,own_team:int=0)->bool:
	if unit==null or not is_instance_valid(unit):return false
	if int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:return false
	var data:Variant=unit.get("soldier_data")
	return data!=null and BAIT_IDS.has(str(data.get("unit_id")))

# A retreat order moves away from the enemy the unit is currently fighting.
static func is_retreat_order(unit:Node,destination:Vector2)->bool:
	var target:Variant=unit.get("target")
	if target==null or not is_instance_valid(target) or not (target is Node2D):return false
	return destination.distance_to(target.position)>unit.position.distance_to(target.position)+MIN_RETREAT_GAIN

# The hammer is a living player light cavalry unit; the caller supplies the attacker of a hit.
static func hammer_candidates(attacker:Node,own_team:int=0)->Array:
	if attacker==null or not is_instance_valid(attacker):return []
	if int(attacker.get("team"))!=own_team or int(attacker.get("health"))<=0:return []
	var data:Variant=attacker.get("soldier_data")
	if data==null or str(data.get("unit_id"))!=HAMMER_ID:return []
	return [attacker]

static func modifiers_for(unit:Node)->Dictionary:
	var data:Variant=unit.get("soldier_data")
	if data==null:return {}
	return HAMMER_SPEED_MODIFIERS if str(data.get("unit_id"))==HAMMER_ID else BAIT_ATTACK_MODIFIERS
