extends RefCounted

# Unbreakable Phalanx: spearmen and large shield bearers brace against a cavalry charge.
# The brace must be ordered before enemy cavalry are on top of the formation.

const SPEARMAN_ID:="spearman"
const SHIELD_ID:="large_shield_bearer"
const TOO_LATE_RADIUS:=130.0
const SPEARMAN_VS_CAVALRY:=1.5

static func _unit_id(unit:Variant)->String:
	if unit==null or not is_instance_valid(unit):return ""
	var data:Variant=unit.get("soldier_data")
	return "" if data==null else str(data.get("unit_id"))

# Living player spearmen and shield bearers from a candidate list.
static func collect_members(candidates:Array,own_team:int=0)->Array:
	var members:Array=[]
	for unit in candidates:
		if not is_instance_valid(unit) or int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:continue
		if [SPEARMAN_ID,SHIELD_ID].has(_unit_id(unit)):members.append(unit)
	return members

static func can_brace(members:Array)->bool:
	var spearmen:=0
	var shields:=0
	for unit in members:
		if _unit_id(unit)==SPEARMAN_ID:spearmen+=1
		elif _unit_id(unit)==SHIELD_ID:shields+=1
	return spearmen>0 and shields>0

# True when enemy cavalry are already on top of the formation.
static func cavalry_too_close(members:Array,all_units:Array,foe_team:int=1,radius:float=TOO_LATE_RADIUS)->bool:
	for enemy in all_units:
		if not is_instance_valid(enemy) or int(enemy.get("team"))!=foe_team or int(enemy.get("health"))<=0:continue
		var data:Variant=enemy.get("soldier_data")
		if data==null or str(data.get("unit_class"))!="cavalry":continue
		for member in members:
			if member.position.distance_to(enemy.position)<=radius:return true
	return false

static func is_spearman(unit:Node)->bool:
	return _unit_id(unit)==SPEARMAN_ID
