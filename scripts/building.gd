extends Node2D

const ProjectileScript := preload("res://scripts/projectile.gd")

var team:int=0
# Multiplayer: authoritative id assigned by the host session (-1 offline).
var net_id:int=-1
# Cached once at spawn: true ONLY when the owning game runs as a multiplayer
# client (host-replicated world). Offline games keep false with no per-frame
# lookup cost.
var net_client_world:=false
var max_health:int=300
var health:int=300
var building_type:String=""
var attack_range:float=230.0
var attack_damage:int=20
var attack_timer:float=0.0
var attack_cooldown:float=1.5
var stone_attack_timer:float=0.0
var health_bar:Polygon2D
var range_indicator:Line2D
var range_fill:Polygon2D
var construction_progress:float=0.0
var is_complete:bool=true
var construction_bar_bg:Polygon2D
var construction_bar_fill:Polygon2D
var construction_label:Label
var town_center_level:int=1
var building_upgrade_level:int=1
var keep_fortified:=false
var keep_fortifying:=false
var is_upgrading:bool=false
var upgrade_progress:float=0.0
var upgrade_label:Label
var upgrade_bar_bg:Polygon2D
var upgrade_bar_fill:Polygon2D
var upgrade_workers:Array[Node2D]=[]
var production_worker:Node2D=null
var death_notified:bool=false
var population_bonus:int=0
var storage_bonus:int=0
var is_gate:bool=false
# Terrain fortifications: Trench slows (and hurts enemies of its owner); Bridge spans a trench.
var bridge_extended:bool=true

var trap_revealed:bool=false

func is_trap()->bool:
        return building_type=="Spike Trap" or building_type=="Pit Trap"

func is_terrain_work()->bool:
        return building_type=="Trench" or building_type=="Bridge" or is_trap()

# Traps are camouflaged: only their owner's LOCAL view sees them until an enemy detector reveals them.
func update_trap_visibility()->void:
        if is_trap():
                var owner_game:Node=get_parent()
                var perspective_team:int=0
                if owner_game!=null and owner_game.get("local_player_team")!=null:
                        perspective_team=int(owner_game.get("local_player_team"))
                visible=team==perspective_team or trap_revealed

# Passable structures never block movement or pathfinding.
func is_passable()->bool:
        return is_terrain_work() or (is_gate and gate_is_open)

func set_bridge_extended(extended:bool)->void:
        if building_type!="Bridge" or bridge_extended==extended:return
        bridge_extended=extended
        var shape:=get_node_or_null("Polygon2D") as Polygon2D
        if shape!=null:
                shape.color=Color(0.62,0.45,0.25) if extended else Color(0.3,0.2,0.12,0.45)
        var label:=get_node_or_null("BuildingNameLabel") as Label
        if label!=null:
                label.text="Bridge" if extended else "Bridge (Raised)"
var gate_mode:String="automatic"
var gate_is_open:bool=false
var gate_close_pending:bool=false
var gate_auto_close_timer:float=0.0

const TOWER_STATS:={
        "Archer Tower":{"range":260.0,"damage":12,"cooldown":0.7},
        "Cannon Tower":{"range":340.0,"damage":85,"cooldown":4.0}
}
const BEACON_RANGE:=420.0
const BEACON_ALARM_RADIUS:=480.0
const BEACON_DURATION:=20.0
const BEACON_COOLDOWN:=45.0
const WALL_ATTACHMENTS:={
        "arrow_slit":{"label":"Arrow Slit","range":200.0,"damage":8,"cooldown":1.2},
        "ballista":{"label":"Wall Ballista","range":320.0,"damage":45,"cooldown":3.0},
        "walkway":{"label":"Guard Walkway"},
        "boiling_oil":{"label":"Boiling Oil"}
}
const OilPoolScript:=preload("res://scripts/oil_pool.gd")
const OIL_RADIUS:=70.0
const OIL_INITIAL_DAMAGE:=40
const OIL_SIEGE_MULTIPLIER:=2.0
const OIL_RECHARGE:=25.0
var oil_cooldown:float=0.0
var alarm_timer:float=0.0
var beacon_cooldown:float=0.0
var beacon_active_timer:float=0.0
var beacon_scan_timer:float=0.0
var wall_attachment:String=""
var has_rally:bool=false
var rally_point:Vector2=Vector2.ZERO

func set_rally_point(point:Vector2)->void:
        has_rally=true
        rally_point=point
        var flag:=get_node_or_null("RallyFlag") as Polygon2D
        if flag==null:
                flag=Polygon2D.new()
                flag.name="RallyFlag"
                flag.polygon=PackedVector2Array([Vector2(0,0),Vector2(0,-26),Vector2(14,-20),Vector2(0,-14)])
                flag.color=Color(0.95,0.8,0.2,0.9)
                flag.top_level=true
                flag.z_index=8
                add_child(flag)
        flag.global_position=get_parent().to_global(point) if get_parent()!=null else point

func clear_rally_point()->void:
        has_rally=false
        var flag:=get_node_or_null("RallyFlag")
        if flag!=null:flag.queue_free()

