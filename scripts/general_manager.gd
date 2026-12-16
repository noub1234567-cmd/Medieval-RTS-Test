extends RefCounted
class_name GeneralManager

const GeneralDataScript = preload("res://scripts/general_data.gd")

const STATE_AVAILABLE := "available"
const STATE_RECRUITED := "recruited"
const STATE_DEAD := "dead"

# General ID -> immutable-by-convention definition resource.
var _definitions: Dictionary = {}
# General ID -> lifecycle state.
var _states: Dictionary = {}


func register_general(data: Resource) -> bool:
        if not data is GeneralDataScript:
                return false
        if not data.is_valid_definition():
                return false
        var general_id: String = data.general_id
        if _definitions.has(general_id):
                return false
        _definitions[general_id] = data
        _states[general_id] = STATE_AVAILABLE
        return true


func get_general(general_id: String) -> Resource:
        if not _definitions.has(general_id):
                return null
        return _definitions[general_id]


func get_general_state(general_id: String) -> String:
        return str(_states.get(general_id, ""))


func recruit_general(general_id: String) -> bool:
        if not _definitions.has(general_id):
                return false
        if get_general_state(general_id) != STATE_AVAILABLE:
                return false
        _states[general_id] = STATE_RECRUITED
        return true


# Death is terminal for this general ID within the current manager session.
func mark_general_dead(general_id: String) -> bool:
        if not _definitions.has(general_id):
                return false
        if get_general_state(general_id) != STATE_RECRUITED:
                return false
        _states[general_id] = STATE_DEAD
        return true


func is_recruited(general_id: String) -> bool:
        return get_general_state(general_id) == STATE_RECRUITED


func get_available_general_ids() -> Array[String]:
        var result: Array[String] = []
        for general_id in _definitions:
                if get_general_state(str(general_id)) == STATE_AVAILABLE:
                        result.append(str(general_id))
        return result


func get_recruited_general_ids() -> Array[String]:
        var result: Array[String] = []
        for general_id in _definitions:
                if get_general_state(str(general_id)) == STATE_RECRUITED:
                        result.append(str(general_id))
        return result


func get_dead_general_ids() -> Array[String]:
        var result: Array[String] = []
        for general_id in _definitions:
                if get_general_state(str(general_id)) == STATE_DEAD:
                        result.append(str(general_id))
        return result


func get_registered_general_ids() -> Array[String]:
        var result: Array[String] = []
        for general_id in _definitions:
                result.append(str(general_id))
        return result


# Save/load support: rebuild the lifecycle states exactly as recorded in a
# snapshot (register -> available, then mark each recorded general recruited).
func reset_states() -> void:
        for general_id in _states:
                _states[general_id] = STATE_AVAILABLE

func snapshot_states() -> Dictionary:
        return _states.duplicate()

# Replica lifecycle is monotonic within a match. Delayed economy packets must
# never resurrect a dead general or make a recruited one available again.
func apply_replica_states(states: Dictionary) -> void:
        var rank := {STATE_AVAILABLE: 0, STATE_RECRUITED: 1, STATE_DEAD: 2}
        for id in states:
                if not _states.has(id) or not rank.has(states[id]):continue
                if int(rank[states[id]]) >= int(rank[_states[id]]):_states[id] = states[id]
