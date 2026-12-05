extends SceneTree

const BatteringRamData = preload("res://resources/soldiers/battering_ram.tres")
const SiegeTowerData = preload("res://resources/soldiers/siege_tower.tres")
const InfantryData = preload("res://resources/soldiers/light_infantry.tres")
const HeavyInfantryData = preload("res://resources/soldiers/heavy_infantry.tres")
const ArcherData = preload("res://resources/soldiers/archer.tres")
const SpearmanData = preload("res://resources/soldiers/spearman.tres")
const ShieldBearerData = preload("res://resources/soldiers/large_shield_bearer.tres")
const CavalryData = preload("res://resources/soldiers/cavalry.tres")
const UnitScript = preload("res://scripts/unit.gd")
const GameScript = preload("res://scripts/game.gd")
const BuildingScript = preload("res://scripts/building.gd")

func expect(condition:bool,message:String)->bool:
	if condition:return true
	push_error("Siege engine expansion test failed: "+message)
	quit(1)
	return false

func make_building(kind:String,team_id:int,at:Vector2)->Node2D:
	var building:=BuildingScript.new()
	building.building_type=kind
	building.team=team_id
	building.health=500
	building.max_health=500
	building.is_complete=true
	building.position=at
	return building

func _initialize()->void:
	if not expect(BatteringRamData!=null and SiegeTowerData!=null,"both siege resources load"):return
	if not expect(BatteringRamData.unit_id=="battering_ram" and BatteringRamData.unit_class=="siege","Battering Ram has a distinct siege identity"):return
	if not expect(BatteringRamData.role_ids.has("anti_structure"),"Battering Ram has explicit anti-structure role"):return
	if not expect(SiegeTowerData.unit_id=="siege_tower" and SiegeTowerData.role_ids.has("transport"),"Siege Tower has explicit transport role"):return
	if not expect(SiegeTowerData.building_damage==0 and SiegeTowerData.attack_damage==0,"Siege Tower is not an attack unit"):return
	for data in [InfantryData,HeavyInfantryData,ArcherData,SpearmanData,ShieldBearerData]:
		if not expect(data.role_ids.has("infantry"),data.unit_id+" has explicit infantry transport role"):return
	if not expect(not CavalryData.role_ids.has("infantry"),"cavalry is not eligible for tower transport"):return

	var game:=GameScript.new()
	game.help_label=Label.new()
	game.resources={"wood":1000,"food":1000,"gold":1000,"stone":1000}
	game.population=0
	game.population_cap=20
	var workshop:=make_building("Siege Workshop",0,game.grid_to_screen(Vector2i(10,10)))
	game.buildings.append(workshop)
	game.add_child(workshop)
	game.recruit_battering_ram()
	game.recruit_siege_tower()
	if not expect(game.population==6,"recruitment applies the shared population cap cost"):return
	if not expect(game.resources.wood==570 and game.resources.gold==750 and game.resources.stone==700,"both siege recruitment costs are deducted"):return
	var recruited_ram:Node2D=null
	var recruited_tower:Node2D=null
	for unit in game.units:
		if unit.soldier_data.unit_id=="battering_ram":recruited_ram=unit
		if unit.soldier_data.unit_id=="siege_tower":recruited_tower=unit
	if not expect(is_instance_valid(recruited_ram) and is_instance_valid(recruited_tower),"both siege units spawn from the workshop"):return
	game.population=game.population_cap
	var before_count:=game.units.size()
	game.recruit_battering_ram()
	if not expect(game.units.size()==before_count,"population cap blocks additional siege recruitment"):return

	var tower:=UnitScript.new()
	tower.set_team(0)
	tower.apply_soldier_data(SiegeTowerData)
	tower.position=game.grid_to_screen(Vector2i(10,10))
	game.add_child(tower)
	game.units.append(tower)
	var passengers:Array[Node2D]=[]
	for i in range(7):
		var passenger:=UnitScript.new()
		passenger.set_team(0)
		passenger.apply_soldier_data(InfantryData)
		passenger.position=tower.position+Vector2(float(i+1)*3.0,0)
		game.add_child(passenger)
		game.units.append(passenger)
		passengers.append(passenger)
	game.selected=[tower]
	for passenger in passengers:game.selected.append(passenger)
	game.load_selected_soldiers_into_siege_tower()
	if not expect(tower.transported_units.size()==6,"tower loads up to six infantry"):return
	if not expect(passengers[0].sheltered and not passengers[0].visible,"loaded infantry is hidden inside tower"):return
	if not expect(not passengers[6].sheltered and passengers[6].visible,"overflow infantry remains outside"):return

	var wall_position:=game.grid_to_screen(Vector2i(11,10))
	var enemy_wall:=make_building("Wall",1,wall_position)
	game.enemy_buildings.append(enemy_wall)
	game.add_child(enemy_wall)
	var landing:=game.grid_to_screen(Vector2i(12,10))
	if not expect(game.siege_tower_crosses_enemy_wall(tower.position,landing),"landing route must cross an enemy wall"):return
	game.active_siege_tower=tower
	game.siege_tower_unload_mode=true
	game.unload_siege_tower_at(landing)
	if not expect(tower.transported_units.is_empty(),"all passengers unload when the landing area has room"):return
	for passenger in passengers.slice(0,6):
		if not expect(not passenger.sheltered and passenger.visible and passenger.position.distance_to(landing)<=90.0,"passenger appears on the far side of the wall"):return

	var ram:=UnitScript.new()
	ram.set_team(0)
	ram.apply_soldier_data(BatteringRamData)
	game.add_child(ram)
	game.enemy_buildings.append(enemy_wall)
	if not expect(ram.get_damage_for_target(enemy_wall)==BatteringRamData.building_damage,"Battering Ram applies its dedicated building damage"):return
	var enemy_barracks:=make_building("Barracks",1,landing+Vector2(120,0))
	game.enemy_buildings.append(enemy_barracks)
	game.add_child(enemy_barracks)
	if not expect(ram.get_damage_for_target(enemy_barracks)==0,"Battering Ram does not damage ordinary buildings"):return
	ram.attack_target(enemy_barracks)
	if not expect(ram.target==null,"Battering Ram refuses ordinary building targets"):return
	var enemy_soldier:=UnitScript.new()
	enemy_soldier.set_team(1)
	enemy_soldier.apply_soldier_data(InfantryData)
	game.add_child(enemy_soldier)
	ram.attack_target(enemy_soldier)
	if not expect(ram.target==null,"Battering Ram refuses to attack enemy soldiers"):return

	var final_passenger:=passengers[6]
	final_passenger.sheltered=true
	final_passenger.shelter_tc=tower
	final_passenger.visible=false
	tower.transported_units.append(final_passenger)
	game.release_siege_tower_passengers(tower)
	if not expect(not final_passenger.sheltered and final_passenger.visible and tower.transported_units.is_empty(),"passengers are released if the Siege Tower is lost"):return

	game.help_label.free()
	game.free()
	print("Siege engine expansion tests: PASS")
	quit(0)
