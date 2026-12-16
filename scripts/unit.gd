extends Node2D

const ProjectileScript = preload("res://scripts/projectile.gd")
const ModifierManagerScript = preload("res://scripts/modifier_manager.gd")
const SoldierDataScript = preload("res://scripts/soldier_data.gd")

var modifier_manager = null

# Stable per-unit spawn order index. Gameplay tie-breaks (push slide direction,
# scatter angles) must use this - NOT get_instance_id() - because instance ids
# shift whenever unrelated object allocations change, which would silently
# reshuffle the whole deterministic simulation.
static var spawn_counter:int=0

var team:int=0
var spawn_index:int=0
# Multiplayer: authoritative id assigned by the host session (-1 offline).
# Clients receive it with the spawn event and never reassign it.
var net_id:int=-1
# Client replica state: latest authoritative position to interpolate toward.
var net_target_pos:=Vector2.ZERO
var net_has_target:=false
var net_game:Node=null
# Cached once at spawn: true ONLY when the owning game runs as a multiplayer
# client (host-replicated world). Offline games keep false with no per-frame
# lookup cost.
var net_client_world:=false
var soldier_data:Resource=null
var general_data:Resource=null
var is_general:=false
var general_insignia:Polygon2D=null
var selected:bool=false
var destination:=Vector2.ZERO
var route:PackedVector2Array=PackedVector2Array()
var route_index:=0
var stuck_timer:=0.0
var last_position:=Vector2.ZERO
var moving:=false
var speed:=120.0
var max_health:=100
var health:=100
var attack_damage:=15
var blacksmith_group:String=""
var blacksmith_damage_reduction:=0.0 # Legacy compatibility; damage reduction is calculated by ModifierManager.
var building_damage:=15
var attack_range:=42.0
var detection_range:=220.0
var attack_cooldown:=1.0
var attack_timer:=0.0
var acquire_timer:=0.0
var target_path_timer:=0.0
var pending_path_destination:=Vector2.ZERO
var path_pending:=false
var harvest_target_node:Node2D=null
var resume_harvest_node:Node2D=null
var harvest_timer:=0.0
var carried_amount:=0
var carried_type:String=""
var cargo_capacity:=100
var storage_target:Node2D=null
var storage_recheck_timer:=0.0
var storage_retry_timer:=0.0
var storage_blocked_by_capacity:=false
var build_target_site:Node2D=null
var upgrade_target_building:Node2D=null
var production_target_building:Node2D=null
var target:Node2D=null
var facing_direction:=Vector2.RIGHT
var has_facing_order:=false
var shield_wall_active:=false
var shield_visual:Polygon2D
var body:Polygon2D
var archer_sprite:Sprite2D
var archer_walk_frame:=0
var archer_walk_timer:=0.0
const ARCHER_WALK_FRAME_TIME:=0.12
var ring:Line2D
var health_bar:Polygon2D
var death_notified:=false
var sheltered:=false
var shelter_pending:=false
var shelter_tc:Node2D=null
var shelter_saved_state:Dictionary={}
var healing_accumulator:=0.0
var medic_range_indicator:Line2D
var medic_range_fill:Polygon2D
var field_heal_target:Node2D=null
var field_healer:Node2D=null
var field_heal_accumulator:=0.0
var population_cost:=1
var planned_gate:Node2D=null
var formation_group_id:int=-1
var volley_focus_managed:=false
# Defend Position (player army command): the unit holds a slot of the square
# defensive zone, engages enemies that enter the zone automatically, may fight
# them anywhere INSIDE the zone but never chases past its boundary. All zone
# geometry lives on the unit as plain values so the checks stay deterministic
# and independent of the camera (world space never moves with zoom or pan).
var defend_zone_managed:=false
var defend_slot:=Vector2.ZERO
var defend_zone_center:=Vector2.ZERO
var defend_zone_half:=0.0
# Patrol Command (player army command): the unit marches back and forth
# between two map points forever, engaging only what enters its small
# engagement circle (anchored where each fight started) and never chasing
# past it. All route/engagement geometry lives on the unit as plain
# world-space values so the behavior stays deterministic and independent
# of the camera - the same contract the defend-zone fields above use.
var patrol_active:=false
var patrol_point_a:=Vector2.ZERO
var patrol_point_b:=Vector2.ZERO
var patrol_waypoint:=Vector2.ZERO
var patrol_anchor:=Vector2.ZERO
var patrol_scan_timer:=0.0
var patrol_reissue_timer:=0.0
var patrol_ignored:Dictionary={}
# Organized patrol march (improvement pass on the existing command): every
# patroller owns one slot in the marching file - rows of three, columns at
# fixed lateral spacing - and the game advances a shared march progress
# (active_patrol march_leg/march_t) along the current leg's curved arc. The
# slot index and the resume flag are the only new per-unit state; the slot
# assignment itself lives on the game side so roster changes (deaths,
# detachments) re-pack the remaining soldiers into rows of three in one place.
var patrol_slot:=0
var patrol_resume:=false
# E2 (phase 17): when a soldier is dispatched to capture a map landmark, the
# landmark node reference is parked here; auto-acquire is suppressed while it
# is set so idle-acquire never yanks the courier into a chase mid-march. The
# reference is cleared by the game once the capture completes or the order is
# replaced.
var landmark_capture_target:Node2D=null
# E4 (phase 18): chaos-testing hook. Only the chaos test sets this; a frozen
# unit refuses to march, acquire or fight, so resilience tests can yank any
# soldier out of the battle and prove the systems recover around the gap.
var chaos_frozen:=false
# H5: remaining seconds of the Volley Focus combat effect window (+10% attack
# range, +25% damage vs unarmored for participating ranged units, definition
# "volley_focus" immediate_effects). Opened at volley fire time.
var volley_focus_effect_timer:=0.0
# B1 (phase 13): general rally ability window (set by game.activate_general_rally).
var rally_timer:=0.0
var transported_units:Array[Node2D]=[]
var siege_visual:Polygon2D=null

const UNIT_SEPARATION:=18.0
const BUILDING_COLLISION_RADIUS:=34.0
const TREE_COLLISION_RADIUS:=26.0
const HARVEST_RANGE:=38.0
var stuck_replans:=0

func _ready()->void:
        # Multiplayer: cache the owning game (the direct parent). When that
        # game runs as a multiplayer CLIENT the process gate below replaces
        # the whole simulation with snapshot interpolation. The flag is final
        # before any unit spawns (the session attaches during game._ready).
        net_game=get_parent()
        # Compare the flag directly instead of bool()-constructing it: a unit
        # parented outside a game (a bare test harness parent) makes get()
        # return null, and bool(null) used to abort the whole _ready - leaving
        # modifier_manager and every visual child uncreated (the blacksmith
        # integration suite hung on exactly that).
        net_client_world=net_game!=null and net_game.get("mp_client_world")==true
        spawn_index=spawn_counter
        spawn_counter+=1
        destination=position
        body=Polygon2D.new()
        body.polygon=PackedVector2Array([Vector2(0,-14),Vector2(9,-4),Vector2(7,8),Vector2(0,13),Vector2(-7,8),Vector2(-9,-4)])
        body.color=team_color()
        body.name="Body"
        add_child(body)
        if soldier_data!=null and soldier_data.unit_id in ["battering_ram","siege_tower"]:create_siege_engine_visual()
        ring=Line2D.new()
        ring.name="Ring"
        ring.points=PackedVector2Array([Vector2(-15,0),Vector2(0,-8),Vector2(15,0),Vector2(0,8),Vector2(-15,0)])
        ring.width=2.0
        ring.default_color=Color(1,0.9,0.3)
        add_child(ring)
        ring.visible=false
        if soldier_data!=null and soldier_data.unit_id=="medic":create_medic_range_indicator()
        health_bar=Polygon2D.new()
        health_bar.position=Vector2(0,-22)
        add_child(health_bar)
        update_health_bar()
        initialize_modifier_manager()

func initialize_modifier_manager()->void:
        if modifier_manager == null:
                modifier_manager = ModifierManagerScript.new()
        modifier_manager.set_base_stats({
                "max_health": float(max_health),
                "attack_damage": float(attack_damage),
                "building_damage": float(building_damage),
                "movement_speed": float(speed),
                "attack_range": float(attack_range),
                "detection_range": float(detection_range),
                "attack_cooldown": float(attack_cooldown),
                "incoming_damage_multiplier": 1.0,
                "damage_reduction": 0.0,
                "projectile_damage_taken_multiplier": 1.0
        })
        refresh_modified_stats()

func get_unit_base_stats()->Dictionary:
        if modifier_manager == null:
                initialize_modifier_manager()
        return modifier_manager.get_base_stats()

func add_unit_modifier(modifier_id:String,source_id:String,stat_modifiers:Dictionary)->bool:
        if modifier_manager == null:
                initialize_modifier_manager()
        if not modifier_manager.add_modifier(modifier_id,source_id,stat_modifiers):
                return false
        refresh_modified_stats()
        return true

func remove_unit_modifier(modifier_id:String)->bool:
        if modifier_manager == null or not modifier_manager.remove_modifier(modifier_id):
                return false
        refresh_modified_stats()
        return true

func remove_unit_modifiers_by_source(source_id:String)->int:
        if modifier_manager == null:
                return 0
        var removed_count:int = modifier_manager.remove_modifiers_by_source(source_id)
        if removed_count > 0:
                refresh_modified_stats()
        return removed_count

func refresh_modified_stats()->void:
        if modifier_manager == null:
                return
        var damage_taken:int = maxi(0,max_health-health)
        var final_stats:Dictionary = modifier_manager.calculate_stats()
        max_health = maxi(1,roundi(float(final_stats.get("max_health",max_health))))
        health = clampi(max_health-damage_taken,0,max_health)
        attack_damage = maxi(0,roundi(float(final_stats.get("attack_damage",attack_damage))))
        building_damage = maxi(0,roundi(float(final_stats.get("building_damage",building_damage))))
        speed = maxf(0.0,float(final_stats.get("movement_speed",speed)))
        attack_range = maxf(0.0,float(final_stats.get("attack_range",attack_range)))
        detection_range = maxf(0.0,float(final_stats.get("detection_range",detection_range)))
        attack_cooldown = maxf(0.01,float(final_stats.get("attack_cooldown",attack_cooldown)))
        update_health_bar()

func create_medic_range_indicator()->void:
        var points:=PackedVector2Array()
        for i in range(65):
                var angle:=TAU*float(i)/64.0
                points.append(Vector2(cos(angle),sin(angle))*100.0)
        medic_range_fill=Polygon2D.new()
        medic_range_fill.polygon=points
        medic_range_fill.color=Color(0.2,0.9,0.45,0.12)
        medic_range_fill.z_index=7
        medic_range_fill.visible=false
        add_child(medic_range_fill)
        medic_range_indicator=Line2D.new()
        medic_range_indicator.points=points
        medic_range_indicator.width=3.0
        medic_range_indicator.default_color=Color(0.25,1.0,0.55,0.95)
        medic_range_indicator.z_index=8
        medic_range_indicator.visible=false
        add_child(medic_range_indicator)

func team_color()->Color:
        if team!=0:return Color(0.8,0.25,0.22)
        if is_general:return Color(0.88,0.68,0.16)
        if soldier_data==null:return Color(0.25,0.75,0.35) # Workers: green
        match soldier_data.unit_id:
                "light_infantry":return Color(0.25,0.48,0.85) # Blue
                "heavy_infantry":return Color(0.9,0.25,0.2) # Red
                "archer":return Color(1.0,0.78,0.2) # Yellow
                "cavalry":return Color(0.65,0.3,0.85) # Purple
                "spearman":return Color(0.2,0.7,0.65) # Teal
                "crossbowman":return Color(0.95,0.5,0.15) # Orange
                "large_shield_bearer":return Color(0.45,0.55,0.7) # Steel blue
                "scout":return Color(0.85,0.85,0.4) # Pale yellow
                "light_cavalry":return Color(0.9,0.62,0.22) # Amber
                "heavy_cavalry":return Color(0.55,0.3,0.22) # Dark bronze
                "battering_ram":return Color(0.38,0.28,0.2) # Timber siege engine
                "siege_tower":return Color(0.55,0.42,0.28) # Tower siege engine
        return Color(0.25,0.48,0.85)

func set_team(t:int)->void:
        team=t
        if is_instance_valid(body):body.color=team_color()
        if is_instance_valid(siege_visual):siege_visual.color=Color(0.48,0.31,0.16) if soldier_data.unit_id=="battering_ram" and team==0 else Color(0.55,0.39,0.22) if team==0 else Color(0.72,0.22,0.18)

