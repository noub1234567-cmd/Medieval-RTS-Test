extends Resource
class_name GeneralData

# Static definition only. This resource does not recruit or spawn a general.
@export var general_id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export_multiline var specialization_description: String = ""
@export var population_cost: int = 1

# Explicit unit IDs; do not infer roles from unit class or display names.
@export var command_unit_ids: Array[String] = []
@export var mastery_unit_ids: Array[String] = []

# Reserved for the later tactics phase; no tactics are activated by this data.
@export var tactic_ids: Array[String] = []


func is_valid_definition() -> bool:
	if general_id.strip_edges().is_empty():
		return false
	if display_name.strip_edges().is_empty() or population_cost != 1:
		return false
	return _are_unique_nonempty_ids(command_unit_ids) \
		and _are_unique_nonempty_ids(mastery_unit_ids) \
		and _are_unique_nonempty_ids(tactic_ids)


func _are_unique_nonempty_ids(values: Array[String]) -> bool:
	var seen: Dictionary = {}
	for value in values:
		var normalized := value.strip_edges()
		if normalized.is_empty() or seen.has(normalized):
			return false
		seen[normalized] = true
	return true
