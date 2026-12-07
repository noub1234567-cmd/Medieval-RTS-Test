extends SceneTree

const CatapultData = preload("res://resources/soldiers/catapult.tres")
const CavalryData = preload("res://resources/soldiers/cavalry.tres")
const CrossbowmanData = preload("res://resources/soldiers/crossbowman.tres")
const ArcherData = preload("res://resources/soldiers/archer.tres")
const HeavyCavalryData = preload("res://resources/soldiers/heavy_cavalry.tres")
const LightCavalryData = preload("res://resources/soldiers/light_cavalry.tres")
const RamData = preload("res://resources/soldiers/battering_ram.tres")
const TowerData = preload("res://resources/soldiers/siege_tower.tres")
const ScoutData = preload("res://resources/soldiers/scout.tres")

func expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("Soldier role IDs test failed: " + message)
	quit(1)
	return false

func has_unique_roles(data: Resource) -> bool:
	var roles: Array[String] = data.role_ids
	var unique_roles: Array[String] = []
	for role in roles:
		if unique_roles.has(role):
			return false
		unique_roles.append(role)
	return true

func _initialize() -> void:
	if not expect(CatapultData.role_ids.has("siege") and CatapultData.role_ids.has("anti_structure"), "Catapult has explicit siege and anti-structure roles"):
		return
	if not expect(CavalryData.role_ids.has("cavalry") and CavalryData.role_ids.has("mounted"), "Cavalry has explicit mounted cavalry roles"):
		return
	if not expect(CrossbowmanData.role_ids.has("crossbowman") and CrossbowmanData.role_ids.has("infantry") and CrossbowmanData.role_ids.has("ranged") and CrossbowmanData.role_ids.has("armor_piercing"), "Crossbowman retains all four required roles"):
		return
	for data in [CatapultData, CavalryData, CrossbowmanData, ArcherData, HeavyCavalryData, LightCavalryData, RamData, TowerData, ScoutData]:
		if not expect(has_unique_roles(data), data.unit_id + " has no duplicate role IDs"):
			return
	if not expect(not CavalryData.role_ids.has("infantry"), "Cavalry is not classified as infantry"):
		return
	print("Soldier role IDs tests: PASS")
	quit(0)
