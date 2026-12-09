extends RefCounted

# Trigger detection for the Breach & Storm tactic: a player siege engine destroys an
# enemy wall segment or gate while armoured infantry are close enough to storm through.
# Only detection and candidate selection live here; effects go through TacticManager.

const SIEGE_IDS:Array=["battering_ram","catapult"]
const WALL_TYPES:Array=["Wall"]
const INFANTRY_ID:="heavy_infantry"
const INFANTRY_RADIUS:=420.0
const ATTACKER_MEMORY:=2.0

# wall instance id -> {"pos":Vector2,"siege":Array,"stamp":float}
var _watch:Dictionary={}
var _clock:=0.0

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
	return 1-own_team

func _is_siege(unit:Node)->bool:
	var data:Variant=unit.get("soldier_data")
	return data!=null and SIEGE_IDS.has(str(data.get("unit_id")))

# Returns one entry per enemy wall/gate destroyed since the last call by a recent player siege attacker.
func update(enemy_buildings:Array,player_units:Array,delta:float)->Array:
	_clock+=delta
	var breaches:Array=[]
	var alive:Dictionary={}
	for structure in enemy_buildings:
		if is_instance_valid(structure) and WALL_TYPES.has(str(structure.get("building_type"))) and int(structure.get("health"))>0:
			alive[structure.get_instance_id()]=structure
	for wall_id in _watch.keys():
		if alive.has(wall_id):continue
		var record:Dictionary=_watch[wall_id]
		var siege:Array=record["siege"]
		if not siege.is_empty() and _clock-float(record["stamp"])<=ATTACKER_MEMORY:
			breaches.append({"pos":record["pos"],"siege":siege})
		_watch.erase(wall_id)
	var siege_units:Array=[]
	for unit in player_units:
		if is_instance_valid(unit) and int(unit.get("team"))==own_team and int(unit.get("health"))>0 and _is_siege(unit):
			siege_units.append(unit)
	for wall_id in alive.keys():
		var wall:Node2D=alive[wall_id]
		if not _watch.has(wall_id):
			_watch[wall_id]={"pos":wall.position,"siege":[],"stamp":-100.0}
		var attackers:Array=[]
		for siege_unit in siege_units:
			if siege_unit.get("target")==wall:attackers.append(siege_unit)
		if not attackers.is_empty():
			_watch[wall_id]["siege"]=attackers
			_watch[wall_id]["stamp"]=_clock
	return breaches

# Candidate units for the tactic: the attacking siege engines plus armoured infantry near the breach.
func collect_candidates(breach:Dictionary,player_units:Array)->Array:
	var candidates:Array=[]
	for siege_unit in breach.get("siege",[]):
		if is_instance_valid(siege_unit) and int(siege_unit.get("health"))>0:candidates.append(siege_unit)
	var center:Vector2=breach.get("pos",Vector2.ZERO)
	for unit in player_units:
		if not is_instance_valid(unit) or int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:continue
		var data:Variant=unit.get("soldier_data")
		if data==null or str(data.get("unit_id"))!=INFANTRY_ID:continue
		if unit.position.distance_to(center)<=INFANTRY_RADIUS:candidates.append(unit)
	return candidates

static func infantry_modifiers()->Dictionary:
	return {
		"movement_speed":{"mode":"additive_percent","value":0.25},
		"building_damage":{"mode":"additive_percent","value":0.20}
	}

func clear()->void:
	_watch.clear()
