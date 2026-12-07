extends Node2D

# A lingering pool of boiling oil: burns and slows enemies of its owner for a few seconds.
var team:int=0
var radius:float=70.0
var remaining:float=6.0
var tick_timer:float=0.0
var tick_damage:int=5
var slow_factor:float=0.6

func _ready()->void:
	z_index=-1
	var pool:=Polygon2D.new()
	var points:=PackedVector2Array()
	for i in range(24):
		var angle:=TAU*float(i)/24.0
		points.append(Vector2(cos(angle)*radius,sin(angle)*radius*0.5))
	pool.polygon=points
	pool.color=Color(0.1,0.07,0.03,0.6)
	add_child(pool)

func _process(delta:float)->void:
	remaining-=delta
	if remaining<=0.0:
		queue_free()
		return
	modulate.a=minf(1.0,remaining/2.0)
	tick_timer-=delta
	if tick_timer>0.0:return
	tick_timer=0.5
	var parent:=get_parent()
	if parent==null or parent.get("units")==null:return
	for unit in parent.units:
		if is_instance_valid(unit) and unit.team!=team and unit.health>0 and not unit.sheltered and position.distance_to(unit.position)<=radius:
			unit.take_damage(tick_damage)
			unit.slow_timer=0.8
			unit.slow_factor=slow_factor