func apply_soldier_data(data:Resource)->void:
        if data==null:return
        soldier_data=data
        population_cost=data.population_cost
        speed=data.movement_speed
        max_health=data.max_health
        health=max_health
        attack_damage=data.attack_damage
        building_damage=data.building_damage
        attack_range=data.attack_range
        detection_range=data.detection_range
        attack_cooldown=data.attack_cooldown
        if is_instance_valid(body):body.color=team_color()
        if data.unit_id=="large_shield_bearer":create_shield_visual()
        if data.unit_id in ["battering_ram","siege_tower"]:create_siege_engine_visual()
        if data.unit_id=="archer":create_archer_walk_sprite()
        if data.unit_id=="medic" and not is_instance_valid(medic_range_indicator):
                create_medic_range_indicator()
        initialize_modifier_manager()

func apply_general_data(data:Resource)->bool:
        if data==null or not data.is_valid_definition() or data.population_cost!=1:
                return false
        general_data=data
        is_general=true
        var commander_data:Resource=SoldierDataScript.new()
        commander_data.unit_id="general"
        commander_data.display_name=data.display_name
        commander_data.description="A battlefield commander. Combat abilities and tactics will be added in a later phase."
        commander_data.max_health=100
        commander_data.attack_damage=0
        commander_data.building_damage=0
        commander_data.attack_range=0.0
        commander_data.detection_range=0.0
        commander_data.attack_cooldown=1.0
        commander_data.movement_speed=120.0
        commander_data.population_cost=1
        commander_data.attack_type="melee"
        commander_data.unit_class="commander"
        commander_data.role_ids.assign(["general","commander"])
        apply_soldier_data(commander_data)
        create_general_visual()
        return true

func create_general_visual()->void:
        if is_instance_valid(body):
                body.polygon=PackedVector2Array([Vector2(0,-16),Vector2(12,-5),Vector2(9,10),Vector2(0,15),Vector2(-9,10),Vector2(-12,-5)])
                body.color=Color(0.88,0.68,0.16)
        if is_instance_valid(general_insignia):return
        general_insignia=Polygon2D.new()
        general_insignia.name="GeneralInsignia"
        var points:=PackedVector2Array()
        for i in range(10):
                var angle:float=-PI/2.0+float(i)*PI/5.0
                var radius:float=8.0 if i%2==0 else 3.5
                points.append(Vector2(cos(angle),sin(angle))*radius)
        general_insignia.polygon=points
        general_insignia.position=Vector2(0,-19)
        general_insignia.color=Color(1.0,0.86,0.25)
        general_insignia.z_index=3
        add_child(general_insignia)

func create_siege_engine_visual()->void:
        if is_instance_valid(body):body.visible=false
        if is_instance_valid(siege_visual):return
        siege_visual=Polygon2D.new()
        siege_visual.name="SiegeEngineVisual"
        if soldier_data.unit_id=="battering_ram":
                siege_visual.polygon=PackedVector2Array([Vector2(-25,-7),Vector2(15,-7),Vector2(27,0),Vector2(15,7),Vector2(-25,7),Vector2(-20,0)])
                siege_visual.color=Color(0.48,0.31,0.16) if team==0 else Color(0.72,0.22,0.18)
        else:
                siege_visual.polygon=PackedVector2Array([Vector2(-15,12),Vector2(-15,-17),Vector2(-8,-25),Vector2(8,-25),Vector2(15,-17),Vector2(15,12)])
                siege_visual.color=Color(0.55,0.39,0.22) if team==0 else Color(0.72,0.22,0.18)
        siege_visual.z_index=1
        add_child(siege_visual)

func create_archer_walk_sprite()->void:
        if is_instance_valid(archer_sprite):return
        var walk_texture:Texture2D=load("res://assets/units/archer/archer_walk_sheet.png")
        if walk_texture==null:return
        archer_sprite=Sprite2D.new()
        archer_sprite.name="ArcherWalkSprite"
        archer_sprite.texture=walk_texture
        archer_sprite.hframes=7
        archer_sprite.vframes=1
        archer_sprite.frame=0
        archer_sprite.scale=Vector2(0.35,0.35)
        archer_sprite.position=Vector2(0,-8)
        archer_sprite.z_index=1
        add_child(archer_sprite)
        if is_instance_valid(body):body.visible=false

func update_archer_walk_animation(delta:float)->void:
        if not is_instance_valid(archer_sprite):return
        if moving:
                archer_walk_timer+=delta
                if archer_walk_timer>=ARCHER_WALK_FRAME_TIME:
                        archer_walk_timer=fmod(archer_walk_timer,ARCHER_WALK_FRAME_TIME)
                        archer_walk_frame=(archer_walk_frame+1)%7
                        archer_sprite.frame=archer_walk_frame
        else:
                archer_walk_timer=0.0
                archer_walk_frame=0
                archer_sprite.frame=0

func create_shield_visual()->void:
        if is_instance_valid(shield_visual):return
        shield_visual=Polygon2D.new()
        shield_visual.name="ShieldWallVisual"
        shield_visual.polygon=PackedVector2Array([Vector2(8,-10),Vector2(17,-8),Vector2(17,8),Vector2(8,10)])
        shield_visual.color=Color(0.68,0.78,0.88,0.95)
        shield_visual.z_index=2
        shield_visual.visible=shield_wall_active
        add_child(shield_visual)
        update_shield_visual()

func update_shield_visual()->void:
        if not is_instance_valid(shield_visual):return
        shield_visual.visible=shield_wall_active
        shield_visual.rotation=facing_direction.angle()

func is_large_shield_bearer()->bool:
        return soldier_data!=null and soldier_data.unit_id=="large_shield_bearer"

func set_shield_wall_active(active:bool)->void:
        if not is_large_shield_bearer():return
        shield_wall_active=active
        var shield_parent=get_parent()
        if shield_parent!=null and shield_parent.has_method("register_shield_unit"):shield_parent.register_shield_unit(self,active)
        if active and not has_facing_order:
                face_nearest_enemy()
        update_shield_visual()

func face_nearest_enemy(max_distance:float=INF)->void:
        var parent=get_parent()
        if parent==null or parent.get("units")==null:return
        var nearest_enemy:Node2D=null
        var nearest_distance:=INF
        for candidate in parent.get("units"):
                if not is_instance_valid(candidate) or candidate.team==team or candidate.health<=0:continue
                var distance:=position.distance_to(candidate.position)
                if distance<=max_distance and distance<nearest_distance:
                        nearest_distance=distance
                        nearest_enemy=candidate
        if nearest_enemy!=null:
                var direction_to_enemy:Vector2=(nearest_enemy.position-position).normalized()
                if direction_to_enemy.length()>0.1:
                        facing_direction=direction_to_enemy
                        has_facing_order=true

func set_selected(v:bool)->void:
        selected=v
        if is_instance_valid(ring):ring.visible=v
        if is_instance_valid(medic_range_indicator):medic_range_indicator.visible=v
        if is_instance_valid(medic_range_fill):medic_range_fill.visible=v

func set_route(to_pos:Vector2)->void:
        planned_gate=null
        var parent=get_parent()
        if parent!=null and parent.has_method("request_path"):
                pending_path_destination=to_pos
                path_pending=true
                parent.request_path(self,to_pos)
        else:
                route=PackedVector2Array([to_pos])
                route_index=0

func execute_pending_path()->void:
        path_pending=false
        var parent=get_parent()
        if parent!=null and parent.has_method("find_path"):
                route=parent.find_path(position,pending_path_destination,self)
        else:
                route=PackedVector2Array([pending_path_destination])
        route_index=0

func clear_production_assignment()->void:
        if is_instance_valid(production_target_building):
                production_target_building.unregister_production_worker(self)
        production_target_building=null

func is_working_for_production(site:Node2D)->bool:
        if storage_blocked_by_capacity:return false
        if production_target_building!=site or not is_instance_valid(site):return false
        var expected_type={"Lumber Mill":"wood","Mill":"food","Gold Mine":"gold","Quarry":"stone"}.get(site.building_type,"")
        if expected_type=="":return false
        if is_instance_valid(harvest_target_node) and harvest_target_node.resource_type==expected_type:return true
        return carried_amount>0 and carried_type==expected_type

func move_to_formation(p:Vector2,group_id:int)->void:
        move_to(p,false)
        formation_group_id=group_id
        # Formation discipline (human-controlled units): a soldier holding a
        # formation slot engages only what enters weapon reach and never chases,
        # so enemy presence can no longer tear the ranks apart while they march
        # or after they settle. AI-driven teams manage their own discipline.
        var formation_controller:=get_parent()
        formation_hold=formation_controller==null or formation_controller.get("team_controllers")==null or formation_controller.is_team_human(team)
        # M4: let the game remember this unit's slot so the periodic formation
        # maintenance can re-issue the march when a push or a jammed crowd drags
        # a settled soldier away from it (previously a displaced formation unit
        # never returned to its rank until a brand new order was issued).
        var formation_parent=get_parent()
        if formation_parent!=null and formation_parent.has_method("record_formation_slot"):
                formation_parent.record_formation_slot(self,p,group_id)

func is_same_formation_unit(other:Node)->bool:
        return is_instance_valid(other) and formation_group_id>=0 and int(other.get("formation_group_id"))==formation_group_id

func move_to(p:Vector2,snap_to_cell:bool=true)->void:
        var manual_order_parent=get_parent()
        if manual_order_parent!=null and manual_order_parent.has_method("notify_volley_focus_manual_order"):
                manual_order_parent.notify_volley_focus_manual_order(self)
        if manual_order_parent!=null and manual_order_parent.has_method("notify_defend_zone_manual_order"):
                manual_order_parent.notify_defend_zone_manual_order(self,p)
        # Patrol Command: a player-issued march cancels that unit's route. The
        # notify compares the requested point with the unit's current patrol
        # waypoint first, so the patrol system's own waypoint marches stay
        # silent (same contract as the defend-slot notify above).
        if manual_order_parent!=null and manual_order_parent.has_method("notify_patrol_manual_order"):
                manual_order_parent.notify_patrol_manual_order(self,p)
        formation_group_id=-1
        formation_hold=false
        auto_engaged=false
        hold_position=false
        speed_cap=0.0
        var movement_parent=get_parent()
        if movement_parent!=null and movement_parent.has_method("notify_wall_batch_manual_order"):
                movement_parent.notify_wall_batch_manual_order(self)
        clear_production_assignment()
        var parent=get_parent()
        if snap_to_cell and parent!=null and parent.has_method("snap_to_map_cell"):
                p=parent.snap_to_map_cell(p)
        p=get_free_destination(p)
        target=null
        harvest_target_node=null
        storage_target=null
        build_target_site=null
        upgrade_target_building=null
        # Manual movement cancels the work assignment, but must not discard carried resources.
        resume_harvest_node=null
        var order_direction:Vector2=(p-position).normalized()
        if order_direction.length()>0.1:
                facing_direction=order_direction
                has_facing_order=true
                update_shield_visual()
        destination=p
        moving=true
        set_route(p)

func harvest_target(node:Node2D)->void:
        if soldier_data!=null and soldier_data.unit_id=="medic":return
        if node==null or not is_instance_valid(node) or soldier_data!=null:return
        var parent=get_parent()
        if parent!=null and parent.has_method("notify_wall_batch_manual_order"):
                parent.notify_wall_batch_manual_order(self)
        if parent!=null and parent.has_method("assign_worker_to_resource_production"):
                parent.assign_worker_to_resource_production(self,node.resource_type)
        target=null
        storage_target=null
        build_target_site=null
        upgrade_target_building=null
        harvest_target_node=node
        resume_harvest_node=node
        storage_blocked_by_capacity=false
        if carried_amount>0:
                return_to_storage()
                return
        moving=true
        destination=node.position
        set_route(destination)

func resume_after_delivery(resource_type:String,parent:Node)->void:
        # Reset the storage/movement state before assigning the worker back to harvesting.
        harvest_timer=0.0
        storage_target=null
        build_target_site=null
        target=null
        carried_amount=0
        carried_type=""
        harvest_target_node=null
        moving=false
        path_pending=false
        route=PackedVector2Array()
        route_index=0
        if is_instance_valid(resume_harvest_node) and resume_harvest_node.amount>0:
                var previous_deposit=resume_harvest_node
                resume_harvest_node=null
                harvest_target(previous_deposit)
                return
        resume_harvest_node=null
        if parent!=null and resource_type!="":
                var next_node=parent.get_nearest_resource_node(position,resource_type)
                if next_node!=null:
                        harvest_target(next_node)
                        return
        moving=false
        destination=position

