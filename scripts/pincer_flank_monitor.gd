class_name PincerFlankMonitor
extends RefCounted

const TRIGGER_WINDOW := 4.0
const REQUIRED_CAVALRY_PER_WING := 2
const FRONT_DOT_MINIMUM := 0.5

var _team_id := -1
var _center_infantry: Array = []
var _left_cavalry: Array = []
var _right_cavalry: Array = []
var _wing_by_unit: Dictionary = {}
var _pending_by_target: Dictionary = {}


func begin_formation(team_id: int, center_infantry: Array, left_cavalry: Array, right_cavalry: Array) -> bool:
        clear()
        if center_infantry.size() < 2 or left_cavalry.size() < REQUIRED_CAVALRY_PER_WING or right_cavalry.size() < REQUIRED_CAVALRY_PER_WING:
                return false
        var seen: Dictionary = {}
        for group in [center_infantry, left_cavalry, right_cavalry]:
                for unit in group:
                        if not _is_valid_friendly_unit(unit, team_id) or seen.has(unit):
                                clear()
                                return false
                        seen[unit] = true
        _team_id = team_id
        _center_infantry = center_infantry.duplicate()
        _left_cavalry = left_cavalry.duplicate()
        _right_cavalry = right_cavalry.duplicate()
        for unit in _left_cavalry:
                _wing_by_unit[unit] = "left"
        for unit in _right_cavalry:
                _wing_by_unit[unit] = "right"
        return true


func get_attack_damage_multiplier(attacker: Node, target: Node) -> float:
        if not _wing_by_unit.has(attacker) or not _is_valid_enemy_target(target):
                return 1.0
        if not _pending_by_target.has(target):
                return 1.0
        var record: Dictionary = _pending_by_target[target]
        if float(record.get("elapsed", TRIGGER_WINDOW + 1.0)) > TRIGGER_WINDOW:
                return 1.0
        if record.get("boosted_cavalry", {}).has(attacker):
                return 1.0
        var reference_facing:Vector2=record.get("target_facing",Vector2.ZERO)
        if not _is_flank_or_rear_hit(attacker, target, reference_facing):
                return 1.0
        return 1.35


func record_hit(attacker: Node, target: Node) -> Dictionary:
        if not is_instance_valid(attacker) or not _is_valid_enemy_target(target):
                return _empty_result()
        if int(attacker.get("team")) != _team_id or int(attacker.get("health")) <= 0:
                return _empty_result()
        if _center_infantry.has(attacker):
                if not _is_front_hit(attacker, target):
                        return _empty_result()
                if not _pending_by_target.has(target):
                        # M5: target_facing was stored raw from target.get(),
                        # so a facing-less target (a building) wrote a null into
                        # the typed Vector2 slot. Because the key then existed,
                        # record.get("target_facing", Vector2.ZERO) returned
                        # that null and assigning it threw a runtime error deep
                        # inside the melee damage path. Sanitize at write time.
                        var stored_facing: Variant = target.get("facing_direction")
                        _pending_by_target[target] = {
                                "elapsed": 0.0,
                                "target_facing": stored_facing if stored_facing is Vector2 else Vector2.ZERO,
                                "infantry_hits": [],
                                "left_hits": [],
                                "right_hits": [],
                                "boosted_cavalry": {}
                        }
                var infantry_record: Dictionary = _pending_by_target[target]
                if not infantry_record["infantry_hits"].has(attacker):
                        infantry_record["infantry_hits"].append(attacker)
                _pending_by_target[target] = infantry_record
                return {"accepted": true, "completed": false, "participants": [], "effect_target": null}
        if not _wing_by_unit.has(attacker) or not _pending_by_target.has(target):
                return _empty_result()
        var record: Dictionary = _pending_by_target[target]
        var reference_facing:Vector2=record.get("target_facing",Vector2.ZERO)
        if float(record.get("elapsed", TRIGGER_WINDOW + 1.0)) > TRIGGER_WINDOW or not _is_flank_or_rear_hit(attacker, target, reference_facing):
                return _empty_result()
        var wing := str(_wing_by_unit[attacker])
        var hit_key := "left_hits" if wing == "left" else "right_hits"
        if not record[hit_key].has(attacker):
                record[hit_key].append(attacker)
        record["boosted_cavalry"][attacker] = true
        _pending_by_target[target] = record
        var left_hits: Array = record["left_hits"]
        var right_hits: Array = record["right_hits"]
        if left_hits.size() >= REQUIRED_CAVALRY_PER_WING and right_hits.size() >= REQUIRED_CAVALRY_PER_WING:
                var participants: Array = record["infantry_hits"].duplicate()
                participants.append_array(left_hits)
                participants.append_array(right_hits)
                _pending_by_target.erase(target)
                return {"accepted": true, "completed": true, "participants": participants, "effect_target": target}
        return {"accepted": true, "completed": false, "participants": [], "effect_target": null}


func process(delta: float) -> void:
        if delta <= 0.0:
                return
        for target in _pending_by_target.keys():
                if not is_instance_valid(target) or int(target.get("health")) <= 0:
                        _pending_by_target.erase(target)
                        continue
                var record: Dictionary = _pending_by_target[target]
                record["elapsed"] = float(record.get("elapsed", 0.0)) + delta
                if float(record["elapsed"]) > TRIGGER_WINDOW:
                        _pending_by_target.erase(target)
                else:
                        _pending_by_target[target] = record


func clear() -> void:
        _team_id = -1
        _center_infantry.clear()
        _left_cavalry.clear()
        _right_cavalry.clear()
        _wing_by_unit.clear()
        _pending_by_target.clear()


func _is_valid_friendly_unit(unit: Node, team_id: int) -> bool:
        return is_instance_valid(unit) and int(unit.get("team")) == team_id and int(unit.get("health")) > 0


func _is_valid_enemy_target(target: Node) -> bool:
        return is_instance_valid(target) and int(target.get("health")) > 0 and int(target.get("team")) != _team_id and target is Node2D


func _is_front_hit(attacker: Node2D, target: Node2D) -> bool:
        if not bool(target.get("has_facing_order")):
                return false
        var facing: Vector2 = target.get("facing_direction")
        if facing.length() < 0.1:
                return false
        var direction_to_attacker := (attacker.position - target.position).normalized()
        return facing.normalized().dot(direction_to_attacker) >= FRONT_DOT_MINIMUM


func _is_flank_or_rear_hit(attacker: Node2D, target: Node2D, reference_facing:Vector2=Vector2.ZERO) -> bool:
        var facing:=reference_facing
        if facing.length()<0.1:
                if not bool(target.get("has_facing_order")):
                        return false
                facing=target.get("facing_direction")
        if facing.length() < 0.1:
                return false
        var direction_to_attacker := (attacker.position - target.position).normalized()
        return facing.normalized().dot(direction_to_attacker) <= FRONT_DOT_MINIMUM


func _empty_result() -> Dictionary:
        return {"accepted": false, "completed": false, "participants": [], "effect_target": null}