func is_tower()->bool:
        return building_type in ["Guard Tower","Watchtower","Archer Tower","Cannon Tower","Beacon Tower","Keep"]

func get_effective_cooldown(base_cooldown:float)->float:
        return base_cooldown/1.3 if alarm_timer>0.0 else base_cooldown

func _ready()->void:
        # Multiplayer: cache the client-world flag once (final before any
        # building spawns - the session attaches during game._ready). Direct
        # comparison instead of bool() construction: a non-game parent makes
        # get() return null and bool(null) aborts the whole _ready.
        var parent_game:Node=get_parent()
        net_client_world=parent_game!=null and parent_game.get("mp_client_world")==true
        if TOWER_STATS.has(building_type):
                attack_range=float(TOWER_STATS[building_type]["range"])
                attack_damage=int(TOWER_STATS[building_type]["damage"])
                attack_cooldown=float(TOWER_STATS[building_type]["cooldown"])
        if is_tower():
                create_range_indicator()
        health_bar=Polygon2D.new()
        health_bar.position=Vector2(0,-36)
        add_child(health_bar)
        update_health_bar()
        if not is_complete:
                create_construction_display()
                update_construction_display()

func create_range_indicator()->void:
        var points:=PackedVector2Array()
        var indicator_range:=get_watchtower_range() if building_type=="Watchtower" else BEACON_RANGE if building_type=="Beacon Tower" else 180.0 if building_type=="Healing Center" else 350.0 if building_type=="Keep" else attack_range
        for i in range(97):
                var angle=TAU*float(i)/96.0
                points.append(Vector2(cos(angle),sin(angle))*indicator_range)
        range_fill=Polygon2D.new()
        range_fill.name="TowerRangeFill"
        range_fill.polygon=points
        range_fill.color=Color(0.05,0.65,1.0,0.16)
        range_fill.z_index=8
        range_fill.visible=false
        add_child(range_fill)
        range_indicator=Line2D.new()
        range_indicator.name="TowerRangeIndicator"
        range_indicator.points=points
        range_indicator.width=5.0
        range_indicator.default_color=Color(0.0,0.9,1.0,0.95)
        range_indicator.z_index=9
        range_indicator.visible=false
        add_child(range_indicator)

func get_watchtower_range()->float:
        return 400.0 if building_upgrade_level>=2 else 280.0

func update_range_indicator_geometry()->void:
        if not is_instance_valid(range_indicator) or not is_instance_valid(range_fill):return
        var points:=PackedVector2Array()
        var indicator_range:=get_watchtower_range() if building_type=="Watchtower" else BEACON_RANGE if building_type=="Beacon Tower" else 180.0 if building_type=="Healing Center" else attack_range
        for i in range(97):
                var angle=TAU*float(i)/96.0
                points.append(Vector2(cos(angle),sin(angle))*indicator_range)
        range_indicator.points=points
        range_fill.polygon=points

func set_range_visible(value:bool)->void:
        var owner_game:Node=get_parent()
        var perspective_team:int=0
        if owner_game!=null and owner_game.get("local_player_team")!=null:
                perspective_team=int(owner_game.get("local_player_team"))
        var show_range:=value and is_complete and (is_tower() or building_type=="Healing Center") and team==perspective_team
        if is_instance_valid(range_indicator):
                range_indicator.visible=show_range
        if is_instance_valid(range_fill):
                range_fill.visible=show_range

func create_construction_display()->void:
        construction_label=Label.new()
        construction_label.text="Building 0%"
        construction_label.position=Vector2(-42,-58)
        construction_label.add_theme_font_size_override("font_size",12)
        construction_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        construction_label.size=Vector2(84,18)
        add_child(construction_label)
        construction_bar_bg=Polygon2D.new()
        construction_bar_bg.position=Vector2(0,-46)
        construction_bar_bg.polygon=PackedVector2Array([Vector2(-22,-2),Vector2(22,-2),Vector2(22,3),Vector2(-22,3)])
        construction_bar_bg.color=Color(0.12,0.12,0.12,0.95)
        add_child(construction_bar_bg)
        construction_bar_fill=Polygon2D.new()
        construction_bar_fill.position=Vector2(-22,-46)
        construction_bar_fill.polygon=PackedVector2Array([Vector2(0,-2),Vector2(0,-2),Vector2(0,3),Vector2(0,3)])
        construction_bar_fill.color=Color(0.25,0.9,0.35,1)
        add_child(construction_bar_fill)

func update_construction_display()->void:
        if not is_instance_valid(construction_bar_fill):return
        var width=44.0*construction_progress/100.0
        construction_bar_fill.polygon=PackedVector2Array([Vector2(0,-2),Vector2(width,-2),Vector2(width,3),Vector2(0,3)])
        if is_instance_valid(construction_label):
                construction_label.text="Building %d%%" % int(construction_progress)
                construction_label.visible=not is_complete
        construction_bar_bg.visible=not is_complete
        construction_bar_fill.visible=not is_complete