func return_to_storage()->void:
        var parent=get_parent()
        if parent==null:return
        harvest_target_node=null
        storage_target=parent.get_nearest_storage(position,carried_type,team)
        storage_recheck_timer=0.0
        storage_retry_timer=1.0
        moving=storage_target!=null
        path_pending=false
        route=PackedVector2Array()
        route_index=0
        if storage_target!=null:
                destination=storage_target.position
                set_route(destination)
        else:
                moving=false

func get_building_approach_point(site:Node2D)->Vector2:
        if site==null or not is_instance_valid(site):return position
        var parent:=get_parent()
        if parent==null or not parent.has_method("find_path") or not parent.has_method("is_unit_position_blocked"):
                var fallback_away:Vector2=(position-site.position).normalized()
                if fallback_away.length()<0.1:fallback_away=Vector2(1,0)
                return site.position+fallback_away*52.0
        # Test several approach points around the structure and keep the shortest clear route.
        var best_point:=Vector2.ZERO
        var best_route_length:=INF
        var ordered_candidates:Array[Vector2]=[]
        for angle_index in range(16):
                var ring_angle:=TAU*float(angle_index)/16.0
                ordered_candidates.append(site.position+Vector2(cos(ring_angle),sin(ring_angle))*52.0)
        ordered_candidates.sort_custom(func(a:Vector2,b:Vector2)->bool:return position.distance_squared_to(a)<position.distance_squared_to(b))
        var evaluated_routes:=0
        for candidate in ordered_candidates:
                # Path-finding for every ring point is expensive; the nearest few are enough.
                if evaluated_routes>=6 and best_route_length<INF:break
                # Reserve distinct approach slots for workers assigned to this same structure.
                var slot_reserved:=false
                for other in parent.units:
                        if not is_instance_valid(other) or other==self or other.health<=0:continue
                        if other.build_target_site!=site and other.upgrade_target_building!=site:continue
                        if other.destination.distance_to(candidate)<28.0:
                                slot_reserved=true
                                break
                if slot_reserved:continue
                if parent.is_unit_position_blocked(candidate,self,site):continue
                evaluated_routes+=1
                var candidate_route:PackedVector2Array=parent.find_path(position,candidate,self,false)
                if candidate_route.is_empty():continue
                var previous:=position
                var route_clear:=true
                var route_length:=0.0
                for waypoint in candidate_route:
                        var segment_length:=previous.distance_to(waypoint)
                        route_length+=segment_length
                        var sample_count:int=maxi(1,int(ceil(segment_length/16.0)))
                        for sample_index in range(1,sample_count+1):
                                var sample_pos:=previous.lerp(waypoint,float(sample_index)/float(sample_count))
                                if parent.is_unit_position_blocked(sample_pos,self,site):
                                        route_clear=false
                                        break
                        if not route_clear:break
                        previous=waypoint
                if route_clear and route_length<best_route_length:
                        best_route_length=route_length
                        best_point=candidate
        if best_route_length<INF:
                return best_point
        # Preserve the previous behavior if every candidate is temporarily blocked.
        var away:Vector2=(position-site.position).normalized()
        if away.length()<0.1:away=Vector2(1,0)
        return site.position+away*52.0

func build_target(site:Node2D,batch_internal:bool=false)->void:
        if soldier_data!=null and soldier_data.unit_id=="medic":return
        if not batch_internal:
                var command_parent=get_parent()
                if command_parent!=null and command_parent.has_method("notify_volley_focus_manual_order"):
                        command_parent.notify_volley_focus_manual_order(self)
                if command_parent!=null and command_parent.has_method("notify_wall_batch_manual_order"):
                        command_parent.notify_wall_batch_manual_order(self)
        clear_production_assignment()
        if site==null or not is_instance_valid(site) or site.is_complete:return
        target=null
        harvest_target_node=null
        storage_target=null
        upgrade_target_building=null
        build_target_site=site
        resume_harvest_node=null
        moving=true
        destination=get_building_approach_point(site)
        set_route(destination)

func upgrade_target(site:Node2D)->bool:
        if soldier_data!=null and soldier_data.unit_id=="medic":return false
        var command_parent=get_parent()
        if command_parent!=null and command_parent.has_method("notify_volley_focus_manual_order"):
                command_parent.notify_volley_focus_manual_order(self)
        if command_parent!=null and command_parent.has_method("notify_wall_batch_manual_order"):
                command_parent.notify_wall_batch_manual_order(self)
        clear_production_assignment()
        # H1: the owner must match the site's owner, not hardcode team 0. The
        # old `team!=0` check made every team 1 worker refuse upgrade work, so
        # the enemy economy could never upgrade any building at all.
        if site==null or not is_instance_valid(site) or team!=site.team or not site.is_upgrading:return false
        if upgrade_target_building!=null and is_instance_valid(upgrade_target_building):
                upgrade_target_building.unregister_upgrade_worker(self)
        target=null
        harvest_target_node=null
        storage_target=null
        build_target_site=null
        upgrade_target_building=site
        resume_harvest_node=null
        moving=true
        destination=get_building_approach_point(site)
        if not site.register_upgrade_worker(self):
                upgrade_target_building=null
                moving=false
                return false
        set_route(destination)
        return true

func attack_target(enemy:Node2D,release_formation:=true)->void:
        auto_engaged=false
        # An explicit attack command releases formation discipline (the unit may
        # chase); the automatic in-reach engagement keeps the soldier on its slot.
        if release_formation:
                formation_hold=false
        # A unit holding position only fights what is already within weapon reach.
        if hold_position and is_instance_valid(enemy) and position.distance_to(enemy.position)>attack_range:return
        speed_cap=0.0
        if is_general:return
        if soldier_data!=null and soldier_data.unit_id in ["medic","siege_tower"]:return
        if soldier_data!=null and soldier_data.unit_id=="battering_ram":
                if is_instance_valid(enemy) and (enemy.has_method("apply_soldier_data") or (enemy.get("building_type")!="Wall" and not bool(enemy.get("is_gate")))):return
        var command_parent=get_parent()
        if command_parent!=null and command_parent.has_method("notify_volley_focus_manual_order"):
                command_parent.notify_volley_focus_manual_order(self)
        # Only an explicit (player) attack releases the zone: the defender's own
        # in-zone engagements and enemy retaliations arrive with release_formation=false.
        if release_formation and command_parent!=null and command_parent.has_method("notify_defend_zone_manual_order"):
                command_parent.notify_defend_zone_manual_order(self,enemy.position if is_instance_valid(enemy) else position)
        # Patrol Command: only an explicit (player) attack releases the route;
        # the patrol's own engagements and enemy retaliations arrive with
        # release_formation=false and never touch the command.
        if release_formation and command_parent!=null and command_parent.has_method("notify_patrol_manual_order"):
                command_parent.notify_patrol_manual_order(self,enemy.position if is_instance_valid(enemy) else position)
        if command_parent!=null and command_parent.has_method("notify_wall_batch_manual_order"):
                command_parent.notify_wall_batch_manual_order(self)
        clear_production_assignment()
        harvest_target_node=null
        storage_target=null
        build_target_site=null
        if enemy==null or not is_instance_valid(enemy):return
        target=enemy
        var attack_direction:Vector2=(enemy.position-position).normalized()
        if attack_direction.length()>0.1:
                facing_direction=attack_direction
                has_facing_order=true
                update_shield_visual()
        target_path_timer=0.0
        moving=false

var auto_engaged:=false
var hold_position:=false
# Set by move_to_formation for player units: keep the assigned formation slot,
# attack only within weapon reach (like hold_position), never chase. Cleared by
# any manual move_to or an explicit attack_target order.
var formation_hold:=false
var speed_cap:=0.0
var auto_origin:=Vector2.ZERO
const AUTO_ATTACK_EXCLUDED:=["medic","siege_tower","battering_ram","scout"]

# Idle soldiers of a HUMAN-controlled team engage hostile units that come within
# their detection range, then return to where they were standing once the fight
# is over or drifts too far. AI-controlled teams use their own acquisition path.
func can_auto_attack()->bool:
        var parent_for_controllers:=get_parent()
        if parent_for_controllers!=null and parent_for_controllers.get("team_controllers")!=null and not parent_for_controllers.is_team_human(team):return false
        if soldier_data==null or is_general or sheltered or shelter_pending or health<=0:return false
        if soldier_data.unit_id in AUTO_ATTACK_EXCLUDED:return false
        if moving or path_pending or stunned_timer>0.0:return false
        if harvest_target_node!=null or storage_target!=null or build_target_site!=null or upgrade_target_building!=null:return false
        return true

func return_from_auto_engagement()->void:
        var home:=auto_origin
        auto_engaged=false
        target=null
        move_to(home,false)

func auto_acquire_enemy()->void:
        var parent=get_parent()
        # Same robustness guard building.gd's _process uses: a unit parented
        # outside a game (test harnesses) has no units roster to scan.
        if parent==null or parent.get("units")==null:return
        # Patrol Command owns acquisition for its units: the route step below
        # engages only what enters the small engagement circle, and the
        # standard detection/chase behavior must never override the patrol.
        if patrol_active:
                return
        # Defend Position owns acquisition for its managed units: they engage
        # enemies that are inside the square zone (regardless of the global
        # auto-attack toggle - that is the whole point of the command) and drift
        # back to their slot once the fight moves on or ends.
        if defend_zone_managed and defend_zone_half>0.0:
                defend_zone_step(parent)
                return
        # Team-aware auto-attack toggle: team 0 keeps the legacy player_auto_attack
        # flag, every human-controlled team consults the game's per-team flag.
        if parent!=null and parent.has_method("team_auto_attack_enabled") and not parent.team_auto_attack_enabled(team):return
        if auto_engaged and target==null:
                return_from_auto_engagement()
                return
        if target!=null or not can_auto_attack():return
        if landmark_capture_target!=null or chaos_frozen:return
        var disciplined:=hold_position or formation_hold
        var closest:Node2D=null
        var nearest:=attack_range if disciplined else detection_range
        # E8 (phase 19): acquire through the spatial buckets when available -
        # the neighbor set within the detection radius is identical to the old
        # full-roster scan, but large armies stop paying O(roster) per tick.
        var bucket_map:Variant=parent.get("unit_bucket") if parent!=null else null
        if bucket_map!=null and typeof(bucket_map)==TYPE_DICTIONARY and not (bucket_map as Dictionary).is_empty():
                var radius_buckets:int=int(ceil(nearest/30.0))+1
                var center_bucket:=Vector2i(int(floor(position.x/30.0)),int(floor(position.y/30.0)))
                for ox in range(-radius_buckets,radius_buckets+1):
                        for oy in range(-radius_buckets,radius_buckets+1):
                                for candidate in (bucket_map as Dictionary).get(center_bucket+Vector2i(ox,oy),[]):
                                        if not is_instance_valid(candidate) or candidate.team==team or candidate.health<=0 or candidate.sheltered:continue
                                        var d:=position.distance_to(candidate.position)
                                        if d<nearest:
                                                if d>100.0 and candidate.has_method("is_concealed") and candidate.call("is_concealed"):continue
                                                nearest=d
                                                closest=candidate
        else:
                for candidate in parent.units:
                        if is_instance_valid(candidate) and candidate.team!=team and candidate.health>0 and not candidate.sheltered:
                                var d:=position.distance_to(candidate.position)
                                if d<nearest:
                                        if d>100.0 and candidate.has_method("is_concealed") and candidate.call("is_concealed"):continue
                                        nearest=d
                                        closest=candidate
        if closest==null:return
        var origin:=position
        attack_target(closest,false)
        auto_engaged=not disciplined
        auto_origin=origin

