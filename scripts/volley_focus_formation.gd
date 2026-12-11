class_name VolleyFocusFormation
extends RefCounted

const MINIMUM_UNITS := 6
const SLOT_COUNT := 48
const MIN_SLOT_SEPARATION := 32.0

static func collect_ranged_units(candidates:Array, friendly_team:int)->Array[Node2D]:
        var result:Array[Node2D]=[]
        for unit in candidates:
                if not is_instance_valid(unit) or not (unit is Node2D):continue
                if int(unit.get("team"))!=friendly_team or int(unit.get("health"))<=0:continue
                var data:Resource=unit.get("soldier_data")
                if data==null or str(data.get("unit_id")) not in ["archer","crossbowman"]:continue
                if bool(unit.get("sheltered")) or bool(unit.get("shelter_pending")):continue
                if result.has(unit):continue
                result.append(unit)
        return result

static func collect_targets(unit_candidates:Array, building_candidates:Array, friendly_team:int, center:Vector2, radius:float)->Array[Node2D]:
        var result:Array[Node2D]=[]
        if radius<=0.0:return result
        for source in [unit_candidates,building_candidates]:
                for target in source:
                        if not is_instance_valid(target) or not (target is Node2D):continue
                        if int(target.get("team"))==friendly_team or int(target.get("health"))<=0:continue
                        if target.position.distance_squared_to(center)>radius*radius:continue
                        if result.has(target):continue
                        result.append(target)
        result.sort_custom(func(a:Node2D,b:Node2D)->bool:return a.position.distance_squared_to(center)<b.position.distance_squared_to(center))
        return result