func update_health_bar()->void:
        if not is_instance_valid(health_bar): return
        var ratio=float(health)/float(max_health)
        health_bar.polygon=PackedVector2Array([Vector2(-18,-2),Vector2(-18+36*ratio,-2),Vector2(-18+36*ratio,2),Vector2(-18,2)])
        health_bar.color=Color(0.2,0.9,0.25) if ratio>0.5 else Color(1,0.65,0.1) if ratio>0.25 else Color(0.95,0.2,0.15)

func is_production_building()->bool:
        return building_type in ["Mill","Lumber Mill","Gold Mine","Quarry"]

func register_production_worker(worker:Node2D)->bool:
        if not is_production_building() or not is_complete or not is_instance_valid(worker):return false
        if is_instance_valid(production_worker) and production_worker!=worker:return false
        production_worker=worker
        return true

func unregister_production_worker(worker:Node2D)->void:
        if production_worker==worker:production_worker=null

func has_active_production_worker()->bool:
        return is_production_building() and is_complete and is_instance_valid(production_worker) and production_worker.health>0 and production_worker.is_working_for_production(self)

func begin_upgrade()->void:
        if building_type!="Town Center" or town_center_level>=2:return
        is_upgrading=true
        upgrade_progress=0.0
        upgrade_label=Label.new()
        upgrade_label.text="Upgrading 0%"
        upgrade_label.position=Vector2(-48,-70)
        upgrade_label.add_theme_font_size_override("font_size",12)
        upgrade_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        upgrade_label.size=Vector2(96,18)
        add_child(upgrade_label)
        upgrade_bar_bg=Polygon2D.new()
        upgrade_bar_bg.position=Vector2(0,-58)
        upgrade_bar_bg.polygon=PackedVector2Array([Vector2(-24,-2),Vector2(24,-2),Vector2(24,3),Vector2(-24,3)])
        upgrade_bar_bg.color=Color(0.12,0.12,0.12,0.95)
        add_child(upgrade_bar_bg)
        upgrade_bar_fill=Polygon2D.new()
        upgrade_bar_fill.position=Vector2(-24,-58)
        upgrade_bar_fill.color=Color(0.3,0.65,1.0,1)
        upgrade_bar_fill.polygon=PackedVector2Array([Vector2(0,-2),Vector2(0,-2),Vector2(0,3),Vector2(0,3)])
        add_child(upgrade_bar_fill)

func cancel_upgrade()->void:
        is_upgrading=false
        keep_fortifying=false
        upgrade_progress=0.0
        for node in [upgrade_label,upgrade_bar_bg,upgrade_bar_fill]:
                if is_instance_valid(node):node.queue_free()
        upgrade_label=null
        upgrade_bar_bg=null
        upgrade_bar_fill=null

func get_upgrade_worker_count()->int:
        var valid_workers:Array[Node2D]=[]
        for worker in upgrade_workers:
                if is_instance_valid(worker) and worker.health>0 and worker.upgrade_target_building==self:
                        valid_workers.append(worker)
        upgrade_workers=valid_workers
        return upgrade_workers.size()

func get_upgrade_active_worker_count()->int:
        var active:=0
        for worker in upgrade_workers:
                if is_instance_valid(worker) and worker.health>0 and worker.upgrade_target_building==self and worker.position.distance_to(position)<=58.0:
                        active+=1
        return active

func get_upgrade_speed_multiplier()->float:
        return 1.0+float(min(max(get_upgrade_active_worker_count()-1,0),7))*0.1

func register_upgrade_worker(worker:Node2D)->bool:
        if not is_instance_valid(worker) or get_upgrade_worker_count()>=8:return false
        if not upgrade_workers.has(worker):
                upgrade_workers.append(worker)
        update_upgrade_display()
        return true

func unregister_upgrade_worker(worker:Node2D)->void:
        upgrade_workers.erase(worker)
        update_upgrade_display()

func update_upgrade_display()->void:
        if is_instance_valid(upgrade_label) and is_upgrading:
                upgrade_label.text="Upgrading %d%% | Workers %d/8 (%d working)" % [int(upgrade_progress),get_upgrade_worker_count(),get_upgrade_active_worker_count()]

# FIX 7: apply a replicated Town Center level on a client replica. The host
# runs the real upgrade flow (add_upgrade_work); the replica only mirrors
# the resulting level and its permanent visual state.
func net_apply_town_center_level(level:int)->void:
        if building_type!="Town Center":return
        town_center_level=level
        if level>=2:
                var shape:=get_node_or_null("Polygon2D") as Polygon2D
                if shape is Polygon2D:shape.color=Color(0.15,0.45,1.0,1.0)
                var original_label:=get_node_or_null("TownCenterNameLabel")
                if original_label is Label:original_label.visible=false

