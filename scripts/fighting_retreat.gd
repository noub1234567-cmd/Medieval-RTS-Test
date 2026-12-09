extends RefCounted

# Fighting Retreat: an ordered withdrawal under fire - archers fall back first while
# shield bearers hold the rear guard and absorb the pressure.

const ARCHER_ID:="archer"
const SHIELD_ID:="large_shield_bearer"
const ENGAGE_RADIUS:=280.0
const RETREAT_DISTANCE:=240.0
const ARCHER_SPEED_BONUS:=0.30
const REARGUARD_REDUCTION:=0.35

static func is_archer(unit:Variant)->bool:
	if unit==null or not is_instance_valid(unit):return false
	var data:Variant=unit.get("soldier_data")
	return data!=null and str(data.get("unit_id"))==ARCHER_ID

static func is_shield(unit:Variant)->bool:
	if unit==null or not is_instance_valid(unit):return false
	var data:Variant=unit.get("soldier_data")
	return data!=null and str(data.get("unit_id"))==SHIELD_ID

# The group is fighting an enemy directly or has one inside the engage radius.
static func in_combat(units:Array,all_units:Array,foe_team:int=1)->bool:
	for unit in units:
		var target:Variant=unit.get("target")
		if target!=null and is_instance_valid(target) and (target is Node2D) and int(target.get("team"))==foe_team:return true
	for enemy in all_units:
		if not is_instance_valid(enemy) or int(enemy.get("team"))!=foe_team or int(enemy.get("health"))<=0:continue
		if enemy.get("soldier_data")==null:continue
		for unit in units:
			if unit.position.distance_to(enemy.position)<=ENGAGE_RADIUS:return true
	return false

# Living enemies pressing the group from inside the engage radius.
static func nearby_enemies(units:Array,all_units:Array,foe_team:int=1)->Array:
	var enemies:Array=[]
	for enemy in all_units:
		if not is_instance_valid(enemy) or int(enemy.get("team"))!=foe_team or int(enemy.get("health"))<=0:continue
		if enemy.get("soldier_data")==null:continue
		for unit in units:
			if unit.position.distance_to(enemy.position)<=ENGAGE_RADIUS:
				enemies.append(enemy)
				break
	return enemies

# A point behind the group, away from the pressing enemies.
static func retreat_destination(units:Array,enemies:Array)->Vector2:
	var centroid:Vector2=Vector2.ZERO
	for unit in units:centroid+=unit.position
	centroid/=float(units.size())
	var threat:Vector2=centroid+Vector2(0,1)
	if not enemies.is_empty():
		threat=Vector2.ZERO
		for enemy in enemies:threat+=enemy.position
		threat/=float(enemies.size())
	var direction:Vector2=(centroid-threat).normalized()
	if direction==Vector2.ZERO:direction=Vector2(0,-1)
	return centroid+direction*RETREAT_DISTANCE

static func archer_modifiers()->Dictionary:
	return {"movement_speed":{"mode":"additive_percent","value":ARCHER_SPEED_BONUS}}

static func rearguard_modifiers()->Dictionary:
	return {"damage_reduction":{"mode":"reduction","value":REARGUARD_REDUCTION}}
