extends SceneTree

const Formation=preload("res://scripts/volley_focus_formation.gd")

class MockData:
	extends Resource
	var unit_id:String="archer"

class MockUnit:
	extends Node2D
	var team:int=0
	var health:int=100
	var attack_range:float=150.0
	var soldier_data:Resource=MockData.new()
	var sheltered:=false
	var shelter_pending:=false

var failed:=false

func _initialize()->void:
	call_deferred("_run_tests")

func _check(condition:bool,message:String)->void:
	if condition:print("PASS: ",message)
	else:
		failed=true
		push_error("FAIL: "+message)

func _make_unit(team_id:int,pos:Vector2,range_value:float=150.0)->MockUnit:
	var unit:=MockUnit.new()
	unit.team=team_id
	unit.position=pos
	unit.attack_range=range_value
	root.add_child(unit)
	return unit

func _run_tests()->void:
	var participants:Array=[]
	for index in range(6):
		var ranged:=_make_unit(0,Vector2(float(index)*20.0,0.0),190.0 if index%2==1 else 150.0)
		if index%2==1:ranged.soldier_data.unit_id="crossbowman"
		participants.append(ranged)
	var extra:=_make_unit(0,Vector2.ZERO)
	extra.soldier_data.unit_id="light_infantry"
	var enemy:=_make_unit(1,Vector2(210,0))
	var dead:=_make_unit(1,Vector2(215,0))
	dead.health=0
	_check(Formation.collect_ranged_units(participants+[extra,enemy],0).size()==6,"accept six mixed Archers and Crossbowmen, ignoring other selections")
	_check(Formation.collect_ranged_units(participants.slice(0,5),0).size()==5,"five ranged units remain below the required minimum")
	var targets:=Formation.collect_targets([enemy,dead],[],0,Vector2.ZERO,220.0)
	_check(targets.size()==1 and targets[0]==enemy,"collect only living enemy targets inside the fixed circle")
	var assignments:=Formation.build_assignments(participants,targets,Vector2.ZERO,220.0,42.0)
	_check(assignments.size()==6,"assign every ranged unit to a distinct reachable firing position outside the circle")
	for unit in participants:
		var assignment:Dictionary=assignments[unit]
		_check(assignment["position"].distance_to(Vector2.ZERO)>=232.0,"keep every firing position outside the 220-unit circle")
		_check(assignment["position"].distance_to(enemy.position)<=unit.attack_range,"keep every assigned target within the unit's attack range")
	var center_enemy:=_make_unit(1,Vector2.ZERO)
	_check(Formation.build_assignments(participants,[center_enemy],Vector2.ZERO,220.0,42.0).is_empty(),"reject a central target that cannot be reached without entering the circle")
	if failed:
		print("Volley Focus tests: FAIL")
		quit(1)
	else:
		print("Volley Focus tests: PASS")
		quit(0)