func add_upgrade_work(amount:float)->void:
        if not is_upgrading:return
        if building_type!="Town Center":
                add_building_upgrade_work(amount)
                return
        upgrade_progress=min(100.0,upgrade_progress+amount)
        var width=48.0*upgrade_progress/100.0
        upgrade_bar_fill.polygon=PackedVector2Array([Vector2(0,-2),Vector2(width,-2),Vector2(width,3),Vector2(0,3)])
        update_upgrade_display()
        if upgrade_progress>=100.0:
                is_upgrading=false
                town_center_level=2
                upgrade_label.text="Town Center Level 2"
                var original_label=get_node_or_null("TownCenterNameLabel")
                if original_label is Label:original_label.visible=false
                upgrade_bar_bg.visible=false
                upgrade_bar_fill.visible=false
                var shape=get_node_or_null("Polygon2D")
                if shape is Polygon2D:shape.color=Color(0.15,0.45,1.0,1.0)
                var parent=get_parent()
                if parent!=null and parent.has_method("town_center_upgrade_completed"):parent.town_center_upgrade_completed(self)

func begin_keep_fortification()->void:
        if building_type!="Keep" or building_upgrade_level<2 or keep_fortified or keep_fortifying or not is_complete or is_upgrading:return
        keep_fortifying=true
        is_upgrading=true
        upgrade_progress=0.0
        upgrade_label=Label.new()
        upgrade_label.text="Fortifying 0%"
        upgrade_label.position=Vector2(-48,-70)
        upgrade_label.add_theme_font_size_override("font_size",12)
        upgrade_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        upgrade_label.size=Vector2(96,18)
        add_child(upgrade_label)
        upgrade_bar_bg=Polygon2D.new()
        upgrade_bar_bg.position=Vector2(0,-58)
        upgrade_bar_bg.polygon=PackedVector2Array([Vector2(-24,-2),Vector2(24,-2),Vector2(24,3),Vector2(-24,3)])
        upgrade_bar_bg.color=Color(0.12,0.12,0.12,0.95)
        add_child(upgrade_bar_bg)
        upgrade_bar_fill=Polygon2D.new()
        upgrade_bar_fill.position=Vector2(-24,-58)
        upgrade_bar_fill.color=Color(0.85,0.65,0.25,1)
        upgrade_bar_fill.polygon=PackedVector2Array([Vector2(0,-2),Vector2(0,-2),Vector2(0,3),Vector2(0,3)])
        add_child(upgrade_bar_fill)

func begin_building_upgrade()->void:
        if not is_complete or building_type=="Town Center" or building_upgrade_level>=2 or is_upgrading:return
        is_upgrading=true
        upgrade_progress=0.0
        upgrade_label=Label.new()
        upgrade_label.text="Upgrading 0%"
        upgrade_label.position=Vector2(-48,-70)
        upgrade_label.add_theme_font_size_override("font_size",12)
        upgrade_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        upgrade_label.size=Vector2(96,18)
        add_child(upgrade_label)
        upgrade_bar_bg=Polygon2D.new()
        upgrade_bar_bg.position=Vector2(0,-58)
        upgrade_bar_bg.polygon=PackedVector2Array([Vector2(-24,-2),Vector2(24,-2),Vector2(24,3),Vector2(-24,3)])
        upgrade_bar_bg.color=Color(0.12,0.12,0.12,0.95)
        add_child(upgrade_bar_bg)
        upgrade_bar_fill=Polygon2D.new()
        upgrade_bar_fill.position=Vector2(-24,-58)
        upgrade_bar_fill.color=Color(0.3,0.65,1.0,1)
        upgrade_bar_fill.polygon=PackedVector2Array([Vector2(0,-2),Vector2(0,-2),Vector2(0,3),Vector2(0,3)])
        add_child(upgrade_bar_fill)

func add_building_upgrade_work(amount:float)->void:
        if not is_upgrading or building_type=="Town Center":return
        upgrade_progress=min(100.0,upgrade_progress+amount)
        var width=48.0*upgrade_progress/100.0
        upgrade_bar_fill.polygon=PackedVector2Array([Vector2(0,-2),Vector2(width,-2),Vector2(width,3),Vector2(0,3)])
        update_upgrade_display()
        if upgrade_progress>=100.0:
                is_upgrading=false
                if keep_fortifying:
                        keep_fortifying=false
                        keep_fortified=true
                        max_health+=400
                        health=min(max_health,health+400)
                        if is_instance_valid(upgrade_label):upgrade_label.text="Fortified"
                        if is_instance_valid(upgrade_bar_bg):upgrade_bar_bg.visible=false
                        if is_instance_valid(upgrade_bar_fill):upgrade_bar_fill.visible=false
                        update_health_bar()
                        return
                building_upgrade_level=2
                if is_instance_valid(upgrade_label):upgrade_label.text="Level 2"
                if is_instance_valid(upgrade_bar_bg):upgrade_bar_bg.visible=false
                if is_instance_valid(upgrade_bar_fill):upgrade_bar_fill.visible=false
                var shape=get_node_or_null("Polygon2D")
                if shape is Polygon2D:shape.color=Color(0.15,0.45,1.0,1.0)
                var parent=get_parent()
                if parent!=null and parent.has_method("building_upgrade_completed"):parent.building_upgrade_completed(self)

