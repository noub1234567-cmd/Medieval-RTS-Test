extends RefCounted

# Heavy Lancers Charge: heavy cavalry that ride a sustained straight line into an enemy
# land one empowered collision (+40% damage) and slow the struck unit.

const CAVALRY_ID:="heavy_cavalry"
const CHARGE_DISTANCE:=180.0
const MIN_STEP:=0.5
const MAX_IDLE:=0.5
const MIN_DIRECTION_DOT:=0.94
const DAMAGE_MULTIPLIER:=1.4
const SLOW_FACTOR:=0.8
const SLOW_DURATION:=3.0

# unit instance id -> {"pos":Vector2,"dir":Vector2,"distance":float,"idle":float}
var _state:Dictionary={}

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
	return 1-own_team

func _is_lancer(unit:Variant)->bool:
	if unit==null or not is_instance_valid(unit):return false
	var data:Variant=unit.get("soldier_data")
	return data!=null and str(data.get("unit_id"))==CAVALRY_ID

func update(all_units:Array,delta:float)->void:
	var seen:Dictionary={}
	for unit in all_units:
		if int(unit.get("team") if is_instance_valid(unit) else -1)!=own_team or not _is_lancer(unit):continue
		var id:int=unit.get_instance_id()
		seen[id]=true
		if not _state.has(id):
			_state[id]={"pos":unit.position,"dir":Vector2.ZERO,"distance":0.0,"idle":0.0}
			continue
		var record:Dictionary=_state[id]
		var step:Vector2=unit.position-record["pos"]
		record["pos"]=unit.position
		if step.length()<MIN_STEP:
			record["idle"]=float(record["idle"])+delta
			if float(record["idle"])>MAX_IDLE:
				record["distance"]=0.0
				record["dir"]=Vector2.ZERO
			continue
		record["idle"]=0.0
		var direction:Vector2=step.normalized()
		var previous:Vector2=record["dir"]
		if previous==Vector2.ZERO or previous.dot(direction)>=MIN_DIRECTION_DOT:
			record["distance"]=float(record["distance"])+step.length()
		else:
			record["distance"]=step.length()
		record["dir"]=direction
	for id in _state.keys():
		if not seen.has(id):_state.erase(id)

func is_charged(unit:Node)->bool:
	if not is_instance_valid(unit):return false
	var record:Dictionary=_state.get(unit.get_instance_id(),{})
	return float(record.get("distance",0.0))>=CHARGE_DISTANCE

func charged_units(all_units:Array)->Array:
	var result:Array=[]
	for unit in all_units:
		if is_instance_valid(unit) and _is_lancer(unit) and is_charged(unit):result.append(unit)
	return result

func spend_charge(unit:Node)->void:
	var record:Dictionary=_state.get(unit.get_instance_id(),{})
	if not record.is_empty():
		record["distance"]=0.0
		record["dir"]=Vector2.ZERO

static func apply_slow(target:Node)->void:
	if target.get("slow_timer")==null:return
	var active:bool=float(target.get("slow_timer"))>0.0
	var factor:float=minf(float(target.get("slow_factor")) if active else 1.0,SLOW_FACTOR)
	target.set("slow_factor",factor)
	target.set("slow_timer",maxf(float(target.get("slow_timer")),SLOW_DURATION))
