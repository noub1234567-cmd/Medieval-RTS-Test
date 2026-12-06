class_name TacticRequirementValidator
extends RefCounted

# Validates unit composition only. Battlefield trigger detection is deliberately
# separate so this class does not alter movement, combat, or building behavior.


static func validate(
	definition: Dictionary,
	candidate_units: Array,
	team_id: int
) -> Dictionary:
	var groups: Array = definition.get("required_groups", [])
	if groups.is_empty():
		return {"valid": false, "participants": [], "missing_groups": [0]}

	var eligible: Array[Node] = []
	var seen: Dictionary = {}
	for unit in candidate_units:
		if not (unit is Node) or not is_instance_valid(unit):
			continue
		if seen.has(unit):
			continue
		seen[unit] = true
		if int(unit.get("team")) != team_id or int(unit.get("health")) <= 0:
			continue
		var data: Variant = unit.get("soldier_data")
		if data == null or str(data.get("unit_id")) == "":
			continue
		eligible.append(unit)

	var used: Dictionary = {}
	var participants: Array[Node] = []
	var missing_groups: Array[int] = []

	for group_index in range(groups.size()):
		var group: Dictionary = groups[group_index]
		var allowed_ids: Array = group.get("any_unit_ids", [])
		var minimum_total: int = maxi(1, int(group.get("minimum_total", 1)))
		var matches: Array[Node] = []
		for unit in eligible:
			if used.has(unit):
				continue
			var data: Resource = unit.get("soldier_data")
			var allowed_role_ids: Array = group.get("any_role_ids", [])
			var matches_by_unit_id := allowed_ids.has(str(data.get("unit_id")))
			var matches_by_role := false
			if not allowed_role_ids.is_empty():
				var unit_roles: Array = data.get("role_ids")
				for role_id in allowed_role_ids:
					if unit_roles.has(str(role_id)):
						matches_by_role = true
						break
			if matches_by_unit_id or matches_by_role:
				matches.append(unit)

		if matches.size() < minimum_total:
			missing_groups.append(group_index)
			continue

		# The minimum gates activation; every matching selected unit joins the tactic.
		for selected in matches:
			used[selected] = true
			participants.append(selected)

	if not missing_groups.is_empty():
		return {
			"valid": false,
			"participants": [],
			"missing_groups": missing_groups
		}

	return {
		"valid": true,
		"participants": participants,
		"missing_groups": []
	}