func add_build_work(amount:float)->void:
        if is_complete:return
        construction_progress=min(100.0,construction_progress+amount)
        if construction_progress>=100.0:
                is_complete=true
                var parent=get_parent()
                if parent!=null and parent.has_method("building_completed"):
                        parent.building_completed(self)
        var shape=get_node_or_null("Polygon2D")
        if shape is Polygon2D:
                shape.color.a=1.0 if is_complete else 0.55+0.4*(construction_progress/100.0)
        update_construction_display()


func convert_to_gate()->bool:
        if building_type!="Wall" or not is_complete or health<=0 or is_gate:
                return false
        is_gate=true
        gate_mode="automatic"
        gate_is_open=false
        gate_close_pending=false
        gate_auto_close_timer=0.0
        update_gate_visual()
        return true

func set_gate_mode(mode:String)->void:
        if not is_gate or mode not in ["automatic","open","closed"]:
                return
        gate_mode=mode
        gate_close_pending=false
        if mode=="open":
                gate_is_open=true
                gate_auto_close_timer=0.0
        elif mode=="closed":
                gate_auto_close_timer=0.0
                gate_close_pending=true
                if not is_gate_occupied():
                        gate_is_open=false
        else:
                gate_auto_close_timer=1.5 if gate_is_open else 0.0
                if gate_is_open and is_gate_occupied():
                        gate_close_pending=true
        update_gate_visual()
        notify_gate_state_changed()

func open_gate_for_auto_passage()->void:
        if not is_gate or gate_mode!="automatic" or not is_complete or health<=0:
                return
        gate_is_open=true
        gate_close_pending=false
        gate_auto_close_timer=2.5
        update_gate_visual()
        notify_gate_state_changed()

func is_gate_occupied()->bool:
        var parent:=get_parent()
        if parent==null:
                return false
        var parent_units=parent.get("units")
        if parent_units==null:
                return false
        for unit in parent_units:
                if not is_instance_valid(unit) or unit.health<=0 or unit.sheltered or unit.team!=team:
                        continue
                var local_position:Vector2=to_local(unit.global_position)
                if unit.get("planned_gate")==self and (unit.moving or unit.path_pending):
                        var planned_target:Vector2=unit.pending_path_destination if unit.path_pending else unit.destination
                        var planned_target_local:Vector2=(planned_target-global_position).rotated(-global_rotation)
                        if local_position.y*planned_target_local.y<=0.0 or absf(local_position.y)<=44.0:
                                return true
                if absf(local_position.x)<=46.0 and absf(local_position.y)<=44.0:
                        return true
                # Keep the gate open for units whose active order still crosses this gate,
                # even while they are approaching and have not reached the passage yet.
                if unit.moving or unit.path_pending:
                        var route_target:Vector2=unit.pending_path_destination if unit.path_pending else unit.destination
                        var target_local:Vector2=(route_target-global_position).rotated(-global_rotation)
                        if local_position.y*target_local.y<=0.0 and absf(local_position.y-target_local.y)>0.001:
                                var crossing_ratio:float=clampf(-local_position.y/(target_local.y-local_position.y),0.0,1.0)
                                var crossing_x:float=lerpf(local_position.x,target_local.x,crossing_ratio)
                                if absf(crossing_x)<=43.0:
                                        return true
        return false

func process_gate(delta:float)->void:
        if not is_gate or not gate_is_open:
                return
        if gate_mode=="automatic" and not gate_close_pending:
                gate_auto_close_timer=maxf(0.0,gate_auto_close_timer-delta)
                if gate_auto_close_timer<=0.0:
                        gate_close_pending=true
        if gate_close_pending and not is_gate_occupied():
                gate_is_open=false
                gate_close_pending=false
                update_gate_visual()
                notify_gate_state_changed()

func update_gate_visual()->void:
        var shape:=get_node_or_null("Polygon2D") as Polygon2D
        if shape!=null:
                shape.scale=Vector2(0.16,1.0) if gate_is_open else Vector2.ONE
        var label:=get_node_or_null("BuildingNameLabel") as Label
        if label!=null:
                if is_gate:
                        label.text=("Gate Level 2" if building_upgrade_level>=2 else "Gate")+(" (Open)" if gate_is_open else "")
                else:
                        label.text="Wall"

func notify_gate_state_changed()->void:
        var parent:=get_parent()
        if parent!=null and parent.has_method("gate_state_changed"):
                parent.gate_state_changed(self)

var watchtower_alert_timer:=0.0

# Symmetric Watchtower detection: counts hostile units in range and raises the
# game-side alert (the game gates the player-facing alert by local team).
func process_watchtower_detection(delta:float,parent:Node)->void:
        watchtower_alert_timer=max(0.0,watchtower_alert_timer-delta)
        if watchtower_alert_timer<=0.0 and parent!=null and parent.has_method("watchtower_alert"):
                var detected:=0
                for enemy_unit in parent.units:
                        if is_instance_valid(enemy_unit) and enemy_unit.team!=team and enemy_unit.health>0 and position.distance_to(enemy_unit.position)<=get_watchtower_range():
                                detected+=1
                if detected>0:
                        parent.watchtower_alert(self,detected)
                        watchtower_alert_timer=15.0

