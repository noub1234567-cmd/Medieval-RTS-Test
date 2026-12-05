extends SceneTree

const LargeShieldBearerData = preload("res://resources/soldiers/large_shield_bearer.tres")
const HeavyInfantryData = preload("res://resources/soldiers/heavy_infantry.tres")
const ArcherData = preload("res://resources/soldiers/archer.tres")
const UnitScript = preload("res://scripts/unit.gd")
const ProjectileScript = preload("res://scripts/projectile.gd")

class TestBattlefield extends Node2D:
	var units:Array[Node2D]=[]

func expect(condition:bool,message:String)->bool:
	if condition:return true
	push_error("Large Shield Bearer test failed: "+message)
	quit(1)
	return false

func _initialize()->void:
	if not expect(LargeShieldBearerData!=null,"resource loads"):return
	if not expect(LargeShieldBearerData.unit_id=="large_shield_bearer","distinct unit id"):return
	if not expect(LargeShieldBearerData.max_health>HeavyInfantryData.max_health,"higher defensive health"):return
	if not expect(LargeShieldBearerData.attack_damage<HeavyInfantryData.attack_damage,"lower attack damage"):return
	if not expect(LargeShieldBearerData.movement_speed<HeavyInfantryData.movement_speed,"lower movement speed"):return
	if not expect(LargeShieldBearerData.role_ids.has("large_shield_bearer"),"explicit role id"):return

	var battlefield:=TestBattlefield.new()
	root.add_child(battlefield)
	var shield:=UnitScript.new()
	shield.set_team(0)
	shield.apply_soldier_data(LargeShieldBearerData)
	shield.position=Vector2(50,0)
	battlefield.add_child(shield)
	battlefield.units.append(shield)
	var archer:=UnitScript.new()
	archer.set_team(0)
	archer.apply_soldier_data(ArcherData)
	archer.position=Vector2(0,0)
	battlefield.add_child(archer)
	battlefield.units.append(archer)
	var enemy:=UnitScript.new()
	enemy.set_team(1)
	enemy.apply_soldier_data(ArcherData)
	enemy.position=Vector2(100,0)
	battlefield.add_child(enemy)
	battlefield.units.append(enemy)

	shield.facing_direction=Vector2.RIGHT
	shield.set_shield_wall_active(true)
	if not expect(shield.shield_wall_active,"manual Shield Wall activation"):return
	var projectile:=ProjectileScript.new()
	projectile.attacker_team=1
	projectile.position=Vector2(100,0)
	battlefield.add_child(projectile)
	projectile.source_position=Vector2(100,0)
	if not expect(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==shield,"blocks an arrow aimed at an ally behind it"):return
	if not expect(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),shield)==shield,"blocks an arrow aimed directly at the shield bearer"):return
	if not expect(projectile.find_shield_interceptor(Vector2(70,0),Vector2(60,0),shield)==shield,"blocks only when a direct arrow reaches its shield radius"):return

	shield.facing_direction=Vector2.LEFT
	if not expect(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==null,"does not block from the unprotected rear"):return
	shield.facing_direction=Vector2.RIGHT
	shield.set_shield_wall_active(false)
	if not expect(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==null,"inactive Shield Wall does not intercept"):return
	shield.set_shield_wall_active(true)
	shield.position=Vector2(50,30)
	if not expect(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==null,"does not intercept arrows outside the shield line"):return

	projectile.queue_free()
	battlefield.queue_free()
	print("Large Shield Bearer tests: PASS")
	quit(0)
