extends SceneTree

const LightCavalryData = preload("res://resources/soldiers/light_cavalry.tres")
const CavalryData = preload("res://resources/soldiers/cavalry.tres")
const UnitScript = preload("res://scripts/unit.gd")
const GameScript = preload("res://scripts/game.gd")

func expect(condition:bool,message:String)->bool:
	if condition:return true
	push_error("Light Cavalry test failed: "+message)
	quit(1)
	return false

func _initialize()->void:
	if not expect(LightCavalryData!=null,"resource loads"):return
	if not expect(LightCavalryData.unit_id=="light_cavalry","separate unit id"):return
	if not expect(LightCavalryData.unit_class=="cavalry","keeps cavalry combat class"):return
	if not expect(LightCavalryData.role_ids.has("light_cavalry"),"explicit light cavalry role"):return
	if not expect(LightCavalryData.role_ids.has("raider"),"explicit raider role"):return
	if not expect(LightCavalryData.max_health<CavalryData.max_health,"less health than standard cavalry"):return
	if not expect(LightCavalryData.attack_damage<CavalryData.attack_damage,"lower damage than standard cavalry"):return
	if not expect(LightCavalryData.movement_speed>CavalryData.movement_speed,"faster than standard cavalry"):return
	if not expect(LightCavalryData.food_cost>0 and LightCavalryData.gold_cost>0 and LightCavalryData.population_cost>0,"valid recruitment costs"):return

	var unit:=UnitScript.new()
	unit.apply_soldier_data(LightCavalryData)
	if not expect(unit.soldier_data.unit_id=="light_cavalry","unit receives light cavalry data"):return
	if not expect(is_equal_approx(unit.speed,LightCavalryData.movement_speed),"movement stat is applied"):return

	var game:=GameScript.new()
	game.blacksmith_upgrades["stable_attack"]=1
	game.apply_blacksmith_bonuses(unit,"stable")
	if not expect(unit.blacksmith_group=="stable","light cavalry belongs to stable upgrade group"):return
	var stats:Dictionary=unit.modifier_manager.calculate_stats()
	if not expect(int(stats.get("attack_damage",0))>LightCavalryData.attack_damage,"Stable Blacksmith attack upgrade applies"):return

	unit.free()
	game.free()
	print("Light Cavalry tests: PASS")
	quit(0)