func _process(delta:float)->void:
        # Multiplayer client replica: construction progress, production and
        # tower firing are host-authoritative; the client building only
        # refreshes its visuals from replicated values.
        if net_client_world:
                update_health_bar()
                update_construction_display()
                update_upgrade_display()
                return
        process_gate(delta)
        alarm_timer=maxf(0.0,alarm_timer-delta)
        oil_cooldown=maxf(0.0,oil_cooldown-delta)
        if is_instance_valid(production_worker) and (production_worker.health<=0 or production_worker.production_target_building!=self):
                production_worker=null
        if not is_complete:return
        var parent=get_parent()
        if team!=0:
                # M9: the enemy Keep was totally silent offensively - this early
                # return skipped both its arrow attack and the level-2 stone
                # attack the player Keep has. Mirror the player numbers and let
                # the tower firing path handle the Keep as well.
                if building_type=="Keep":
                        attack_range=350.0
                        attack_damage=30
                        attack_cooldown=1.5
                process_enemy_tower(delta)
                if building_type=="Keep" and building_upgrade_level>=2:
                        if parent!=null:process_keep_stone_attack(delta,parent)
                # PvP preparation: the SAME utility behaviors the player's
                # buildings have (Watchtower alert, Beacon, wall attachments) now
                # run for this team as well, with team-relative hostility. The
                # AI-facing tower path above stays byte-identical.
                if building_type=="Watchtower":
                        process_watchtower_detection(delta,parent)
                        return
                if building_type=="Beacon Tower":
                        process_beacon(delta,parent)
                        return
                if building_type=="Wall":
                        process_wall_defense(delta,parent)
                        return
                return
        if building_type=="Watchtower":
                process_watchtower_detection(delta,parent)
                return
        if building_type=="Beacon Tower":
                process_beacon(delta,parent)
                return
        if building_type=="Wall":
                process_wall_defense(delta,parent)
                return
        if building_type not in ["Guard Tower","Keep","Archer Tower","Cannon Tower"]:return
        if building_type=="Keep":
                attack_range=350.0
                attack_damage=30
                attack_cooldown=1.5
                if building_upgrade_level>=2:
                        process_keep_stone_attack(delta,parent)
        attack_timer=max(0.0,attack_timer-delta)
        if attack_timer>0.0:return
        if not parent.has_method("enemy_count"):return
        var hostile_team:int=1-team
        var target:Node2D=null
        var nearest=attack_range
        for u in parent.units:
                if is_instance_valid(u) and u.team==hostile_team and u.health>0:
                        var d=position.distance_to(u.position)
                        if d<nearest:
                                nearest=d
                                target=u
        if building_type=="Cannon Tower":
                for enemy_structure in parent.team_buildings(hostile_team):
                        if is_instance_valid(enemy_structure) and enemy_structure.health>0:
                                var structure_distance:=position.distance_to(enemy_structure.position)
                                if structure_distance<nearest:
                                        nearest=structure_distance
                                        target=enemy_structure
        if target!=null:
                var projectile: Node2D = null
                if parent!=null and parent.has_method("acquire_projectile"):
                        projectile=parent.call("acquire_projectile")
                if projectile==null:
                        projectile=Node2D.new()
                        projectile.set_script(ProjectileScript)
                projectile.target=target
                projectile.damage=attack_damage
                projectile.attacker_team=team
                projectile.position=position+Vector2(0,-24)
                if building_type=="Cannon Tower":
                        projectile.speed=300.0
                        projectile.arc_height=70.0
                        projectile.splash_radius=60.0
                parent.add_child(projectile)
                attack_timer=get_effective_cooldown(attack_cooldown)

# The AI's towers (Guard, Archer, Cannon) shoot the player's units like the player's own towers do;
# Cannon Towers also bombard the player's buildings with splash damage.
func process_enemy_tower(delta:float)->void:
        if building_type not in ["Guard Tower","Archer Tower","Cannon Tower","Keep"]:return
        attack_timer=maxf(0.0,attack_timer-delta)
        if attack_timer>0.0:return
        var parent:=get_parent()
        if parent==null or parent.get("units")==null:return
        var target:Node2D=null
        var nearest:=attack_range
        for u in parent.units:
                if is_instance_valid(u) and u.team==0 and u.health>0 and not u.sheltered:
                        var d:=position.distance_to(u.position)
                        if d<nearest:
                                nearest=d
                                target=u
        if building_type=="Cannon Tower":
                for player_structure in parent.buildings:
                        if is_instance_valid(player_structure) and player_structure.health>0 and not player_structure.is_terrain_work():
                                var structure_distance:=position.distance_to(player_structure.position)
                                if structure_distance<nearest:
                                        nearest=structure_distance
                                        target=player_structure
        if target==null:return
        var projectile: Node2D = null
        if parent!=null and parent.has_method("acquire_projectile"):
                projectile=parent.call("acquire_projectile")
        if projectile==null:
                projectile=Node2D.new()
                projectile.set_script(ProjectileScript)
        projectile.target=target
        projectile.damage=attack_damage
        projectile.attacker_team=team
        projectile.position=position+Vector2(0,-24)
        if building_type=="Cannon Tower":
                projectile.speed=300.0
                projectile.arc_height=70.0
                projectile.splash_radius=60.0
        parent.add_child(projectile)
        attack_timer=get_effective_cooldown(attack_cooldown)

