extends RefCounted

# Last Stand at the Gate: armoured infantry and shield bearers fight enemies at a
# badly damaged friendly gate (below 40% health).

const INFANTRY_ID:="heavy_infantry"
const SHIELD_ID:="large_shield_bearer"
const GATE_HEALTH_RATIO:=0.40
const BATTLE_RADIUS:=220.0

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
	return 1-own_team

static func _unit_id(unit:Node)->String:
	var data:Variant=unit.get("soldier_data")
	return "" if data==null else str(data.get("unit_id"))

func is_damaged_gate(structure:Node)->bool:
	if not is_instance_valid(structure) or int(structure.get("team"))!=own_team or not bool(structure.get("is_gate")):return false
	var max_hp:int=int(structure.get("max_health"))
	var hp:int=int(structure.get("health"))
	return max_hp>0 and hp>0 and float(hp)/float(max_hp)<GATE_HEALTH_RATIO

# Defenders at a damaged gate with enemies close by and at least one defender fighting.
func detect(buildings:Array,all_units:Array)->Array:
	for gate in buildings:
		if not is_instance_valid(gate) or not is_damaged_gate(gate):continue
		var enemies:=0
		var defenders:Array=[]
		var engaged:=false
		for unit in all_units:
			if not is_instance_valid(unit) or int(unit.get("health"))<=0 or unit.get("soldier_data")==null:continue
			if unit.position.distance_to(gate.position)>BATTLE_RADIUS:continue
			if int(unit.get("team"))==foe_team():
				enemies+=1
			elif int(unit.get("team"))==own_team and [INFANTRY_ID,SHIELD_ID].has(_unit_id(unit)):
				defenders.append(unit)
				var target:Variant=unit.get("target")
				if target!=null and is_instance_valid(target) and target is Node2D and int(target.get("team"))==foe_team() and target.get("soldier_data")!=null:engaged=true
		if enemies>0 and engaged and not defenders.is_empty():return defenders
	return []

static func modifiers_for(unit:Node)->Dictionary:
	var modifiers:Dictionary={"damage_reduction":{"mode":"reduction","value":0.20}}
	if _unit_id(unit)==INFANTRY_ID:
		modifiers["attack_cooldown"]={"mode":"multiplicative","value":1.0/1.30}
	return modifiers