func acquire_player_target()->void:
        # H1-class parity fix: the enemy auto-acquire skipped only medics,
        # while the player's auto-attack excludes the full AUTO_ATTACK_EXCLUDED
        # roster (medic, siege_tower, battering_ram, scout) - so enemy scouts
        # chased player units and enemy siege engines abandoned their roles.
        # The enemy now honors the exact same exclusion list as the player.
        if sheltered or shelter_pending or health<=0:return
        if soldier_data==null or soldier_data.unit_id in AUTO_ATTACK_EXCLUDED:return
        if landmark_capture_target!=null or chaos_frozen:return
        var parent=get_parent()
        if not parent.has_method("enemy_count"):return
        var closest:Node2D=null
        var nearest=detection_range
        # E8 (phase 19): mirrored bucket scan for the enemy side.
        var bucket_map1:Variant=parent.get("unit_bucket") if parent!=null else null
        if bucket_map1!=null and typeof(bucket_map1)==TYPE_DICTIONARY and not (bucket_map1 as Dictionary).is_empty():
                var radius_buckets1:int=int(ceil(nearest/30.0))+1
                var center_bucket1:=Vector2i(int(floor(position.x/30.0)),int(floor(position.y/30.0)))
                for ox in range(-radius_buckets1,radius_buckets1+1):
                        for oy in range(-radius_buckets1,radius_buckets1+1):
                                for candidate in (bucket_map1 as Dictionary).get(center_bucket1+Vector2i(ox,oy),[]):
                                        if not is_instance_valid(candidate) or candidate.team==team or candidate.health<=0 or candidate.sheltered or candidate.shelter_pending:continue
                                        var d=position.distance_to(candidate.position)
                                        if d<nearest:
                                                if d>100.0 and candidate.has_method("is_concealed") and candidate.call("is_concealed"):continue
                                                nearest=d;closest=candidate
        else:
                for candidate in parent.units:
                        if is_instance_valid(candidate) and candidate.team!=team and candidate.health>0 and not candidate.sheltered and not candidate.shelter_pending:
                                var d=position.distance_to(candidate.position)
                                if d<nearest:
                                        if d>100.0 and candidate.has_method("is_concealed") and candidate.call("is_concealed"):continue
                                        nearest=d;closest=candidate
        if closest!=null:attack_target(closest)

# Defend Position geometry (world space): the square stays anchored to the
# ground no matter where the camera pans or how far it zooms.
func defend_zone_rect()->Rect2:
        return Rect2(defend_zone_center-Vector2(defend_zone_half,defend_zone_half),Vector2(defend_zone_half*2.0,defend_zone_half*2.0))

func defend_zone_contains(p:Vector2)->bool:
        return defend_zone_half>0.0 and defend_zone_rect().has_point(p)

# One defender per enemy: an enemy inside the square is 'taken' when another
# zone-managed friendly already fights it. Mirrors the game-side allocator's
# engaged map (participants only) so both allocation paths agree and the
# assignment stays deterministic no matter which runs first this frame.
func zone_enemy_has_defender(parent:Node,enemy:Node2D)->bool:
        for other in parent.units:
                if other==self or not is_instance_valid(other):continue
                if other.team!=self.team or not other.defend_zone_managed:continue
                if other.health<=0:continue
                if other.target==enemy:return true
        return false

# Start fighting an enemy that entered the zone. release_formation=false keeps
# the game-side manual-order notify silent, and formation_hold is dropped so
# the standard chase block is allowed to close the distance INSIDE the zone
# (the zone clamp below keeps the pursuit from ever crossing the boundary).
func defend_zone_engage(enemy:Node2D)->void:
        if not is_instance_valid(enemy) or enemy.health<=0:return
        formation_hold=false
        attack_target(enemy,false)

# Per-acquire defend logic: engage the nearest enemy inside the zone, otherwise
# drift back to the assigned slot. hold_position units keep the Hold Position
# rules (fight only within weapon reach) - the two commands coexist.
# One defender per enemy (the documented allocator contract): an idle guard
# never dogpiles an enemy another guard already fights. Free guards wait at
# their slots, so a newly entered enemy (a second raider, the escaping runner)
# is engaged at once instead of starving behind a pile-on - with the old
# nearest-enemy grab every idle guard locked onto the first raiders and a
# later enemy could wait the whole engagement timeout without ever finding a
# free defender (frame-rate dependent, CI-flaky).
func defend_zone_step(parent:Node)->void:
        if hold_position:return
        if target!=null or moving or path_pending:return
        if parent==null or not ("units" in parent):return
        var closest:Node2D=null
        var nearest:=INF
        for candidate in parent.units:
                if not is_instance_valid(candidate) or candidate.team==self.team or candidate.health<=0 or candidate.sheltered:continue
                if not defend_zone_contains(candidate.position):continue
                if zone_enemy_has_defender(parent,candidate):continue
                var d:=position.distance_to(candidate.position)
                if d<nearest:
                        nearest=d
                        closest=candidate
        if closest!=null:
                defend_zone_engage(closest)
                return
        if defend_zone_half>0.0 and position.distance_to(defend_slot)>10.0:
                destination=defend_slot
                moving=true
                set_route(defend_slot)

# Hard zone guarantee, applied after movement and collision resolution every
# frame: a defender with a combat order or a settled slot can never stand
# outside the square, and a target that leaves the zone is dropped at once
# (no chasing past the boundary). Marches INTO the zone from far away are
# exempt so issuing the order from across the map never teleports anyone.
func defend_zone_enforce()->void:
        if not defend_zone_managed or defend_zone_half<=0.0:return
        if target!=null:
                if not is_instance_valid(target) or target.health<=0 or not defend_zone_contains(target.position):
                        target=null
        var keep_inside:=target!=null or (not moving and not path_pending)
        if not keep_inside:return
        var rect:=defend_zone_rect()
        if not rect.has_point(position):return
        var inset:=3.0
        var left:=rect.position.x+inset
        var top:=rect.position.y+inset
        var right:=rect.end.x-inset
        var bottom:=rect.end.y-inset
        if position.x<left or position.x>right or position.y<top or position.y>bottom:
                position=Vector2(clampf(position.x,left,right),clampf(position.y,top,bottom))

# ======================================================================
# Patrol Command (unit side)
# While patrol_active this soldier is owned by the route: it marches back
# and forth between Point A and Point B, engages only hostiles inside its
# small engagement circle (PATROL_ENGAGE_RADIUS around the anchor recorded
# when the fight started) and never chases past that circle. Enemies inside
# the wider detection radius but beyond the engagement circle are watched
# but deliberately NOT pursued - the patrol keeps its route instead of
# drifting after something it cannot reach without leaving its permitted
# engagement area. Everything reuses the existing march machinery
# (move_to / set_route / move_along_route) and the standard attack chain;
# the enemy-chase rules are guarded twice: auto-acquisition refuses
# patrollers (see auto_acquire_enemy) and patrol_enforce() clamps/drops at
# the end of every frame exactly like defend_zone_enforce() does.
# ======================================================================
const PATROL_DETECTION_RADIUS:=200.0
const PATROL_ENGAGE_RADIUS:=90.0
const PATROL_ESCAPE_IGNORE_SECONDS:=3.0
const PATROL_WAYPOINT_ARRIVAL:=16.0
# Elliptical route geometry: leg 0 sweeps A -> B on one side of the chord,
# leg 1 sweeps B -> A on the opposite side, and both use a sin^2 lateral
# offset - exactly zero at the pins AND with a vanishing lateral rate there,
# so the two arcs share one tangent line at A and B and join into one smooth
# closed oval. The bulge stays moderate and practical: a fraction of the
# chord length, clamped to a fixed band regardless of how long the player's
# route is.
const PATROL_CURVE_RATIO:=0.12
const PATROL_CURVE_MIN:=30.0
const PATROL_CURVE_MAX:=70.0
# Polyline resolution for arc-length integration and progress projection.
const PATROL_ARC_SAMPLES:=24
# Marching file: three soldiers per row. Slots are numbered front-to-back;
# slot/3 is the row (trailing distance behind the group's front), slot%3 is
# the column (left/center/right). Spacing keeps every soldier clear of the
# unit separation radius, and the lateral spread fades to zero at the pins
# so the whole file can turn around at A and B without leaving the route.
const PATROL_COLUMN_SPACING:=26.0
const PATROL_ROW_SPACING:=34.0
# Slot tracking cadence: a patroller re-issues its slot march when its
# destination trails the live slot by this much, at most once per interval.
const PATROL_SLOT_RETRACK:=24.0
const PATROL_SLOT_REISSUE:=0.25
# Unified group speed: while a patroller tracks its slot (closer than this
# radius) its march is capped at the group speed - the slowest member - so
# nobody runs ahead. Beyond the radius it catches up at its own speed. The
# radius sits well above the re-track threshold so a steady march stays
# capped instead of flickering between cap and catch-up every beat.
const PATROL_GROUP_CAP_RADIUS:=48.0
# After a fight ends the soldier first walks back to the waypoint it was
# marching toward when the fight started (the route continues exactly where
# it stopped, never restarts) before slot tracking takes over again.
const PATROL_RESUME_ARRIVAL:=24.0

# --- Patrol route geometry (shared by the unit march, the route overlay
# --- and the tests; pure functions so the behavior stays deterministic).
static func patrol_bulge(chord:float)->float:
        return clampf(chord*PATROL_CURVE_RATIO,PATROL_CURVE_MIN,PATROL_CURVE_MAX)

static func patrol_arc_point(point_a:Vector2,point_b:Vector2,leg:int,t:float)->Vector2:
        var span:=point_b-point_a
        var dist:=span.length()
        if dist<1.0:return point_a
        var dir:=span/dist
        var perp:=Vector2(-dir.y,dir.x)
        var forward:=leg%2==0
        var tc:=clampf(t,0.0,1.0)
        var base:=point_a.lerp(point_b,tc) if forward else point_b.lerp(point_a,tc)
        var side:=1.0 if forward else -1.0
        var wave:=sin(PI*tc)
        return base+perp*(side*patrol_bulge(dist)*wave*wave)

static func patrol_arc_tangent(point_a:Vector2,point_b:Vector2,leg:int,t:float)->Vector2:
        var span:=point_b-point_a
        var dist:=span.length()
        if dist<1.0:return Vector2.RIGHT
        var dir:=span/dist
        var perp:=Vector2(-dir.y,dir.x)
        var forward:=leg%2==0
        var tc:=clampf(t,0.0,1.0)
        var travel:=span if forward else -span
        var side:=1.0 if forward else -1.0
        var wave:=sin(2.0*PI*tc)
        var tangent:=travel+perp*(side*patrol_bulge(dist)*PI*wave)
        return tangent.normalized() if tangent.length()>0.001 else (dir if forward else -dir)

static func patrol_leg_length(point_a:Vector2,point_b:Vector2,leg:int)->float:
        var total:=0.0
        var prev:=patrol_arc_point(point_a,point_b,leg,0.0)
        for k in range(1,PATROL_ARC_SAMPLES+1):
                var cur:=patrol_arc_point(point_a,point_b,leg,float(k)/float(PATROL_ARC_SAMPLES))
                total+=prev.distance_to(cur)
                prev=cur
        return total

static func patrol_arc_polyline(point_a:Vector2,point_b:Vector2,leg:int)->PackedVector2Array:
        var points:=PackedVector2Array()
        for k in range(PATROL_ARC_SAMPLES+1):
                points.append(patrol_arc_point(point_a,point_b,leg,float(k)/float(PATROL_ARC_SAMPLES)))
        return points

# Arc progress (0..1) of a world position: nearest sample of the leg arc.
# Used to order the marching file front-to-back when slots are assigned.
static func patrol_progress(point_a:Vector2,point_b:Vector2,leg:int,pos:Vector2)->float:
        var best:=0.0
        var best_d:=INF
        for k in range(PATROL_ARC_SAMPLES+1):
                var t:=float(k)/float(PATROL_ARC_SAMPLES)
                var d:=pos.distance_to(patrol_arc_point(point_a,point_b,leg,t))
                if d<best_d:
                        best_d=d
                        best=t
        return best

# The world point a patroller slot marches toward: the row's staggered
# progress along the arc plus the column's lateral offset, with the lateral
# spread fading out at the pins so every column connects exactly at A and B.
static func patrol_lane_point(point_a:Vector2,point_b:Vector2,leg:int,march_t:float,leg_len:float,slot:int)->Vector2:
        var row:=slot/3
        var col:=slot%3
        var stagger:=float(row)*PATROL_ROW_SPACING/maxf(leg_len,1.0)
        var t:=clampf(clampf(march_t,0.0,1.0)-stagger,0.0,1.0)
        var base:=patrol_arc_point(point_a,point_b,leg,t)
        var spread:=sin(PI*t)
        spread=spread*spread
        if spread<=0.0001:return base
        var tangent:=patrol_arc_tangent(point_a,point_b,leg,t)
        var normal:=Vector2(-tangent.y,tangent.x)
        return base+normal*(float(col-1)*PATROL_COLUMN_SPACING*spread)

func start_patrol_route(point_a:Vector2,point_b:Vector2)->void:
        patrol_active=true
        patrol_point_a=point_a
        patrol_point_b=point_b
        patrol_waypoint=point_a
        patrol_anchor=position
        patrol_scan_timer=0.0
        patrol_reissue_timer=0.0
        patrol_ignored.clear()
        patrol_slot=0
        patrol_resume=false
        hold_position=false
        auto_engaged=false
        formation_hold=false

func end_patrol()->void:
        patrol_active=false
        patrol_ignored.clear()
        # A released soldier must not keep marching under the group's speed cap
        # (move_to and attack_target clear it on their own; ending the route
        # without a new order leaves the last cap behind otherwise).
        speed_cap=0.0

