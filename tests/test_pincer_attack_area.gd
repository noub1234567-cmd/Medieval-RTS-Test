extends SceneTree

const AttackArea = preload("res://scripts/pincer_attack_area.gd")
const Game = preload("res://scripts/game.gd")
const AreaOverlay = preload("res://scripts/pincer_attack_area_overlay.gd")

class MockUnit:
	extends Node2D
	var team:int=0
	var health:int=100

var failed:=false

func _initialize()->void:
	call_deferred("_run_tests")

func _check(condition:bool,description:String)->void:
	if condition:
		print("PASS: ",description)
	else:
		failed=true
		push_error("FAIL: "+description)

func _make_unit(team_id:int,health_value:int,pos:Vector2)->MockUnit:
	var unit:=MockUnit.new()
	unit.team=team_id
	unit.health=health_value
	unit.position=pos
	root.add_child(unit)
	return unit

func _run_tests()->void:
	var inside_near:=_make_unit(1,100,Vector2(30,0))
	var inside_far:=_make_unit(1,100,Vector2(0,180))
	var on_edge:=_make_unit(1,100,Vector2(220,0))
	var outside:=_make_unit(1,100,Vector2(220.1,0))
	var friendly:=_make_unit(0,100,Vector2(10,0))
	var dead:=_make_unit(1,0,Vector2(5,0))
	var candidates:Array=[inside_far,outside,friendly,on_edge,dead,inside_near]
	var targets:Array[Node2D]=AttackArea.collect_enemy_units_in_radius(candidates,0,Vector2.ZERO,220.0)
	_check(targets.size()==3,"include every living enemy soldier inside or on the radius")
	_check(targets.size()>=2 and targets[0]==inside_near and targets[1]==inside_far,"sort targets from nearest to farthest")
	_check(targets.has(on_edge) and not targets.has(outside),"exclude units strictly beyond the radius")
	_check(not targets.has(friendly) and not targets.has(dead),"exclude friendly and dead units")
	var empty:Array[Node2D]=AttackArea.collect_enemy_units_in_radius(candidates,0,Vector2.ZERO,0.0)
	_check(empty.is_empty(),"reject a non-positive radius")

	var game:=Game.new()
	game.active_pincer_flank={"active":true}
	game.help_label=Label.new()
	var overlay:=Node2D.new()
	overlay.set_script(AreaOverlay)
	game.pincer_area_overlay=overlay
	game.add_child(overlay)
	overlay.call("show_area",Vector2(80,90),220.0)
	game.pincer_area_visible=true
	game.begin_pincer_area_targeting()
	_check(game.pincer_area_target_mode,"pressing Pincer Area enters map-selection mode")
	_check(not game.pincer_area_visible,"pressing Pincer Area alone does not activate the area")
	_check(not bool(overlay.get("area_visible")),"starting a new selection clears any previous visible circle")
	game.free()

	if failed:
		print("Pincer Attack Area tests: FAIL")
		quit(1)
	else:
		print("Pincer Attack Area tests: PASS")
		quit(0)
