extends Control

# Isometric minimap: a linear scale of the world, so the camera view stays a plain rectangle.
const MAP_SIZE:=Vector2(220,110)
const REFRESH:=0.25
const PLAYER_COLOR:=Color(0.35,0.75,1.0)
const ENEMY_COLOR:=Color(1.0,0.3,0.25)
const TERRAIN_COLOR:=Color(0.24,0.42,0.2)

var game:Node=null
var scale_factor:=1.0
var timer:=0.0
var dragging:=false

func setup(game_node:Node)->void:
        game=game_node
        custom_minimum_size=MAP_SIZE
        size=MAP_SIZE
        mouse_filter=Control.MOUSE_FILTER_STOP
        # The grid spans (cells-1)*half_tile on each axis of the projection.
        var extent:float=(float(game.GRID.x)-1.0)*game.TILE_W*0.5
        scale_factor=(MAP_SIZE.x*0.5)/extent
        z_index=100
        queue_redraw()

func world_to_minimap(world:Vector2)->Vector2:
        return world*scale_factor+Vector2(MAP_SIZE.x*0.5,0.0)

func minimap_to_world(point:Vector2)->Vector2:
        return (point-Vector2(MAP_SIZE.x*0.5,0.0))/scale_factor

func center_camera_on(world:Vector2)->void:
        var viewport_size:=get_viewport().get_visible_rect().size
        game.camera_offset=viewport_size*0.5-world*game.zoom_level
        game.update_view()

func _gui_input(event:InputEvent)->void:
        if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
                dragging=event.pressed
                if event.pressed:center_camera_on(minimap_to_world(event.position))
                accept_event()
        elif event is InputEventMouseMotion and dragging:
                center_camera_on(minimap_to_world(event.position))
                accept_event()

func _process(delta:float)->void:
        timer-=delta
        if timer>0.0:return
        timer=REFRESH
        queue_redraw()

func local_team()->int:
        var team=game.get("local_player_team") if game!=null else 0
        return 0 if team==null else int(team)

# Friendly/enemy presentation follows the LOCAL PERSPECTIVE, not the team
# identity (PvP prep): switching local_player_team reverses the presentation.
func own_team(team:int)->bool:
        return team==local_team()

func team_color(team:int)->Color:
        return PLAYER_COLOR if own_team(team) else ENEMY_COLOR

func _draw()->void:
        if game==null:return
        draw_rect(Rect2(Vector2.ZERO,MAP_SIZE),Color(0.04,0.05,0.07,0.9))
        var diamond:=PackedVector2Array([
                world_to_minimap(game.grid_to_screen(Vector2i(0,0))),
                world_to_minimap(game.grid_to_screen(Vector2i(game.GRID.x-1,0))),
                world_to_minimap(game.grid_to_screen(Vector2i(game.GRID.x-1,game.GRID.y-1))),
                world_to_minimap(game.grid_to_screen(Vector2i(0,game.GRID.y-1)))])
        draw_colored_polygon(diamond,TERRAIN_COLOR)
        var fog=game.fog
        if fog!=null and fog.enabled and fog.mesh!=null and fog.mesh.get_surface_count()>0:
                # Fog lag fix: the world fog mesh already contains every
                # hidden/explored diamond (visible cells are fully transparent
                # quads), so one transformed draw replaces the old per-cell
                # loop of up to ~14,000 draw_colored_polygon calls per redraw.
                # The mesh is rebuilt by the fog system only when its state
                # changes, so the minimap always renders the current fog.
                # world_to_minimap() is linear (world*scale+offset), which is
                # exactly this transform. Vertex colors carry the fog shades
                # (alpha 0.96 hidden / 0.50 explored versus the previous
                # 0.95 / 0.55 - visually indistinguishable).
                draw_mesh(fog.mesh,null,Transform2D(Vector2(scale_factor,0),Vector2(0,scale_factor),world_to_minimap(Vector2.ZERO)))
        for resource in game.resource_nodes:
                if is_instance_valid(resource) and resource.amount>0 and (fog==null or fog.is_explored_at(resource.position)):
                        draw_rect(Rect2(world_to_minimap(resource.position)-Vector2(1,1),Vector2(2,2)),Color(0.8,0.7,0.25))
        for team in [0,1]:
                # The LOCAL team's structures are always shown with the friendly
                # presentation; the hostile team's only when visible/explored
                # through the fog, with the enemy presentation.
                var color:=team_color(team)
                var is_own:=own_team(team)
                for structure in game.team_buildings(team):
                        if not is_instance_valid(structure) or structure.health<=0 or structure.is_terrain_work():continue
                        if not is_own:
                                if not structure.visible or structure.is_trap():continue
                        draw_rect(Rect2(world_to_minimap(structure.position)-Vector2(2,2),Vector2(4,4)),color)
        for unit in game.units:
                if not is_instance_valid(unit) or unit.health<=0:continue
                if own_team(int(unit.team)):
                        draw_rect(Rect2(world_to_minimap(unit.position)-Vector2(1,1),Vector2(2,2)),Color(0.5,1.0,0.5))
                elif unit.visible:
                        draw_rect(Rect2(world_to_minimap(unit.position)-Vector2(1.5,1.5),Vector2(3,3)),ENEMY_COLOR)
        # Camera rectangle.
        var viewport_size:=get_viewport().get_visible_rect().size
        var top_left:Vector2=(Vector2.ZERO-game.camera_offset)/game.zoom_level
        var bottom_right:Vector2=(viewport_size-game.camera_offset)/game.zoom_level
        var a:=world_to_minimap(top_left)
        var b:=world_to_minimap(bottom_right)
        draw_rect(Rect2(a,b-a),Color(1,1,1,0.9),false,1.0)
        # A5: alert pulses - the alert center records where something happened.
        if game.alert_center!=null:
                var sim_time:float=float(game.sim_time)
                for pulse in game.alert_center.pulses:
                        var remaining:float=float(pulse["until"])-sim_time
                        if remaining<=0.0:continue
                        var radius:=5.0+3.0*sin(sim_time*10.0)
                        var center:=world_to_minimap(pulse["pos"])
                        draw_arc(center,radius,0.0,TAU,16,Color(float(pulse["color"].r),float(pulse["color"].g),float(pulse["color"].b),minf(1.0,remaining)),1.5)
        draw_rect(Rect2(Vector2.ZERO,MAP_SIZE),Color(0.75,0.65,0.4),false,2.0)