# One patroller per hostile: an enemy already fought by another route member
# is skipped by this scan (mirrors the documented zone allocator contract -
# the old nearest-enemy grab made every idle patroller dogpile the first
# raider while a second enemy starved behind the pile-on, which is exactly
# the frame-rate-dependent flake the defend system fixed).
func patrol_enemy_is_taken(parent:Node,enemy:Node2D)->bool:
        for other in parent.units:
                if other==self or not is_instance_valid(other):continue
                if other.team!=self.team or not other.patrol_active:continue
                if other.health<=0:continue
                if other.target==enemy:return true
        return false

# Nearest hostile that may be engaged: within the engagement radius of the
# unit's CURRENT position, alive, on the field, not on the short escape
# ignore list and not already taken by another patroller. Excluded support
# IDs never engage (same roster the auto attack and the zone allocator skip).
func patrol_engagement_candidate(parent:Node)->Node2D:
        if parent==null or not ("units" in parent):return null
        if soldier_data!=null and soldier_data.unit_id in AUTO_ATTACK_EXCLUDED:return null
        if is_general or chaos_frozen:return null
        var closest:Node2D=null
        var nearest:=PATROL_ENGAGE_RADIUS
        for candidate in parent.units:
                if not is_instance_valid(candidate) or candidate.team==self.team or candidate.health<=0 or candidate.sheltered:continue
                if patrol_ignored.has(candidate.get_instance_id()):continue
                if patrol_enemy_is_taken(parent,candidate):continue
                var d:=position.distance_to(candidate.position)
                if d<nearest:
                        if d>100.0 and candidate.has_method("is_concealed") and candidate.call("is_concealed"):continue
                        nearest=d
                        closest=candidate
        return closest

func patrol_step(parent:Node,delta:float)->void:
        # A non-route order that takes the soldier over (Hold Position,
        # garrison, shelter) ends its patrol; the game roster prune closes
        # the command when its last participant leaves.
        if hold_position or sheltered or shelter_pending or health<=0 or chaos_frozen:
                end_patrol()
                return
        var expired:Array=[]
        for enemy_id in patrol_ignored:
                patrol_ignored[enemy_id]=maxf(0.0,float(patrol_ignored[enemy_id])-delta)
                if float(patrol_ignored[enemy_id])<=0.0:expired.append(enemy_id)
        for enemy_id in expired:patrol_ignored.erase(enemy_id)
        # Engagement bookkeeping: a dead target releases the route at once; a
        # target that left the engagement circle is dropped and briefly
        # ignored, so a fleeing enemy can never drag the patrol after it and
        # the re-acquire cycle can never drift into a chase. Either way the
        # fight ended, so the soldier must first walk back to the waypoint it
        # was marching toward when the fight started - the route continues
        # exactly where it stopped instead of jumping to the file's new slot.
        if target!=null:
                if not is_instance_valid(target) or target.health<=0:
                        target=null
                        moving=false
                        path_pending=false
                        route=PackedVector2Array()
                        patrol_resume=true
                elif target.position.distance_to(patrol_anchor)>PATROL_ENGAGE_RADIUS:
                        patrol_ignored[target.get_instance_id()]=PATROL_ESCAPE_IGNORE_SECONDS
                        target=null
                        moving=false
                        path_pending=false
                        route=PackedVector2Array()
                        patrol_resume=true
        if target!=null:
                return
        # Acquisition: engage the nearest hostile inside the engagement circle
        # (throttled scan, deterministic cadence like every other timer).
        patrol_scan_timer-=delta
        if patrol_scan_timer<=0.0:
                patrol_scan_timer=0.3
                var enemy:=patrol_engagement_candidate(parent)
                if enemy!=null:
                        patrol_anchor=position
                        attack_target(enemy,false)
                        return
        # Route movement: the marching file. The game advances one shared
        # progress value (active_patrol march_leg/march_t) along the current
        # leg's curved arc; this soldier's slot (rows of three) maps that
        # progress onto a world point, and the standard march machinery
        # (move_to / request_path / move_along_route) walks it there at the
        # group's unified speed. After a fight the stored waypoint comes
        # first, so an engagement never restarts or reshuffles the route.
        var march:Dictionary={}
        if parent!=null:
                # FIX 3: read THIS unit's team route progress, not whichever
                # team's state the game's frame context currently exposes.
                var state:Variant=null
                if parent.has_method("patrol_state_for_unit"):
                        state=parent.call("patrol_state_for_unit",int(team))
                elif parent.get("active_patrol")!=null:
                        state=parent.get("active_patrol")
                if state!=null and typeof(state)==TYPE_DICTIONARY:
                        march=state
        var slot:=Vector2.ZERO
        var slot_valid:=false
        if not march.is_empty() and march.has("march_t"):
                slot=patrol_lane_point(patrol_point_a,patrol_point_b,int(march.get("march_leg",0)),float(march.get("march_t",0.0)),maxf(float(march.get("leg_len",1.0)),1.0),patrol_slot)
                slot_valid=true
        if patrol_resume:
                if position.distance_to(patrol_waypoint)>PATROL_RESUME_ARRIVAL:
                        patrol_reissue_timer-=delta
                        if patrol_reissue_timer<=0.0:
                                patrol_reissue_timer=PATROL_SLOT_REISSUE
                                move_to(patrol_waypoint,false)
                        return
                patrol_resume=false
        if not slot_valid:
                # Defensive fallback (march state missing): keep the old
                # waypoint march so the soldier never freezes mid-route.
                if not moving and not path_pending and position.distance_to(patrol_waypoint)>PATROL_WAYPOINT_ARRIVAL:
                        patrol_reissue_timer-=delta
                        if patrol_reissue_timer<=0.0:
                                patrol_reissue_timer=PATROL_SLOT_REISSUE
                                move_to(patrol_waypoint,false)
                return
        patrol_reissue_timer-=delta
        var idle:=not moving and not path_pending
        var stale:=moving and destination.distance_to(slot)>PATROL_SLOT_RETRACK
        if (idle and position.distance_to(slot)>PATROL_WAYPOINT_ARRIVAL) or stale:
                if patrol_reissue_timer<=0.0:
                        patrol_reissue_timer=PATROL_SLOT_REISSUE
                        patrol_waypoint=slot
                        move_to(slot,false)
                        # Unified group speed: tracking soldiers march at the
                        # group's (slowest member's) base speed so the file
                        # stays together; a soldier far from its slot keeps
                        # its own speed to catch back up. Set AFTER move_to,
                        # which clears the cap for every fresh march.
                        speed_cap=maxf(0.0,float(march.get("group_speed",0.0))) if position.distance_to(slot)<=PATROL_GROUP_CAP_RADIUS else 0.0

# Hard engagement guarantee, applied after movement and collision resolution
# every frame: while a patroller fights, it can never stand outside its
# engagement circle, and the target escape itself is dropped by patrol_step
# (no chasing past the boundary, ever).
func patrol_enforce()->void:
        if not patrol_active or target==null:return
        if not is_instance_valid(target) or target.health<=0:return
        var offset:Vector2=position-patrol_anchor
        var distance:=offset.length()
        if distance>PATROL_ENGAGE_RADIUS and distance>0.001:
                position=patrol_anchor+offset.normalized()*(PATROL_ENGAGE_RADIUS-3.0)

func take_damage(amount:int, damage_type:String="melee")->void:
        # FIX 2: a client replica NEVER applies damage, dies or fires death
        # notifications locally. The host is the only damage authority; the
        # replica's health arrives through authoritative snapshots (net_apply_state)
        # and its despawn arrives through the reliable despawn event. Without this
        # guard a local kill could free the replica while the host still considers
        # the authoritative unit alive.
        if net_client_world or sheltered or health<=0:return
        if is_instance_valid(field_heal_target) and field_heal_target.field_healer==self:field_heal_target.field_healer=null
        if is_instance_valid(field_healer) and field_healer.field_heal_target==self:field_healer.field_heal_target=null
        var damage_reduction:=0.0
        var damage_multiplier:=1.0
        var incoming_damage_multiplier:=1.0
        if modifier_manager!=null:
                damage_reduction=clampf(modifier_manager.get_final_stat("damage_reduction",0.0),0.0,0.9)
                incoming_damage_multiplier=clampf(modifier_manager.get_final_stat("incoming_damage_multiplier",1.0),0.1,3.0)
                if damage_type=="projectile":
                        damage_multiplier=clampf(modifier_manager.get_final_stat("projectile_damage_taken_multiplier",1.0),0.0,1.0)
        health=max(0,health-int(round(float(amount)*incoming_damage_multiplier*damage_multiplier*(1.0-damage_reduction))))
        update_health_bar()
        if health<=0 and not death_notified:
                death_notified=true
                var parent=get_parent()
                if soldier_data!=null and soldier_data.unit_id=="siege_tower" and parent!=null and parent.has_method("release_siege_tower_passengers"):
                        parent.release_siege_tower_passengers(self)
                if team==0 and parent!=null and parent.has_method("player_unit_died"):
                        parent.player_unit_died(self)
                elif team==1 and parent!=null and parent.has_method("enemy_unit_died"):
                        parent.enemy_unit_died(self)
                # Leave the game roster at death time, before queue_free. The
                # game's health filter runs mid-_process, so a unit killed
                # afterwards (e.g. by a projectile child node) stayed listed
                # until the next frame; its freed corpse then sat in
                # game.units across the frame boundary, and in intense battles
                # the sanity monitor caught that one-frame window in 3
                # consecutive 1Hz sweeps, flagging a false freed-reference
                # leak (seed 1337 @ 275s).
                if parent!=null and "units" in parent and parent.units.has(self):
                        parent.units.erase(self)
                # M10: a worker that dies while sheltering still carries its
                # saved work state, whose entries reference nodes that may
                # already be freed. Clear it (and the shelter pointers) at
                # death like every other work reference.
                shelter_saved_state={}
                shelter_pending=false
                shelter_tc=null
                queue_free()

func update_health_bar()->void:
        if not is_instance_valid(health_bar):return
        var ratio=float(health)/float(max_health)
        health_bar.polygon=PackedVector2Array([Vector2(-12,-2),Vector2(-12+24*ratio,-2),Vector2(-12+24*ratio,2),Vector2(-12,2)])
        health_bar.color=Color(0.2,0.9,0.25) if ratio>0.5 else Color(1,0.65,0.1) if ratio>0.25 else Color(0.95,0.2,0.15)

var shield_refacing_timer:=0.0
var terrain_check_timer:=0.0
var stunned_timer:=0.0
# Order-completion watchdog state (see the watchdog block in _process): a
# 'moving' unit with no combat order must either keep getting closer to its
# destination or complete/close the order. Sampling-free: continuous distance
# tracking cannot be fooled by oscillations or state flicker the way
# per-second sampling can.
var march_timer:=0.0
var march_best_dist:=INF
var march_dest:=Vector2.ZERO
# Rate limiter for path re-requests: task approach blocks used to call
# set_route() EVERY frame when the computed path ended short of an unreachable
# target - a per-frame request flood that toggled path_pending constantly.
var route_retry_timer:=0.0
# Cooldown that blocks an immediate re-shelter after the watchdog dropped a
# blocked shelter walk, so the caller cannot re-order it without an idle gap.
var shelter_cooldown:=0.0
# H3: same pattern as shelter_cooldown, but for storage walks. After the march
# watchdog drops an unreachable storage delivery, the worker-cycle branch must
# not re-arm `moving=true` on the very next frame - that reset the watchdog
# counter every cycle and kept the worker flagged 'moving without progress'
# forever (the live CI soak violations).
var storage_cooldown:=0.0
var slow_timer:=0.0
var slow_factor:=1.0
var terrain_speed_multiplier:=1.0
var terrain_harmed:=false
var terrain_damage_accumulator:=0.0

func update_terrain_effect(delta:float)->void:
        slow_timer=maxf(0.0,slow_timer-delta)
        var parent=get_parent()
        if parent==null or not parent.has_method("get_terrain_effect"):return
        terrain_check_timer-=delta
        if terrain_check_timer<=0.0:
                terrain_check_timer=0.1
                var effect:Dictionary=parent.get_terrain_effect(position,team) if parent.has_trenches() else {"slow":1.0,"harm":false}
                terrain_speed_multiplier=float(effect["slow"])
                terrain_harmed=bool(effect["harm"])
        # FIX 2: terrain effects stay VISUAL-ONLY on a client replica. The slow
        # factor and harm flag above still update (so any presentation keeps its
        # terrain feedback), but the damage application is host-authoritative:
        # the replica must not self-injure or self-kill, the resulting health
        # arrives through snapshots instead.
        if net_client_world:
                terrain_damage_accumulator=0.0
        elif terrain_harmed and not sheltered and health>0:
                terrain_damage_accumulator+=parent.TRENCH_DAMAGE_PER_SECOND*delta
                if terrain_damage_accumulator>=1.0:
                        var whole:=int(terrain_damage_accumulator)
                        terrain_damage_accumulator-=float(whole)
                        take_damage(whole)
        else:
                terrain_damage_accumulator=0.0

