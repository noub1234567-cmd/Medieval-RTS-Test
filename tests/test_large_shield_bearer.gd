extends SceneTree

const LargeShieldBearerData = preload("res://resources/soldiers/large_shield_bearer.tres")
const HeavyInfantryData = preload("res://resources/soldiers/heavy_infantry.tres")
const ArcherData = preload("res://resources/soldiers/archer.tres")
const UnitScript = preload("res://scripts/unit.gd")
const ProjectileScript = preload("res://scripts/projectile.gd")

class TestBattlefield extends Node2D:
	var units:Array[Node2D]=[]

func _initialize()->void:
	assert(LargeShieldBearerData!=null)
	assert(LargeShieldBearerData.unit_id=="large_shield_bearer")
	assert(LargeShieldBearerData.max_health>HeavyInfantryData.max_health)
	assert(LargeShieldBearerData.attack_damage<HeavyInfantryData.attack_damage)
	assert(LargeShieldBearerData.movement_speed<HeavyInfantryData.movement_speed)
	assert(LargeShieldBearerData.role_ids.has("large_shield_bearer"))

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
	assert(shield.shield_wall_active)
	var projectile:=ProjectileScript.new()
	projectile.attacker_team=1
	projectile.position=Vector2(100,0)
	battlefield.add_child(projectile)
	assert(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==shield)
	assert(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),shield)==shield)
	assert(projectile.find_shield_interceptor(Vector2(70,0),Vector2(60,0),shield)==shield)

	shield.facing_direction=Vector2.LEFT
	assert(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==null)
	shield.facing_direction=Vector2.RIGHT
	shield.set_shield_wall_active(false)
	assert(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==null)
	shield.set_shield_wall_active(true)
	shield.position=Vector2(50,30)
	assert(projectile.find_shield_interceptor(Vector2(55,0),Vector2(45,0),archer)==null)

	projectile.queue_free()
	battlefield.queue_free()
	print("Large Shield Bearer tests: PASS")
	quit(0)
