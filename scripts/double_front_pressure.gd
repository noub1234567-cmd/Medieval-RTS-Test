extends RefCounted

# Double-Front Pressure: two separated friendly groups engage the enemy at the same
# time on distant map positions, forcing the defender to split its attention.

const FRONT_INFANTRY_IDS:Array=["light_infantry","heavy_infantry","spearman","archer","crossbowman"]
const CAVALRY_IDS:Array=["light_cavalry","heavy_cavalry"]
const CLUSTER_RADIUS:=150.0
const MIN_FRONT_SEPARATION:=420.0
const ENGAGE_MARGIN:=40.0
const GROUP_SPEED_BONUS:=0.15
const GROUP_ATTACK_SPEED_FACTOR:=1.0/1.15

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
	return 1-own_team

static func _unit_id(unit:Node)->String:
	if unit==null or not is_instance_valid(unit):return ""
	var data:Variant=unit.get("soldier_data")
	return "" if data==null else str(data.get("unit_id"))

# Living player units locked in melee/range with a living enemy target.
func engaged_units(all_units:Array)->Array:
	var engaged:Array=[]
	for unit in all_units:
		if not is_instance_valid(unit) or int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:continue
		if unit.get("soldier_data")==null:continue
		var target:Variant=unit.get("target")
		if target==null or not is_instance_valid(target) or not (target is Node2D) or int(target.get("team"))!=foe_team() or int(target.get("health"))<=0:continue
		if target.get("soldier_data")==null:continue
		if unit.position.distance_to(target.position)>float(unit.get("attack_range"))+ENGAGE_MARGIN:continue
		engaged.append(unit)
	return engaged

# Greedy positional clusters of engaged units.
static func _clusters(units:Array)->Array:
	var clusters:Array=[]
	for unit in units:
		var placed:=false
		for cluster in clusters:
			if unit.position.distance_to(cluster[0].position)<=CLUSTER_RADIUS:
				cluster.append(unit)
				placed=true
				break
		if not placed:clusters.append([unit])
	return clusters

static func _centroid(cluster:Array)->Vector2:
	var centroid:Vector2=Vector2.ZERO
	for unit in cluster:centroid+=unit.position
	return centroid/float(cluster.size())

static func has_id(cluster:Array,ids:Array)->bool:
	for unit in cluster:
		if ids.has(_unit_id(unit)):return true
	return false

# Returns [] or [front_units, second_front_units] for two distant simultaneous fronts.
func detect(all_units:Array)->Array:
	var clusters:=_clusters(engaged_units(all_units))
	if clusters.size()<2:return []
	for i in range(clusters.size()):
		if not has_id(clusters[i],FRONT_INFANTRY_IDS):continue
		for j in range(clusters.size()):
			if j==i:continue
			if not has_id(clusters[j],CAVALRY_IDS):continue
			if _centroid(clusters[i]).distance_to(_centroid(clusters[j]))<MIN_FRONT_SEPARATION:continue
			return [clusters[i],clusters[j]]
	return []

static func group_modifiers()->Dictionary:
	return {
		"movement_speed":{"mode":"additive_percent","value":GROUP_SPEED_BONUS},
		"attack_cooldown":{"mode":"multiplicative","value":GROUP_ATTACK_SPEED_FACTOR}
	}