# ---- Multiplayer client replica (host-authoritative) ----
# The host simulates; the client node only renders. Movement arrives through
# 10 Hz state snapshots and is interpolated so remote units stay smooth.
func net_client_step(delta:float)->void:
        if net_has_target:
                var step:float=clampf(delta*12.0,0.0,1.0)
                var next_pos:=position.lerp(net_target_pos,step)
                moving=next_pos.distance_to(position)>0.5
                if moving:
                        facing_direction=(net_target_pos-position).normalized()
                        has_facing_order=true
                position=next_pos
                if position.distance_to(net_target_pos)<1.5:
                        net_has_target=false
                        moving=false
        update_terrain_effect(delta)
        if soldier_data!=null and soldier_data.unit_id=="archer":
                update_archer_walk_animation(delta)

# One-time application of the authoritative spawn record (called by the game
# right after it builds the replica node, before it enters the tree).
func net_apply_spawn(data:Dictionary)->void:
        position=data.get("pos",Vector2.ZERO)
        destination=position
        net_target_pos=position
        net_has_target=false
        health=int(data.get("hp",max_health))
        update_health_bar()
        net_apply_flags(int(data.get("flags",0)))

# FIX 7: authoritative presentation flags (bit 0 sheltered, bit 1 shelter
# pending, bit 2 shield wall, bit 3 hold position). A sheltered replica is
# hidden exactly like the host-side unit; shield-wall replicas render their
# wall visual, so neither device can show a contradictory state.
func net_apply_flags(flags:int)->void:
        sheltered=(flags&1)!=0
        shelter_pending=(flags&2)!=0
        shield_wall_active=(flags&4)!=0
        hold_position=(flags&8)!=0
        visible=not sheltered
        if not sheltered and not shelter_pending:
                shelter_tc=null
                shelter_saved_state={}
        if shield_wall_active and has_method("update_shield_visual"):
                update_shield_visual()

# Per-snapshot authoritative state (position interpolation target + health).
func net_apply_state(snapshot_pos:Vector2,hp:int,flags:int=-1)->void:
        if hp!=health:
                health=hp
                update_health_bar()
        if flags>=0:
                net_apply_flags(flags)
        net_target_pos=snapshot_pos
        net_has_target=true

func _process(delta:float)->void:
        # Multiplayer client replica: the HOST simulates movement, combat and
        # gathering; this instance only interpolates toward the latest
        # authoritative snapshot so remote movement looks smooth at 10 Hz.
        if net_client_world:
                net_client_step(delta)
                return
        update_terrain_effect(delta)
        if stunned_timer>0.0:
                stunned_timer=maxf(0.0,stunned_timer-delta)
                modulate=Color(1.0,1.0,0.45) if stunned_timer>0.0 else Color.WHITE
                if stunned_timer>0.0:return
        # An idle Shield Wall unit keeps turning toward the nearest enemy in range.
        if shield_wall_active and not moving and not path_pending and not is_instance_valid(target):
                shield_refacing_timer-=delta
                if shield_refacing_timer<=0.0:
                        shield_refacing_timer=0.5
                        face_nearest_enemy(detection_range)
                        update_shield_visual()
        if sheltered:
                if is_instance_valid(shelter_tc) and shelter_tc.get("building_type")=="Healing Center" and health<max_health:
                        healing_accumulator+=delta*5.0
                        var healing_points:=int(floor(healing_accumulator))
                        if healing_points>0:
                                healing_accumulator-=float(healing_points)
                                health=min(max_health,health+healing_points)
                                update_health_bar()
                else:
                        healing_accumulator=0.0
                return
        if shelter_pending:
                if not is_instance_valid(shelter_tc) or shelter_tc.health<=0:
                        shelter_pending=false
                        shelter_tc=null
                else:
                        if position.distance_to(shelter_tc.position)<=64.0:
                                var parent_for_healing=get_parent()
                                if shelter_tc.get("building_type")=="Healing Center" and parent_for_healing!=null and parent_for_healing.has_method("pay_healing_cost") and not parent_for_healing.pay_healing_cost(self,shelter_tc):
                                        shelter_pending=false
                                        shelter_tc=null
                                        moving=false
                                        path_pending=false
                                        route=PackedVector2Array()
                                        return
                                shelter_pending=false
                                sheltered=true
                                visible=false
                                moving=false
                                path_pending=false
                                route=PackedVector2Array()
                                position=shelter_tc.position
                                return
        if soldier_data!=null and soldier_data.unit_id=="medic":
                process_field_healing(delta)
                if moving:
                        var medic_parent=get_parent()
                        if medic_parent!=null:move_along_route(delta,medic_parent)
                resolve_collisions(delta)
                return
        # Retry storage assignment for any full worker whose storage target was
        # lost. The storage cooldown keeps this retry from instantly re-arming
        # a walk the march watchdog just dropped as unreachable.
        if carried_amount>=cargo_capacity and storage_target==null and not storage_blocked_by_capacity and storage_cooldown<=0.0:
                storage_retry_timer-=delta
                if storage_retry_timer<=0.0:
                        return_to_storage()
        if storage_target!=null:
                # Periodically reassess storage options while travelling; switch immediately
                # if another live storage has become the closest to the worker's current position.
                storage_recheck_timer-=delta
                if storage_recheck_timer<=0.0:
                        storage_recheck_timer=0.6
                        var parent_for_storage=get_parent()
                        if parent_for_storage!=null and parent_for_storage.has_method("get_nearest_storage"):
                                var closest_storage=parent_for_storage.get_nearest_storage(position,carried_type,team)
                                if closest_storage!=null and closest_storage!=storage_target and position.distance_to(closest_storage.position)<position.distance_to(storage_target.position)-24.0:
                                        storage_target=closest_storage
                                        path_pending=false
                                        route=PackedVector2Array()
                                        route_index=0
                                        if storage_target!=null:
                                                destination=storage_target.position
                                                set_route(destination)
                if not is_instance_valid(storage_target) or storage_target.health<=0:
                        return_to_storage()
                elif position.distance_to(storage_target.position)<=76.0:
                        moving=false
                        var parent=get_parent()
                        if parent!=null and carried_amount>0:
                                var delivered=parent.deliver_resource(carried_type,carried_amount,team)
                                carried_amount-=delivered
                                if carried_amount<=0:
                                        var old_type=carried_type
                                        resume_after_delivery(old_type,parent)
                                else:
                                        # Storage is full: stop here instead of repeatedly attempting an impossible deposit.
                                        storage_target=null
                                        storage_blocked_by_capacity=true
                                        moving=false
                else:
                        moving=true
                        var approach_direction=(position-storage_target.position).normalized()
                        if approach_direction.length()<0.1:approach_direction=Vector2(1,0)
                        destination=storage_target.position
                        if route_retry_timer<=0.0 and (route.is_empty() or route[route.size()-1].distance_to(destination)>8.0):
                                route_retry_timer=0.4
                                set_route(destination)
        if harvest_target_node!=null and storage_target==null:
                if not is_instance_valid(harvest_target_node) or harvest_target_node.amount<=0:
                        var exhausted_type=carried_type if carried_type!="" else harvest_target_node.resource_type if is_instance_valid(harvest_target_node) else ""
                        harvest_target_node=null
                        if carried_amount>0:return_to_storage()
                        elif exhausted_type!="":
                                var next=get_parent().get_nearest_resource_node(position,exhausted_type)
                                if next!=null:harvest_target(next)
                        else:moving=false
                else:
                        var d_h=position.distance_to(harvest_target_node.position)
                        if d_h>HARVEST_RANGE:
                                moving=true
                                destination=harvest_target_node.position
                                if route_retry_timer<=0.0 and (route.is_empty() or route[route.size()-1].distance_to(destination)>8.0):
                                        route_retry_timer=0.4
                                        set_route(destination)
                        else:
                                moving=false
                                harvest_timer+=delta
                                if carried_amount>=cargo_capacity:return_to_storage()
                                elif harvest_timer>=1.5:
                                        harvest_timer=0.0
                                        var gather_amount:=10
                                        var parent_for_production=get_parent()
                                        if parent_for_production!=null and parent_for_production.has_method("get_motivation_gather_amount"):
                                                gather_amount=parent_for_production.get_motivation_gather_amount(gather_amount,team)
                                        var amount=harvest_target_node.harvest(min(gather_amount,cargo_capacity-carried_amount))
                                        carried_amount+=amount
                                        carried_type=harvest_target_node.resource_type
                                        if carried_amount>=cargo_capacity or harvest_target_node.amount<=0:return_to_storage()
        if production_target_building!=null and (not is_instance_valid(production_target_building) or not production_target_building.is_complete or production_target_building.health<=0):
                clear_production_assignment()
        if upgrade_target_building!=null:
                if not is_instance_valid(upgrade_target_building) or not upgrade_target_building.is_upgrading:
                        if is_instance_valid(upgrade_target_building):
                                upgrade_target_building.unregister_upgrade_worker(self)
                        upgrade_target_building=null
                        moving=false
                        if carried_amount>0:
                                return_to_storage()
                elif position.distance_to(destination)<=12.0:
                        moving=false
                        path_pending=false
                        route=PackedVector2Array()
                        var worker_count=max(1,upgrade_target_building.get_upgrade_active_worker_count())
                        var speed_multiplier=upgrade_target_building.get_upgrade_speed_multiplier()
                        upgrade_target_building.add_upgrade_work(delta*8.0*speed_multiplier/float(worker_count))
                else:
                        moving=true
                        # Keep the assigned approach slot stable while travelling.
                        if route_retry_timer<=0.0 and (route.is_empty() or route[route.size()-1].distance_to(destination)>8.0):
                                route_retry_timer=0.4
                                set_route(destination)
        if build_target_site!=null:
                if not is_instance_valid(build_target_site) or build_target_site.is_complete:
                        build_target_site=null
                        moving=false
                elif position.distance_to(destination)<=12.0:
                        moving=false
                        path_pending=false
                        route=PackedVector2Array()
                        build_target_site.add_build_work(delta*10.0)
                else:
                        moving=true
                        # Keep the assigned approach slot stable while travelling.
                        if route_retry_timer<=0.0 and (route.is_empty() or route[route.size()-1].distance_to(destination)>8.0):
                                route_retry_timer=0.4
                                set_route(destination)
        attack_timer=max(0.0,attack_timer-delta)
        acquire_timer-=delta
        route_retry_timer=max(0.0,route_retry_timer-delta)
        shelter_cooldown=max(0.0,shelter_cooldown-delta)
        storage_cooldown=max(0.0,storage_cooldown-delta)
        volley_focus_effect_timer=maxf(0.0,volley_focus_effect_timer-delta)
        rally_timer=maxf(0.0,rally_timer-delta)
        var parent_for_enemy=get_parent()
        var enemy_active=parent_for_enemy!=null and parent_for_enemy.get("enemy_enabled")
        # H2: the enemy auto-acquire branch needs the same guards the player
        # branch has. Without `not volley_focus_managed` the 1.5s auto-acquire
        # pulls a Volley Focus archer (or a unit assembling a formation such as
        # Pincer) into a chase: attack_target() sets moving=false and the
        # chase/attack block is skipped for managed units, freezing the tactic
        # in place until its 35s timeout. `formation_group_id<0` keeps every
        # unit assembling an enemy formation locked on its slot until the
        # formation finishes and clears its group id.
        if team==1 and enemy_active and soldier_data!=null and target==null and acquire_timer<=0.0 and not volley_focus_managed and formation_group_id<0 and landmark_capture_target==null and not (parent_for_enemy!=null and parent_for_enemy.get("team_controllers")!=null and parent_for_enemy.is_team_human(team)):
                acquire_timer=1.5
                acquire_player_target()
        elif acquire_timer<=0.0 and not volley_focus_managed and landmark_capture_target==null and (team==0 or (parent_for_enemy!=null and parent_for_enemy.get("team_controllers")!=null and parent_for_enemy.is_team_human(team))):
                acquire_timer=0.8
                auto_acquire_enemy()
        if auto_engaged and target!=null and position.distance_to(auto_origin)>detection_range*1.6:
                return_from_auto_engagement()
        # Patrol Command: while the route is active it owns movement and
        # target selection for this soldier, every frame (auto_acquire_enemy
        # refuses patrollers, see above).
        if patrol_active and health>0 and (parent_for_enemy==null or parent_for_enemy.get("team_controllers")==null or parent_for_enemy.is_team_human(team)):
                patrol_step(parent_for_enemy,delta)
        # Order-completion watchdog: a 'moving' unit without a combat order must
        # either arrive or keep making real approach progress toward its
        # destination.
        # - Within 8 px of the destination but unable to close the gap for 3 s
        #   (blocked final waypoint, map-edge point): the order completes where
        #   the unit stands.
        # - No net approach of 2 px for 8 s (deterministic push-cycle between
        #   two fixed points, jammed against a crowd): the destination is
        #   unreachable - the order is dropped and the unit turns idle so the
        #   player or the AI can re-task it.
        # Both fire well before the sanity monitor's 12-sweep stuck violation,
        # and being continuous (not per-second samples) they cannot be dodged
        # by oscillation phase or path_pending flicker.
        if moving and target==null and not sheltered and not volley_focus_managed:
                if destination!=march_dest:
                        march_dest=destination
                        march_timer=0.0
                        march_best_dist=position.distance_to(destination)
                march_timer+=delta
                var march_d_now:float=position.distance_to(destination)
                if march_d_now<march_best_dist-2.0:
                        march_best_dist=march_d_now
                        march_timer=0.0
                if march_d_now<=8.0 and march_timer>=3.0:
                        moving=false
                        path_pending=false
                        route=PackedVector2Array()
                        harvest_target_node=null
                        resume_harvest_node=null
                        if storage_target!=null:storage_cooldown=8.0
                        storage_target=null
                        build_target_site=null
                        if upgrade_target_building!=null and is_instance_valid(upgrade_target_building):
                                upgrade_target_building.unregister_upgrade_worker(self)
                                upgrade_target_building=null
                        clear_production_assignment()
                        if shelter_pending:
                                shelter_pending=false
                                shelter_tc=null
                                shelter_cooldown=8.0
                        march_timer=0.0
                elif march_timer>=8.0:
                        moving=false
                        path_pending=false
                        route=PackedVector2Array()
                        harvest_target_node=null
                        resume_harvest_node=null
                        if storage_target!=null:storage_cooldown=8.0
                        storage_target=null
                        build_target_site=null
                        if upgrade_target_building!=null and is_instance_valid(upgrade_target_building):
                                upgrade_target_building.unregister_upgrade_worker(self)
                                upgrade_target_building=null
                        clear_production_assignment()
                        if shelter_pending:
                                shelter_pending=false
                                shelter_tc=null
                                shelter_cooldown=8.0
                        # M4: when the watchdog abandons an unreachable march the
                        # unit must stop claiming formation discipline while it
                        # sits outside its rank. formation_group_id is kept so
                        # active pincer/shielded-advance flows still recognize
                        # the unit; the periodic formation maintenance re-issues
                        # the slot march within a second when the tactic is live.
                        formation_hold=false
                        march_timer=0.0
        else:
                march_timer=0.0
                march_dest=Vector2.ZERO
                march_best_dist=INF
        if not volley_focus_managed and target!=null and not chaos_frozen:
                if not is_instance_valid(target) or target.health<=0:target=null
                else:
                        var d=target.position-position
                        if (hold_position or formation_hold) and d.length()>effective_attack_range():
                                target=null
                        elif d.length()>effective_attack_range():
                                var parent=get_parent()
                                target_path_timer-=delta
                                if route.is_empty() or target_path_timer<=0.0:
                                        destination=target.position
                                        set_route(destination)
                                        target_path_timer=1.25
                                move_along_route(delta,parent,target)
                        elif attack_timer<=0.0:
                                if soldier_data!=null and soldier_data.attack_type=="ranged":
                                        var spawn_parent:=get_parent()
                                        var projectile:Node2D=null
                                        # D2 (phase 13): acquire from the game's projectile pool when available.
                                        if spawn_parent!=null and spawn_parent.has_method("acquire_projectile"):
                                                projectile=spawn_parent.call("acquire_projectile")
                                        if projectile==null:
                                                projectile=Node2D.new()
                                                projectile.set_script(ProjectileScript)
                                        projectile.set("target",target)
                                        # M2: tactical damage multipliers (ambush first strike,
                                        # lancer charge, pincer) were applied on the melee path
                                        # only, so ranged units - the main ambush beneficiaries -
                                        # never got them and their ambush_first_strike entries
                                        # stayed stuck until the tactic ended. Apply the same
                                        # multiplier at projectile launch.
                                        var projectile_damage:=get_damage_for_target(target)
                                        var launch_parent:=get_parent()
                                        if launch_parent!=null and launch_parent.has_method("get_tactical_attack_damage_multiplier"):
                                                projectile_damage=roundi(float(projectile_damage)*float(launch_parent.call("get_tactical_attack_damage_multiplier",self,target)))
                                        projectile.set("damage",projectile_damage)
                                        projectile.set("attacker_team",team)
                                        projectile.set("attacker",self)
                                        projectile.set("speed",420.0)
                                        if soldier_data.unit_id=="catapult":projectile.set("arc_height",100.0)
                                        projectile.position=position+Vector2(0,-6)
                                        var projectile_parent=get_parent()
                                        if projectile_parent!=null:projectile_parent.add_child(projectile)
                                        else:target.take_damage(projectile_damage)
                                        if projectile_parent!=null and projectile_parent.has_method("play_audio"):
                                                projectile_parent.call("play_audio","arrow")
                                else:
                                        var melee_damage:=get_damage_for_target(target)
                                        var tactical_parent:=get_parent()
                                        if tactical_parent!=null and tactical_parent.has_method("get_tactical_attack_damage_multiplier"):
                                                melee_damage=roundi(float(melee_damage)*float(tactical_parent.call("get_tactical_attack_damage_multiplier",self,target)))
                                        if tactical_parent!=null and tactical_parent.has_method("notify_tactical_attack_hit"):
                                                tactical_parent.call("notify_tactical_attack_hit",self,target)
                                        if tactical_parent!=null and tactical_parent.has_method("play_audio"):
                                                tactical_parent.call("play_audio","sword")
                                        target.take_damage(melee_damage)
                                attack_timer=attack_cooldown
                                if is_instance_valid(target) and target.health>0 and target.has_method("attack_target") and target.team!=team:target.attack_target(self,false)
        if moving and target==null:
                var parent=get_parent()
                if parent!=null:move_along_route(delta,parent,storage_target)
        update_archer_walk_animation(delta)
        resolve_collisions(delta)
        # Last operation of the frame: the zone guarantee runs after movement AND
        # collision resolution, so the position a frame ends on is always inside
        # the square (for units that are already inside it).
        defend_zone_enforce()
        # Patrol Command: the same end-of-frame contract for the engagement
        # circle - a fighting patroller never ends a frame outside it.
        patrol_enforce()

