extends Node2D

var target:Node2D=null
var damage:int=20
var attacker_team:int=-1
var attacker:Node2D=null
var source_position:=Vector2.ZERO
var speed:float=520.0
var direction:=Vector2.RIGHT
var trail:Line2D
var arrow:Polygon2D
var arc_height:float=0.0
var arc_progress:float=0.0
var arc_duration:float=0.0
var arc_start:Vector2=Vector2.ZERO
var splash_radius:float=0.0
var splash_factor:float=0.5

# D2 (phase 13): launch-time initialization lives in _enter_tree so a POOLED
# projectile (added back to the tree many times) re-derives arc_start and the
# arc duration on every flight, exactly like a fresh instance did through
# _ready. The trail/arrow children are built once per node lifetime.
func _enter_tree()->void:
        arc_start=position
        source_position=position
        if arc_height>0.0 and is_instance_valid(target):
                arc_duration=maxf(arc_start.distance_to(target.position)/maxf(speed,1.0),0.05)
        z_index=30
        trail=get_node_or_null("Trail") as Line2D
        if trail==null:
                trail=Line2D.new()
                trail.name="Trail"
                trail.points=PackedVector2Array([Vector2(-12,0),Vector2(0,0)])
                trail.width=3.0
                trail.default_color=Color(1.0,0.82,0.25,1.0)
                add_child(trail)
        arrow=get_node_or_null("ArrowTip") as Polygon2D
        if arrow==null:
                arrow=Polygon2D.new()
                arrow.name="ArrowTip"
                arrow.polygon=PackedVector2Array([Vector2(0,0),Vector2(-8,-4),Vector2(-8,4)])
                arrow.color=Color(1.0,0.92,0.55,1.0)
                add_child(arrow)

func _process(delta:float)->void:
        if not is_instance_valid(target) or target.health<=0:
                recycle()
                return
        if arc_height<=0.0:
                var interception_direction:Vector2=(target.position-position).normalized()
                var interception_step:=minf(speed*delta,position.distance_to(target.position))
                var next_position:=position+interception_direction*interception_step
                if find_shield_interceptor(position,next_position,target)!=null:
                        recycle()
                        return
        if arc_height>0.0:
                arc_progress=minf(arc_progress+delta/maxf(arc_duration,0.05),1.0)
                var base_position=arc_start.lerp(target.position,arc_progress)
                position=base_position+Vector2(0.0,-4.0*arc_height*arc_progress*(1.0-arc_progress))
                direction=(target.position-position).normalized()
                rotation=direction.angle()
                if arc_progress>=1.0:
                        apply_hit()
                        recycle()
                return
        var offset=target.position-position
        if offset.length()<=speed*delta+8.0:
                position=target.position
                apply_hit()
                recycle()
                return
        direction=offset.normalized()
        position+=direction*speed*delta
        rotation=direction.angle()

# D2 (phase 13): pooled projectiles return to the game's free list instead of
# being freed and re-instantiated every shot. A projectile spawned without a
# pooling parent (tests, headless probes) still frees itself as before.
func recycle()->void:
        var parent:=get_parent()
        if parent!=null and parent.has_method("recycle_projectile"):
                parent.call("recycle_projectile",self)
        else:
                queue_free()

func apply_hit()->void:
        if not is_instance_valid(target):
                return
        var impact_point:=target.position
        var hit_parent:=get_parent()
        # A2: impact sound, centrally throttled by the audio manager.
        if hit_parent!=null and hit_parent.has_method("play_audio"):
                hit_parent.call("play_audio","impact")
        # M2: the tactical-hit notification used to be gated on attacker_team==0,
        # so enemy projectiles never resolved lancer charges, pincer hits or the
        # enemy bait window. Every handler below is team-aware (enemy_orders.on_hit
        # guards on attacker team, pending_bait_flank is empty for team 1), so the
        # notification is now symmetric.
        if is_instance_valid(attacker) and hit_parent!=null and hit_parent.has_method("notify_tactical_attack_hit"):
                hit_parent.call("notify_tactical_attack_hit",attacker,target)
        # Phase 14: building-sourced projectiles (attacker unset - towers, wall
        # weapons) respect the defender's general leadership tower-arrow evasion
        # (Storm Marshal leading Deep Raid: cavalry take 10% less from them).
        # Unit-sourced shots keep full damage.
        var effective_damage:int=damage
        if not is_instance_valid(attacker) and hit_parent!=null and hit_parent.has_method("leadership_tower_arrow_multiplier"):
                effective_damage=int(round(float(damage)*float(hit_parent.call("leadership_tower_arrow_multiplier",target))))
        if target.has_method("is_large_shield_bearer"):
                target.take_damage(effective_damage,"projectile")
        else:
                target.take_damage(effective_damage)
        if splash_radius<=0.0:return
        var parent:=get_parent()
        if parent==null:return
        var splash_damage:=maxi(1,roundi(float(damage)*splash_factor))
        var all_units=parent.get("units")
        if all_units!=null:
                for other in all_units:
                        if is_instance_valid(other) and other!=target and other.health>0 and other.team!=attacker_team and other.position.distance_to(impact_point)<=splash_radius:
                                other.take_damage(splash_damage)
        # M1: building splash was player-only (attacker_team==0 gate), so the
        # enemy Cannon Tower lobbing at player buildings dealt zero splash to
        # them while the player's catapult splashed enemy buildings. Pick the
        # hostile building list from the attacker's team instead.
        var hostile_buildings=parent.get("enemy_buildings") if attacker_team==0 else parent.get("buildings")
        if hostile_buildings!=null:
                for structure in hostile_buildings:
                        if is_instance_valid(structure) and structure!=target and structure.health>0 and structure.position.distance_to(impact_point)<=splash_radius:
                                structure.take_damage(splash_damage)

func find_shield_interceptor(from_position:Vector2,to_position:Vector2,target_unit:Node2D)->Node2D:
        if target_unit==null or not is_instance_valid(target_unit):return null
        var parent:=get_parent()
        if parent==null:return null
        # Buildings are not protected by Shield Walls; only units are.
        if not target_unit.has_method("is_large_shield_bearer"):return null
        var all_units=parent.get("active_shield_units")
        if all_units==null:all_units=parent.get("units")
        if all_units==null:return null
        var segment:Vector2=to_position-from_position
        var segment_length_squared:=segment.length_squared()
        if segment_length_squared<0.001:return null
        for candidate in all_units:
                if not is_instance_valid(candidate) or candidate.health<=0:continue
                if candidate.team!=target_unit.team or candidate.team==attacker_team:continue
                if candidate.soldier_data==null or candidate.soldier_data.unit_id!="large_shield_bearer":continue
                if not candidate.shield_wall_active:continue
                var projection:=clampf((candidate.position-from_position).dot(segment)/segment_length_squared,0.0,1.0)
                var closest_point:=from_position+segment*projection
                if candidate.position.distance_to(closest_point)>20.0:continue
                var toward_source:Vector2=(source_position-candidate.position).normalized()
                if toward_source.length()<0.1 or candidate.facing_direction.dot(toward_source)<0.45:continue
                return candidate
        return null
