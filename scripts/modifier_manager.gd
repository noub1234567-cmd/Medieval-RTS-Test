class_name ModifierManager
extends RefCounted

# Modifier modes:
# - flat: add a fixed amount before percentage bonuses.
# - additive_percent: add percentage bonuses together (0.15 = +15%).
# - multiplicative: apply a separate factor (1.10 = x1.10).
# - reduction: combine damage-reduction sources multiplicatively.
const MODE_FLAT := "flat"
const MODE_ADDITIVE_PERCENT := "additive_percent"
const MODE_MULTIPLICATIVE := "multiplicative"
const MODE_REDUCTION := "reduction"
const DAMAGE_REDUCTION_STAT := "damage_reduction"
const MAX_DAMAGE_REDUCTION := 0.90

var _base_stats: Dictionary = {}
# modifier_id -> {"source_id": String, "stats": Dictionary}
var _modifiers: Dictionary = {}


func set_base_stats(stats: Dictionary) -> void:
        _base_stats = stats.duplicate(true)


func get_base_stats() -> Dictionary:
        return _base_stats.duplicate(true)


# A modifier ID is unique and replaceable, making repeated application idempotent.
# Each stat entry must be {"mode": String, "value": float}.
func add_modifier(modifier_id: String, source_id: String, stat_modifiers: Dictionary) -> bool:
        if modifier_id.strip_edges().is_empty() or source_id.strip_edges().is_empty():
                return false
        if stat_modifiers.is_empty():
                return false

        if _modifiers.has(modifier_id):
                var existing: Dictionary = _modifiers[modifier_id]
                if str(existing.get("source_id", "")) != source_id:
                        return false

        for stat_name in stat_modifiers:
                if str(stat_name).strip_edges().is_empty():
                        return false
                var specification: Variant = stat_modifiers[stat_name]
                if not specification is Dictionary:
                        return false
                var mode := str(specification.get("mode", ""))
                var value: Variant = specification.get("value", null)
                if not [MODE_FLAT, MODE_ADDITIVE_PERCENT, MODE_MULTIPLICATIVE, MODE_REDUCTION].has(mode):
                        return false
                if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
                        return false
                var numeric_value := float(value)
                # M6: for the damage_reduction stat every non-reduction mode
                # (flat / additive_percent / multiplicative) was accepted here
                # but then silently discarded in _calculate_stat, which returns
                # the remaining-damage fraction only - a silent no-op modifier.
                # Reject those modes so the add/get contract stays honest; the
                # mirror rule (reduction mode on other stats) is below.
                if str(stat_name) == DAMAGE_REDUCTION_STAT and mode != MODE_REDUCTION:
                        return false
                if mode == MODE_REDUCTION:
                        if str(stat_name) != DAMAGE_REDUCTION_STAT or numeric_value < 0.0 or numeric_value > 1.0:
                                return false
                elif mode == MODE_MULTIPLICATIVE and numeric_value < 0.0:
                        return false

        _modifiers[modifier_id] = {
                "source_id": source_id,
                "stats": stat_modifiers.duplicate(true)
        }
        return true


func remove_modifier(modifier_id: String) -> bool:
        if not _modifiers.has(modifier_id):
                return false
        _modifiers.erase(modifier_id)
        return true


func remove_modifiers_by_source(source_id: String) -> int:
        var ids_to_remove: Array[String] = []
        for modifier_id in _modifiers:
                var modifier: Dictionary = _modifiers[modifier_id]
                if str(modifier.get("source_id", "")) == source_id:
                        ids_to_remove.append(str(modifier_id))
        for modifier_id in ids_to_remove:
                _modifiers.erase(modifier_id)
        return ids_to_remove.size()


func clear_modifiers() -> void:
        _modifiers.clear()


func has_modifier(modifier_id: String) -> bool:
        return _modifiers.has(modifier_id)


func get_modifier_ids_for_source(source_id: String) -> Array[String]:
        var result: Array[String] = []
        for modifier_id in _modifiers:
                var modifier: Dictionary = _modifiers[modifier_id]
                if str(modifier.get("source_id", "")) == source_id:
                        result.append(str(modifier_id))
        return result


func calculate_stats() -> Dictionary:
        var stat_names: Dictionary = {}
        for stat_name in _base_stats:
                stat_names[stat_name] = true
        for modifier in _modifiers.values():
                var stats: Dictionary = modifier.get("stats", {})
                for stat_name in stats:
                        stat_names[stat_name] = true

        var result: Dictionary = {}
        for stat_name in stat_names:
                var base_value := float(_base_stats.get(stat_name, 0.0))
                result[stat_name] = _calculate_stat(str(stat_name), base_value)
        return result


func get_final_stat(stat_name: String, default_value: float = 0.0) -> float:
        if not _base_stats.has(stat_name):
                var found := false
                for modifier in _modifiers.values():
                        var stats: Dictionary = modifier.get("stats", {})
                        if stats.has(stat_name):
                                found = true
                                break
                if not found:
                        return default_value
        return _calculate_stat(stat_name, float(_base_stats.get(stat_name, 0.0)))


func _calculate_stat(stat_name: String, base_value: float) -> float:
        var flat_total := 0.0
        var additive_percent_total := 0.0
        var multiplier_product := 1.0
        var remaining_damage_fraction := 1.0

        for modifier in _modifiers.values():
                var stats: Dictionary = modifier.get("stats", {})
                if not stats.has(stat_name):
                        continue
                var specification: Dictionary = stats[stat_name]
                var mode := str(specification.get("mode", ""))
                var value := float(specification.get("value", 0.0))
                match mode:
                        MODE_FLAT:
                                flat_total += value
                        MODE_ADDITIVE_PERCENT:
                                additive_percent_total += value
                        MODE_MULTIPLICATIVE:
                                multiplier_product *= value
                        MODE_REDUCTION:
                                remaining_damage_fraction *= 1.0 - value

        if stat_name == DAMAGE_REDUCTION_STAT:
                var base_reduction := clampf(base_value, 0.0, 1.0)
                var combined_reduction := 1.0 - ((1.0 - base_reduction) * remaining_damage_fraction)
                return clampf(combined_reduction, 0.0, MAX_DAMAGE_REDUCTION)

        return (base_value + flat_total) * (1.0 + additive_percent_total) * multiplier_product