func process_beacon(delta:float,parent:Node)->void:
        beacon_cooldown=maxf(0.0,beacon_cooldown-delta)
        beacon_active_timer=maxf(0.0,beacon_active_timer-delta)
        update_beacon_visual()
        if beacon_cooldown>0.0 or parent==null or parent.get("units")==null:return
        beacon_scan_timer-=delta
        if beacon_scan_timer>0.0:return
        beacon_scan_timer=0.5
        var detected:=0
        for enemy_unit in parent.units:
                if is_instance_valid(enemy_unit) and enemy_unit.team!=team and enemy_unit.health>0 and position.distance_to(enemy_unit.position)<=BEACON_RANGE:
                        detected+=1
        if detected==0:return
        # Light the beacon: every friendly tower and wall weapon nearby fires faster for a while.
        beacon_active_timer=BEACON_DURATION
        beacon_cooldown=BEACON_COOLDOWN
        for structure in parent.team_buildings(team):
                if is_instance_valid(structure) and structure.team==team and structure.is_complete and structure.health>0 and structure!=self and (structure.is_tower() or structure.wall_attachment!="") and position.distance_to(structure.position)<=BEACON_ALARM_RADIUS:
                        structure.alarm_timer=BEACON_DURATION
        if parent.has_method("beacon_ignited"):
                parent.beacon_ignited(self,detected)
        update_beacon_visual()

func update_beacon_visual()->void:
        var flame:=get_node_or_null("BeaconFlame") as Polygon2D
        if flame==null:
                flame=Polygon2D.new()
                flame.name="BeaconFlame"
                flame.polygon=PackedVector2Array([Vector2(0,-62),Vector2(7,-44),Vector2(-7,-44)])
                flame.color=Color(1.0,0.5,0.1,0.95)
                flame.z_index=6
                add_child(flame)
        flame.visible=beacon_active_timer>0.0

func process_wall_defense(delta:float,parent:Node)->void:
        if not WALL_ATTACHMENTS.has(wall_attachment) or not WALL_ATTACHMENTS[wall_attachment].has("range"):return
        attack_timer=maxf(0.0,attack_timer-delta)
        if attack_timer>0.0 or parent==null or parent.get("units")==null:return
        var weapon:Dictionary=WALL_ATTACHMENTS[wall_attachment]
        var target:Node2D=null
        var nearest:float=float(weapon["range"])
        for u in parent.units:
                if is_instance_valid(u) and u.team!=team and u.health>0:
                        var d:=position.distance_to(u.position)
                        if d<nearest:
                                nearest=d
                                target=u
        if target==null:return
        var projectile: Node2D = null
        if parent!=null and parent.has_method("acquire_projectile"):
                projectile=parent.call("acquire_projectile")
        if projectile==null:
                projectile=Node2D.new()
                projectile.set_script(ProjectileScript)
        projectile.target=target
        projectile.damage=int(weapon["damage"])
        projectile.attacker_team=team
        projectile.position=position+Vector2(0,-14)
        parent.add_child(projectile)
        # A Guard Walkway within reach keeps defenders on the wall: weapons nearby fire 25% faster.
        var cooldown:=get_effective_cooldown(float(weapon["cooldown"]))
        for other in parent.buildings:
                if is_instance_valid(other) and other!=self and other.building_type=="Wall" and other.wall_attachment=="walkway" and other.is_complete and other.health>0 and position.distance_to(other.position)<=150.0:
                        cooldown/=1.25
                        break
        attack_timer=cooldown

# Manual defense: scalds everything hostile at the foot of the wall, then leaves a burning pool.
func pour_oil()->bool:
        if building_type!="Wall" or wall_attachment!="boiling_oil" or not is_complete or health<=0 or oil_cooldown>0.0:return false
        var parent:=get_parent()
        if parent==null or parent.get("units")==null:return false
        for unit in parent.units:
                if is_instance_valid(unit) and unit.team!=team and unit.health>0 and not unit.sheltered and position.distance_to(unit.position)<=OIL_RADIUS:
                        var multiplier:=OIL_SIEGE_MULTIPLIER if unit.soldier_data!=null and unit.soldier_data.unit_class=="siege" else 1.0
                        unit.take_damage(roundi(float(OIL_INITIAL_DAMAGE)*multiplier))
                        unit.slow_timer=0.8
                        unit.slow_factor=0.6
        var pool:=Node2D.new()
        pool.set_script(OilPoolScript)
        pool.team=team
        pool.radius=OIL_RADIUS
        pool.position=position
        parent.add_child(pool)
        oil_cooldown=OIL_RECHARGE
        return true

