extends SceneTree

const HeavyCavalryData = preload("res://resources/soldiers/heavy_cavalry.tres")
const CavalryData = preload("res://resources/soldiers/cavalry.tres")
const LightCavalryData = preload("res://resources/soldiers/light_cavalry.tres")
const UnitScript = preload("res://scripts/unit.gd")
const GameScript = preload("res://scripts/game.gd")

func expect(condition:bool,message:String)->bool:
	if condition:return true
	push_error("Heavy Cavalry test failed: "+message)
	quit(1)
	return false

func _initialize()->void:
	if not expect(HeavyCavalryData!=null,"resource loads"):return
	if not expect(HeavyCavalryData.unit_id=="heavy_cavalry","separate unit id"):return
	if not expect(HeavyCavalryData.unit_class=="cavalry","retains cavalry combat class"):return
	for role in ["heavy_cavalry","cavalry","mounted","armored","shock_cavalry"]:
		if not expect(HeavyCavalryData.role_ids.has(role),"explicit role "+role):return
	if not expect(HeavyCavalryData.max_health>CavalryData.max_health,"more durable than standard cavalry"):return
	if not expect(HeavyCavalryData.attack_damage>CavalryData.attack_damage,"higher damage than standard cavalry"):return
	if not expect(HeavyCavalryData.movement_speed<CavalryData.movement_speed,"slower than standard cavalry"):return
	if not expect(HeavyCavalryData.armor>CavalryData.armor,"higher armor than standard cavalry"):return
	if not expect(HeavyCavalryData.max_health>LightCavalryData.max_health,"more durable than light cavalry"):return
	if not expect(HeavyCavalryData.movement_speed<LightCavalryData.movement_speed,"slower than light cavalry"):return
	if not expect(HeavyCavalryData.population_cost==2,"uses two population"):return
	var unit:=UnitScript.new()
	unit.apply_soldier_data(HeavyCavalryData)
	if not expect(unit.soldier_data.unit_id=="heavy_cavalry","unit receives heavy cavalry data"):return
	if not expect(is_equal_approx(unit.speed,HeavyCavalryData.movement_speed),"movement stat is applied"):return
	var game:=GameScript.new()
	game.blacksmith_upgrades["stable_attack"]=1
	game.apply_blacksmith_bonuses(unit,"stable")
	if not expect(unit.blacksmith_group=="stable","heavy cavalry belongs to Stable upgrade group"):return
	var stats:Dictionary=unit.modifier_manager.calculate_stats()
	if not expect(int(stats.get("attack_damage",0))>HeavyCavalryData.attack_damage,"Stable Blacksmith attack upgrade applies"):return
	unit.free()
	game.free()
	print("Heavy Cavalry tests: PASS")
	quit(0)
