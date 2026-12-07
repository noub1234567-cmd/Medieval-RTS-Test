class_name VolleyFocusFormation
extends RefCounted

const MINIMUM_UNITS := 6
const SLOT_COUNT := 48
const MIN_SLOT_SEPARATION := 32.0

static func collect_ranged_units(candidates:Array, friendly_team:int)->Array[Node2D]:
	var result:Array[Node2D]=[]
	for unit in candidates:
		if not (unit is Node2D) or not is_instance_valid(unit):continue
		if int(unit.get("team"))!=friendly_team or int(unit.get("health"))<=0:continue
		var data:Resource=unit.get("soldier_data")
		if data==null or str(data.get("unit_id")) not in ["archer","crossbowman"]:continue
		if bool(unit.get("sheltered")) or bool(unit.get("shelter_pending")):continue
		if result.has(unit):continue
		result.append(unit)
	return result

static func collect_targets(unit_candidates:Array, building_candidates:Array, friendly_team:int, center:Vector2, radius:float)->Array[Node2D]:
	var result:Array[Node2D]=[]
	if radius<=0.0:return result
	for source in [unit_candidates,building_candidates]:
		for target in source:
			if not (target is Node2D) or not is_instance_valid(target):continue
			if int(target.get("team"))==friendly_team or int(target.get("health"))<=0:continue
			if target.position.distance_squared_to(center)>radius*radius:continue
			if result.has(target):continue
			result.append(target)
	result.sort_custom(func(a:Node2D,b:Node2D)->bool:return a.position.distance_squared_to(center)<b.position.distance_squared_to(center))
	return result

static func build_assignments(participants:Array, targets:Array, center:Vector2, radius:float, ring_margin:float=42.0)->Dictionary:
	var assignments:Dictionary={}
	if participants.size()<MINIMUM_UNITS or targets.is_empty() or radius<=0.0:return assignments
	var ordered:=participants.duplicate()
	ordered.sort_custom(func(a,b)->bool:return float(a.get("attack_range"))<float(b.get("attack_range")))
	var used_slots:Array[Vector2]=[]
	var ring_radius:=radius+ring_margin
	for unit in ordered:
		if not is_instance_valid(unit) or int(unit.get("health"))<=0:return {}
		var best_position:=Vector2.ZERO
		var best_target:Node2D=null
		var best_score:=INF
		for slot_index in range(SLOT_COUNT):
			var angle:=TAU*float(slot_index)/float(SLOT_COUNT)
			var candidate:=center+Vector2(cos(angle),sin(angle))*ring_radius
			if unit.has_method("get_free_destination"):candidate=unit.get_free_destination(candidate)
			if candidate.distance_to(center)<radius+12.0:continue
			var slot_used:=false
			for reserved_position in used_slots:
				if candidate.distance_to(reserved_position)<MIN_SLOT_SEPARATION:
					slot_used=true
					break
			if slot_used:continue
			for target in targets:
				if not is_instance_valid(target) or int(target.get("health"))<=0:continue
				var target_distance:=candidate.distance_to(target.position)
				if target_distance>float(unit.get("attack_range")):continue
				var score: float = unit.position.distance_to(candidate) + target_distance * 0.05
				if score<best_score:
					best_score=score
					best_position=candidate
					best_target=target
		if best_target==null:return {}
		used_slots.append(best_position)
		assignments[unit]={"position":best_position,"target":best_target}
	return assignments