func process_field_healing(delta:float)->void:
        # H1-class fix: field healing was hardcoded to team 0 - enemy medics
        # could never heal anyone (exposed by test_enemy_parity once H1 made
        # the enemy upgrade tree work: "an enemy medic must heal enemy
        # soldiers"). The medic now heals its OWN team on both sides.
        if health<=0:return
        if is_instance_valid(field_heal_target):
                if field_heal_target.health>=field_heal_target.max_health or field_heal_target.sheltered or field_heal_target.shelter_pending or position.distance_to(field_heal_target.position)>100.0:
                        if field_heal_target.field_healer==self:field_heal_target.field_healer=null
                        field_heal_target=null
                        field_heal_accumulator=0.0
        if not is_instance_valid(field_heal_target):
                var parent=get_parent()
                var closest:Node2D=null
                var nearest:=100.0
                if parent!=null:
                        for candidate in parent.units:
                                if not is_instance_valid(candidate) or candidate==self or candidate.team!=team or candidate.health<=0 or candidate.soldier_data==null:continue
                                if candidate.soldier_data.unit_id in ["medic","catapult","battering_ram","siege_tower"] or candidate.sheltered or candidate.shelter_pending or candidate.health>=candidate.max_health:continue
                                if is_instance_valid(candidate.field_healer) and candidate.field_healer!=self and candidate.field_healer.health>0:continue
                                var distance:=position.distance_to(candidate.position)
                                if distance<=nearest:
                                        nearest=distance
                                        closest=candidate
                if closest!=null:
                        field_heal_target=closest
                        closest.field_healer=self
        if is_instance_valid(field_heal_target) and position.distance_to(field_heal_target.position)<=100.0:
                field_heal_accumulator+=delta*3.0
                var points:=int(floor(field_heal_accumulator))
                if points>0:
                        field_heal_accumulator-=float(points)
                        field_heal_target.health=min(field_heal_target.max_health,field_heal_target.health+points)
                        field_heal_target.update_health_bar()
        else:
                field_heal_accumulator=0.0

func get_damage_for_target(enemy:Node2D)->int:
        var parent=get_parent()
        if soldier_data!=null and soldier_data.unit_id in ["catapult","battering_ram"] and parent!=null:
                for list_name in ["buildings","enemy_buildings"]:
                        var list=parent.get(list_name)
                        if list!=null and list.has(enemy):
                                if soldier_data.unit_id=="battering_ram" and enemy.get("building_type")!="Wall" and not bool(enemy.get("is_gate")):return 0
                                return building_damage
        if soldier_data!=null and soldier_data.unit_id in ["battering_ram","siege_tower"]:return 0
        if soldier_data!=null and is_instance_valid(enemy) and enemy.has_method("apply_soldier_data"):
                var target_data:Resource=enemy.get("soldier_data")
                if target_data!=null:
                        var target_class:=str(target_data.get("unit_class"))
                        var multiplier:=float(soldier_data.bonus_damage_vs_unit_classes.get(target_class,1.0))
                        # H5: Volley Focus effect - participating ranged units deal
                        # +25% damage against unarmored units (armor<=0) while the
                        # 8s effect window is open. Covers the synchronized volley
                        # projectiles and any follow-up ranged attack in the window.
                        var target_armor_value:Variant=target_data.get("armor")
                        if volley_focus_effect_timer>0.0 and soldier_data.attack_type=="ranged" and (target_armor_value==null or int(target_armor_value)<=0):
                                multiplier*=1.25
                        return maxi(0,roundi(float(attack_damage)*multiplier))
        return attack_damage

func begin_volley_focus_effect(duration:float)->void:
        volley_focus_effect_timer=maxf(volley_focus_effect_timer,duration)

func effective_attack_range()->float:
        # H5: Volley Focus effect - +10% attack range for participating ranged
        # units while the effect window is open.
        # E2 (phase 17): ranged units standing on a high-ground tile see +12%
        # attack range. The two sources stack multiplicatively.
        var base:=attack_range
        if volley_focus_effect_timer>0.0 and soldier_data!=null and soldier_data.attack_type=="ranged":
                base*=1.10
        if soldier_data!=null and soldier_data.attack_type=="ranged" and _on_high_ground():
                base*=1.12
        return base

# E2 (phase 17): terrain hooks. All three query the game through has_method so
# unit tests that attach units to plain parents keep working unchanged.
func _terrain_kind()->String:
        var parent=get_parent()
        if parent!=null and parent.has_method("terrain_kind_at_pos"):
                return str(parent.call("terrain_kind_at_pos",position))
        return "grass"

func _on_high_ground()->bool:
        return _terrain_kind()=="high_ground"

func is_concealed()->bool:
        # Only stationary units take advantage of forest cover; a marching
        # column is visible as soon as it moves.
        return (not moving) and (not path_pending) and _terrain_kind()=="forest"

func terrain_ground_factor()->float:
        var parent=get_parent()
        if parent!=null and parent.has_method("terrain_speed_factor_at"):
                return float(parent.call("terrain_speed_factor_at",position))
        return 1.0

# E8 (phase 19): the per-neighbor steering rule extracted from the old inline
# loop, unchanged in behavior: push away from neighbors inside 30px, with a
# lateral "pass on the right" nudge for head-on pairs.
func _separation_contribution(other:Node2D,move_direction:Vector2,lateral:Vector2)->Vector2:
        if is_instance_valid(other) and other!=self and other.health>0 and not other.sheltered and not is_same_formation_unit(other):
                var separation:Vector2=position-other.position
                var distance:=separation.length()
                if distance>0.0 and distance<30.0:
                        var weight:=(30.0-distance)/30.0
                        var contribution:=separation.normalized()*weight
                        # Someone is ahead: pass on the right so head-on units do not deadlock.
                        if (-separation.normalized()).dot(move_direction)>0.4:
                                contribution+=lateral*weight*0.8
                        return contribution
        return Vector2.ZERO

