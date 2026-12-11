class_name ShieldedAdvanceFormation
extends RefCounted

const DEFAULT_SLOT_SPACING := 38.0
const ARRIVAL_TOLERANCE := 10.0
const ROW_DEPTH_TOLERANCE := 12.0
# M7: the 12px spacing tolerance demanded near-exact slot-spacing equality for
# every adjacent pair. Any small separation push or jostled soldier in a
# crowded field failed the check until the 30s timeout, so the tactic died in
# exactly the packed fights it exists for. 20px keeps the rank honest while
# tolerating normal body-separation drift (expected slot spacing is 38px).
const SPACING_TOLERANCE := 20.0


static func make_row_positions(target: Vector2, forward: Vector2, count: int, offset: float, spacing: float = DEFAULT_SLOT_SPACING) -> Array[Vector2]:
        var positions: Array[Vector2] = []
        if count <= 0:
                return positions
        var direction := forward.normalized()
        if direction.length() < 0.1:
                direction = Vector2.RIGHT
        var lateral := Vector2(-direction.y, direction.x)
        var row_center := target - direction * offset
        for index in range(count):
                var side_offset := (float(index) - float(count - 1) / 2.0) * spacing
                positions.append(row_center + lateral * side_offset)
        return positions


static func sort_units_for_row(units: Array, forward: Vector2) -> Array:
        var ordered := units.duplicate()
        var direction := forward.normalized()
        if direction.length() < 0.1:
                direction = Vector2.RIGHT
        var lateral := Vector2(-direction.y, direction.x)
        for index in range(1, ordered.size()):
                var current = ordered[index]
                var current_side: float = current.position.dot(lateral)
                var insert_at: int = index - 1
                while insert_at >= 0 and ordered[insert_at].position.dot(lateral) > current_side:
                        ordered[insert_at + 1] = ordered[insert_at]
                        insert_at -= 1
                ordered[insert_at + 1] = current
        return ordered


static func row_has_arrived(units: Array, destinations: Dictionary, tolerance: float = ARRIVAL_TOLERANCE) -> bool:
        if units.is_empty():
                return false
        for unit in units:
                if not is_instance_valid(unit) or unit.health <= 0:
                        return false
                if unit.moving or unit.path_pending:
                        return false
                if not destinations.has(unit) or unit.position.distance_to(destinations[unit]) > tolerance:
                        return false
        return true


static func row_is_organized(units: Array, destinations: Dictionary, forward: Vector2, tolerance: float = ARRIVAL_TOLERANCE, row_depth_tolerance: float = ROW_DEPTH_TOLERANCE, spacing_tolerance: float = SPACING_TOLERANCE) -> bool:
        if not row_has_arrived(units, destinations, tolerance):
                return false
        if units.size() <= 1:
                return true
        var direction := forward.normalized()
        if direction.length() < 0.1:
                return false
        var lateral := Vector2(-direction.y, direction.x)
        var ordered := sort_units_for_row(units, forward)
        var min_depth := INF
        var max_depth := -INF
        for unit in ordered:
                var depth: float = unit.position.dot(direction)
                min_depth = minf(min_depth, depth)
                max_depth = maxf(max_depth, depth)
        if max_depth - min_depth > row_depth_tolerance:
                return false
        var expected_spacing := 0.0
        for index in range(ordered.size()):
                var slot: Vector2 = destinations[ordered[index]]
                if index == 0:
                        expected_spacing = absf((destinations[ordered[1]] - slot).dot(lateral))
                else:
                        var previous: Vector2 = destinations[ordered[index - 1]]
                        var actual_spacing: float = (ordered[index].position - ordered[index - 1].position).dot(lateral)
                        if actual_spacing <= 0.0 or absf(actual_spacing - expected_spacing) > spacing_tolerance:
                                return false
        return true


static func shield_row_is_forward(shield_units: Array, ranged_units: Array, forward: Vector2, minimum_gap: float = 20.0) -> bool:
        if shield_units.is_empty() or ranged_units.is_empty():
                return false
        var direction := forward.normalized()
        if direction.length() < 0.1:
                return false
        var shield_depth := 0.0
        var ranged_depth := 0.0
        for unit in shield_units:
                if not is_instance_valid(unit):
                        return false
                shield_depth += unit.position.dot(direction)
        for unit in ranged_units:
                if not is_instance_valid(unit):
                        return false
                ranged_depth += unit.position.dot(direction)
        shield_depth /= float(shield_units.size())
        ranged_depth /= float(ranged_units.size())
        return shield_depth - ranged_depth >= minimum_gap