func set_wall_attachment(kind:String)->void:
        if building_type!="Wall" or not WALL_ATTACHMENTS.has(kind) or wall_attachment!="":return
        wall_attachment=kind
        var marker:=Polygon2D.new()
        marker.name="WallAttachment"
        marker.z_index=3
        if kind=="arrow_slit":
                marker.polygon=PackedVector2Array([Vector2(-3,-12),Vector2(3,-12),Vector2(3,-2),Vector2(-3,-2)])
                marker.color=Color(0.1,0.1,0.1,0.95)
        elif kind=="boiling_oil":
                marker.polygon=PackedVector2Array([Vector2(-7,-14),Vector2(0,-17),Vector2(7,-14),Vector2(7,-6),Vector2(0,-3),Vector2(-7,-6)])
                marker.color=Color(0.85,0.4,0.1,0.98)
        elif kind=="ballista":
                marker.polygon=PackedVector2Array([Vector2(0,-16),Vector2(8,-4),Vector2(-8,-4)])
                marker.color=Color(0.65,0.45,0.2,0.98)
        else:
                marker.polygon=PackedVector2Array([Vector2(-14,-9),Vector2(14,-9),Vector2(14,-5),Vector2(-14,-5)])
                marker.color=Color(0.75,0.65,0.45,0.98)
                max_health+=100
                health+=100
                update_health_bar()
        add_child(marker)

func process_keep_stone_attack(delta:float,parent:Node)->void:
        stone_attack_timer=maxf(0.0,stone_attack_timer-delta)
        if stone_attack_timer>0.0 or parent==null:return
        # M9: the stone attack was written for the player Keep only (hostile
        # building list and unit team hardcoded); pick both from the owning
        # team so the enemy Keep fires the exact same numbers through the same
        # level-2 gate.
        var hostile_buildings:Array=parent.enemy_buildings if team==0 else parent.buildings
        var hostile_unit_team:int=1 if team==0 else 0
        var stone_target:Node2D=null
        var stone_target_distance:=450.0
        for enemy_structure in hostile_buildings:
                if is_instance_valid(enemy_structure) and enemy_structure.health>0:
                        var building_distance:=position.distance_to(enemy_structure.position)
                        if building_distance<=stone_target_distance:
                                stone_target_distance=building_distance
                                stone_target=enemy_structure
        if stone_target==null:
                for enemy_soldier in parent.units:
                        if is_instance_valid(enemy_soldier) and enemy_soldier.team==hostile_unit_team and enemy_soldier.health>0:
                                var unit_distance:=position.distance_to(enemy_soldier.position)
                                if unit_distance<=stone_target_distance:
                                        stone_target_distance=unit_distance
                                        stone_target=enemy_soldier
        if stone_target==null:return
        var stone_projectile: Node2D = null
        if parent!=null and parent.has_method("acquire_projectile"):
                stone_projectile=parent.call("acquire_projectile")
        if stone_projectile==null:
                stone_projectile=Node2D.new()
                stone_projectile.set_script(ProjectileScript)
        stone_projectile.target=stone_target
        stone_projectile.attacker_team=team
        stone_projectile.damage=180 if stone_target in hostile_buildings else 80
        stone_projectile.speed=320.0
        stone_projectile.arc_height=90.0
        stone_projectile.position=position+Vector2(0,-28)
        parent.add_child(stone_projectile)
        stone_attack_timer=5.0


func take_damage(amount:int)->void:
        # FIX 2: client replicas never apply damage or destruction locally.
        # The host replicates authoritative health through snapshots and
        # destruction through the despawn event; a local kill here would free
        # the replica while the host still considers the building alive.
        if net_client_world or health<=0 or death_notified:return
        var applied_damage:=int(round(float(amount)*0.75)) if building_type=="Keep" and keep_fortified else amount
        health=max(0,health-applied_damage)
        update_health_bar()
        if health<=0:
                death_notified=true
                if building_type=="Keep":
                        var keep_parent=get_parent()
                        if keep_parent!=null and keep_parent.has_method("release_keep_units"):
                                keep_parent.release_keep_units(self)
                if team==0 and building_type=="Town Center":
                        var parent=get_parent()
                        if parent!=null and parent.has_method("town_center_destroyed"):
                                parent.town_center_destroyed(self)
                if team==0 and building_type!="Town Center":
                        var destroyed_parent=get_parent()
                        if destroyed_parent!=null and destroyed_parent.has_method("player_building_destroyed"):
                                destroyed_parent.player_building_destroyed(self)
                if team==1:
                        var enemy_parent=get_parent()
                        if enemy_parent!=null and enemy_parent.has_method("enemy_building_destroyed"):
                                enemy_parent.enemy_building_destroyed(self)
                # Same freed-corpse window fix as unit.gd: leave the roster arrays at
                # death time so the freed building never sits in a game array across
                # the frame boundary (the per-frame health filter runs mid-_process,
                # so destruction after that point left a freed reference listed until
                # the next frame - a false sanity-monitor leak in destructive battles).
                var roster_parent=get_parent()
                if roster_parent!=null:
                        if "buildings" in roster_parent and roster_parent.buildings.has(self):
                                roster_parent.buildings.erase(self)
                        if "enemy_buildings" in roster_parent and roster_parent.enemy_buildings.has(self):
                                roster_parent.enemy_buildings.erase(self)
                queue_free()