static func build_assignments(participants:Array, targets:Array, center:Vector2, radius:float, ring_margin:float=42.0)->Dictionary:
        var empty_result:Dictionary={}
        if participants.size()<MINIMUM_UNITS or targets.is_empty() or radius<=0.0:return empty_result
        var army_center:=Vector2.ZERO
        for unit in participants:
                if not is_instance_valid(unit) or int(unit.get("health"))<=0:return empty_result
                army_center+=unit.position
        army_center/=float(participants.size())
        var army_direction:Vector2=(army_center-center).normalized()
        if army_direction.length()<0.1:army_direction=Vector2.RIGHT
        var columns:int=ceili(sqrt(float(participants.size())))
        var rows:int=ceili(float(participants.size())/float(columns))
        const FORMATION_SPACING:=36.0
        const MIN_FORMATION_SEPARATION:=30.0
        var ordered:=participants.duplicate()
        ordered.sort_custom(func(a,b)->bool:return float(a.get("attack_range"))<float(b.get("attack_range")))
        # M8: this search used to run 24 orientations x units x slots x targets
        # inside the tap input handler. get_free_destination was called once per
        # (unit, slot) pair even though it depends on the slot alone, and every
        # target was rescanned per pair - millions of GDScript iterations with
        # full armies (a dropped frame on phones). The result is unchanged
        # semantically: 8 orientations, the unit-independent slot work (obstacle
        # adjustment, circle gate) runs once per orientation, and the best
        # reachable target per slot is precomputed per distinct attack range.
        var adjustment_unit:Variant=null
        for unit in participants:
                if is_instance_valid(unit) and unit.has_method("get_free_destination"):
                        adjustment_unit=unit
                        break
        var unit_ranges:Array=[]
        for unit in ordered:
                var unit_range:float=float(unit.get("attack_range"))
                if not unit_ranges.has(unit_range):unit_ranges.append(unit_range)
        var best_assignments:Dictionary={}
        var best_total_score:=INF
        # Search several square-block orientations; choose the reachable one requiring the least movement.
        for orientation_index in range(8):
                var angle:=army_direction.angle()+TAU*float(orientation_index)/8.0
                var radial:=Vector2(cos(angle),sin(angle))
                var lateral:=Vector2(-radial.y,radial.x)
                var slots:Array[Vector2]=[]
                for row_index in range(rows):
                        for column_index in range(columns):
                                if slots.size()>=participants.size():break
                                var side_offset:float=(float(column_index)-float(columns-1)*0.5)*FORMATION_SPACING
                                var outward_offset:float=radius+ring_margin+float(row_index)*FORMATION_SPACING
                                slots.append(center+radial*outward_offset+lateral*side_offset)
                # Unit-independent slot work, once per orientation.
                var slot_positions:Array[Vector2]=[]
                var slot_valid:Array[bool]=[]
                for slot_index in range(slots.size()):
                        var candidate_position:Vector2=slots[slot_index]
                        var valid:=true
                        if adjustment_unit!=null:
                                var adjusted_position:Vector2=adjustment_unit.get_free_destination(candidate_position)
                                # Do not let obstacle avoidance deform the square into scattered positions.
                                if adjusted_position.distance_to(candidate_position)>10.0:
                                        valid=false
                                else:
                                        candidate_position=adjusted_position
                        if valid and candidate_position.distance_to(center)<radius+12.0:valid=false
                        slot_positions.append(candidate_position)
                        slot_valid.append(valid)
                # Best reachable target per slot, precomputed per distinct range.
                var best_target_by_range:Dictionary={}
                for unit_range in unit_ranges:
                        var per_slot:Array=[]
                        for slot_index in range(slots.size()):
                                if not slot_valid[slot_index]:
                                        per_slot.append(null)
                                        continue
                                var candidate_position:Vector2=slot_positions[slot_index]
                                var chosen_target:Node2D=null
                                var chosen_target_distance:=INF
                                for target in targets:
                                        if not is_instance_valid(target) or int(target.get("health"))<=0:continue
                                        var target_distance:float=candidate_position.distance_to(target.position)
                                        if target_distance>unit_range:continue
                                        if target_distance<chosen_target_distance:
                                                chosen_target_distance=target_distance
                                                chosen_target=target
                                per_slot.append({"target":chosen_target,"cost":chosen_target_distance*0.05} if chosen_target!=null else null)
                        best_target_by_range[unit_range]=per_slot
                var used_slots:Dictionary={}
                var trial_assignments:Dictionary={}
                var assigned_positions:Array[Vector2]=[]
                var total_score:=0.0
                var orientation_valid:=true
                for unit in ordered:
                        var unit_range:float=float(unit.get("attack_range"))
                        var range_table:Array=best_target_by_range.get(unit_range,[])
                        var chosen_slot:=-1
                        var chosen_position:=Vector2.ZERO
                        var chosen_score:=INF
                        var chosen_target:Node2D=null
                        for slot_index in range(slots.size()):
                                if used_slots.has(slot_index):continue
                                if not slot_valid[slot_index]:continue
                                var entry_variant:Variant=range_table[slot_index] if slot_index<range_table.size() else null
                                if entry_variant==null:continue
                                var entry:Dictionary=entry_variant
                                var candidate_position:Vector2=slot_positions[slot_index]
                                var overlaps_slot:=false
                                for assigned_position in assigned_positions:
                                        if candidate_position.distance_to(assigned_position)<MIN_FORMATION_SEPARATION:
                                                overlaps_slot=true
                                                break
                                if overlaps_slot:continue
                                var score:float=unit.position.distance_to(candidate_position)+float(entry["cost"])
                                if score<chosen_score:
                                        chosen_score=score
                                        chosen_slot=slot_index
                                        chosen_position=candidate_position
                                        chosen_target=entry["target"]
                        if chosen_slot<0 or chosen_target==null:
                                orientation_valid=false
                                break
                        used_slots[chosen_slot]=true
                        trial_assignments[unit]={"position":chosen_position,"target":chosen_target}
                        assigned_positions.append(chosen_position)
                        total_score+=chosen_score
                if orientation_valid and trial_assignments.size()==participants.size() and total_score<best_total_score:
                        best_total_score=total_score
                        best_assignments=trial_assignments
        return best_assignments