func move_along_route(delta:float,parent:Node,_target_override:Node=null)->void:
        if path_pending or chaos_frozen:return
        if route.is_empty():set_route(destination)
        if route.is_empty():return
        if route_index>=route.size():route_index=route.size()-1
        var waypoint=route[route_index]
        if position.distance_to(waypoint)<14.0 and route_index<route.size()-1:
                route_index+=1
                waypoint=route[route_index]
        var direction=waypoint-position
        if direction.length()<3.0:
                if route_index>=route.size()-1:
                        moving=false
                        stuck_replans=0
                        return
                route_index+=1
                return
        var move_direction:Vector2=direction.normalized()
        var lateral:=Vector2(-move_direction.y,move_direction.x)
        var steer:=Vector2.ZERO
        # E8 (phase 19): neighbor scan through the game's 30px spatial buckets
        # when present (identical neighbor set to the old full-roster scan,
        # because the steering radius equals the bucket size); the roster scan
        # stays as the fallback for parents without a bucket index. GDScript
        # passes Vector2 by value, so the helper RETURNS its contribution.
        var bucket_map:Variant=parent.get("unit_bucket") if parent!=null else null
        if bucket_map!=null and typeof(bucket_map)==TYPE_DICTIONARY and not (bucket_map as Dictionary).is_empty():
                var center_bucket:=Vector2i(int(floor(position.x/30.0)),int(floor(position.y/30.0)))
                for ox in range(-1,2):
                        for oy in range(-1,2):
                                for other in (bucket_map as Dictionary).get(center_bucket+Vector2i(ox,oy),[]):
                                        steer+=_separation_contribution(other,move_direction,lateral)
        else:
                for other in parent.units:
                        steer+=_separation_contribution(other,move_direction,lateral)
        if steer.length()>0.01:
                move_direction=(move_direction+steer*0.5).normalized()
        var distance_before_move:=position.distance_to(waypoint)
        var ground_factor:=terrain_ground_factor()
        var step_length:=minf((minf(speed,speed_cap) if speed_cap>0.0 else speed)*terrain_speed_multiplier*ground_factor*(slow_factor if slow_timer>0.0 else 1.0)*(1.15 if rally_timer>0.0 else 1.0)*delta,direction.length())
        position+=move_direction*step_length
        push_out_of_obstacles(parent,move_direction,step_length)
        if position.distance_to(waypoint)<distance_before_move-0.5:
                stuck_timer=0.0
                stuck_replans=0
        else:
                stuck_timer+=delta
                if stuck_timer>=0.75:
                        stuck_timer=0.0
                        stuck_replans+=1
                        # Close to an unreachable final point: stop instead of replanning forever.
                        if route_index>=route.size()-1 and position.distance_to(waypoint)<60.0 and stuck_replans>=2:
                                moving=false
                                stuck_replans=0
                        elif stuck_replans>=8:
                                # Far from an unreachable destination: give up on the order after
                                # ~6s of no progress instead of replanning forever. The unit
                                # becomes idle so the player or the AI can re-task it.
                                moving=false
                                stuck_replans=0
                        else:
                                set_route(destination)


func collision_pushability()->float:
        # Higher value = this unit yields more when overlapped.
        if moving or target!=null:return 0.4
        if is_instance_valid(harvest_target_node) or is_instance_valid(build_target_site) or is_instance_valid(upgrade_target_building) or is_instance_valid(storage_target):return 0.2
        return 1.0

func resolve_collisions(delta:float)->void:
        var parent=get_parent()
        if parent==null:return
        push_out_of_obstacles(parent,Vector2.ZERO,0.0)
        separate_from_units(parent,delta)
        push_out_of_obstacles(parent,Vector2.ZERO,0.0)

func push_out_of_circle(center:Vector2,radius:float,move_direction:Vector2,step_length:float)->void:
        var offset:Vector2=position-center
        var dist:=offset.length()
        if dist>=radius:return
        var normal:Vector2=offset/dist if dist>0.001 else Vector2(0,1)
        position=center+normal*radius
        # Heading straight into the obstacle would stall completely, so slide sideways.
        if step_length>0.0 and move_direction!=Vector2.ZERO and -normal.dot(move_direction)>0.75:
                var tangent:=Vector2(-normal.y,normal.x)
                var side:=tangent.dot(destination-position)
                if absf(side)<1.0:
                        side=1.0 if spawn_index%2==0 else -1.0
                position+=tangent*signf(side)*step_length*0.6

# E8 (phase 19): the collision list names are a constant (the old inline array
# literal allocated on every call), and the cheap bounds test now runs BEFORE
# any has_method / is_passable traffic - at 1000 soldiers the old order paid a
# C++ has_method call per building per soldier per frame for nothing.
const COLLISION_LIST_NAMES:=["buildings","enemy_buildings"]

func push_out_of_obstacles(parent:Node,move_direction:Vector2,step_length:float)->void:
        # E8 (phase 19): buildings live in 128px buckets rebuilt each frame;
        # the 3x3 neighborhood covers the ~40px collision radius. The plain
        # list scan stays as the fallback for parents without the index.
        var building_buckets:Variant=parent.get("building_bucket") if parent!=null else null
        if building_buckets!=null and typeof(building_buckets)==TYPE_DICTIONARY and not (building_buckets as Dictionary).is_empty():
                var center:=Vector2i(int(floor(position.x/128.0)),int(floor(position.y/128.0)))
                for ox in range(-1,2):
                        for oy in range(-1,2):
                                for structure in (building_buckets as Dictionary).get(center+Vector2i(ox,oy),[]):
                                        if not is_instance_valid(structure) or structure.health<=0:continue
                                        var structure_offset:Vector2=position-structure.position
                                        if absf(structure_offset.x)>=BUILDING_COLLISION_RADIUS or absf(structure_offset.y)>=BUILDING_COLLISION_RADIUS:continue
                                        if structure.has_method("is_passable") and structure.is_passable():continue
                                        push_out_of_circle(structure.position,BUILDING_COLLISION_RADIUS,move_direction,step_length)
                return
        for list_name in COLLISION_LIST_NAMES:
                var list=parent.get(list_name)
                if list==null:continue
                for structure in list:
                        if not is_instance_valid(structure) or structure.health<=0:continue
                        var structure_offset:Vector2=position-structure.position
                        if absf(structure_offset.x)>=BUILDING_COLLISION_RADIUS or absf(structure_offset.y)>=BUILDING_COLLISION_RADIUS:continue
                        if structure.has_method("is_passable") and structure.is_passable():continue
                        push_out_of_circle(structure.position,BUILDING_COLLISION_RADIUS,move_direction,step_length)
        # E8 (phase 19): trees are looked up through 128px buckets (3x3
        # neighborhood covers the ~24px collision radius); the plain list scan
        # remains the fallback for parents without an index.
        var tree_buckets:Variant=parent.get("tree_bucket") if parent!=null else null
        if tree_buckets!=null and typeof(tree_buckets)==TYPE_DICTIONARY and not (tree_buckets as Dictionary).is_empty():
                var tree_bucket_center:=Vector2i(int(floor(position.x/128.0)),int(floor(position.y/128.0)))
                for ox in range(-1,2):
                        for oy in range(-1,2):
                                for tree_pos in (tree_buckets as Dictionary).get(tree_bucket_center+Vector2i(ox,oy),[]):
                                        if absf(position.x-tree_pos.x)>=TREE_COLLISION_RADIUS or absf(position.y-tree_pos.y)>=TREE_COLLISION_RADIUS:continue
                                        push_out_of_circle(tree_pos,TREE_COLLISION_RADIUS,move_direction,step_length)
        else:
                var trees=parent.get("tree_positions")
                if trees!=null:
                        for tree_pos in trees:
                                if absf(position.x-tree_pos.x)>=TREE_COLLISION_RADIUS or absf(position.y-tree_pos.y)>=TREE_COLLISION_RADIUS:continue
                                push_out_of_circle(tree_pos,TREE_COLLISION_RADIUS,move_direction,step_length)

func separate_from_units(parent:Node,delta:float)->void:
        var all_units=parent.get("units")
        if all_units==null:return
        var my_push:=collision_pushability()
        var total:=Vector2.ZERO
        # E8 (phase 19): body separation runs once per soldier per frame, so the
        # old full-roster scan was O(n^2) - six figures of distance checks per
        # step at 1000 units. The spatial buckets return EXACTLY the same
        # neighbor set (UNIT_SEPARATION fits inside one 30px bucket radius),
        # and the full roster scan remains as the fallback for parents without
        # a bucket index.
        var bucket_map:Variant=parent.get("unit_bucket") if parent!=null else null
        if bucket_map!=null and typeof(bucket_map)==TYPE_DICTIONARY and not (bucket_map as Dictionary).is_empty():
                var center_bucket:=Vector2i(int(floor(position.x/30.0)),int(floor(position.y/30.0)))
                for ox in range(-1,2):
                        for oy in range(-1,2):
                                for other in (bucket_map as Dictionary).get(center_bucket+Vector2i(ox,oy),[]):
                                        total+=_body_separation_contribution(other,my_push)
        else:
                for other in all_units:
                        total+=_body_separation_contribution(other,my_push)
        if total!=Vector2.ZERO:
                # The separation cap must be frame-rate independent: a constant
                # per-frame floor (the old maxf(...,4.0)) turned body separation
                # into 4*fps px/s, so uncapped headless CI (thousands of fps)
                # shoved packed defenders around violently while a dev box at
                # ~60 fps behaved calmly - the protect-building suite timed out
                # on CI only. min(4.0, 240*delta) keeps the exact 60 fps design
                # value at delta=1/60 (fixed-fps battles and the seed baselines
                # stay bit-identical) and scales the floor by delta below it,
                # capping separation at ~240 px/s on ANY machine.
                position+=total.limit_length(maxf(speed*delta*0.8,minf(4.0,240.0*delta)))

# Body-separation rule per neighbor, unchanged in behavior (see the M4 note:
# marching formation members stream through each other; settled ones
# separate). GDScript passes Vector2 by value, so the helper RETURNS its
# share and the caller accumulates.
func _body_separation_contribution(other:Node2D,my_push:float)->Vector2:
        if not is_instance_valid(other) or other==self or other.health<=0 or other.sheltered:return Vector2.ZERO
        # M4: same-formation members used to be fully exempt from body
        # separation, so two soldiers of one formation could end up
        # stacked exactly on top of each other with nothing ever pulling
        # them apart again. Keep the exemption only while either of the
        # two is still marching to its slot (so columns can stream
        # through each other); once both have settled, separate them
        # like everyone else - slots sit 38px apart, so settled
        # neighbours never fight the layout.
        if is_same_formation_unit(other) and (moving or other.moving or path_pending or other.path_pending):return Vector2.ZERO
        var offset:Vector2=position-other.position
        var dist:=offset.length()
        if dist>=UNIT_SEPARATION:return Vector2.ZERO
        var direction:Vector2
        if dist>0.01:
                direction=offset/dist
        else:
                var angle:=float(spawn_index%360)*PI/180.0
                direction=Vector2(cos(angle),sin(angle))
        var other_push:float=other.collision_pushability()
        return direction*(UNIT_SEPARATION-dist)*(my_push/(my_push+other_push))

func get_free_destination(p:Vector2)->Vector2:
        var parent=get_parent()
        if parent==null:return p
        for pass_index in range(3):
                var moved:=false
                for list_name in ["buildings","enemy_buildings"]:
                        var list=parent.get(list_name)
                        if list==null:continue
                        for structure in list:
                                if not is_instance_valid(structure) or structure.health<=0:continue
                                if structure.has_method("is_passable") and structure.is_passable():
                                        continue
                                var offset:Vector2=p-structure.position
                                var dist:=offset.length()
                                if dist<BUILDING_COLLISION_RADIUS+4.0:
                                        var normal:Vector2=offset/dist if dist>0.001 else Vector2(0,1)
                                        p=structure.position+normal*(BUILDING_COLLISION_RADIUS+6.0)
                                        moved=true
                var trees=parent.get("tree_positions")
                if trees!=null:
                        for tree_pos in trees:
                                var offset:Vector2=p-tree_pos
                                var dist:=offset.length()
                                if dist<TREE_COLLISION_RADIUS+4.0:
                                        var normal:Vector2=offset/dist if dist>0.001 else Vector2(0,1)
                                        p=tree_pos+normal*(TREE_COLLISION_RADIUS+6.0)
                                        moved=true
                if not moved:break
        return p
