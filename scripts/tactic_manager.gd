class_name TacticManager
extends RefCounted

# Runtime coordinator for temporary tactics.
# Tactical definitions and battlefield trigger detection are kept outside this class.
# A unit can belong to only one active tactic at a time; separate tactics may run
# concurrently when their participant sets do not overlap.

const RequirementValidatorScript = preload("res://scripts/tactic_requirement_validator.gd")

var _active_tactics: Dictionary = {}
var _unit_reservations: Dictionary = {}

# Phase 14: optional leadership listener. When set (game.gd wires the
# GeneralLeadership manager), every SUCCESSFUL start notifies it with
# (tactic_id, team_id, participants) so the owning general can take command and
# apply his general_bonus. The hook never influences the all-or-nothing start
# contract: it runs after the tactic is booked, and standalone test managers
# leave it null (no-op).
var leadership_hook: Variant = null


func start_tactic(
        tactic_id: String,
        team_id: int,
        participants: Array,
        duration: float,
        modifiers_by_unit: Dictionary,
        effect_modifiers_by_target: Dictionary = {}
) -> bool:
        var normalized_id := tactic_id.strip_edges()
        if normalized_id.is_empty() or duration <= 0.0 or participants.is_empty():
                return false

        var active_key := _make_active_key(normalized_id, team_id)
        if _active_tactics.has(active_key):
                return false

        var seen_units: Dictionary = {}
        for unit in participants:
                if not (unit is Node) or not is_instance_valid(unit):
                        return false
                if seen_units.has(unit) or _unit_reservations.has(unit):
                        return false
                seen_units[unit] = true
                if int(unit.get("team")) != team_id or int(unit.get("health")) <= 0:
                        return false
                if unit.get("soldier_data") == null:
                        return false
                if modifiers_by_unit.has(unit):
                        if not unit.has_method("add_unit_modifier") or not unit.has_method("remove_unit_modifier"):
                                return false
                        var unit_modifiers: Variant = modifiers_by_unit[unit]
                        if not (unit_modifiers is Dictionary) or unit_modifiers.is_empty():
                                return false

        for effect_target in effect_modifiers_by_target:
                if not (effect_target is Node) or not is_instance_valid(effect_target):
                        return false
                if seen_units.has(effect_target) or int(effect_target.get("health")) <= 0 or int(effect_target.get("team")) == team_id:
                        return false
                if not effect_target.has_method("add_unit_modifier") or not effect_target.has_method("remove_unit_modifier"):
                        return false
                var target_modifiers: Variant = effect_modifiers_by_target[effect_target]
                if not (target_modifiers is Dictionary) or target_modifiers.is_empty():
                        return false

        var source_id := "tactic:%s:%d" % [normalized_id, team_id]
        var applied: Array[Node] = []
        var modifier_ids: Dictionary = {}
        for unit in participants:
                if not modifiers_by_unit.has(unit):
                        continue
                var modifier_id := "%s:%d" % [source_id, unit.get_instance_id()]
                if not bool(unit.call("add_unit_modifier", modifier_id, source_id, modifiers_by_unit[unit])):
                        for applied_unit in applied:
                                if is_instance_valid(applied_unit):
                                        applied_unit.call("remove_unit_modifier", modifier_ids[applied_unit])
                        return false
                applied.append(unit)
                modifier_ids[unit] = modifier_id

        var applied_effect_targets: Array[Node] = []
        var effect_modifier_ids: Dictionary = {}
        for effect_target in effect_modifiers_by_target:
                var effect_modifier_id := "%s:effect:%d" % [source_id, effect_target.get_instance_id()]
                if not bool(effect_target.call("add_unit_modifier", effect_modifier_id, source_id, effect_modifiers_by_target[effect_target])):
                        for applied_unit in applied:
                                if is_instance_valid(applied_unit):
                                        applied_unit.call("remove_unit_modifier", modifier_ids[applied_unit])
                        for applied_target in applied_effect_targets:
                                if is_instance_valid(applied_target):
                                        applied_target.call("remove_unit_modifier", effect_modifier_ids[applied_target])
                        return false
                applied_effect_targets.append(effect_target)
                effect_modifier_ids[effect_target] = effect_modifier_id

        _active_tactics[active_key] = {
                "tactic_id": normalized_id,
                "team_id": team_id,
                "source_id": source_id,
                "remaining": duration,
                "participants": participants.duplicate(),
                "modifier_ids": modifier_ids,
                "effect_targets": applied_effect_targets,
                "effect_modifier_ids": effect_modifier_ids
        }
        for unit in participants:
                _unit_reservations[unit] = active_key
        if leadership_hook != null and leadership_hook.has_method("on_tactic_started"):
                leadership_hook.call("on_tactic_started", normalized_id, team_id, _active_tactics[active_key]["participants"])
        return true


