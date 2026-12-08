class_name PincerAttackArea
extends RefCounted


static func collect_enemy_units_in_radius(units:Array, friendly_team:int, center:Vector2, radius:float)->Array[Node2D]:
	var targets:Array[Node2D]=[]
	if radius<=0.0:return targets
	for unit in units:
		if not (unit is Node2D) or not is_instance_valid(unit):continue
		if int(unit.get("team"))==friendly_team or int(unit.get("health"))<=0:continue
		if unit.position.distance_squared_to(center)<=radius*radius:
			targets.append(unit)
	targets.sort_custom(func(a:Node2D,b:Node2D)->bool:
		var a_distance:=a.position.distance_squared_to(center)
		var b_distance:=b.position.distance_squared_to(center)
		if not is_equal_approx(a_distance,b_distance):return a_distance<b_distance
		return a.get_instance_id()<b.get_instance_id()
	)
	return targets
