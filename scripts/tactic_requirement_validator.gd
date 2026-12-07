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
		return {"valid": false, "participants": [], "missing_groups": [0], "group_matches": {}}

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
	var group_matches: Dictionary = {}
	var processed_pools: Dictionary = {}

	for group_index in range(groups.size()):
		var group: Dictionary = groups[group_index]
		var pool_id := str(group.get("shared_pool_id", ""))
		if not pool_id.is_empty():
			if processed_pools.has(pool_id):
				continue
			processed_pools[pool_id] = true
			var pool_indices: Array[int] = []
			for candidate_index in range(groups.size()):
				if str(groups[candidate_index].get("shared_pool_id", "")) == pool_id:
					pool_indices.append(candidate_index)
			var pool_matches: Array[Node] = []
			for unit in eligible:
				if used.has(unit):
					continue
				if _matches_group(unit, group):
					pool_matches.append(unit)
			var required_total := 0
			for pool_index in pool_indices:
				required_total += maxi(1, int(groups[pool_index].get("minimum_total", 1)))
			if pool_matches.size() < required_total:
				for pool_index in pool_indices:
					missing_groups.append(pool_index)
				continue
			var cursor := 0
			for pool_position in range(pool_indices.size()):
				var current_index: int = pool_indices[pool_position]
				var minimum_total := maxi(1, int(groups[current_index].get("minimum_total", 1)))
				var remaining_groups := pool_indices.size() - pool_position
				var remaining_units := pool_matches.size() - cursor
				var take_count := maxi(minimum_total, ceili(float(remaining_units) / float(remaining_groups)))
				var assigned: Array[Node] = []
				for offset in range(take_count):
					var selected: Node = pool_matches[cursor + offset]
					assigned.append(selected)
					used[selected] = true
					participants.append(selected)
				cursor += take_count
				group_matches[str(groups[current_index].get("group_id", current_index))] = assigned
			continue

		var matches: Array[Node] = []
		for unit in eligible:
			if used.has(unit):
				continue
			if _matches_group(unit, group):
				matches.append(unit)
		var minimum_total: int = maxi(1, int(group.get("minimum_total", 1)))
		if matches.size() < minimum_total:
			missing_groups.append(group_index)
			continue
		for selected in matches:
			used[selected] = true
			participants.append(selected)
		group_matches[str(group.get("group_id", group_index))] = matches

	if not missing_groups.is_empty():
		return {
			"valid": false,
			"participants": [],
			"missing_groups": missing_groups,
			"group_matches": {}
		}

	return {
		"valid": true,
		"participants": participants,
		"missing_groups": [],
		"group_matches": group_matches
	}


static func _matches_group(unit: Node, group: Dictionary) -> bool:
	var data: Resource = unit.get("soldier_data")
	var allowed_ids: Array = group.get("any_unit_ids", [])
	if allowed_ids.has(str(data.get("unit_id"))):
		return true
	var allowed_role_ids: Array = group.get("any_role_ids", [])
	if allowed_role_ids.is_empty():
		return false
	var unit_roles: Array = data.get("role_ids")
	for role_id in allowed_role_ids:
		if unit_roles.has(str(role_id)):
			return true
	return false