# Entry point for event handlers: validate the required composition before applying effects.
func start_tactic_with_requirements(
        tactic_id: String,
        definition: Dictionary,
        team_id: int,
        candidate_units: Array,
        duration: float,
        modifiers_by_unit: Dictionary,
        effect_targets: Array = [],
        modifiers_by_effect_target: Dictionary = {}
) -> bool:
        var validation: Dictionary = RequirementValidatorScript.validate(definition, candidate_units, team_id)
        if not bool(validation.get("valid", false)):
                return false

        var participants: Array = validation.get("participants", [])
        var participant_modifiers: Dictionary = {}
        for unit in participants:
                if modifiers_by_unit.has(unit):
                        participant_modifiers[unit] = modifiers_by_unit[unit]

        var effect_modifiers: Dictionary = {}
        for effect_target in effect_targets:
                if modifiers_by_effect_target.has(effect_target):
                        effect_modifiers[effect_target] = modifiers_by_effect_target[effect_target]
        return start_tactic(tactic_id, team_id, participants, duration, participant_modifiers, effect_modifiers)


func process(delta: float) -> void:
        if delta <= 0.0 or _active_tactics.is_empty():
                return

        var expired_keys: Array[String] = []
        for active_key_variant in _active_tactics.keys():
                var active_key := str(active_key_variant)
                var record: Dictionary = _active_tactics[active_key]
                var source_id := str(record.get("source_id", ""))
                var living_participants: Array = []

                for unit in record.get("participants", []):
                        if is_instance_valid(unit) and int(unit.get("health")) > 0:
                                living_participants.append(unit)
                        else:
                                if is_instance_valid(unit) and unit.has_method("remove_unit_modifiers_by_source"):
                                        unit.call("remove_unit_modifiers_by_source", source_id)
                                _unit_reservations.erase(unit)

                record["participants"] = living_participants
                var living_effect_targets: Array[Node] = []
                for effect_target in record.get("effect_targets", []):
                        if is_instance_valid(effect_target) and int(effect_target.get("health")) > 0:
                                living_effect_targets.append(effect_target)
                        else:
                                if is_instance_valid(effect_target) and effect_target.has_method("remove_unit_modifiers_by_source"):
                                        effect_target.call("remove_unit_modifiers_by_source", source_id)
                                record.get("effect_modifier_ids", {}).erase(effect_target)
                record["effect_targets"] = living_effect_targets
                record["remaining"] = maxf(0.0, float(record.get("remaining", 0.0)) - delta)
                _active_tactics[active_key] = record
                if float(record["remaining"]) <= 0.0 or living_participants.is_empty():
                        expired_keys.append(active_key)

        for active_key in expired_keys:
                _finish_tactic(active_key)


func cancel_tactic(tactic_id: String, team_id: int) -> bool:
        var active_key := _make_active_key(tactic_id.strip_edges(), team_id)
        if not _active_tactics.has(active_key):
                return false
        _finish_tactic(active_key)
        return true


func cancel_tactic_for_unit(unit: Node) -> bool:
        if not is_instance_valid(unit) or not _unit_reservations.has(unit):
                return false
        var active_key := str(_unit_reservations[unit])
        _finish_tactic(active_key)
        return true


func is_unit_reserved(unit: Node) -> bool:
        return is_instance_valid(unit) and _unit_reservations.has(unit)


func get_active_tactic_for_unit(unit: Node) -> String:
        if not is_instance_valid(unit) or not _unit_reservations.has(unit):
                return ""
        var active_key := str(_unit_reservations[unit])
        var record: Dictionary = _active_tactics.get(active_key, {})
        return str(record.get("tactic_id", ""))


func is_tactic_active(tactic_id: String, team_id: int) -> bool:
        return _active_tactics.has(_make_active_key(tactic_id.strip_edges(), team_id))


func get_remaining_time(tactic_id: String, team_id: int) -> float:
        var active_key := _make_active_key(tactic_id.strip_edges(), team_id)
        if not _active_tactics.has(active_key):
                return 0.0
        return maxf(0.0, float(_active_tactics[active_key].get("remaining", 0.0)))


func get_active_tactic_count() -> int:
        return _active_tactics.size()


func clear() -> void:
        for active_key in _active_tactics.keys():
                _finish_tactic(str(active_key))
        _unit_reservations.clear()


func _finish_tactic(active_key: String) -> void:
        if not _active_tactics.has(active_key):
                return
        var record: Dictionary = _active_tactics[active_key]
        var source_id := str(record.get("source_id", ""))
        for unit in record.get("participants", []):
                if is_instance_valid(unit):
                        if unit.has_method("remove_unit_modifiers_by_source"):
                                unit.call("remove_unit_modifiers_by_source", source_id)
                        if str(_unit_reservations.get(unit, "")) == active_key:
                                _unit_reservations.erase(unit)
        for effect_target in record.get("effect_targets", []):
                if is_instance_valid(effect_target) and effect_target.has_method("remove_unit_modifiers_by_source"):
                        effect_target.call("remove_unit_modifiers_by_source", source_id)
        _active_tactics.erase(active_key)


func _make_active_key(tactic_id: String, team_id: int) -> String:
        return "team:%d:%s" % [team_id, tactic_id]
